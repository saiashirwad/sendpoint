///|
/// Pure state-machine transitions split by mode.

///|
fn joined(body : String, spoken : String) -> String {
  let spoken = trimmed(spoken)
  guard !spoken.is_empty() else { return body }
  guard !trimmed(body).is_empty() else { return spoken }
  let last_char = body.clamped_view(start=body.length() - 1)
  if last_char == " " ||
    last_char == "\t" ||
    last_char == "\n" ||
    last_char == "\r" {
    "\{body}\{spoken}"
  } else {
    "\{body} \{spoken}"
  }
}

///|
fn fill_quote_if_empty(draft : Draft, text : String) -> Draft? {
  if draft.quote.is_empty() && draft.detached_quote.is_empty() {
    Some({ ..draft, quote: text, })
  } else {
    None
  }
}

///|
fn draft_to_note(draft : Draft) -> Note {
  Note::new(
    quote=trimmed(draft.quote),
    body=trimmed(draft.body),
    frames=draft.frames.copy(),
    contact_sheet=draft.contact_sheet,
  )
}

///|
fn perform_paste(
  w : World,
  draft_opt : Draft?,
  target_editable : Bool,
) -> (World, Array[Effect]) {
  let (w1, committed) = match draft_opt {
    Some(d) if d.has_content() =>
      (w.with_active_stack(fn(s) { s.push_note(draft_to_note(d)) }), true)
    _ => (w, false)
  }
  let cur = w1.active_stack()
  guard !cur.notes.is_empty() else { return (w1, []) }
  let md = export_markdown(cur.notes)
  let next_seq = w1.toast_seq + 1
  if !target_editable {
    let effs : Array[Effect] = if committed {
      [CopyText(md), Save, ExpirePreview(next_seq)]
    } else {
      [CopyText(md), ExpirePreview(next_seq)]
    }
    return (
      {
        ..w1,
        toast_seq: next_seq,
        mode: Notice(
          "No text field focused — copied to clipboard",
          notice_id=next_seq,
        ),
      },
      effs,
    )
  }
  let archive : PasteArchive = {
    stack: w1.active,
    notes: cur.notes.copy(),
    cleared: false,
  }
  let next_w = w1.with_active_stack(fn(s) { s.with_notes([]) })
  (
    {
      ..next_w,
      paste_archive: Some(archive),
      toast_seq: next_seq,
      mode: PasteToast(archive, toast_id=next_seq),
    },
    [PasteText(md), Save, ExpireToast(next_seq)],
  )
}

///|
fn perform_clear(w : World) -> (World, Array[Effect]) {
  let cur = w.active_stack()
  guard !cur.notes.is_empty() else { return (w, []) }
  let archive : PasteArchive = {
    stack: w.active,
    notes: cur.notes.copy(),
    cleared: true,
  }
  let next_seq = w.toast_seq + 1
  let next_w = w.with_active_stack(fn(s) { s.with_notes([]) })
  (
    {
      ..next_w,
      paste_archive: Some(archive),
      toast_seq: next_seq,
      mode: PasteToast(archive, toast_id=next_seq),
    },
    [Save, ExpireToast(next_seq)],
  )
}

///|
fn handle_final(
  w : World,
  draft : Draft,
  save : Bool,
  take : Int32,
  text : String,
) -> (World, Array[Effect]) {
  guard take == w.take else { return (w, []) }
  let next_draft = Draft::new(
    quote=draft.quote,
    detached_quote=draft.detached_quote,
    body=joined(draft.body, text),
    frames=draft.frames.copy(),
    contact_sheet=draft.contact_sheet,
  )
  if save && trimmed(next_draft.body).is_empty() {
    let next_seq = w.toast_seq + 1
    (
      {
        ..w,
        toast_seq: next_seq,
        mode: Notice("Nothing recorded", notice_id=next_seq),
        meter: Meter::empty(),
      },
      [ExpirePreview(next_seq)],
    )
  } else if !save || trimmed(text).is_empty() {
    (
      {
        ..w,
        mode: Drafting(next_draft, queue_open=false, view=Capture),
        meter: Meter::empty(),
      },
      [],
    )
  } else {
    let note = draft_to_note(next_draft)
    let next_seq = w.toast_seq + 1
    let next_w = w.with_active_stack(fn(s) { s.push_note(note) })
    (
      {
        ..next_w,
        toast_seq: next_seq,
        mode: VoicePreview(note, preview_id=next_seq),
        meter: Meter::empty(),
      },
      [Save, ExpirePreview(next_seq)],
    )
  }
}

