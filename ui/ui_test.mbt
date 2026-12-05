///|
fn sid(i : Int32) -> @core.StackId {
  @core.StackId::from_int(i).unwrap()
}

///|
test "card_app unified panel headless tests" {
  let emitted : Array[@ui.Out] = []
  let app = @ui.card_app(emit=fn(out) { emitted.push(out) })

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
          Placeholder(s) =>
            editor_props.val.set("placeholder", @Ui.PropValue::Str(s))
          FontSize(sz) =>
            editor_props.val.set("font_size", @Ui.PropValue::Num(sz))
          CustomProp(k, v) => editor_props.val.set(k, v)
          _ => ()
        }
      },
      measure_leaf=fn(_node, _aw, _ah) { (150.0, 50.0) },
    ),
  )

  let root = @UiNativeReconciler.mount_root(host.host_ops(), app, ())

  // 1. Drafting with empty quote + single queue pill
  let world_empty = @core.World::default()
    .with_stack(sid(0), fn(s) {
      { ..s, name: "Reading notes", notes: [{ quote: "q1", body: "b1", }], }
    })
    .with_stack(sid(1), fn(s) { { ..s, name: "Ideas", } })
  let world_empty : @core.World = {
    ..world_empty,
    mode: Drafting(@core.Draft::new(quote="", body=""), view=Capture),
  }
  root.send(@ui.CardMsg::SyncWorld(world_empty))
  root.flush()

  assert_true(host.node_by_testid("excerpt-chip") is None)
  assert_eq(
    host.text_of(host.node_by_testid("queue-pill-label").unwrap()),
    "1 note",
  )
  assert_true(host.node_by_testid("stack-pills") is None)
  let editor_id = host.node_by_testid("note-editor").unwrap()
  let frame = host.frame_of(editor_id).unwrap()
  assert_true(frame.w > 0.0 && frame.h > 0.0)

  // 2. Visible excerpt chip + detach / reattach
  let world_quote : @core.World = {
    ..world_empty,
    mode: Drafting(
      @core.Draft::new(quote="one two three", body="hello"),
      view=Capture,
    ),
  }
  root.send(@ui.CardMsg::SyncWorld(world_quote))
  root.flush()

  assert_eq(
    host.text_of(host.node_by_testid("excerpt-text").unwrap()),
    "one two three",
  )
  assert_true(host.node_by_testid("detach-excerpt") is Some(_))

  let world_detached : @core.World = {
    ..world_empty,
    mode: Drafting(
      @core.Draft::new(quote="", body="hello", detached_quote="one two three"),
      view=Capture,
    ),
  }
  root.send(@ui.CardMsg::SyncWorld(world_detached))
  root.flush()

  assert_true(host.node_by_testid("excerpt-chip") is None)
  assert_true(host.node_by_testid("restore-excerpt") is Some(_))

  // 3. Inline stack drawer (clean notes list + Paste CTA + progressive-disclosure options)
  let world_drawer : @core.World = {
    ..world_empty.with_stack(sid(0), fn(s) {
      { ..s, prompt: "Review context", }
    }),
    mode: Drafting(@core.Draft::new(quote="", body=""), view=StackDrawer),
  }
  root.send(@ui.CardMsg::SyncWorld(world_drawer))
  root.flush()

  assert_true(host.node_by_testid("stack-drawer") is Some(_))
  assert_true(host.node_by_testid("stack-title-input") is Some(_))
  assert_true(host.node_by_testid("stack-prompt-input") is Some(_))
  assert_true(host.node_by_testid("drawer-paste-btn") is Some(_))
  assert_true(host.node_by_testid("drawer-options-toggle") is Some(_))
  assert_true(host.node_by_testid("drawer-options-section") is None)
  assert_true(host.node_by_testid("note-editor") is None)
  assert_eq(
    host.text_of(host.node_by_testid("stack-note-quote-0").unwrap()),
    "q1",
  )
  assert_true(host.node_by_testid("stack-note-body-0") is Some(_))
  assert_true(host.node_by_testid("stack-note-delete-0") is Some(_))

  // Expanding drawer options reveals the stack switcher
  root.send(@ui.CardMsg::ToggleDrawerOptions)
  root.flush()
  assert_true(host.node_by_testid("drawer-options-section") is Some(_))
  assert_eq(
    host.text_of(host.node_by_testid("stack-pill-name-1").unwrap()),
    "Reading",
  )
  assert_eq(
    host.text_of(host.node_by_testid("stack-pill-name-2").unwrap()),
    "Ideas",
  )

  // 4. Recording (meter driven by core), Transcribing, VoicePreview, PasteToast, and Settings
  let mut world_rec : @core.World = {
    ..world_empty,
    mode: Recording(
      @core.Draft::new(quote="", body=""),
      save=true,
      latched=false,
      down_ms=0L,
    ),
    voice: @core.Ready,
  }
  root.send(@ui.CardMsg::SyncWorld(world_rec))
  root.flush()
  assert_true(host.node_by_testid("voice-wave") is Some(_))
  assert_true(host.node_by_testid("note-editor") is None)
  assert_eq(host.text_of(host.node_by_testid("voice-status").unwrap()), "0:00")
  for _ in 0..<31 {
    world_rec = @core.step(world_rec, @core.MeterTick(0.5)).0
  }
  root.send(@ui.CardMsg::SyncWorld(world_rec))
  root.flush()
  assert_eq(host.text_of(host.node_by_testid("voice-status").unwrap()), "0:01")

  let world_trans : @core.World = {
    ..world_rec,
    mode: Transcribing(@core.Draft::new(quote="", body=""), save=true),
  }
  root.send(@ui.CardMsg::SyncWorld(world_trans))
  root.flush()
  assert_eq(
    host.text_of(host.node_by_testid("voice-status").unwrap()),
    "Transcribing",
  )

  let world_preview : @core.World = {
    ..world_empty,
    mode: VoicePreview(
      @core.Draft::new(quote="", body="Spoken preview text"),
      preview_id=1,
    ),
  }
  root.send(@ui.CardMsg::SyncWorld(world_preview))
  root.flush()
  assert_true(host.node_by_testid("voice-preview-banner") is Some(_))
  assert_eq(
    host.text_of(host.node_by_testid("voice-preview-transcript").unwrap()),
    "Spoken preview text",
  )

  let world_paste : @core.World = {
    ..world_empty,
    mode: PasteToast(
      { stack: sid(0), notes: [{ quote: "q1", body: "b1", }], },
      toast_id=1,
    ),
  }
  root.send(@ui.CardMsg::SyncWorld(world_paste))
  root.flush()
  assert_true(host.node_by_testid("paste-toast-banner") is Some(_))
  assert_true(host.node_by_testid("undo-paste-btn") is Some(_))

  let world_settings : @core.World = {
    ..world_empty,
    mode: Drafting(@core.Draft::new(quote="", body=""), view=Settings),
  }
  root.send(@ui.CardMsg::SyncWorld(world_settings))
  root.flush()
  assert_true(host.node_by_testid("settings-panel") is Some(_))
  assert_eq(
    host.text_of(host.node_by_testid("shortcut-rec-note-label").unwrap()),
    "⌃⌘N",
  )

  emitted.clear()
  root.send(@ui.CardMsg::ToggleRecordShortcut(@core.Note))
  root.flush()
  assert_eq(
    host.text_of(host.node_by_testid("shortcut-rec-note-label").unwrap()),
    "Type shortcut…",
  )
  root.send(@ui.CardMsg::SetVoiceModel("qwen3-asr-0.6b-int8"))
  root.send(@ui.CardMsg::RetryVoice)
  root.send(@ui.CardMsg::EditVoiceSetup)
  root.send(@ui.CardMsg::OpenMicSettings)
  root.send(@ui.CardMsg::EditVoicePreview)
  root.send(@ui.CardMsg::UndoPaste)
  root.send(@ui.CardMsg::EditorInput("test edit"))
  root.send(@ui.CardMsg::RequestCommit)
  root.send(@ui.CardMsg::RequestCancel)
  root.send(@ui.CardMsg::SelectStack(sid(2)))
  root.send(@ui.CardMsg::DetachExcerpt)
  root.send(@ui.CardMsg::ReattachExcerpt)
  root.send(@ui.CardMsg::ToggleVoice)
  root.send(@ui.CardMsg::ToggleDrawer)
  root.send(@ui.CardMsg::RequestPaste)
  root.send(@ui.CardMsg::RenameStack("New Name"))
  root.send(@ui.CardMsg::SetStackPrompt("Prompt:"))
  root.send(@ui.CardMsg::EditNote(0, "updated"))
  root.send(@ui.CardMsg::DeleteNote(0))

  debug_inspect(
    emitted,
    content=(
      #|[
      #|  RecordingShortcut(Some(Note)),
      #|  Core(SetVoiceModel("qwen3-asr-0.6b-int8")),
      #|  Core(RetryVoice),
      #|  Core(EditVoiceSetup),
      #|  OpenMicSettings,
      #|  Core(EditVoicePreview),
      #|  Core(UndoPaste),
      #|  Core(Edit("test edit")),
      #|  Core(Commit),
      #|  Core(Cancel),
      #|  Core(Select(StackId(2))),
      #|  Core(DetachExcerpt),
      #|  Core(ReattachExcerpt),
      #|  ToggleVoice,
      #|  Core(ToggleDrawer),
      #|  Core(Paste),
      #|  Core(RenameStack("New Name")),
      #|  Core(SetStackPrompt("Prompt:")),
      #|  Core(EditNote(index=0, body="updated")),
      #|  Core(DeleteNote(index=0)),
      #|]
    ),
  )

  root.dispose()
}
