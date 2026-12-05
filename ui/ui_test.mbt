///|
test "card_app unified panel headless tests" {
  let edit_called : Ref[String] = Ref("")
  let commit_called : Ref[Bool] = Ref(false)
  let cancel_called : Ref[Bool] = Ref(false)
  let selected_stack : Ref[Int] = Ref(-1)
  let detached_called : Ref[Bool] = Ref(false)
  let reattached_called : Ref[Bool] = Ref(false)
  let voice_toggled : Ref[Bool] = Ref(false)
  let drawer_toggled : Ref[Int] = Ref(0)
  let renamed_to : Ref[String] = Ref("")
  let prompt_set : Ref[String] = Ref("")
  let edited_note : Ref[(Int, String)] = Ref((-1, ""))
  let deleted_note : Ref[Int] = Ref(-1)
  let preview_edit_called : Ref[Bool] = Ref(false)
  let undo_paste_called : Ref[Bool] = Ref(false)
  let rec_action : Ref[@core.Action?] = Ref(None)
  let voice_model_set : Ref[String] = Ref("")

  let app = @ui.card_app(
    on_edit=fn(s) { edit_called.val = s },
    on_commit=fn() { commit_called.val = true },
    on_cancel=fn() { cancel_called.val = true },
    on_select_stack=fn(i) { selected_stack.val = i },
    on_detach_excerpt=fn() { detached_called.val = true },
    on_reattach_excerpt=fn() { reattached_called.val = true },
    on_toggle_voice=fn() { voice_toggled.val = true },
    on_toggle_drawer=fn() { drawer_toggled.val = drawer_toggled.val + 1 },
    on_rename_stack=fn(s) { renamed_to.val = s },
    on_set_prompt=fn(s) { prompt_set.val = s },
    on_edit_note=fn(i, s) { edited_note.val = (i, s) },
    on_delete_note=fn(i) { deleted_note.val = i },
    on_edit_voice_preview=fn() { preview_edit_called.val = true },
    on_undo_paste=fn() { undo_paste_called.val = true },
    on_recording_shortcut=fn(a) { rec_action.val = a },
    on_set_voice_model=fn(m) { voice_model_set.val = m },
  )

  let host = @UiNativeTesting.MockNativeHost::new()
  let editor_props : Ref[Map[String, @Ui.PropValue]] = Ref({})
  let editor_node = host.alloc_custom_node("note-editor")
  host.define_view(
    "note-editor",
    @UiNativeReconciler.CustomViewSpec::make(
      create=fn() { editor_node },
      set_prop=fn(_node, prop) {
        match prop {
          Value(s) => editor_props.val.set("value", @Ui.PropValue::Str(s))
          Placeholder(s) => editor_props.val.set("placeholder", @Ui.PropValue::Str(s))
          FontSize(sz) => editor_props.val.set("font_size", @Ui.PropValue::Num(sz))
          CustomProp(k, v) => editor_props.val.set(k, v)
          _ => ()
        }
      },
      measure_leaf=fn(_node, _aw, _ah) { (150.0, 50.0) },
    ),
  )

  let root = @UiNativeReconciler.mount_root(host.host_ops(), app, ())

  // 1. Drafting with empty quote + 4 stack pills
  let base = @core.World::new()
  let cfg = base.config.with_name(0, "Reading notes").with_name(1, "Ideas")
  let world_empty : @core.World = {
    ..base,
    config: cfg,
    stacks: [[{ quote: "q1", body: "b1" }], [], [], []],
    mode: Drafting(@core.Draft::new(quote="", body="")),
  }
  root.send(@ui.CardMsg::SyncWorld(world_empty))
  root.flush()

  assert_true(host.node_by_testid("excerpt-chip") is None)
  assert_eq(host.text_of(host.node_by_testid("stack-pill-name-1").unwrap()), "Reading")
  assert_eq(host.text_of(host.node_by_testid("stack-pill-count-1").unwrap()), "1")
  assert_eq(host.text_of(host.node_by_testid("stack-pill-name-2").unwrap()), "Ideas")
  assert_true(host.node_by_testid("stack-pill-count-2") is None)
  let editor_id = host.node_by_testid("note-editor").unwrap()
  let frame = host.frame_of(editor_id).unwrap()
  assert_true(frame.w > 0.0 && frame.h > 0.0)

  // 2. Visible excerpt chip + detach / reattach
  let world_quote : @core.World = {
    ..world_empty,
    mode: Drafting(@core.Draft::new(quote="one two three", body="hello")),
  }
  root.send(@ui.CardMsg::SyncWorld(world_quote))
  root.flush()

  assert_eq(host.text_of(host.node_by_testid("excerpt-text").unwrap()), "one two three")
  assert_true(host.node_by_testid("detach-excerpt") is Some(_))

  let world_detached : @core.World = {
    ..world_empty,
    mode: Drafting(@core.Draft::new(quote="", body="hello", detached_quote="one two three")),
  }
  root.send(@ui.CardMsg::SyncWorld(world_detached))
  root.flush()

  assert_true(host.node_by_testid("excerpt-chip") is None)
  assert_true(host.node_by_testid("restore-excerpt") is Some(_))

  // 3. Inline stack drawer
  let world_drawer : @core.World = {
    ..world_empty,
    prompts: ["Review context", "", "", ""],
    panel_view: @core.StackDrawer,
  }
  root.send(@ui.CardMsg::SyncWorld(world_drawer))
  root.flush()

  assert_true(host.node_by_testid("stack-drawer") is Some(_))
  assert_true(host.node_by_testid("stack-title-input") is Some(_))
  assert_true(host.node_by_testid("stack-prompt-input") is Some(_))
  assert_eq(host.text_of(host.node_by_testid("stack-note-quote-0").unwrap()), "q1")
  assert_true(host.node_by_testid("stack-note-body-0") is Some(_))
  assert_true(host.node_by_testid("stack-note-delete-0") is Some(_))

  // 4. Recording, Transcribing, VoicePreview, PasteToast, and Settings
  let world_rec : @core.World = {
    ..world_empty,
    mode: Recording(@core.Draft::new(quote="", body=""), save=true, latched=false, down_ms=0L),
    voice: @core.Ready,
  }
  root.send(@ui.CardMsg::SyncWorld(world_rec))
  root.flush()
  assert_true(host.node_by_testid("voice-wave") is Some(_))
  assert_true(host.node_by_testid("note-editor") is None)
  assert_eq(host.text_of(host.node_by_testid("voice-status").unwrap()), "0:00")
  for _ in 0..<31 {
    root.send(@ui.CardMsg::SetLoudness(0.5))
  }
  root.flush()
  assert_eq(host.text_of(host.node_by_testid("voice-status").unwrap()), "0:01")

  let world_trans : @core.World = {
    ..world_empty,
    mode: Transcribing(@core.Draft::new(quote="", body=""), save=true),
  }
  root.send(@ui.CardMsg::SyncWorld(world_trans))
  root.flush()
  assert_eq(host.text_of(host.node_by_testid("voice-status").unwrap()), "Transcribing")

  let world_preview : @core.World = {
    ..world_empty,
    mode: VoicePreview(@core.Draft::new(quote="", body="Spoken preview text"), preview_id=1),
  }
  root.send(@ui.CardMsg::SyncWorld(world_preview))
  root.flush()
  assert_true(host.node_by_testid("voice-preview-banner") is Some(_))
  assert_eq(host.text_of(host.node_by_testid("voice-preview-transcript").unwrap()), "Spoken preview text")

  let world_paste : @core.World = {
    ..world_empty,
    mode: PasteToast({ stack: 0, notes: [{ quote: "q1", body: "b1" }] }, toast_id=1),
  }
  root.send(@ui.CardMsg::SyncWorld(world_paste))
  root.flush()
  assert_true(host.node_by_testid("paste-toast-banner") is Some(_))
  assert_true(host.node_by_testid("undo-paste-btn") is Some(_))

  let world_settings : @core.World = {
    ..world_empty,
    panel_view: @core.Settings,
  }
  root.send(@ui.CardMsg::SyncWorld(world_settings))
  root.flush()
  assert_true(host.node_by_testid("settings-panel") is Some(_))
  assert_eq(host.text_of(host.node_by_testid("shortcut-rec-note-label").unwrap()), "⌃⌘N")
  root.send(@ui.CardMsg::ToggleRecordShortcut(@core.Note))
  root.flush()
  assert_eq(rec_action.val, Some(@core.Note))
  assert_eq(host.text_of(host.node_by_testid("shortcut-rec-note-label").unwrap()), "Type shortcut…")
  root.send(@ui.CardMsg::SetVoiceModel("Qwen/Qwen3-ASR-0.6B"))
  assert_eq(voice_model_set.val, "Qwen/Qwen3-ASR-0.6B")
  root.send(@ui.CardMsg::EditVoicePreview)
  assert_true(preview_edit_called.val)
  root.send(@ui.CardMsg::UndoPaste)
  assert_true(undo_paste_called.val)

  // 5. Callbacks
  root.send(@ui.CardMsg::EditorInput("test edit"))
  assert_eq(edit_called.val, "test edit")
  root.send(@ui.CardMsg::RequestCommit)
  assert_true(commit_called.val)
  root.send(@ui.CardMsg::RequestCancel)
  assert_true(cancel_called.val)
  root.send(@ui.CardMsg::SelectStack(2))
  assert_eq(selected_stack.val, 2)
  root.send(@ui.CardMsg::DetachExcerpt)
  assert_true(detached_called.val)
  root.send(@ui.CardMsg::ReattachExcerpt)
  assert_true(reattached_called.val)
  root.send(@ui.CardMsg::ToggleVoice)
  assert_true(voice_toggled.val)
  root.send(@ui.CardMsg::ToggleDrawer)
  assert_eq(drawer_toggled.val, 1)
  root.send(@ui.CardMsg::RenameStack("New Name"))
  assert_eq(renamed_to.val, "New Name")
  root.send(@ui.CardMsg::SetStackPrompt("Prompt:"))
  assert_eq(prompt_set.val, "Prompt:")
  root.send(@ui.CardMsg::EditNote(0, "updated"))
  assert_eq(edited_note.val, (0, "updated"))
  root.send(@ui.CardMsg::DeleteNote(0))
  assert_eq(deleted_note.val, 0)

  root.dispose()
}
