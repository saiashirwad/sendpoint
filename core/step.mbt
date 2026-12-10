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
  if draft.quote.is_empty() &&
    draft.detached_quote.is_empty() &&
    !draft.pointing() {
    Some({ ..draft, quote: text, })
  } else {
    None
  }
}

///|
/// A fresh draft: a point draft (seeking or on its element) when a point
/// shortcut opened it, else about the selected passage.
fn point_draft(selection : String, aim : Aim) -> Draft {
  match aim {
    Off => Draft::new(quote=selection)
    Seeking | On(_) => Draft::new(quote="", aim~)
  }
}

///|
/// The point draft aimed at `el` (its first element, or a re-aim); drafts
/// that are not pointing ignore it.
fn aim_draft(draft : Draft, el : ElementAnchor) -> Draft {
  if draft.pointing() {
    { ..draft, aim: On(el), }
  } else {
    draft
  }
}

///|
fn draft_to_note(draft : Draft) -> Note {
  Note::new(
    quote=trimmed(draft.quote),
    body=trimmed(draft.body),
    element?=draft.element(),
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
        mode: Notice(no_text_field_copied, notice_id=next_seq),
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
  dest : VoiceDest,
  take : Int32,
  heard : Bool,
  parts : Array[String],
) -> (World, Array[Effect]) {
  guard take == w.take else { return (w, []) }
  let cleaned = parts.map(fn(p) { transcript_text(p, heard~, w.config) })
  let notice = fn(message : String, effects : Array[Effect]) {
    let next_seq = w.toast_seq + 1
    effects.push(ExpirePreview(next_seq))
    (
      {
        ..w,
        toast_seq: next_seq,
        mode: Notice(message, notice_id=next_seq),
        meter: Meter::empty(),
        slices: [],
      },
      effects,
    )
  }
  // A split take saved to the stack: pair each closed slice (and the open
  // draft) with its part, in order. An empty part leaves no note.
  if dest is IntoStack &&
    !w.slices.is_empty() &&
    parts.length() == w.slices.length() + 1 {
    let drafts = w.slices.map(fn(s) { s.draft })
    drafts.push(draft)
    let notes : Array[Note] = []
    for i in 0..<drafts.length() {
      if !trimmed(cleaned[i]).is_empty() {
        let d = drafts[i]
        let next_draft = Draft::new(
          quote=d.quote,
          detached_quote=d.detached_quote,
          body=joined(d.body, cleaned[i]),
          aim=d.aim,
        )
        notes.push(draft_to_note(next_draft))
      }
    }
    guard !notes.is_empty() else { return notice(nothing_recorded, []) }
    let next_seq = w.toast_seq + 1
    let next_w = w.with_active_stack(fn(s) { s.with_notes(s.notes + notes) })
    return (
      {
        ..next_w,
        toast_seq: next_seq,
        mode: VoicePreview(notes.last().unwrap(), preview_id=next_seq),
        meter: Meter::empty(),
        slices: [],
      },
      [Save, ExpirePreview(next_seq)],
    )
  }
  let kept = cleaned.filter(fn(p) { !trimmed(p).is_empty() })
  let next_draft = Draft::new(
    quote=draft.quote,
    detached_quote=draft.detached_quote,
    body=joined(draft.body, kept.join(" ")),
    aim=draft.aim,
  )
  match dest {
    IntoNote =>
      (
        {
          ..w,
          mode: Drafting(next_draft, queue_open=false, view=Capture),
          meter: Meter::empty(),
          slices: [],
        },
        [],
      )
    _ if trimmed(next_draft.body).is_empty() => notice(nothing_recorded, [])
    IntoApp(editable=true) =>
      (
        { ..w, mode: Idle, meter: Meter::empty(), slices: [], },
        [PasteText(trimmed(next_draft.body))],
      )
    IntoApp(editable=false) =>
      notice(no_text_field_copied, [CopyText(trimmed(next_draft.body))])
    IntoStack => {
      let note = draft_to_note(next_draft)
      let next_seq = w.toast_seq + 1
      let next_w = w.with_active_stack(fn(s) { s.push_note(note) })
      (
        {
          ..next_w,
          toast_seq: next_seq,
          mode: VoicePreview(note, preview_id=next_seq),
          meter: Meter::empty(),
          slices: [],
        },
        [Save, ExpirePreview(next_seq)],
      )
    }
  }
}

///|
/// A take that failed: voice is marked unavailable with the reason, so the
/// next Speak reloads it. A saved voice note or dictation shows the reason as
/// a notice; a note being drafted keeps its text and shows the reason with
/// Retry.
fn handle_voice_failure(
  w : World,
  draft : Draft,
  dest : VoiceDest,
  take : Int32,
  failure : VoiceFailure,
) -> (World, Array[Effect]) {
  guard take == w.take else { return (w, []) }
  let voice = Unavailable(failure.message())
  if dest != IntoNote {
    let next_seq = w.toast_seq + 1
    (
      {
        ..w,
        voice,
        toast_seq: next_seq,
        mode: Notice(failure.message(), notice_id=next_seq),
        meter: Meter::empty(),
        slices: [],
      },
      [ExpirePreview(next_seq)],
    )
  } else {
    (
      {
        ..w,
        voice,
        mode: VoiceSetup(draft, save=false),
        meter: Meter::empty(),
        slices: [],
      },
      [],
    )
  }
}

///|
/// Voice state and effects for a key that needs voice before it is ready:
/// a model that is missing or failed starts loading again.
fn voice_load(w : World) -> (Voice, Array[Effect]) {
  match w.voice {
    NotLoaded | Unavailable(_) =>
      (Preparing, [ReloadVoiceModel(w.config.voice_model)])
    v => (v, [])
  }
}

///|
/// A take starts: the mic opens for a new take number.
fn start_take(
  w : World,
  draft : Draft,
  dest : VoiceDest,
  down_ms : Int64,
) -> (World, Array[Effect]) {
  let next_take = w.take + 1
  (
    {
      ..w,
      take: next_take,
      mode: Recording(draft, dest~, latched=false, down_ms~),
      meter: Meter::empty(),
      slices: [],
    },
    [MicStart(take=next_take)],
  )
}

///|
fn step_resting(w : World, event : Event) -> (World, Array[Effect])? {
  match event {
    Capture(selection~, aim~) =>
      Some(
        (
          {
            ..w,
            mode: Drafting(
              point_draft(selection, aim),
              queue_open=false,
              view=Capture,
            ),
          },
          [],
        ),
      )
    SpeakDown(selection~, now_ms~, aim~) =>
      if w.voice != Ready {
        let (voice, effs) = voice_load(w)
        Some(
          (
            {
              ..w,
              voice,
              mode: VoiceSetup(point_draft(selection, aim), save=true),
            },
            effs,
          ),
        )
      } else {
        Some(start_take(w, point_draft(selection, aim), IntoStack, now_ms))
      }
    // Dictation never opens the focus-taking setup card: while voice gets
    // ready it only says so.
    DictateDown(now_ms~, target_editable~) =>
      if w.voice != Ready {
        let (voice, effs) = voice_load(w)
        let next_seq = w.toast_seq + 1
        effs.push(ExpirePreview(next_seq))
        Some(
          (
            {
              ..w,
              voice,
              toast_seq: next_seq,
              mode: Notice(voice.label(), notice_id=next_seq),
            },
            effs,
          ),
        )
      } else {
        Some(
          start_take(
            w,
            Draft::new(quote=""),
            IntoApp(editable=target_editable),
            now_ms,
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
            aim=match note.element {
              Some(el) => On(el)
              None => Off
            },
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
        let (voice, effs) = voice_load(w)
        Some(({ ..w, voice, mode: VoiceSetup(draft, save=false), }, effs))
      } else {
        Some(start_take(w, draft, IntoNote, now_ms))
      }
    Quoted(text) =>
      match fill_quote_if_empty(draft, text) {
        Some(next_draft) =>
          Some(({ ..w, mode: Drafting(next_draft, queue_open~, view~), }, []))
        None => Some((w, []))
      }
    AimElement(el) =>
      Some(
        ({ ..w, mode: Drafting(aim_draft(draft, el), queue_open~, view~), }, []),
      )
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
            mode: Recording(
              draft,
              dest=if save { IntoStack } else { IntoNote },
              latched=true,
              down_ms=0L,
            ),
            meter: Meter::empty(),
            slices: [],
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
    AimElement(el) =>
      Some(({ ..w, mode: VoiceSetup(aim_draft(draft, el), save~), }, []))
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
  dest : VoiceDest,
  latched : Bool,
  down_ms : Int64,
  event : Event,
) -> (World, Array[Effect])? {
  // Each take answers only the key that started it.
  let dictating = dest is IntoApp(..)
  let stop = fn() {
    let cuts = w.slices.map(fn(s) { s.until_frame })
    Some(
      (
        { ..w, mode: Transcribing(draft, dest~), },
        [MicStop(take=w.take, quote=draft.quote, cuts~)],
      ),
    )
  }
  let release = fn(now_ms : Int64) {
    if now_ms - down_ms >= hybrid_hold_threshold_ms {
      stop()
    } else {
      Some(
        ({ ..w, mode: Recording(draft, dest~, latched=true, down_ms~), }, []),
      )
    }
  }
  match event {
    SpeakDown(..) if latched && !dictating => stop()
    DictateDown(..) if latched && dictating => stop()
    SpeakUp(now_ms~) if !latched && !dictating => release(now_ms)
    DictateUp(now_ms~) if !latched && dictating => release(now_ms)
    DictateAbort if !latched && dictating =>
      Some(
        ({ ..w, mode: Idle, meter: Meter::empty(), slices: [], }, [MicCancel]),
      )
    SpeakStopNow => stop()
    MeterTick(level) => Some(({ ..w, meter: w.meter.push(level), }, []))
    Reselect(selection~, frame~) => {
      let last_frame = match w.slices.last() {
        Some(s) => s.until_frame
        None => 0
      }
      if latched &&
        dest is IntoStack &&
        draft.aim is Off &&
        !trimmed(selection).is_empty() &&
        trimmed(selection) != trimmed(draft.quote) &&
        frame > 0 &&
        frame > last_frame {
        let slices = w.slices.copy()
        slices.push({ draft, until_frame: frame, })
        Some(
          (
            {
              ..w,
              slices,
              mode: Recording(
                Draft::new(quote=selection),
                dest~,
                latched~,
                down_ms~,
              ),
            },
            [],
          ),
        )
      } else {
        Some((w, []))
      }
    }
    Final(take~, heard~, parts) =>
      Some(handle_final(w, draft, dest, take, heard, parts))
    VoiceFailed(take~, failure) =>
      Some(handle_voice_failure(w, draft, dest, take, failure))
    Quoted(text) =>
      match fill_quote_if_empty(draft, text) {
        Some(next_draft) =>
          Some(
            (
              { ..w, mode: Recording(next_draft, dest~, latched~, down_ms~), },
              [],
            ),
          )
        None => Some((w, []))
      }
    AimElement(el) =>
      Some(
        (
          {
            ..w,
            mode: Recording(aim_draft(draft, el), dest~, latched~, down_ms~),
          },
          [],
        ),
      )
    Cancel =>
      Some(
        ({ ..w, mode: Idle, meter: Meter::empty(), slices: [], }, [MicCancel]),
      )
    _ => None
  }
}

///|
fn step_transcribing(
  w : World,
  draft : Draft,
  dest : VoiceDest,
  event : Event,
) -> (World, Array[Effect])? {
  match event {
    Final(take~, heard~, parts) =>
      Some(handle_final(w, draft, dest, take, heard, parts))
    VoiceFailed(take~, failure) =>
      Some(handle_voice_failure(w, draft, dest, take, failure))
    Quoted(text) =>
      match fill_quote_if_empty(draft, text) {
        Some(next_draft) =>
          Some(({ ..w, mode: Transcribing(next_draft, dest~), }, []))
        None => Some((w, []))
      }
    Cancel =>
      Some(
        ({ ..w, mode: Idle, meter: Meter::empty(), slices: [], }, [MicCancel]),
      )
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
        if trimmed(cur.body).is_empty() {
          ignore(next_notes.remove(index))
        } else {
          next_notes[index] = { ..cur, quote: "", }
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
    SetDictateKey(key) => {
      guard key != w.config.dictate else { return (w, []) }
      ({ ..w, config: { ..w.config, dictate: key, }, }, [SaveConfig])
    }
    SetAppearance(a) => {
      guard a != w.config.appearance else { return (w, []) }
      ({ ..w, config: { ..w.config, appearance: a, }, }, [SaveConfig])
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
      Recording(draft, dest~, latched~, down_ms~) =>
        step_recording(w, draft, dest, latched, down_ms, event)
      Transcribing(draft, dest~) => step_transcribing(w, draft, dest, event)
      _ => None
    }
  }
  match mode_result {
    Some(res) => res
    None => step_shared(w, event)
  }
}