///|
fn finish_annotation_note(
  w : World,
  spoken : String,
  payload : String,
) -> (World, Array[Effect]) {
  let (frames, contact_sheet) = parse_annotation_payload(payload)
  let note = Note::new(quote="", body=trimmed(spoken), frames~, contact_sheet~)
  let next_seq = w.toast_seq + 1
  let next_w = w.with_active_stack(fn(s) { s.push_note(note) })
  (
    {
      ..next_w,
      toast_seq: next_seq,
      mode: VoicePreview(note, preview_id=next_seq),
      meter: Meter::empty(),
    },
    [Save, ExpirePreview(next_seq)],
  )
}

///|
fn start_annotate(w : World) -> (World, Array[Effect]) {
  if w.voice == Ready {
    let next_take = w.take + 1
    (
      {
        ..w,
        take: next_take,
        mode: Annotating(recording=true),
        meter: Meter::empty(),
      },
      [AnnotateBegin, MicStart(take=next_take)],
    )
  } else {
    (
      { ..w, mode: Annotating(recording=false), meter: Meter::empty(), },
      [AnnotateBegin],
    )
  }
}

///|
fn step_resting(w : World, event : Event) -> (World, Array[Effect])? {
  match event {
    AnnotateStart | AnnotateKey(down=true) => Some(start_annotate(w))
    Capture(selection~) =>
      Some(
        (
          {
            ..w,
            mode: Drafting(
              Draft::new(quote=selection),
              queue_open=false,
              view=Capture,
            ),
          },
          [],
        ),
      )
    SpeakDown(selection~, now_ms~) =>
      if w.voice != Ready {
        let needs_load = match w.voice {
          NotLoaded | Unavailable(_) => true
          _ => false
        }
        let next_voice : Voice = if needs_load { Preparing } else { w.voice }
        let effs : Array[Effect] = if needs_load {
          [ReloadVoiceModel(w.config.voice_model)]
        } else {
          []
        }
        Some(
          (
            {
              ..w,
              voice: next_voice,
              mode: VoiceSetup(Draft::new(quote=selection), save=true),
            },
            effs,
          ),
        )
      } else {
        let next_take = w.take + 1
        Some(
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
              meter: Meter::empty(),
            },
            [MicStart(take=next_take)],
          ),
        )
      }
    ToggleDrawer =>
      Some(
        (
          {
            ..w,
            mode: Drafting(Draft::new(quote=""), queue_open=true, view=Capture),
          },
          [],
        ),
      )
    ToggleSettings =>
      Some(
        (
          {
            ..w,
            mode: Drafting(
              Draft::new(quote=""),
              queue_open=false,
              view=Settings,
            ),
          },
          [],
        ),
      )
    Paste(target_editable~) => Some(perform_paste(w, None, target_editable))
    Clear => Some(perform_clear(w))
    Cancel if w.mode != Idle => Some(({ ..w, mode: Idle, }, []))
    EditVoicePreview =>
      match w.mode {
        VoicePreview(note, ..) => {
          let (updated_stack, popped) = w.active_stack().pop_note()
          let next_w = w.with_active_stack(fn(_) { updated_stack })
          let effs = if popped is Some(_) { [Save] } else { [] }
          let draft = Draft::new(
            quote=note.quote,
            body=note.body,
            frames=note.frames.copy(),
            contact_sheet=note.contact_sheet,
          )
          Some(
            (
              {
                ..next_w,
                mode: Drafting(draft, queue_open=false, view=Capture),
              },
              effs,
            ),
          )
        }
        _ => None
      }
    DiscardVoicePreview =>
      match w.mode {
        VoicePreview(_, ..) => {
          let (updated_stack, popped) = w.active_stack().pop_note()
          let next_w = w.with_active_stack(fn(_) { updated_stack })
          let effs = if popped is Some(_) { [Save] } else { [] }
          Some(({ ..next_w, mode: Idle, }, effs))
        }
        _ => None
      }
    PreviewElapsed(id) =>
      match w.mode {
        VoicePreview(_, preview_id~) if id == preview_id =>
          Some(({ ..w, mode: Idle, }, []))
        Notice(_, notice_id~) if id == notice_id =>
          Some(({ ..w, mode: Idle, }, []))
        _ => Some((w, []))
      }
    ToastElapsed(id) =>
      match w.mode {
        PasteToast(_, toast_id~) if id == toast_id =>
          Some(({ ..w, mode: Idle, }, []))
        _ => Some((w, []))
      }
    _ => None
  }
}

