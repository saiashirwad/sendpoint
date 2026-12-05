
#derive(Eq, Debug)
pub(all) struct Note {
  quote : String
  body : String
}

#derive(Eq, Debug)
pub(all) struct Draft {
  quote : String
  detached_quote : String
  body : String
}

pub fn Draft::new(
  quote~ : String,
  body~ : String = "",
  detached_quote~ : String = "",
) -> Draft {
  { quote, detached_quote, body }
}

#derive(Eq, Debug)
pub(all) enum PanelView {
  Capture
  StackDrawer
  Settings
}

#derive(Eq, Debug)
pub(all) struct PasteArchive {
  stack : Int
  notes : Array[Note]
}

#derive(Eq, Debug)
pub(all) enum Mode {
  Idle
  Drafting(Draft)
  Recording(Draft, save~ : Bool, latched~ : Bool, down_ms~ : Int64)
  Transcribing(Draft, save~ : Bool)
  VoicePreview(Draft, preview_id~ : Int)
  PasteToast(PasteArchive, toast_id~ : Int)
  /// Brief one-line message (e.g. "Nothing recorded") that closes itself.
  Notice(String, notice_id~ : Int)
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
  prompts : Array[String]
  active : Int
  mode : Mode
  panel_view : PanelView
  take : Int
  config : Config
  voice : Voice
  paste_archive : PasteArchive?
  toast_seq : Int
}

