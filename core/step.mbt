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
  if draft.target is Free && draft.shadow_quote is None {
    Some({ ..draft, target: Target::passage(text), })
  } else {
    None
  }
}

///|
/// A fresh draft: a point draft (seeking or on its element) when a point
/// shortcut opened it, else about the selected passage.
fn point_draft(selection : String, aim : Aim) -> Draft {
  match aim {
    Off => Draft::new(target=Target::passage(selection))
    Seeking => Draft::new(target=Seeking)
    On(el) => Draft::new(target=Element(el))
  }
}

///|
/// The point draft aimed at `el` (its first element, or a re-aim); drafts
/// that are not pointing ignore it.
fn aim_draft(draft : Draft, el : ElementAnchor) -> Draft {
  if draft.pointing() {
    { ..draft, target: Element(el), }
  } else {
    draft
  }
}

///|
fn draft_to_note(draft : Draft) -> Note {
  let anchor = match draft.target {
    Passage(q) => Anchor::passage(trimmed(q))
    Element(el) => Element(el)
    Free | Seeking => Free
  }
  Note::new(anchor~, body=trimmed(draft.body))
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
  let undo : Undo = {
    stack: w1.active,
    notes: cur.notes.copy(),
    cleared: false,
  }
  let next_w = w1.with_active_stack(fn(_) { Stack::with_notes([]) })
  (
    {
      ..next_w,
      undo: Some(undo),
      toast_seq: next_seq,
      mode: PasteToast(toast_id=next_seq),
    },
    [PasteText(md), Save, ExpireToast(next_seq)],
  )
}

///|
fn perform_clear(w : World) -> (World, Array[Effect]) {
  let cur = w.active_stack()
  guard !cur.notes.is_empty() else { return (w, []) }
  let undo : Undo = { stack: w.active, notes: cur.notes.copy(), cleared: true, }
  let next_seq = w.toast_seq + 1
  let next_w = w.with_active_stack(fn(_) { Stack::with_notes([]) })
  (
    {
      ..next_w,
      undo: Some(undo),
      toast_seq: next_seq,
      mode: PasteToast(toast_id=next_seq),
    },
    [Save, ExpireToast(next_seq)],
  )
}

///|
/// A closed part's transcript arrived while its take runs: its note goes onto
/// the active stack now (saved, so a crash later in the take keeps it), and
/// the part is marked so the take's final transcripts skip it, and ends where
/// its cut landed (`until`), where crash recovery picks up. `mode` rebuilds
/// the take's mode around the updated parts.
fn handle_part(
  w : World,
  closed : Array[Slice],
  take : Int32,
  index : Int32,
  heard : Bool,
  until : Int32,
  text : String,
  mode : (Array[Slice]) -> Mode,
) -> (World, Array[Effect]) {
  guard take == w.take &&
    index >= 0 &&
    index < closed.length() &&
    !closed[index].saved else {
    return (w, [])
  }
  let part = closed[index]
  let closed = closed.copy()
  closed[index] = { ..part, saved: true, until_frame: until, }
  let spoken = transcript_text(text, heard~, w.record.config)
  if trimmed(spoken).is_empty() {
    return ({ ..w, mode: mode(closed), }, [])
  }
  let note = draft_to_note({
    ..part.draft,
    body: joined(part.draft.body, spoken),
  })
  let next_w = w.with_active_stack(fn(s) { s.push_note(note) })
  ({ ..next_w, mode: mode(closed), }, [Save])
}