///|
fn step_drafting(
  w : World,
  draft : Draft,
  queue_open : Bool,
  view : PanelView,
  event : Event,
) -> (World, Array[Effect])? {
  match event {
    SpeakDown(now_ms~, ..) =>
      if w.voice != Ready {
        let needs_load = match w.voice {
          NotLoaded | Unavailable(_) => true
          _ => false
        }
        let next_voice : Voice = if needs_load { Preparing } else { w.voice }
        let effs : Array[Effect] = if needs_load {
          [ReloadVoiceModel(w.config.voice_model)]
        } else {
          []
        }
        Some(
          (
            { ..w, voice: next_voice, mode: VoiceSetup(draft, save=false), },
            effs,
          ),
        )
      } else {
        let next_take = w.take + 1
        Some(
          (
            {
              ..w,
              take: next_take,
              mode: Recording(draft, save=false, latched=false, down_ms=now_ms),
              meter: Meter::empty(),
            },
            [MicStart(take=next_take)],
          ),
        )
      }
    Quoted(text) =>
      match fill_quote_if_empty(draft, text) {
        Some(next_draft) =>
          Some(({ ..w, mode: Drafting(next_draft, queue_open~, view~), }, []))
        None => Some((w, []))
      }
    Edit(text) =>
      Some(
        (
          { ..w, mode: Drafting({ ..draft, body: text, }, queue_open~, view~), },
          [],
        ),
      )
    DetachExcerpt =>
      if !draft.quote.is_empty() {
        Some(
          (
            {
              ..w,
              mode: Drafting(
                { ..draft, quote: "", detached_quote: draft.quote, },
                queue_open~,
                view~,
              ),
            },
            [],
          ),
        )
      } else {
        Some((w, []))
      }
    ReattachExcerpt =>
      if draft.quote.is_empty() && !draft.detached_quote.is_empty() {
        Some(
          (
            {
              ..w,
              mode: Drafting(
                { ..draft, quote: draft.detached_quote, detached_quote: "", },
                queue_open~,
                view~,
              ),
            },
            [],
          ),
        )
      } else {
        Some((w, []))
      }
    Commit => {
      let has_content = draft.has_content()
      let next_w = if has_content {
        w.with_active_stack(fn(s) { s.push_note(draft_to_note(draft)) })
      } else {
        w
      }
      let effects = if has_content { [Save] } else { [] }
      let next_mode : Mode = if view == Capture && queue_open {
        Drafting(Draft::new(quote="", body=""), queue_open=true, view=Capture)
      } else {
        Idle
      }
      Some(({ ..next_w, mode: next_mode, }, effects))
    }
    Cancel =>
      match view {
        Settings =>
          if !draft.has_content() && !queue_open {
            Some(({ ..w, mode: Idle, }, []))
          } else {
            Some(
              ({ ..w, mode: Drafting(draft, queue_open~, view=Capture), }, []),
            )
          }
        Capture =>
          if queue_open && draft.has_content() {
            Some(
              (
                { ..w, mode: Drafting(draft, queue_open=false, view=Capture), },
                [],
              ),
            )
          } else {
            Some(({ ..w, mode: Idle, }, []))
          }
      }
    Paste(target_editable~) =>
      Some(perform_paste(w, Some(draft), target_editable))
    Clear => Some(perform_clear(w))
    ToggleDrawer =>
      match view {
        Capture =>
          Some(
            (
              {
                ..w,
                mode: Drafting(draft, queue_open=!queue_open, view=Capture),
              },
              [],
            ),
          )
        Settings =>
          Some(
            ({ ..w, mode: Drafting(draft, queue_open=true, view=Capture), }, []),
          )
      }
    ToggleSettings => {
      let next_view : PanelView = match view {
        Settings => Capture
        Capture => Settings
      }
      Some(({ ..w, mode: Drafting(draft, queue_open~, view=next_view), }, []))
    }
    AnnotateStart | AnnotateKey(down=true) => Some(start_annotate(w))
    CloseOverlay =>
      Some(
        ({ ..w, mode: Drafting(draft, queue_open=false, view=Capture), }, []),
      )
    _ => None
  }
}