pub fn World::new(
  stacks? : Array[Array[Note]],
  prompts? : Array[String],
  active? : Int,
  mode? : Mode,
  panel_view? : PanelView,
  take? : Int,
  config? : Config,
  voice? : Voice,
  paste_archive? : PasteArchive?,
  toast_seq? : Int,
) -> World {
  let stacks = match stacks {
    Some(s) => s
    None => [[], [], [], []]
  }
  let prompts = match prompts {
    Some(p) => p
    None => ["", "", "", ""]
  }
  let active = match active {
    Some(a) => a
    None => 0
  }
  let mode = match mode {
    Some(m) => m
    None => Idle
  }
  let panel_view = match panel_view {
    Some(v) => v
    None => Capture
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
  let paste_archive = match paste_archive {
    Some(pa) => pa
    None => None
  }
  let toast_seq = match toast_seq {
    Some(ts) => ts
    None => 0
  }
  {
    stacks,
    prompts,
    active,
    mode,
    panel_view,
    take,
    config,
    voice,
    paste_archive,
    toast_seq,
  }
}

pub let hybrid_hold_threshold_ms : Int64 = 250L

#derive(Eq, Debug)
pub(all) enum Event {
  Capture(selection~ : String)
  SpeakDown(selection~ : String, now_ms~ : Int64)
  Quoted(String)
  SpeakUp(now_ms~ : Int64)
  SpeakStopNow
  Final(take~ : Int, String)
  Edit(String)
  DetachExcerpt
  ReattachExcerpt
  Commit
  Cancel
  Select(Int)
  ToggleDrawer
  ToggleSettings
  CloseOverlay
  EditNote(index~ : Int, body~ : String)
  DeleteNote(index~ : Int)
  RenameStack(String)
  SetStackPrompt(String)
  Paste
  UndoPaste
  Open
  Clear
  Configure(Config)
  SetShortcut(Action, Shortcut?)
  SetVoiceModel(String)
  VoiceChanged(Voice)
  EditVoicePreview
  PreviewElapsed(Int)
  ToastElapsed(Int)
  Edited(stack~ : Int, Array[Note])
  EditedPrompt(stack~ : Int, String)
}

#derive(Eq, Debug)
pub(all) enum Effect {
  MicStart(take~ : Int)
  MicStop(take~ : Int, quote~ : String)
  MicCancel
  ReloadVoiceModel(String)
  PasteText(String)
  Save
  SaveConfig
  OpenStack(Int)
  BindKeys
  ExpirePreview(Int)
  ExpireToast(Int)
}

fn joined(body : String, spoken : String) -> String {
  let spoken = trimmed(spoken)
  if spoken.is_empty() {
    return body
  }
  if trimmed(body).is_empty() {
    return spoken
  }
  let last_char = body.clamped_view(start=body.length() - 1).to_owned()
  if last_char == " " || last_char == "\t" || last_char == "\n" || last_char == "\r" {
    body + spoken
  } else {
    body + " " + spoken
  }
}

fn clone_stacks(stacks : Array[Array[Note]]) -> Array[Array[Note]] {
  let out : Array[Array[Note]] = []
  for s in stacks {
    let ns : Array[Note] = []
    for n in s {
      ns.push(n)
    }
    out.push(ns)
  }
  out
}

fn clone_prompts(prompts : Array[String]) -> Array[String] {
  let out : Array[String] = []
  for p in prompts {
    out.push(p)
  }
  out
}

fn active_prompt_for(w : World) -> String {
  if w.active >= 0 && w.active < w.prompts.length() {
    trimmed(w.prompts[w.active])
  } else {
    ""
  }
}

pub fn step(w : World, event : Event) -> (World, Array[Effect]) {
  decide(w, event)
}

fn decide(w : World, event : Event) -> (World, Array[Effect]) {
  let stack_count = w.stacks.length()
  match (w.mode, event) {
    (Idle, Capture(selection~))
    | (PasteToast(_, ..), Capture(selection~))
    | (Notice(_, ..), Capture(selection~))
    | (VoicePreview(_, ..), Capture(selection~)) =>
      ({ ..w, mode: Drafting(Draft::new(quote=selection)), panel_view: Capture }, [])

    (Idle, SpeakDown(selection~, now_ms~))
    | (PasteToast(_, ..), SpeakDown(selection~, now_ms~))
    | (Notice(_, ..), SpeakDown(selection~, now_ms~))
    | (VoicePreview(_, ..), SpeakDown(selection~, now_ms~)) =>
      if w.voice != Ready {
        ({ ..w, mode: Drafting(Draft::new(quote=selection)), panel_view: Capture }, [])
      } else {
        let next_take = w.take + 1
        (
          {
            ..w,
            take: next_take,
            mode: Recording(
              Draft::new(quote=selection),
              save=true,
              latched=false,
              down_ms=now_ms,
            ),
            panel_view: Capture,
          },
          [MicStart(take=next_take)],
        )
      }

    (Drafting(draft), SpeakDown(now_ms~, ..)) =>
      if w.voice != Ready {
        (w, [])
      } else {
        let next_take = w.take + 1
        (
          {
            ..w,
            take: next_take,
            mode: Recording(draft, save=false, latched=false, down_ms=now_ms),
          },
          [MicStart(take=next_take)],
        )
      }

    // Second tap while latched stops recording
    (Recording(draft, save~, latched=true, ..), SpeakDown(..)) =>
      (
        { ..w, mode: Transcribing(draft, save~) },
        [MicStop(take=w.take, quote=draft.quote)],
      )

    // Hybrid gesture on key-up: <250ms latches, >=250ms stops on release
    (Recording(draft, save~, latched=false, down_ms~), SpeakUp(now_ms~)) =>
      if now_ms - down_ms >= hybrid_hold_threshold_ms {
        (
          { ..w, mode: Transcribing(draft, save~) },
          [MicStop(take=w.take, quote=draft.quote)],
        )
      } else {
        (
          { ..w, mode: Recording(draft, save~, latched=true, down_ms~) },
          [],
        )
      }

    (Recording(draft, save~, ..), SpeakStopNow) =>
      (
        { ..w, mode: Transcribing(draft, save~) },
        [MicStop(take=w.take, quote=draft.quote)],
      )

    (Recording(draft, save~, ..), Final(take~, text))
    | (Transcribing(draft, save~), Final(take~, text)) =>
      if take == w.take {
        let next_draft = Draft::new(
          quote=draft.quote,
          detached_quote=draft.detached_quote,
          body=joined(draft.body, text),
        )
        if save && trimmed(next_draft.body).is_empty() {
          // Voice-only take that heard nothing: say so briefly, then close.
          let next_seq = w.toast_seq + 1
          (
            {
              ..w,
              toast_seq: next_seq,
              mode: Notice("Nothing recorded", notice_id=next_seq),
              panel_view: Capture,
            },
            [ExpirePreview(next_seq)],
          )
        } else if !save || trimmed(text).is_empty() {
          ({ ..w, mode: Drafting(next_draft) }, [])
        } else {
          let trimmed_quote = trimmed(next_draft.quote)
          let trimmed_body = trimmed(next_draft.body)
          let new_stacks = clone_stacks(w.stacks)
          if w.active >= 0 && w.active < new_stacks.length() {
            new_stacks[w.active].push({ quote: trimmed_quote, body: trimmed_body })
          }
          let next_seq = w.toast_seq + 1
          (
            {
              ..w,
              stacks: new_stacks,
              toast_seq: next_seq,
              mode: VoicePreview(next_draft, preview_id=next_seq),
              panel_view: Capture,
            },
            [Save, ExpirePreview(next_seq)],
          )
        }
      } else {
        (w, [])
      }

    (VoicePreview(draft, ..), EditVoicePreview) => {
      // Pop the just-saved note back into Drafting so editing does not duplicate it
      let new_stacks = clone_stacks(w.stacks)
      let mut popped = false
      if w.active >= 0 &&
        w.active < new_stacks.length() &&
        !new_stacks[w.active].is_empty() {
        ignore(new_stacks[w.active].pop())
        popped = true
      }
      let effs = if popped { [Save] } else { [] }
      (
        { ..w, stacks: new_stacks, mode: Drafting(draft), panel_view: Capture },
        effs,
      )
    }

    (VoicePreview(_, preview_id~), PreviewElapsed(id)) =>
      if id == preview_id {
        ({ ..w, mode: Idle, panel_view: Capture }, [])
      } else {
        (w, [])
      }

    (Notice(_, notice_id~), PreviewElapsed(id)) =>
      if id == notice_id {
        ({ ..w, mode: Idle, panel_view: Capture }, [])
      } else {
        (w, [])
      }

    (PasteToast(_, toast_id~), ToastElapsed(id)) =>
      if id == toast_id {
        ({ ..w, mode: Idle, panel_view: Capture }, [])
      } else {
        (w, [])
      }

    (Drafting(draft), Quoted(text)) =>
      if draft.quote.is_empty() && draft.detached_quote.is_empty() {
        ({ ..w, mode: Drafting({ ..draft, quote: text }) }, [])
      } else {
        (w, [])
      }

    (Recording(draft, save~, latched~, down_ms~), Quoted(text)) =>
      if draft.quote.is_empty() && draft.detached_quote.is_empty() {
        ({ ..w, mode: Recording({ ..draft, quote: text }, save~, latched~, down_ms~) }, [])
      } else {
        (w, [])
      }

    (Transcribing(draft, save~), Quoted(text)) =>
      if draft.quote.is_empty() && draft.detached_quote.is_empty() {
        ({ ..w, mode: Transcribing({ ..draft, quote: text }, save~) }, [])
      } else {
        (w, [])
      }

    (Drafting(draft), Edit(text)) =>
      ({ ..w, mode: Drafting({ ..draft, body: text }) }, [])

    (Drafting(draft), DetachExcerpt) =>
      if !draft.quote.is_empty() {
        (
          {
            ..w,
            mode: Drafting({ ..draft, quote: "", detached_quote: draft.quote }),
          },
          [],
        )
      } else {
        (w, [])
      }

    (Drafting(draft), ReattachExcerpt) =>
      if draft.quote.is_empty() && !draft.detached_quote.is_empty() {
        (
          {
            ..w,
            mode: Drafting({ ..draft, quote: draft.detached_quote, detached_quote: "" }),
          },
          [],
        )
      } else {
        (w, [])
      }

    (Drafting(draft), Commit) => {
      let trimmed_quote = trimmed(draft.quote)
      let trimmed_body = trimmed(draft.body)
      let has_content = !trimmed_quote.is_empty() || !trimmed_body.is_empty()
      let new_stacks = clone_stacks(w.stacks)
      if has_content && w.active >= 0 && w.active < new_stacks.length() {
        new_stacks[w.active].push({ quote: trimmed_quote, body: trimmed_body })
      }
      let effects = if has_content { [Save] } else { [] }
      let next_mode : Mode = match w.panel_view {
        StackDrawer => Drafting(Draft::new(quote="", body=""))
        _ => Idle
      }
      let next_view : PanelView = match w.panel_view {
        StackDrawer => StackDrawer
        _ => Capture
      }
      ({ ..w, mode: next_mode, panel_view: next_view, stacks: new_stacks }, effects)
    }

    (Drafting(_), Cancel) =>
      match w.panel_view {
        Capture => ({ ..w, mode: Idle, panel_view: Capture }, [])
        StackDrawer | Settings => ({ ..w, panel_view: Capture }, [])
      }

    (VoicePreview(_, ..), Cancel)
    | (PasteToast(_, ..), Cancel)
    | (Notice(_, ..), Cancel) =>
      ({ ..w, mode: Idle, panel_view: Capture }, [])

    (Recording(_, ..), Cancel) | (Transcribing(_, ..), Cancel) =>
      ({ ..w, mode: Idle, panel_view: Capture }, [MicCancel])

    (Idle, ToggleDrawer)
    | (PasteToast(_, ..), ToggleDrawer)
    | (Notice(_, ..), ToggleDrawer)
    | (VoicePreview(_, ..), ToggleDrawer) =>
      ({ ..w, mode: Drafting(Draft::new(quote="")), panel_view: StackDrawer }, [])

    (Drafting(_), ToggleDrawer) => {
      let next_view : PanelView = match w.panel_view {
        StackDrawer => Capture
        _ => StackDrawer
      }
      ({ ..w, panel_view: next_view }, [])
    }

    (Idle, ToggleSettings)
    | (PasteToast(_, ..), ToggleSettings)
    | (Notice(_, ..), ToggleSettings)
    | (VoicePreview(_, ..), ToggleSettings) =>
      ({ ..w, mode: Drafting(Draft::new(quote="")), panel_view: Settings }, [])

    (Drafting(_), ToggleSettings) => {
      let next_view : PanelView = match w.panel_view {
        Settings => Capture
        _ => Settings
      }
      ({ ..w, panel_view: next_view }, [])
    }

    (_, CloseOverlay) =>
      ({ ..w, panel_view: Capture }, [])

    (_, Select(index)) =>
      if index >= 0 && index < stack_count {
        let effects = if index == w.active { [] } else { [Save] }
        ({ ..w, active: index }, effects)
      } else {
        (w, [])
      }

    (_, EditNote(index~, body~)) =>
      if w.active >= 0 &&
        w.active < stack_count &&
        index >= 0 &&
        index < w.stacks[w.active].length() {
        let cur = w.stacks[w.active][index]
        if cur.body == body {
          (w, [])
        } else {
          let new_stacks = clone_stacks(w.stacks)
          new_stacks[w.active][index] = { ..cur, body }
          ({ ..w, stacks: new_stacks }, [Save])
        }
      } else {
        (w, [])
      }

    (_, DeleteNote(index~)) =>
      if w.active >= 0 &&
        w.active < stack_count &&
        index >= 0 &&
        index < w.stacks[w.active].length() {
        let new_stacks = clone_stacks(w.stacks)
        ignore(new_stacks[w.active].remove(index))
        ({ ..w, stacks: new_stacks }, [Save])
      } else {
        (w, [])
      }

    (_, RenameStack(name)) => {
      let cleaned = trimmed(name)
      let resolved = if cleaned.is_empty() {
        "Stack " + (w.active + 1).to_string()
      } else {
        cleaned
      }
      if w.active >= 0 &&
        w.active < w.config.names.length() &&
        w.config.names[w.active] != resolved {
        let next_cfg = w.config.with_name(w.active, resolved)
        ({ ..w, config: next_cfg }, [Save, SaveConfig])
      } else {
        (w, [])
      }
    }

    (_, SetStackPrompt(prompt)) =>
      if w.active >= 0 && w.active < w.prompts.length() && w.prompts[w.active] != prompt {
        let next_prompts = clone_prompts(w.prompts)
        next_prompts[w.active] = prompt
        ({ ..w, prompts: next_prompts }, [Save])
      } else {
        (w, [])
      }

    (_, Edited(stack~, notes)) =>
      if stack >= 0 && stack < stack_count && notes != w.stacks[stack] {
        let new_stacks = clone_stacks(w.stacks)
        let ns : Array[Note] = []
        for n in notes {
          ns.push(n)
        }
        new_stacks[stack] = ns
        ({ ..w, stacks: new_stacks }, [])
      } else {
        (w, [])
      }

    (_, EditedPrompt(stack~, prompt)) =>
      if stack >= 0 && stack < w.prompts.length() && prompt != w.prompts[stack] {
        let next_prompts = clone_prompts(w.prompts)
        next_prompts[stack] = prompt
        ({ ..w, prompts: next_prompts }, [])
      } else {
        (w, [])
      }

    (Idle, Paste)
    | (PasteToast(_, ..), Paste)
    | (VoicePreview(_, ..), Paste)
    | (Notice(_, ..), Paste) =>
      if !w.stacks[w.active].is_empty() {
        let md = export_markdown(active_prompt_for(w), w.stacks[w.active])
        let archived : Array[Note] = []
        for n in w.stacks[w.active] {
          archived.push(n)
        }
        let archive : PasteArchive = { stack: w.active, notes: archived }
        let new_stacks = clone_stacks(w.stacks)
        new_stacks[w.active] = []
        let next_seq = w.toast_seq + 1
        (
          {
            ..w,
            stacks: new_stacks,
            paste_archive: Some(archive),
            toast_seq: next_seq,
            mode: PasteToast(archive, toast_id=next_seq),
            panel_view: Capture,
          },
          [PasteText(md), Save, ExpireToast(next_seq)],
        )
      } else {
        (w, [])
      }

    (_, UndoPaste) =>
      match w.paste_archive {
        Some(archive) =>
          if archive.stack >= 0 && archive.stack < stack_count {
            let new_stacks = clone_stacks(w.stacks)
            let restored : Array[Note] = []
            for n in archive.notes {
              restored.push(n)
            }
            for n in new_stacks[archive.stack] {
              restored.push(n)
            }
            new_stacks[archive.stack] = restored
            let next_mode = match w.mode {
              PasteToast(_, ..) => Idle
              other => other
            }
            (
              {
                ..w,
                stacks: new_stacks,
                active: archive.stack,
                paste_archive: None,
                mode: next_mode,
              },
              [Save],
            )
          } else {
            ({ ..w, paste_archive: None }, [])
          }
        None => (w, [])
      }

    (Idle, Clear) =>
      if !w.stacks[w.active].is_empty() {
        let new_stacks = clone_stacks(w.stacks)
        new_stacks[w.active] = []
        ({ ..w, stacks: new_stacks }, [Save])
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
      ({ ..w, config: cfg }, effs)
    }

    (_, SetShortcut(action, shortcut)) => {
      let idx = action.index()
      if idx >= 0 && idx < w.config.keys.length() && w.config.keys[idx] != shortcut {
        let next_keys = w.config.keys.copy()
        // Clear any conflicting action that already owns this shortcut
        match shortcut {
          Some(sc) =>
            for i = 0; i < next_keys.length(); i = i + 1 {
              if i != idx && next_keys[i] == Some(sc) {
                next_keys[i] = None
              }
            }
          None => ()
        }
        next_keys[idx] = shortcut
        let next_cfg = { ..w.config, keys: next_keys }
        ({ ..w, config: next_cfg }, [BindKeys, SaveConfig])
      } else {
        (w, [])
      }
    }

    (_, SetVoiceModel(model)) => {
      let m = trimmed(model)
      if !m.is_empty() && m != w.config.voice_model {
        let next_cfg = { ..w.config, voice_model: m }
        ({ ..w, config: next_cfg }, [ReloadVoiceModel(m), SaveConfig])
      } else {
        (w, [])
      }
    }

    (_, VoiceChanged(v)) =>
      ({ ..w, voice: v }, [])

    _ => (w, [])
  }
}
