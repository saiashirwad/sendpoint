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
  host.define_view(
    "attachment-thumb",
    @UiNativeReconciler.CustomViewSpec::make(
      create=fn() { host.alloc_custom_node("attachment-thumb") },
      set_prop=fn(_node, _prop) { () },
      measure_leaf=fn(_node, aw, ah) {
        (aw.unwrap_or(110.0), ah.unwrap_or(62.0))
      },
    ),
  )

  let root = @UiNativeReconciler.mount_root(host.host_ops(), app, ())

  // 1. Drafting with empty quote + single queue pill
  let world_empty = @core.World::default().with_stack(sid(0), fn(s) {
    {
      ..s,
      notes: [
        @core.Note::new(quote="q1", body="b1", frames=[
          @core.Frame::new(path="/tmp/f1.png", elapsed="0:01"),
        ]),
      ],
    }
  })
  let world_empty : @core.World = {
    ..world_empty,
    mode: Drafting(
      @core.Draft::new(quote="", body=""),
      queue_open=false,
      view=Capture,
    ),
  }
  root.send(@ui.CardMsg::SyncWorld(world_empty))
  root.flush()

  assert_true(host.node_by_testid("excerpt-chip") is None)
  assert_eq(
    host.text_of(host.node_by_testid("queue-pill-label").unwrap()),
    "1 note",
  )
  assert_true(host.node_by_testid("stack-pills") is None)
  assert_true(host.node_by_testid("drawer-paste-btn") is Some(_))
  let editor_id = host.node_by_testid("note-editor").unwrap()
  let frame = host.frame_of(editor_id).unwrap()
  assert_true(frame.w > 0.0 && frame.h > 0.0)

  // 2. Visible excerpt chip + detach / reattach
  let world_quote : @core.World = {
    ..world_empty,
    mode: Drafting(
      @core.Draft::new(quote="one two three", body="hello"),
      queue_open=false,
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
      queue_open=false,
      view=Capture,
    ),
  }
  root.send(@ui.CardMsg::SyncWorld(world_detached))
  root.flush()

  assert_true(host.node_by_testid("excerpt-chip") is None)
  assert_true(host.node_by_testid("restore-excerpt") is Some(_))

  // 3. Unified Queue-above-Composer (keeps note-editor alive + inline Clear + per-frame delete)
  let world_drawer : @core.World = {
    ..world_empty,
    mode: Drafting(
      @core.Draft::new(quote="", body=""),
      queue_open=true,
      view=Capture,
    ),
  }
  root.send(@ui.CardMsg::SyncWorld(world_drawer))
  root.flush()

  assert_true(host.node_by_testid("stack-drawer") is Some(_))
  assert_true(host.node_by_testid("queue-clear-btn") is Some(_))
  assert_true(host.node_by_testid("drawer-paste-btn") is Some(_))
  assert_true(host.node_by_testid("note-editor") is Some(_))
  assert_eq(
    host.text_of(host.node_by_testid("stack-note-quote-0").unwrap()),
    "q1",
  )
  assert_true(host.node_by_testid("stack-note-detach-quote-0") is Some(_))
  assert_true(host.node_by_testid("stack-note-body-0") is Some(_))
  assert_true(host.node_by_testid("stack-note-delete-0") is Some(_))
  assert_true(host.node_by_testid("stack-note-thumb-0-0") is Some(_))
  assert_true(host.node_by_testid("stack-note-frame-delete-0-0") is Some(_))

  // 3b. Multi-stack pills keep distinct labels ("Queue", "Queue 2", ...)
  //     and multi-frame notes render all frames in a horizontal scroll strip.
  let world_multi = world_drawer
    .with_stack(sid(0), fn(s) {
      {
        ..s,
        notes: [
          @core.Note::new(quote="q1", body="b1", frames=[
            @core.Frame::new(path="/tmp/f1.png", elapsed="0:00"),
            @core.Frame::new(path="/tmp/f2.png", elapsed="0:01"),
            @core.Frame::new(path="/tmp/f3.png", elapsed="0:02"),
            @core.Frame::new(path="/tmp/f4.png", elapsed="0:03"),
            @core.Frame::new(path="/tmp/f5.png", elapsed="0:04"),
            @core.Frame::new(path="/tmp/f6.png", elapsed="0:05"),
          ]),
        ],
      }
    })
    .with_stack(sid(1), fn(s) { { ..s, notes: [@core.Note::new(body="s2")], } })
  root.send(@ui.CardMsg::SyncWorld(world_multi))
  root.flush()
  assert_true(host.node_by_testid("stack-note-strip-0") is Some(_))
  assert_true(host.node_by_testid("stack-note-thumb-0-5") is Some(_))
  assert_eq(
    host.text_of(host.node_by_testid("stack-pill-name-1").unwrap()),
    "Queue",
  )
  assert_eq(
    host.text_of(host.node_by_testid("stack-pill-name-2").unwrap()),
    "Queue 2",
  )
  assert_eq(
    host.text_of(host.node_by_testid("stack-pill-name-3").unwrap()),
    "Queue 3",
  )
  assert_eq(
    host.text_of(host.node_by_testid("stack-pill-name-4").unwrap()),
    "Queue 4",
  )

  // 4. Recording, Transcribing, actionable VoicePreview, PasteToast, and Settings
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
      @core.Note::new(body="Spoken preview text"),
      preview_id=1,
    ),
  }
  root.send(@ui.CardMsg::SyncWorld(world_preview))
  root.flush()
  assert_true(host.node_by_testid("voice-preview-banner") is Some(_))
  assert_true(host.node_by_testid("voice-preview-edit") is Some(_))
  // The transcript stays in the capsule: no footer, count or discard.
  assert_true(host.node_by_testid("voice-preview-discard") is None)
  assert_true(host.node_by_testid("queue-pill") is None)
  assert_eq(
    host.text_of(host.node_by_testid("voice-preview-transcript").unwrap()),
    "Spoken preview text",
  )
  assert_eq(
    @ui.preview_capsule_size(@core.Note::new(body="Spoken preview text")),
    (@ui.capsule_width, @ui.capsule_height),
  )
  let long = @core.Note::new(
    body="Paste should restore the clipboard only after the target app has actually read it, not on a fixed timer.",
  )
  let (lw, lh) = @ui.preview_capsule_size(long)
  assert_eq(lh, 84.0)
  assert_true(lw > @ui.capsule_width && lw <= 420.0)

  let world_paste : @core.World = {
    ..world_empty,
    mode: PasteToast(
      {
        stack: sid(0),
        notes: [@core.Note::new(quote="q1", body="b1")],
        cleared: false,
      },
      toast_id=1,
    ),
  }
  root.send(@ui.CardMsg::SyncWorld(world_paste))
  root.flush()
  assert_true(host.node_by_testid("paste-toast-banner") is Some(_))
  assert_true(host.node_by_testid("undo-paste-btn") is Some(_))

  let world_settings : @core.World = {
    ..world_empty,
    mode: Drafting(
      @core.Draft::new(quote="", body=""),
      queue_open=false,
      view=Settings,
    ),
  }
  root.send(@ui.CardMsg::SyncWorld(world_settings))
  root.flush()
  assert_true(host.node_by_testid("settings-panel") is Some(_))
  assert_eq(
    host.text_of(host.node_by_testid("shortcut-rec-note-label").unwrap()),
    "⌃⌘N",
  )
  assert_eq(
    host.text_of(host.node_by_testid("shortcut-rec-clear-label").unwrap()),
    "Off",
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
  root.send(@ui.CardMsg::DiscardVoicePreview)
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
  root.send(@ui.CardMsg::RequestClear)
  root.send(@ui.CardMsg::EditNote(0, "updated"))
  root.send(@ui.CardMsg::DetachNoteExcerpt(0))
  root.send(@ui.CardMsg::DeleteNoteFrame(0, 0))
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
      #|  Core(DiscardVoicePreview),
      #|  Core(UndoPaste),
      #|  Core(Edit("test edit")),
      #|  Core(Commit),
      #|  Core(Cancel),
      #|  Core(Select(StackId(2))),
      #|  Core(DetachExcerpt),
      #|  Core(ReattachExcerpt),
      #|  ToggleVoice,
      #|  Core(ToggleDrawer),
      #|  RequestPaste,
      #|  Core(Clear),
      #|  Core(EditNote(index=0, body="updated")),
      #|  Core(DetachNoteExcerpt(index=0)),
      #|  Core(DeleteNoteFrame(note_index=0, frame_index=0)),
      #|  Core(DeleteNote(index=0)),
      #|]
    ),
  )

  root.dispose()
}