///|
fn step_voice_setup(
  w : World,
  draft : Draft,
  save : Bool,
  event : Event,
) -> (World, Array[Effect])? {
  match event {
    VoiceChanged(Ready) => {
      let next_take = w.take + 1
      Some(
        (
          {
            ..w,
            voice: Ready,
            take: next_take,
            mode: Recording(draft, save~, latched=true, down_ms=0L),
            meter: Meter::empty(),
          },
          [MicStart(take=next_take)],
        ),
      )
    }
    VoiceChanged(v) => Some(({ ..w, voice: v, }, []))
    RetryVoice =>
      Some(
        ({ ..w, voice: Preparing, }, [ReloadVoiceModel(w.config.voice_model)]),
      )
    EditVoiceSetup | Capture(_) =>
      Some(
        ({ ..w, mode: Drafting(draft, queue_open=false, view=Capture), }, []),
      )
    Quoted(text) =>
      match fill_quote_if_empty(draft, text) {
        Some(next_draft) =>
          Some(({ ..w, mode: VoiceSetup(next_draft, save~), }, []))
        None => Some((w, []))
      }
    Cancel =>
      if save {
        Some(({ ..w, mode: Idle, }, []))
      } else {
        Some(
          ({ ..w, mode: Drafting(draft, queue_open=false, view=Capture), }, []),
        )
      }
    _ => None
  }
}

///|
fn step_recording(
  w : World,
  draft : Draft,
  save : Bool,
  latched : Bool,
  down_ms : Int64,
  event : Event,
) -> (World, Array[Effect])? {
  match event {
    SpeakDown(..) if latched =>
      Some(
        (
          { ..w, mode: Transcribing(draft, save~), },
          [MicStop(take=w.take, quote=draft.quote)],
        ),
      )
    SpeakUp(now_ms~) if !latched =>
      if now_ms - down_ms >= hybrid_hold_threshold_ms {
        Some(
          (
            { ..w, mode: Transcribing(draft, save~), },
            [MicStop(take=w.take, quote=draft.quote)],
          ),
        )
      } else {
        Some(
          ({ ..w, mode: Recording(draft, save~, latched=true, down_ms~), }, []),
        )
      }
    SpeakStopNow =>
      Some(
        (
          { ..w, mode: Transcribing(draft, save~), },
          [MicStop(take=w.take, quote=draft.quote)],
        ),
      )
    MeterTick(level) => Some(({ ..w, meter: w.meter.push(level), }, []))
    Final(take~, text) => Some(handle_final(w, draft, save, take, text))
    Quoted(text) =>
      match fill_quote_if_empty(draft, text) {
        Some(next_draft) =>
          Some(
            (
              { ..w, mode: Recording(next_draft, save~, latched~, down_ms~), },
              [],
            ),
          )
        None => Some((w, []))
      }
    Cancel => Some(({ ..w, mode: Idle, meter: Meter::empty(), }, [MicCancel]))
    _ => None
  }
}

///|
fn step_transcribing(
  w : World,
  draft : Draft,
  save : Bool,
  event : Event,
) -> (World, Array[Effect])? {
  match event {
    Final(take~, text) => Some(handle_final(w, draft, save, take, text))
    Quoted(text) =>
      match fill_quote_if_empty(draft, text) {
        Some(next_draft) =>
          Some(({ ..w, mode: Transcribing(next_draft, save~), }, []))
        None => Some((w, []))
      }
    Cancel => Some(({ ..w, mode: Idle, meter: Meter::empty(), }, [MicCancel]))
    _ => None
  }
}