///|
fn handle_final(
  w : World,
  draft : Draft,
  closed : Array[Slice],
  dest : VoiceDest,
  take : Int32,
  heard : Bool,
  parts : Array[String],
) -> (World, Array[Effect]) {
  guard take == w.take else { return (w, []) }
  let cleaned = parts.map(fn(p) { transcript_text(p, heard~, w.record.config) })
  let kept = cleaned.filter(fn(p) { !trimmed(p).is_empty() })
  let notice = fn(message : String, effects : Array[Effect]) {
    let next_seq = w.toast_seq + 1
    effects.push(ExpirePreview(next_seq))
    (
      {
        ..w,
        toast_seq: next_seq,
        mode: Notice(message, notice_id=next_seq),
        meter: Meter::empty(),
      },
      effects,
    )
  }
  // A saved note starts a preview of itself: its place is in the active queue.
  let preview = fn(notes : Array[Note]) {
    let first = w.active_stack().notes.length()
    let next_seq = w.toast_seq + 1
    let next_w = w.with_active_stack(fn(s) {
      Stack::with_notes(s.notes + notes)
    })
    (
      {
        ..next_w,
        toast_seq: next_seq,
        mode: VoicePreview(
          stack=w.active,
          index=first + notes.length() - 1,
          preview_id=next_seq,
        ),
        meter: Meter::empty(),
      },
      [Save, ExpirePreview(next_seq)],
    )
  }
  // Saved notes start a preview, or a note session ending on the talk key
  // pastes the whole queue (saved notes included) at once. With no new notes
  // the take recorded nothing, unless parts were saved while it ran.
  let saved_early = closed.iter().any(fn(s) { s.saved })
  let save = fn(notes : Array[Note]) {
    match dest {
      PasteQueue(editable~) => {
        let saved = w.with_active_stack(fn(s) {
          Stack::with_notes(s.notes + notes)
        })
        guard !saved.active_stack().notes.is_empty() else {
          return notice(nothing_recorded, [])
        }
        let (pasted, effects) = perform_paste(
          { ..saved, meter: Meter::empty(), },
          None,
          editable,
        )
        // A copy (no text field) keeps the queue: save the new notes.
        if !notes.is_empty() && !effects.contains(Save) {
          effects.insert(0, Save)
        }
        (pasted, effects)
      }
      _ if !notes.is_empty() => preview(notes)
      _ if saved_early => ({ ..w, mode: Idle, meter: Meter::empty(), }, [])
      _ => notice(nothing_recorded, [])
    }
  }
  // A split take: pair each closed part (and the open draft) with its
  // transcript, in order. An empty transcript leaves no note. Any other
  // count is a failure: no note, the text goes to the clipboard.
  if !closed.is_empty() {
    guard parts.length() == closed.length() + 1 else {
      return if kept.is_empty() {
        notice(nothing_recorded, [])
      } else {
        notice(split_failed_copied, [CopyText(kept.join(" "))])
      }
    }
    let drafts = closed.map(fn(s) { s.draft })
    drafts.push(draft)
    let notes : Array[Note] = []
    for i in 0..<drafts.length() {
      // A part saved while the take ran is on the stack already.
      let saved = i < closed.length() && closed[i].saved
      if !saved && !trimmed(cleaned[i]).is_empty() {
        let d = drafts[i]
        notes.push(draft_to_note({ ..d, body: joined(d.body, cleaned[i]), }))
      }
    }
    return save(notes)
  }
  let next_draft = { ..draft, body: joined(draft.body, kept.join(" ")), }
  match dest {
    IntoNote =>
      (
        {
          ..w,
          mode: Drafting(next_draft, queue_open=false, view=Capture),
          meter: Meter::empty(),
        },
        [],
      )
    PasteQueue(_) =>
      save(
        if trimmed(next_draft.body).is_empty() {
          []
        } else {
          [draft_to_note(next_draft)]
        },
      )
    _ if trimmed(next_draft.body).is_empty() => notice(nothing_recorded, [])
    IntoApp(editable=true) => {
      // With a passage, the note as it would paste; else just the words.
      let text = match next_draft.target {
        Free => trimmed(next_draft.body)
        Passage(_) | Seeking | Element(_) =>
          compose([draft_to_note(next_draft)])
      }
      ({ ..w, mode: Idle, meter: Meter::empty(), }, [PasteText(text)])
    }
    // Nowhere to paste: keep it as a note.
    IntoStack | IntoApp(editable=false) => preview([draft_to_note(next_draft)])
  }
}