///|
test "queue toggle, hint fade, and recording capsule" {
  let app = @ui.card_app(emit=fn(_out) { () })
  let host = @UiNativeTesting.MockNativeHost::new()
  let editor_node = host.alloc_custom_node("note-editor")
  host.define_view(
    "note-editor",
    @UiNativeReconciler.CustomViewSpec::make(
      create=fn() { editor_node },
      set_prop=fn(_node, _prop) { () },
      measure_leaf=fn(_node, _aw, _ah) { (150.0, 50.0) },
    ),
  )
  let root = @UiNativeReconciler.mount_root(host.host_ops(), app, ())
  let draft = @core.Draft::new(quote="", body="")
  let world = @core.World::default().with_stack(sid(0), fn(s) {
    { ..s, notes: [@core.Note::new(body="a"), @core.Note::new(body="b")], }
  })
  let drafting : @core.World = {
    ..world,
    mode: Drafting(draft, queue_open=false, view=Capture),
  }
  root.send(@ui.CardMsg::SyncWorld(drafting))
  root.flush()

  // The footer count is the single drawer toggle; no lip under the card.
  assert_true(host.node_by_testid("queue-pill") is Some(_))
  assert_true(host.node_by_testid("deck-lip-edge-0") is None)
  assert_eq(
    host.text_of(host.node_by_testid("queue-pill-label").unwrap()),
    "2 notes",
  )

  // Shortcut hints start hidden and fade in while the host says so.
  let save = host.node_by_testid("save-hint").unwrap()
  assert_eq(host.prop_of(save, "opacity"), Some(Opacity(0.0)))
  root.send(@ui.CardMsg::SetHintsVisible(true))
  root.flush()
  ignore(root.advance_frame_ms(200.0))
  root.flush()
  assert_eq(host.prop_of(save, "opacity"), Some(Opacity(1.0)))

  // Recording: the card is a capsule with the elapsed time; the host
  // colours it with the voice.
  let mut rec : @core.World = {
    ..drafting,
    mode: Recording(draft, save=true, latched=false, down_ms=0L),
    voice: @core.Ready,
  }
  for _ in 0..<3 {
    rec = @core.step(rec, @core.MeterTick(0.5)).0
  }
  root.send(@ui.CardMsg::SyncWorld(rec))
  root.flush()
  assert_true(host.node_by_testid("voice-wave") is Some(_))
  assert_true(host.node_by_testid("voice-status") is Some(_))

  // Transcribing: the capsule says so and drops the timer.
  root.send(
    @ui.CardMsg::SyncWorld({ ..rec, mode: Transcribing(draft, save=true), }),
  )
  root.flush()
  assert_eq(
    host.text_of(host.node_by_testid("voice-status").unwrap()),
    "Transcribing",
  )

  // The capsule has no footer: no queue count while recording.
  root.send(@ui.CardMsg::SyncWorld(rec))
  root.flush()
  assert_true(host.node_by_testid("queue-pill") is None)
  assert_eq(
    host.text_of(host.node_by_testid("capsule-label").unwrap()),
    "New note",
  )
  root.send(
    @ui.CardMsg::SyncWorld({
      ..rec,
      mode: Recording(
        @core.Draft::new(quote="first line\nsecond line", body=""),
        save=true,
        latched=false,
        down_ms=0L,
      ),
    }),
  )
  root.flush()
  assert_eq(
    host.text_of(host.node_by_testid("capsule-label").unwrap()),
    "\u{201C} 2 lines",
  )
  assert_true(host.node_by_testid("excerpt-text") is None)

  // Settings has no queue toggle.
  root.send(
    @ui.CardMsg::SyncWorld({
      ..drafting,
      mode: Drafting(draft, queue_open=false, view=Settings),
    }),
  )
  root.flush()
  assert_true(host.node_by_testid("queue-pill") is None)
  root.dispose()
}

