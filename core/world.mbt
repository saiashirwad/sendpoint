
#derive(Eq, Debug)
pub(all) struct Note {
  quote : String
  body : String
}

#derive(Eq, Debug)
pub(all) struct Draft {
  quote : String
  body : String
}

pub fn Draft::new(quote~ : String, body~ : String = "") -> Draft {
  { quote, body }
}

#derive(Eq, Debug)
pub(all) enum Mode {
  Idle
  Drafting(Draft)
  Recording(Draft, save~ : Bool)
  Transcribing(Draft, save~ : Bool)
}

#derive(Eq, Debug)
pub(all) enum Voice {
  Preparing
  Downloading(Int)
  Ready
  Unavailable(String)
}

pub fn Voice::label(self : Voice) -> String {
  match self {
    Preparing => "Preparing voice…"
    Downloading(pct) => "Downloading voice model \{pct}%"
    Ready => ""
    Unavailable(reason) => reason
  }
}

#derive(Eq, Debug)
pub(all) struct World {
  stacks : Array[Array[Note]]
  active : Int
  mode : Mode
  take : Int
  config : Config
  voice : Voice
  readout : Int?
  readouts : Int
}

pub fn World::new(
  stacks? : Array[Array[Note]],
  active? : Int,
  mode? : Mode,
  take? : Int,
  config? : Config,
  voice? : Voice,
  readout? : Int?,
  readouts? : Int
) -> World {
  let stacks = match stacks {
    Some(s) => s
    None => [ [], [], [], [] ]
  }
  let active = match active {
    Some(a) => a
    None => 0
  }
  let mode = match mode {
    Some(m) => m
    None => Idle
  }
  let take = match take {
    Some(t) => t
    None => 0
  }
  let config = match config {
    Some(c) => c
    None => Config::default()
  }
  let voice = match voice {
    Some(v) => v
    None => Preparing
  }
  let readout = match readout {
    Some(r) => r
    None => None
  }
  let readouts = match readouts {
    Some(rs) => rs
    None => 0
  }
  {
    stacks,
    active,
    mode,
    take,
    config,
    voice,
    readout,
    readouts,
  }
}

#derive(Eq, Debug)
pub(all) enum Event {
  Capture(selection~ : String)
  SpeakDown(selection~ : String)
  Quoted(String)
  SpeakUp
  Final(take~ : Int, String)
  Edit(String)
  Commit
  Cancel
  Select(Int)
  Paste
  Open
  Clear
  Configure(Config)
  VoiceChanged(Voice)
  ReadoutElapsed(Int)
  Edited(stack~ : Int, Array[Note])
}

#derive(Eq, Debug)
pub(all) enum Effect {
  MicStart(take~ : Int)
  MicStop(take~ : Int, quote~ : String)
  MicCancel
  ReloadVoiceModel(String)
  PasteText(String)
  Save
  OpenStack(Int)
  BindKeys
  ExpireReadout(Int)
}


fn joined(body : String, spoken : String) -> String {
  let spoken = trimmed(spoken)
  if spoken.is_empty() {
    return body
  }
  if trimmed(body).is_empty() {
    return spoken
  }
  // Check if body ends with whitespace
  let last_char = body.clamped_view(start=body.length() - 1).to_owned()
  if last_char == " " || last_char == "\t" || last_char == "\n" || last_char == "\r" {
    body + spoken
  } else {
    body + " " + spoken
  }
}



pub fn step(w : World, event : Event) -> (World, Array[Effect]) {
  let (next_w, effects) = decide(w, event)
  let final_w = if next_w.mode != Idle {
    { ..next_w, readout : None }
  } else {
    next_w
  }
  (final_w, effects)
}

