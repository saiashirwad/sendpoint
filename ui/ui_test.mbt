///|
test "card_app headless tests" {
  let edit_called : Ref[String] = Ref("")
  let commit_called : Ref[Bool] = Ref(false)
  let cancel_called : Ref[Bool] = Ref(false)

  let app = @ui.card_app(
    on_edit=fn(s) { edit_called.val = s },
    on_commit=fn() { commit_called.val = true },
    on_cancel=fn() { cancel_called.val = true },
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

  // 1. Drafting with empty quote
  let world_empty = @core.World::new()
  let cfg_empty = world_empty.config.with_name(0, "Reading notes")
  let world_empty = { ..world_empty, config: cfg_empty, mode: Drafting(@core.Draft::new(quote="", body="")) }
  root.send(@ui.CardMsg::SyncWorld(world_empty))
  root.flush()

  assert_true(host.node_by_testid("quote-tether") is None)
  let stack_name_id = host.node_by_testid("stack-name").unwrap()
  assert_eq(host.text_of(stack_name_id), "Reading notes")
  let stack_count_id = host.node_by_testid("stack-count").unwrap()
  assert_eq(host.text_of(stack_count_id), "0")
  let editor_id = host.node_by_testid("note-editor").unwrap()
  let frame = host.frame_of(editor_id).unwrap()
  assert_true(frame.w > 0.0 && frame.h > 0.0)

  // 2. Drafting with 3-word quote
  let world_quote = { ..world_empty, mode: Drafting(@core.Draft::new(quote="one two three", body="hello")) }
  root.send(@ui.CardMsg::SyncWorld(world_quote))
  root.flush()

  let tether_id = host.node_by_testid("quote-tether").unwrap()
  assert_eq(host.text_of(tether_id), "3 words selected")

  // 3. Recording
  let world_rec = { ..world_empty, mode: Recording(@core.Draft::new(quote="", body=""), save=true) }
  root.send(@ui.CardMsg::SyncWorld(world_rec))
  root.flush()

  match editor_props.val.get("placeholder") {
    Some(Str(p)) => assert_eq(p, "Listening…")
    _ => assert_true(false)
  }
  match editor_props.val.get("editable") {
    Some(Bool(b)) => assert_true(!b)
    _ => assert_true(false)
  }

  // 4. Transcribing
  let world_trans = { ..world_empty, mode: Transcribing(@core.Draft::new(quote="", body=""), save=true) }
  root.send(@ui.CardMsg::SyncWorld(world_trans))
  root.flush()

  let status_id = host.node_by_testid("voice-status").unwrap()
  assert_eq(host.text_of(status_id), "Transcribing…")
  match editor_props.val.get("placeholder") {
    Some(Str(p)) => assert_eq(p, "Transcribing…")
    _ => assert_true(false)
  }

  // 5. Callbacks
  root.send(@ui.CardMsg::EditorInput("test edit"))
  assert_eq(edit_called.val, "test edit")

  root.send(@ui.CardMsg::RequestCommit)
  assert_true(commit_called.val)

  root.send(@ui.CardMsg::RequestCancel)
  assert_true(cancel_called.val)

  root.dispose()
}

///|
test "readout_app headless tests" {
  let app = @ui.readout_app()
  let host = @UiNativeTesting.MockNativeHost::new()
  let root = @UiNativeReconciler.mount_root(host.host_ops(), app, ())

  // Stack 0: empty notes
  let w0 = @core.World::new(active=0)
  let world = { ..w0, config: w0.config.with_name(0, "Inbox") }
  root.send(@ui.ReadoutMsg::SyncWorld(world))
  root.flush()

  assert_eq(host.text_of(host.node_by_testid("readout-number").unwrap()), "1")
  assert_eq(host.text_of(host.node_by_testid("readout-name").unwrap()), "Inbox")
  assert_eq(host.text_of(host.node_by_testid("readout-count").unwrap()), "Empty")

  // Stack 1: 1 note
  let stacks = []
  for i = 0; i < 4; i = i + 1 {
    stacks.push([])
  }
  stacks[1].push(@core.Note::{ quote: "q", body: "b" })
  let world2 = @core.World::new(stacks~, active=1)
  let world2 = { ..world2, config: world2.config.with_name(1, "Notes") }
  root.send(@ui.ReadoutMsg::SyncWorld(world2))
  root.flush()

  assert_eq(host.text_of(host.node_by_testid("readout-number").unwrap()), "2")
  assert_eq(host.text_of(host.node_by_testid("readout-name").unwrap()), "Notes")
  assert_eq(host.text_of(host.node_by_testid("readout-count").unwrap()), "1 note")

  // Stack 1 with 2 notes
  stacks[1].push(@core.Note::{ quote: "q2", body: "b2" })
  let world3 = @core.World::new(stacks~, active=1)
  let world3 = { ..world3, config: world3.config.with_name(1, "Notes") }
  root.send(@ui.ReadoutMsg::SyncWorld(world3))
  root.flush()

  assert_eq(host.text_of(host.node_by_testid("readout-count").unwrap()), "2 notes")

  // Verify readout strips 1..4
  for i = 1; i <= 4; i = i + 1 {
    let testid = "readout-strip-" + i.to_string()
    let strip_id = host.node_by_testid(testid).unwrap()
    assert_eq(host.text_of(strip_id), i.to_string())
  }

  root.dispose()
}