///|
fn step_annotating(
  w : World,
  recording : Bool,
  event : Event,
) -> (World, Array[Effect])? {
  match event {
    AnnotateKey(down~) => Some((w, [AnnotateKeyEvent(down~)]))
    AnnotateFinish(image_path~) => {
      let path = trimmed(image_path)
      if path.is_empty() {
        let effs : Array[Effect] = if recording { [MicCancel] } else { [] }
        Some(({ ..w, mode: Idle, meter: Meter::empty(), }, effs))
      } else if recording {
        Some(
          (
            { ..w, mode: AnnotateTranscribing(image_path=path), },
            [MicStop(take=w.take, quote="")],
          ),
        )
      } else {
        Some(finish_annotation_note(w, "", path))
      }
    }
    AnnotateError(msg) => {
      let next_seq = w.toast_seq + 1
      let effs : Array[Effect] = if recording {
        [MicCancel, ExpirePreview(next_seq)]
      } else {
        [ExpirePreview(next_seq)]
      }
      Some(
        (
          {
            ..w,
            toast_seq: next_seq,
            mode: Notice(msg, notice_id=next_seq),
            meter: Meter::empty(),
          },
          effs,
        ),
      )
    }
    MeterTick(level) => Some(({ ..w, meter: w.meter.push(level), }, []))
    Cancel => {
      let effs : Array[Effect] = if recording {
        [AnnotateEnd, MicCancel]
      } else {
        [AnnotateEnd]
      }
      Some(({ ..w, mode: Idle, meter: Meter::empty(), }, effs))
    }
    _ => None
  }
}

///|
fn step_annotate_transcribing(
  w : World,
  image_path : String,
  event : Event,
) -> (World, Array[Effect])? {
  match event {
    Final(take~, text) => {
      guard take == w.take else { return Some((w, [])) }
      Some(finish_annotation_note(w, text, image_path))
    }
    Cancel => Some(({ ..w, mode: Idle, meter: Meter::empty(), }, [MicCancel]))
    _ => None
  }
}