fn decide(w : World, event : Event) -> (World, Array[Effect]) {
  let stack_count = w.stacks.length()
  match (w.mode, event) {
    (Idle, Capture(selection~)) =>
      ({ ..w, mode : Drafting(Draft::new(quote=selection)) }, [])

    (Idle, SpeakDown(selection~)) =>
      if w.voice != Ready {
        ({ ..w, mode : Drafting(Draft::new(quote=selection)) }, [])
      } else {
        let next_take = w.take + 1
        ({ ..w, take : next_take, mode : Recording(Draft::new(quote=selection), save=true) }, [MicStart(take=next_take)])
      }

    (Drafting(_), SpeakDown(_)) =>
      if w.voice != Ready {
        (w, [])
      } else {
        let next_take = w.take + 1
        match w.mode {
          Drafting(draft) =>
            ({ ..w, take : next_take, mode : Recording(draft, save=false) }, [MicStart(take=next_take)])
          _ => (w, [])
        }
      }

    (Recording(draft, save~), SpeakDown(_)) =>
      match w.config.voice {
        Tap =>
          ({ ..w, mode : Transcribing(draft, save~) }, [MicStop(take=w.take, quote=draft.quote)])
        _ => (w, [])
      }

    (Recording(draft, save~), SpeakUp) =>
      match w.config.voice {
        Hold =>
          ({ ..w, mode : Transcribing(draft, save~) }, [MicStop(take=w.take, quote=draft.quote)])
        _ => (w, [])
      }

    (Recording(draft, save~), Final(take~, text)) | (Transcribing(draft, save~), Final(take~, text)) =>
      if take == w.take {
        let next_draft = Draft::new(quote=draft.quote, body=joined(draft.body, text))
        if !save || trimmed(text).is_empty() {
          ({ ..w, mode : Drafting(next_draft) }, [])
        } else {
          step({ ..w, mode : Drafting(next_draft) }, Commit)
        }
      } else {
        (w, [])
      }

    (Drafting(draft), Quoted(text)) =>
      if draft.quote.is_empty() {
        ({ ..w, mode : Drafting(Draft::new(quote=text, body=draft.body)) }, [])
      } else {
        (w, [])
      }

    (Recording(draft, save~), Quoted(text)) =>
      if draft.quote.is_empty() {
        ({ ..w, mode : Recording(Draft::new(quote=text, body=draft.body), save~) }, [])
      } else {
        (w, [])
      }

    (Transcribing(draft, save~), Quoted(text)) =>
      if draft.quote.is_empty() {
        ({ ..w, mode : Transcribing(Draft::new(quote=text, body=draft.body), save~) }, [])
      } else {
        (w, [])
      }

    (Drafting(draft), Edit(text)) =>
      ({ ..w, mode : Drafting(Draft::new(quote=draft.quote, body=text)) }, [])

    (Drafting(draft), Commit) => {
      let trimmed_quote = trimmed(draft.quote)
      let trimmed_body = trimmed(draft.body)
      let new_stacks = []
      for i = 0; i < w.stacks.length(); i = i + 1 {
        if i == w.active {
          let notes = []
          for note in w.stacks[i] {
            notes.push(note)
          }
          if !trimmed_quote.is_empty() || !trimmed_body.is_empty() {
            notes.push({ quote : trimmed_quote, body : trimmed_body })
          }
          new_stacks.push(notes)
        } else {
          let notes = []
          for note in w.stacks[i] {
            notes.push(note)
          }
          new_stacks.push(notes)
        }
      }
      let effects = if !trimmed_quote.is_empty() || !trimmed_body.is_empty() {
        [Save]
      } else {
        []
      }
      ({ ..w, mode : Idle, stacks : new_stacks }, effects)
    }

    (Drafting(_), Cancel) =>
      ({ ..w, mode : Idle }, [])

    (Recording(_), Cancel) | (Transcribing(_), Cancel) =>
      ({ ..w, mode : Idle }, [MicCancel])

    (_, Select(index)) =>
      if index >= 0 && index < stack_count {
        let effects = if index == w.active { [] } else { [Save] }
        let next_readouts = w.readouts + 1
        let (next_readout, readouts_val) = if w.mode == Idle {
          (Some(next_readouts), next_readouts)
        } else {
          (w.readout, w.readouts)
        }
        let all_effects = if w.mode == Idle {
          let effs = []
          for e in effects {
            effs.push(e)
          }
          effs.push(ExpireReadout(next_readouts))
          effs
        } else {
          let effs = []
          for e in effects {
            effs.push(e)
          }
          effs
        }
        ({ ..w, active : index, readout : next_readout, readouts : readouts_val }, all_effects)
      } else {
        (w, [])
      }

    (_, Edited(stack~, notes)) =>
      if stack >= 0 && stack < stack_count && notes != w.stacks[stack] {
        let new_stacks = []
        for i = 0; i < w.stacks.length(); i = i + 1 {
          if i == stack {
            let ns = []
            for n in notes {
              ns.push(n)
            }
            new_stacks.push(ns)
          } else {
            let ns = []
            for n in w.stacks[i] {
              ns.push(n)
            }
            new_stacks.push(ns)
          }
        }
        ({ ..w, stacks : new_stacks }, [])
      } else {
        (w, [])
      }

    (_, ReadoutElapsed(n)) =>
      match w.readout {
        Some(val) =>
          if val == n {
            ({ ..w, readout : None }, [])
          } else {
            (w, [])
          }
        None => (w, [])
      }

    (Idle, Paste) =>
      if !w.stacks[w.active].is_empty() {
        let md = export_markdown(w.config.preamble, w.stacks[w.active])
        let new_stacks = []
        for i = 0; i < w.stacks.length(); i = i + 1 {
          if i == w.active {
            new_stacks.push([])
          } else {
            let ns = []
            for n in w.stacks[i] {
              ns.push(n)
            }
            new_stacks.push(ns)
          }
        }
        ({ ..w, stacks : new_stacks }, [PasteText(md), Save])
      } else {
        (w, [])
      }

    (Idle, Clear) =>
      if !w.stacks[w.active].is_empty() {
        let new_stacks = []
        for i = 0; i < w.stacks.length(); i = i + 1 {
          if i == w.active {
            new_stacks.push([])
          } else {
            let ns = []
            for n in w.stacks[i] {
              ns.push(n)
            }
            new_stacks.push(ns)
          }
        }
        ({ ..w, stacks : new_stacks }, [Save])
      } else {
        (w, [])
      }

    (Idle, Open) =>
      (w, [OpenStack(w.active)])

    (_, Configure(cfg)) => {
      let keys_changed = cfg.keys != w.config.keys
      let model_changed = cfg.voice_model != w.config.voice_model && !trimmed(cfg.voice_model).is_empty()
      let effs = []
      if keys_changed {
        effs.push(BindKeys)
      }
      if model_changed {
        effs.push(ReloadVoiceModel(cfg.voice_model))
      }
      ({ ..w, config : cfg }, effs)
    }

    (_, VoiceChanged(v)) =>
      ({ ..w, voice : v }, [])

    _ => (w, [])
  }
}
