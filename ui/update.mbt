///|
/// Pure UI state transition function for `CardModel`.

///|
pub fn update_model(m : CardModel, msg : CardMsg) -> (CardModel, Array[Out]) {
  match msg {
    SyncWorld(w) => {
      // Entering capture from another mode or returning from Settings mounts
      // a fresh note editor that needs focus. Toggling the queue keeps the
      // slim note mounted, so focus stays put.
      let entered_drafting = match (m.world.mode, w.mode) {
        (Drafting(_, view=prev_view, ..), Drafting(_, view=Capture, ..)) =>
          prev_view != Capture
        (_, Drafting(_, view=Capture, ..)) => true
        // With a passage underline, voice setup is a note to type into instead.
        (VoiceSetup(_, ..), VoiceSetup(_, ..)) => false
        (_, VoiceSetup(_, ..)) => shows_note(w, m.passage_tie.uses_underline())
        _ => false
      }
      let next_seq = if entered_drafting {
        m.focus_seq + 1
      } else {
        m.focus_seq
      }
      let outs : Array[Out] = []
      let next_rec = if w.mode.panel_view() != @core.Settings {
        if m.recording_action is Some(_) {
          outs.push(RecordingShortcut(None))
        }
        None
      } else {
        m.recording_action
      }
      let note_count = w.active_stack().notes.length()
      let next_hovered = match m.hovered_slip {
        Some(i) if i >= 0 && i < note_count => Some(i)
        _ => None
      }
      let next_editing = match m.editing_slip {
        Some(i) if i >= 0 && i < note_count => Some(i)
        _ => None
      }
      (
        {
          ..m,
          world: w,
          focus_seq: next_seq,
          recording_action: next_rec,
          hovered_slip: next_hovered,
          editing_slip: next_editing,
        },
        outs,
      )
    }
    // Typing during the voice setup leaves it for the note ("type instead").
    EditorInput(s) =>
      if m.world.mode is VoiceSetup(_, ..) {
        (m, [Core(@core.EditVoiceSetup), Core(@core.Edit(s))])
      } else {
        (m, [Core(@core.Edit(s))])
      }
    ToggleSettings => (m, [Core(@core.ToggleSettings)])
    RequestClear => (m, [Core(@core.Clear)])
    EditNote(idx, body) => (m, [Core(@core.EditNote(index=idx, body~))])
    DeleteNote(idx) => (m, [Core(@core.DeleteNote(index=idx))])
    EditVoicePreview => (m, [Core(@core.EditVoicePreview)])
    RetryVoice => (m, [Core(@core.RetryVoice)])
    EditVoiceSetup => (m, [Core(@core.EditVoiceSetup)])
    OpenMicSettings => (m, [Out::OpenMicSettings])
    ToggleRecordShortcut(action) => {
      let next = if m.recording_action == Some(action) {
        None
      } else {
        Some(action)
      }
      ({ ..m, recording_action: next, }, [RecordingShortcut(next)])
    }
    ClearRecordShortcut => {
      let outs : Array[Out] = if m.recording_action is Some(_) {
        [RecordingShortcut(None)]
      } else {
        []
      }
      ({ ..m, recording_action: None, }, outs)
    }
    SetVoiceModel(model) => (m, [Core(@core.SetVoiceModel(model))])
    SetAppearance(a) => (m, [Core(@core.SetAppearance(a))])
    ToggleDictate => {
      let next : @core.ModifierKey? = match m.world.record.config.dictate {
        Some(_) => None
        None => Some(RightOption)
      }
      (m, [Core(@core.SetDictateKey(next))])
    }
    SetHintsVisible(_) => (m, [])
    SetReduceMotion(on) => ({ ..m, reduce_motion: on, }, [])
    SetTheme(theme) => ({ ..m, theme, }, [])
    SetPassageTie(tie) => {
      if tie == m.passage_tie {
        return (m, [])
      }
      let was_note = shows_note(m.world, m.passage_tie.uses_underline())
      let now_note = shows_note(m.world, tie.uses_underline())
      let next_seq = if m.world.mode is VoiceSetup(_, ..) &&
        !was_note &&
        now_note {
        m.focus_seq + 1
      } else {
        m.focus_seq
      }
      ({ ..m, passage_tie: tie, focus_seq: next_seq, }, [])
    }
    HoverSlip(idx, on) => {
      let next = if on {
        Some(idx)
      } else if m.hovered_slip == Some(idx) {
        None
      } else {
        m.hovered_slip
      }
      ({ ..m, hovered_slip: next, }, [])
    }
    SlipsClosed => ({ ..m, hovered_slip: None, editing_slip: None, }, [])
    SetEditingSlip(idx) => ({ ..m, editing_slip: idx, }, [])
    SetSlipsLayout(scroll_h, scrolls) =>
      ({ ..m, slips_scroll_h: scroll_h, slips_scrolls: scrolls, }, [])
  }
}