///|
fn step_shared(w : World, event : Event) -> (World, Array[Effect]) {
  match event {
    Select(id) => {
      let effects = if id == w.active { [] } else { [Save] }
      ({ ..w, active: id, }, effects)
    }
    EditNote(index~, body~) => {
      let notes = w.active_stack().notes
      guard index >= 0 && index < notes.length() else { return (w, []) }
      let cur = notes[index]
      guard cur.body != body else { return (w, []) }
      let next_w = w.with_active_stack(fn(s) {
        let next_notes = s.notes.copy()
        next_notes[index] = { ..cur, body, }
        { ..s, notes: next_notes, }
      })
      (next_w, [Save])
    }
    DetachNoteExcerpt(index~) => {
      let notes = w.active_stack().notes
      guard index >= 0 && index < notes.length() else { return (w, []) }
      let cur = notes[index]
      guard !cur.quote.is_empty() else { return (w, []) }
      let next_w = w.with_active_stack(fn(s) {
        let next_notes = s.notes.copy()
        if trimmed(cur.body).is_empty() && cur.frames.is_empty() {
          ignore(next_notes.remove(index))
        } else {
          next_notes[index] = { ..cur, quote: "", }
        }
        { ..s, notes: next_notes, }
      })
      (next_w, [Save])
    }
    DeleteNoteFrame(note_index~, frame_index~) => {
      let notes = w.active_stack().notes
      guard note_index >= 0 && note_index < notes.length() else {
        return (w, [])
      }
      let cur = notes[note_index]
      guard frame_index >= 0 && frame_index < cur.frames.length() else {
        return (w, [])
      }
      let next_frames = cur.frames.copy()
      ignore(next_frames.remove(frame_index))
      let next_cs = if next_frames.length() <= 1 {
        ""
      } else {
        cur.contact_sheet
      }
      let next_w = w.with_active_stack(fn(s) {
        let next_notes = s.notes.copy()
        if cur.quote.is_empty() &&
          trimmed(cur.body).is_empty() &&
          next_frames.is_empty() {
          ignore(next_notes.remove(note_index))
        } else {
          next_notes[note_index] = {
            ..cur,
            frames: next_frames,
            contact_sheet: next_cs,
          }
        }
        { ..s, notes: next_notes, }
      })
      (next_w, [Save])
    }
    DeleteNote(index~) => {
      let notes = w.active_stack().notes
      guard index >= 0 && index < notes.length() else { return (w, []) }
      let next_w = w.with_active_stack(fn(s) {
        let next_notes = s.notes.copy()
        ignore(next_notes.remove(index))
        { ..s, notes: next_notes, }
      })
      (next_w, [Save])
    }
    Edited(stack~, notes) => {
      guard w.stack(stack).notes != notes else { return (w, []) }
      (w.with_stack(stack, fn(s) { s.with_notes(notes) }), [])
    }
    UndoPaste => {
      guard w.paste_archive is Some(archive) else { return (w, []) }
      let next_w = w.with_stack(archive.stack, fn(s) {
        let restored = archive.notes.copy()
        for n in s.notes {
          restored.push(n)
        }
        { ..s, notes: restored, }
      })
      let next_mode = match w.mode {
        PasteToast(_, ..) => Idle
        other => other
      }
      (
        {
          ..next_w,
          active: archive.stack,
          paste_archive: None,
          mode: next_mode,
        },
        [Save],
      )
    }
    Configure(cfg) => {
      let keys_changed = cfg.keys != w.config.keys
      let model_changed = cfg.voice_model != w.config.voice_model &&
        !trimmed(cfg.voice_model).is_empty()
      let effs : Array[Effect] = []
      if keys_changed {
        effs.push(BindKeys)
      }
      if model_changed && w.voice != NotLoaded {
        effs.push(ReloadVoiceModel(cfg.voice_model))
      }
      ({ ..w, config: cfg, }, effs)
    }
    SetShortcut(action, shortcut) => {
      let idx = action.index()
      guard w.config.keys[idx] != shortcut else { return (w, []) }
      let next_keys = w.config.keys.copy()
      if shortcut is Some(sc) {
        for i in 0..<next_keys.length() {
          if i != idx && next_keys[i] == Some(sc) {
            next_keys[i] = None
          }
        }
      }
      next_keys[idx] = shortcut
      (
        { ..w, config: { ..w.config, keys: next_keys, }, },
        [BindKeys, SaveConfig],
      )
    }
    SetVoiceModel(model) => {
      let m = trimmed(model)
      guard !m.is_empty() && m != w.config.voice_model else { return (w, []) }
      (
        { ..w, voice: Preparing, config: { ..w.config, voice_model: m, }, },
        [ReloadVoiceModel(m), SaveConfig],
      )
    }
    VoiceChanged(v) => ({ ..w, voice: v, }, [])
    _ => (w, [])
  }
}

///|
/// Core event triggered by a mouse-down while a voice transcript preview may be
/// open: clicking inside edits the transcript, while clicking outside ends the
/// preview via its normal expiry event (keeping the note). Other modes ignore
/// the click.
pub fn preview_click_event(mode : Mode, inside_preview~ : Bool) -> Event? {
  match mode {
    VoicePreview(_, preview_id~) =>
      if inside_preview {
        Some(EditVoicePreview)
      } else {
        Some(PreviewElapsed(preview_id))
      }
    _ => None
  }
}

///|
/// Advance the Sendpoint state machine by one `Event`, returning the next
/// `World` and the list of side-effects for the host to execute.
pub fn step(w : World, event : Event) -> (World, Array[Effect]) {
  let mode_result = if w.mode.is_resting() {
    step_resting(w, event)
  } else {
    match w.mode {
      Drafting(draft, queue_open~, view~) =>
        step_drafting(w, draft, queue_open, view, event)
      VoiceSetup(draft, save~) => step_voice_setup(w, draft, save, event)
      Recording(draft, save~, latched~, down_ms~) =>
        step_recording(w, draft, save, latched, down_ms, event)
      Transcribing(draft, save~) => step_transcribing(w, draft, save, event)
      Annotating(recording~) => step_annotating(w, recording, event)
      AnnotateTranscribing(image_path~) =>
        step_annotate_transcribing(w, image_path, event)
      _ => None
    }
  }
  match mode_result {
    Some(res) => res
    None => step_shared(w, event)
  }
}