///|
/// A take that failed: voice is marked unavailable with the reason, so the
/// next take reloads it. A saved voice note or talk-key take shows the reason
/// as a notice; a note being drafted keeps its text and shows the reason with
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
      (Preparing, [ReloadVoiceModel(w.record.config.voice_model)])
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
      mode: Recording(draft, closed=[], dest~, latched=false, down_ms~),
      meter: Meter::empty(),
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
    // The talk key never opens the focus-taking setup card: while voice gets
    // ready it only says so.
    DictateDown(selection~, now_ms~, target_editable~) =>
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
            Draft::new(target=Target::passage(selection)),
            IntoApp(editable=target_editable),
            now_ms,
          ),
        )
      }
    ToggleDrawer =>
      Some(
        (
          { ..w, mode: Drafting(Draft::new(), queue_open=true, view=Capture), },
          [],
        ),
      )
    ToggleSettings =>
      Some(
        (
          {
            ..w,
            mode: Drafting(Draft::new(), queue_open=false, view=Settings),
          },
          [],
        ),
      )
    Paste(target_editable~) => Some(perform_paste(w, None, target_editable))
    Clear => Some(perform_clear(w))
    Cancel if w.mode != Idle => Some(({ ..w, mode: Idle, }, []))
    EditVoicePreview =>
      match (w.mode, w.preview_note()) {
        (VoicePreview(stack~, index~, ..), Some(note)) => {
          let (updated_stack, removed) = w.stack(stack).remove_note(index)
          let next_w = w.with_stack(stack, fn(_) { updated_stack })
          let effs = if removed is Some(_) { [Save] } else { [] }
          let target = match note.anchor {
            Passage(q) => Target::Passage(q)
            Element(el) => Target::Element(el)
            Free => Target::Free
          }
          let draft = Draft::new(target~, body=note.body)
          Some(
            (
              {
                ..next_w,
                active: stack,
                mode: Drafting(draft, queue_open=false, view=Capture),
              },
              effs,
            ),
          )
        }
        (VoicePreview(..), None) => Some(({ ..w, mode: Idle, }, []))
        _ => None
      }
    DiscardVoicePreview =>
      match w.mode {
        VoicePreview(stack~, index~, ..) => {
          let (updated_stack, removed) = w.stack(stack).remove_note(index)
          let next_w = w.with_stack(stack, fn(_) { updated_stack })
          let effs = if removed is Some(_) { [Save] } else { [] }
          Some(({ ..next_w, mode: Idle, }, effs))
        }
        _ => None
      }
    PreviewElapsed(id) =>
      match w.mode {
        VoicePreview(preview_id~, ..) if id == preview_id =>
          Some(({ ..w, mode: Idle, }, []))
        Notice(_, notice_id~) if id == notice_id =>
          Some(({ ..w, mode: Idle, }, []))
        _ => Some((w, []))
      }
    ToastElapsed(id) =>
      match w.mode {
        PasteToast(toast_id~) if id == toast_id =>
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
      if draft.target is Passage(q) {
        Some(
          (
            {
              ..w,
              mode: Drafting(
                { ..draft, target: Free, shadow_quote: Some(q), },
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
      if draft.target is Free && draft.shadow_quote is Some(q) {
        Some(
          (
            {
              ..w,
              mode: Drafting(
                { ..draft, target: Passage(q), shadow_quote: None, },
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
        Drafting(Draft::new(), queue_open=true, view=Capture)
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
              closed=[],
              dest=if save { IntoStack } else { IntoNote },
              latched=true,
              down_ms=0L,
            ),
            meter: Meter::empty(),
          },
          [MicStart(take=next_take)],
        ),
      )
    }
    VoiceChanged(v) => Some(({ ..w, voice: v, }, []))
    RetryVoice =>
      Some(
        (
          { ..w, voice: Preparing, },
          [ReloadVoiceModel(w.record.config.voice_model)],
        ),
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
  closed : Array[Slice],
  dest : VoiceDest,
  latched : Bool,
  down_ms : Int64,
  event : Event,
) -> (World, Array[Effect])? {
  let stop = fn(dest : VoiceDest) {
    let cuts = closed.map(fn(s) { s.until_frame })
    Some(
      (
        { ..w, mode: Transcribing(draft, closed~, dest~), },
        [MicStop(take=w.take, quote=draft.quote(), cuts~)],
      ),
    )
  }
  let latch = fn(dest : VoiceDest) {
    Some(
      (
        { ..w, mode: Recording(draft, closed~, dest~, latched=true, down_ms~), },
        [],
      ),
    )
  }
  let held = fn(now_ms : Int64) { now_ms - down_ms >= hybrid_hold_threshold_ms }
  // Where the open part began: the last split, or the take's first frame.
  let last_frame = match closed.last() {
    Some(s) => s.until_frame
    None => 0
  }
  // Split the take at `frame`, opening `next`. With no audio since the last
  // split there is no part to close, so `next` just replaces the open one.
  // The closed part decodes right away, while the take runs on.
  let open_part = fn(next : Draft, frame : Int32) {
    let closed = closed.copy()
    let effects : Array[Effect] = []
    if frame > last_frame {
      closed.push({ draft, until_frame: frame, saved: false, })
      effects.push(ClosePart(take=w.take, index=closed.length() - 1, frame~))
    }
    Some(
      (
        { ..w, mode: Recording(next, closed~, dest~, latched~, down_ms~), },
        effects,
      ),
    )
  }
  match event {
    // A latched take stops on the next press of either voice key. The talk
    // key ends a note session by pasting the queue when so configured.
    DictateDown(target_editable~, ..) if latched &&
      dest is IntoStack &&
      w.record.config.dictate_tap is TapPastes =>
      stop(PasteQueue(editable=target_editable))
    SpeakDown(..) | DictateDown(..) if latched => stop(dest)
    EndSession if w.mode.is_latched_stack_take() => stop(dest)
    // A held take answers only the key holding it. `IntoApp` means the talk
    // key: its release decides where the take goes.
    SpeakUp(now_ms~) if !latched =>
      match dest {
        IntoApp(_) | PasteQueue(_) => None
        IntoStack | IntoNote =>
          if held(now_ms) {
            stop(dest)
          } else {
            latch(dest)
          }
      }
    DictateUp(now_ms~) if !latched =>
      match dest {
        IntoApp(editable~) =>
          if !held(now_ms) {
            latch(IntoStack)
          } else if editable {
            stop(dest)
          } else {
            stop(IntoStack)
          }
        IntoStack | IntoNote | PasteQueue(_) => None
      }
    DictateAbort if !latched && dest is IntoApp(_) =>
      Some(({ ..w, mode: Idle, meter: Meter::empty(), }, [MicCancel]))
    SpeakStopNow => stop(dest)
    MeterTick(level) => Some(({ ..w, meter: w.meter.push(level), }, []))
    Reselect(selection~, frame~) =>
      if w.mode.splits_on_selection() &&
        !trimmed(selection).is_empty() &&
        trimmed(selection) != trimmed(draft.quote()) &&
        frame > last_frame {
        open_part(Draft::new(target=Target::passage(selection)), frame)
      } else {
        Some((w, []))
      }
    PointMark(aim~, frame~) if w.mode.is_latched_stack_take() && aim != Off =>
      // With neither voice key bound, the point key is the only way left to
      // close the microphone, so it still stops.
      if w.record.config.dictate is None && w.record.config.key(Speak) is None {
        stop(dest)
      } else {
        open_part(point_draft("", aim), frame)
      }
    PartFinal(take~, index~, heard~, until~, text) =>
      Some(
        handle_part(w, closed, take, index, heard, until, text, fn(closed) {
          Recording(draft, closed~, dest~, latched~, down_ms~)
        }),
      )
    Final(take~, heard~, parts) =>
      Some(handle_final(w, draft, closed, dest, take, heard, parts))
    VoiceFailed(take~, failure) =>
      Some(handle_voice_failure(w, draft, dest, take, failure))
    Quoted(text) =>
      match fill_quote_if_empty(draft, text) {
        Some(next_draft) =>
          Some(
            (
              {
                ..w,
                mode: Recording(next_draft, closed~, dest~, latched~, down_ms~),
              },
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
            mode: Recording(
              aim_draft(draft, el),
              closed~,
              dest~,
              latched~,
              down_ms~,
            ),
          },
          [],
        ),
      )
    Cancel => Some(({ ..w, mode: Idle, meter: Meter::empty(), }, [MicCancel]))
    _ => None
  }
}

///|
fn step_transcribing(
  w : World,
  draft : Draft,
  closed : Array[Slice],
  dest : VoiceDest,
  event : Event,
) -> (World, Array[Effect])? {
  match event {
    PartFinal(take~, index~, heard~, until~, text) =>
      Some(
        handle_part(w, closed, take, index, heard, until, text, fn(closed) {
          Transcribing(draft, closed~, dest~)
        }),
      )
    Final(take~, heard~, parts) =>
      Some(handle_final(w, draft, closed, dest, take, heard, parts))
    VoiceFailed(take~, failure) =>
      Some(handle_voice_failure(w, draft, dest, take, failure))
    Quoted(text) =>
      match fill_quote_if_empty(draft, text) {
        Some(next_draft) =>
          Some(({ ..w, mode: Transcribing(next_draft, closed~, dest~), }, []))
        None => Some((w, []))
      }
    Cancel => Some(({ ..w, mode: Idle, meter: Meter::empty(), }, [MicCancel]))
    _ => None
  }
}

///|
/// The mode once the notes of queue `stack` have changed: a voice preview
/// of that queue ends, since its place in the queue may have moved.
fn without_preview_of(w : World, stack : StackId) -> Mode {
  match w.mode {
    VoicePreview(stack=s, ..) if s == stack => Idle
    other => other
  }
}

///|
fn step_shared(w : World, event : Event) -> (World, Array[Effect]) {
  match event {
    Select(id) => ({ ..w, active: id, }, [])
    EditNote(index~, body~) => {
      let notes = w.active_stack().notes
      guard index >= 0 && index < notes.length() else { return (w, []) }
      let cur = notes[index]
      guard cur.body != body else { return (w, []) }
      let next_w = w.with_active_stack(fn(s) {
        let next_notes = s.notes.copy()
        next_notes[index] = { ..cur, body, }
        { notes: next_notes, }
      })
      ({ ..next_w, mode: without_preview_of(w, w.active), }, [Save])
    }
    DetachNoteExcerpt(index~) => {
      let notes = w.active_stack().notes
      guard index >= 0 && index < notes.length() else { return (w, []) }
      let cur = notes[index]
      guard cur.anchor is Passage(_) else { return (w, []) }
      let next_w = w.with_active_stack(fn(s) {
        let next_notes = s.notes.copy()
        if trimmed(cur.body).is_empty() {
          ignore(next_notes.remove(index))
        } else {
          next_notes[index] = { ..cur, anchor: Free, }
        }
        { notes: next_notes, }
      })
      ({ ..next_w, mode: without_preview_of(w, w.active), }, [Save])
    }
    DeleteNote(index~) => {
      let notes = w.active_stack().notes
      guard index >= 0 && index < notes.length() else { return (w, []) }
      let next_w = w.with_active_stack(fn(s) {
        let next_notes = s.notes.copy()
        ignore(next_notes.remove(index))
        { notes: next_notes, }
      })
      ({ ..next_w, mode: without_preview_of(w, w.active), }, [Save])
    }
    UndoPaste => {
      guard w.undo is Some(undo) else { return (w, []) }
      let next_w = w.with_stack(undo.stack, fn(s) {
        let restored = undo.notes.copy()
        for n in s.notes {
          restored.push(n)
        }
        { notes: restored, }
      })
      let next_mode = match without_preview_of(w, undo.stack) {
        PasteToast(..) => Idle
        other => other
      }
      ({ ..next_w, active: undo.stack, undo: None, mode: next_mode, }, [Save])
    }
    Configure(cfg) => {
      let keys_changed = cfg.keys != w.record.config.keys
      let model_changed = cfg.voice_model != w.record.config.voice_model
      let effs : Array[Effect] = []
      if keys_changed {
        effs.push(BindKeys)
      }
      if model_changed && w.voice != NotLoaded {
        effs.push(ReloadVoiceModel(cfg.voice_model))
      }
      ({ ..w, record: { ..w.record, config: cfg, }, }, effs)
    }
    SetShortcut(action, shortcut) => {
      let config = w.record.config.set(action, shortcut)
      guard config.keys != w.record.config.keys else { return (w, []) }
      ({ ..w, record: { ..w.record, config, }, }, [BindKeys, SaveConfig])
    }
    SetDictateKey(key) => {
      guard key != w.record.config.dictate else { return (w, []) }
      (
        {
          ..w,
          record: { ..w.record, config: { ..w.record.config, dictate: key, }, },
        },
        [SaveConfig],
      )
    }
    SetDictateTap(tap) => {
      guard tap != w.record.config.dictate_tap else { return (w, []) }
      (
        {
          ..w,
          record: {
            ..w.record,
            config: { ..w.record.config, dictate_tap: tap, },
          },
        },
        [SaveConfig],
      )
    }
    Recovered(pending, heard~, parts) => {
      let notes : Array[Note] = []
      for i, part in pending {
        let spoken = if i < parts.length() {
          transcript_text(parts[i], heard~, w.record.config)
        } else {
          ""
        }
        let body = joined(part.note.body, spoken)
        if !trimmed(body).is_empty() {
          notes.push({ ..part.note, body: trimmed(body), })
        }
      }
      guard !notes.is_empty() else { return (w, []) }
      let next_w = w.with_active_stack(fn(s) {
        Stack::with_notes(s.notes + notes)
      })
      // Say so only where nothing is open to cover.
      guard w.mode.is_resting() else { return (next_w, [Save]) }
      let next_seq = w.toast_seq + 1
      (
        {
          ..next_w,
          toast_seq: next_seq,
          mode: Notice(recovered_notice(notes.length()), notice_id=next_seq),
        },
        [Save, ExpirePreview(next_seq)],
      )
    }
    SetAppearance(a) => {
      guard a != w.record.config.appearance else { return (w, []) }
      (
        {
          ..w,
          record: { ..w.record, config: { ..w.record.config, appearance: a, }, },
        },
        [SaveConfig],
      )
    }
    SetVoiceModel(model) => {
      guard model != w.record.config.voice_model else { return (w, []) }
      (
        {
          ..w,
          voice: Preparing,
          record: {
            ..w.record,
            config: { ..w.record.config, voice_model: model, },
          },
        },
        [ReloadVoiceModel(model), SaveConfig],
      )
    }
    ShowNotice(message) => {
      // Only where nothing is open to lose: a resting card, or Settings
      // over an empty draft (where config changes are made).
      let free = w.mode.is_resting() ||
        (match w.mode {
          Drafting(d, view=Settings, ..) => d.body.is_empty()
          _ => false
        })
      guard free else { return (w, []) }
      let next_seq = w.toast_seq + 1
      (
        { ..w, toast_seq: next_seq, mode: Notice(message, notice_id=next_seq), },
        [ExpirePreview(next_seq)],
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
    VoicePreview(preview_id~, ..) =>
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
      Recording(draft, closed~, dest~, latched~, down_ms~) =>
        step_recording(w, draft, closed, dest, latched, down_ms, event)
      Transcribing(draft, closed~, dest~) =>
        step_transcribing(w, draft, closed, dest, event)
      _ => None
    }
  }
  match mode_result {
    Some(res) => res
    None => step_shared(w, event)
  }
}
