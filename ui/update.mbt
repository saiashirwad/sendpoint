///|
/// Pure UI state transition function for `CardModel`.

///|
pub fn update_model(m : CardModel, msg : CardMsg) -> (CardModel, Array[Out]) {
  match msg {
    SyncWorld(w) => {
      let entered_drafting = match (m.world.mode, w.mode) {
        (Drafting(_, view=prev_view), Drafting(_, view=Capture)) =>
          prev_view != Capture
        (_, Drafting(_, view=Capture)) => true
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
      let next_drawer_opts = if w.mode.panel_view() == @core.StackDrawer {
        m.drawer_options_open
      } else {
        if m.drawer_options_open {
          outs.push(DrawerOptionsChanged(false))
        }
        false
      }
      (
        {
          ..m,
          world: w,
          focus_seq: next_seq,
          recording_action: next_rec,
          drawer_options_open: next_drawer_opts,
        },
        outs,
      )
    }
    SetLoudness(_) => (m, [])
    PulseTick(p) => ({ ..m, pulse_phase: p, }, [])
    EditorInput(s) => (m, [Core(@core.Edit(s))])
    RequestCommit => (m, [Core(@core.Commit)])
    RequestCancel => (m, [Core(@core.Cancel)])
    SelectStack(id) => (m, [Core(@core.Select(id))])
    DetachExcerpt => (m, [Core(@core.DetachExcerpt)])
    ReattachExcerpt => (m, [Core(@core.ReattachExcerpt)])
    ToggleVoice => (m, [Out::ToggleVoice])
    ToggleDrawer => (m, [Core(@core.ToggleDrawer)])
    ToggleDrawerOptions => {
      let next = !m.drawer_options_open
      ({ ..m, drawer_options_open: next, }, [DrawerOptionsChanged(next)])
    }
    ToggleSettings => (m, [Core(@core.ToggleSettings)])
    RequestPaste => (m, [Core(@core.Paste)])
    RenameStack(name) => (m, [Core(@core.RenameStack(name))])
    SetStackPrompt(prompt) => (m, [Core(@core.SetStackPrompt(prompt))])
    EditNote(idx, body) => (m, [Core(@core.EditNote(index=idx, body~))])
    DeleteNote(idx) => (m, [Core(@core.DeleteNote(index=idx))])
    OpenAttachment(path) => (m, [Out::OpenFile(path)])
    EditVoicePreview => (m, [Core(@core.EditVoicePreview)])
    RetryVoice => (m, [Core(@core.RetryVoice)])
    EditVoiceSetup => (m, [Core(@core.EditVoiceSetup)])
    OpenMicSettings => (m, [Out::OpenMicSettings])
    UndoPaste => (m, [Core(@core.UndoPaste)])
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
    SetVoiceModel(model_id) => (m, [Core(@core.SetVoiceModel(model_id))])
  }
}