///|
test "capsule label names the quote" {
  assert_eq(@ui.capsule_label(""), "New note")
  assert_eq(@ui.capsule_label("  \n \n"), "New note")
  assert_eq(@ui.capsule_label("hello"), "\u{201C} 1 word")
  assert_eq(@ui.capsule_label("  pub fn paste(self)  "), "\u{201C} 3 words")
  assert_eq(@ui.capsule_label("a b\nc"), "\u{201C} 2 lines")
  assert_eq(@ui.capsule_label("one\n\ntwo\nthree\n"), "\u{201C} 3 lines")
}

///|
test "rapidly adding notes while queue drawer is open keeps all rows opaque" {
  let app = @ui.card_app(emit=fn(_) { () })
  let host = @UiNativeTesting.MockNativeHost::new()
  let editor_node = host.alloc_custom_node("note-editor")
  host.define_view(
    "note-editor",
    @UiNativeReconciler.CustomViewSpec::make(
      create=fn() { editor_node },
      set_prop=fn(_n, _p) { () },
      measure_leaf=fn(_n, _aw, _ah) { (150.0, 50.0) },
    ),
  )
  let root = @UiNativeReconciler.mount_root(host.host_ops(), app, ())
  let draft = @core.Draft::new(quote="", body="")
  let mut w = @core.World::default().with_stack(sid(0), fn(s) {
    { ..s, notes: [@core.Note::new(body="n1"), @core.Note::new(body="n2")], }
  })
  // Start closed, then open with 2 notes and settle the fan-up clock.
  root.send(
    @ui.CardMsg::SyncWorld({
      ..w,
      mode: Drafting(draft, queue_open=false, view=Capture),
    }),
  )
  root.flush()
  w = { ..w, mode: Drafting(draft, queue_open=true, view=Capture), }
  root.send(@ui.CardMsg::SyncWorld(w))
  root.flush()
  for _ in 0..<40 {
    ignore(root.advance_frame_ms(16.0))
  }
  root.flush()

  // Rapidly append 7 more notes (9 total) while the drawer remains open.
  for k in 3..<=9 {
    w = w.with_stack(sid(0), fn(s) {
      s.push_note(@core.Note::new(body="n\{k}"))
    })
    root.send(@ui.CardMsg::SyncWorld(w))
    root.flush()
  }
  for _ in 0..<60 {
    if !root.has_active_animations() {
      break
    }
    ignore(root.advance_frame_ms(16.0))
  }
  root.flush()

  // Every row (including top rows 0..2) must remain mounted and visible.
  for i in 0..<9 {
    assert_true(host.node_by_testid("stack-note-\{i}") is Some(_))
  }
  assert_true(!root.has_active_animations())
  root.dispose()
}
