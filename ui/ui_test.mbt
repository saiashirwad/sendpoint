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
  host.define_view(
    "note-editor",
    @UiNativeReconciler.CustomViewSpec::make(
      create=fn() { host.alloc_custom_node("note-editor") },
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

  // 1. Drafting with empty quote: the note is the editor alone, no footer.
  let world_empty = @core.World::default().with_stack(sid(0), fn(_) {
    { notes: [@core.Note::new(anchor=Passage("q1"), body="b1")], }
  })
  let world_empty : @core.World = {
    ..world_empty,
    mode: Drafting(@core.Draft::new(body=""), queue_open=false, view=Capture),
  }
  root.send(@ui.CardMsg::SyncWorld(world_empty))
  root.flush()

  // The note is the editor alone: no footer, count, key chips or close.
  assert_true(host.node_by_testid("excerpt-chip") is None)
  assert_true(host.node_by_testid("card-footer") is None)
  assert_true(host.node_by_testid("note-return") is None)
  let editor_id = host.node_by_testid("note-editor").unwrap()
  let frame = host.frame_of(editor_id).unwrap()
  assert_true(frame.w > 0.0 && frame.h > 0.0)

  // 2. At the pointer the note keeps a one-line excerpt; `↩` once typed.
  let world_quote : @core.World = {
    ..world_empty,
    mode: Drafting(
      @core.Draft::new(target=Passage("one two three"), body="hello"),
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
  assert_eq(host.text_of(host.node_by_testid("note-return").unwrap()), "↩")

  // Beside the passage itself, the card does not repeat the quote.
  root.send(@ui.CardMsg::SetPassageTie(@core.Exact))
  root.flush()
  assert_true(host.node_by_testid("excerpt-chip") is None)
  assert_true(host.node_by_testid("note-editor") is Some(_))
  root.send(@ui.CardMsg::SetPassageTie(@core.Pointer))
  root.flush()
  assert_true(host.node_by_testid("excerpt-chip") is Some(_))

  let world_detached : @core.World = {
    ..world_empty,
    mode: Drafting(
      @core.Draft::new(body="hello", shadow_quote="one two three"),
      queue_open=false,
      view=Capture,
    ),
  }
  root.send(@ui.CardMsg::SyncWorld(world_detached))
  root.flush()

  assert_true(host.node_by_testid("excerpt-chip") is None)

  // 3. Queue open keeps the card as the slim note (slips live by the tally).
  let world_drawer : @core.World = {
    ..world_empty,
    mode: Drafting(@core.Draft::new(body=""), queue_open=true, view=Capture),
  }
  root.send(@ui.CardMsg::SyncWorld(world_drawer))
  root.flush()

  assert_true(host.node_by_testid("card-footer") is None)
  assert_true(host.node_by_testid("note-editor") is Some(_))

  // 4. Recording, Transcribing, actionable VoicePreview, and Settings
  let mut world_rec : @core.World = {
    ..world_empty,
    mode: Recording(
      closed=[],
      @core.Draft::new(body=""),
      dest=IntoStack,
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
    mode: Transcribing(closed=[], @core.Draft::new(body=""), dest=IntoStack),
  }
  root.send(@ui.CardMsg::SyncWorld(world_trans))
  root.flush()
  assert_eq(
    host.text_of(host.node_by_testid("voice-status").unwrap()),
    "Transcribing",
  )

  let world_preview : @core.World = {
    ..world_empty.with_active_stack(fn(s) {
      s.push_note(@core.Note::new(body="Spoken preview text"))
    }),
    mode: VoicePreview(
      stack=sid(0),
      index=world_empty.stack(sid(0)).notes.length(),
      preview_id=1,
    ),
  }
  root.send(@ui.CardMsg::SyncWorld(world_preview))
  root.flush()
  assert_true(host.node_by_testid("voice-preview-banner") is Some(_))
  assert_true(host.node_by_testid("voice-preview-edit") is Some(_))
  // The transcript stays in the capsule: no footer.
  assert_true(host.node_by_testid("card-footer") is None)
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

  let world_settings : @core.World = {
    ..world_empty,
    mode: Drafting(@core.Draft::new(body=""), queue_open=false, view=Settings),
  }
  root.send(@ui.CardMsg::SyncWorld(world_settings))
  root.flush()
  assert_true(host.node_by_testid("settings-panel") is Some(_))
  // A set shortcut is one keycap per key; an unset one is a well reading "off".
  assert_eq(
    [0, 1, 2].map(fn(i) {
      host.text_of(host.node_by_testid("shortcut-rec-note-key-\{i}").unwrap())
    }),
    ["⌃", "⌘", "N"],
  )
  assert_true(host.node_by_testid("shortcut-rec-note-key-3") is None)
  assert_eq(
    host.text_of(host.node_by_testid("shortcut-rec-clear-label").unwrap()),
    "off",
  )
  assert_eq(
    host.text_of(host.node_by_testid("dictate-toggle-label").unwrap()),
    "Right ⌥",
  )
  // The point shortcuts are rows with their defaults.
  assert_eq(
    host.text_of(host.node_by_testid("shortcut-rec-point-speak-key-1").unwrap()),
    "`",
  )
  assert_true(host.node_by_testid("shortcut-rec-point-speak-key-2") is None)
  assert_true(host.node_by_testid("shortcut-rec-point-note-key-3") is Some(_))
  emitted.clear()
  root.send(@ui.CardMsg::ToggleDictate)
  root.flush()
  assert_eq(emitted, [@ui.Core(@core.SetDictateKey(None))])

  emitted.clear()
  root.send(@ui.CardMsg::ToggleRecordShortcut(@core.Note))
  root.flush()
  assert_eq(
    host.text_of(host.node_by_testid("shortcut-rec-note-label").unwrap()),
    "Type shortcut…",
  )
  root.send(@ui.CardMsg::SetVoiceModel(Qwen3))
  root.send(@ui.CardMsg::RetryVoice)
  root.send(@ui.CardMsg::EditVoiceSetup)
  root.send(@ui.CardMsg::OpenMicSettings)
  root.send(@ui.CardMsg::EditVoicePreview)
  root.send(@ui.CardMsg::EditorInput("test edit"))
  root.send(@ui.CardMsg::ToggleSettings)
  root.send(@ui.CardMsg::RequestClear)
  root.send(@ui.CardMsg::EditNote(0, "updated"))
  root.send(@ui.CardMsg::DeleteNote(0))

  debug_inspect(
    emitted,
    content=(
      #|[
      #|  RecordingShortcut(Some(Note)),
      #|  Core(SetVoiceModel(Qwen3)),
      #|  Core(RetryVoice),
      #|  Core(EditVoiceSetup),
      #|  OpenMicSettings,
      #|  Core(EditVoicePreview),
      #|  Core(Edit("test edit")),
      #|  Core(ToggleSettings),
      #|  Core(Clear),
      #|  Core(EditNote(index=0, body="updated")),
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
  host.define_view(
    "note-editor",
    @UiNativeReconciler.CustomViewSpec::make(
      create=fn() { host.alloc_custom_node("note-editor") },
      set_prop=fn(_node, _prop) { () },
      measure_leaf=fn(_node, _aw, _ah) { (150.0, 50.0) },
    ),
  )
  let root = @UiNativeReconciler.mount_root(host.host_ops(), app, ())
  let draft = @core.Draft::new(body="")
  let world = @core.World::default().with_stack(sid(0), fn(_) {
    { notes: [@core.Note::new(body="a"), @core.Note::new(body="b")], }
  })
  let drafting : @core.World = {
    ..world,
    mode: Drafting(draft, queue_open=false, view=Capture),
  }
  root.send(@ui.CardMsg::SyncWorld(drafting))
  root.flush()

  // The note has no footer.
  assert_true(host.node_by_testid("card-footer") is None)

  // Even with queue_open=true, the card stays the slim note with no footer.
  root.send(
    @ui.CardMsg::SyncWorld({
      ..drafting,
      mode: Drafting(draft, queue_open=true, view=Capture),
    }),
  )
  root.flush()
  assert_true(host.node_by_testid("card-footer") is None)
  assert_true(host.node_by_testid("note-editor") is Some(_))

  // In Settings, shortcut hints start hidden and fade in while the host says so.
  root.send(
    @ui.CardMsg::SyncWorld({
      ..drafting,
      mode: Drafting(draft, queue_open=false, view=Settings),
    }),
  )
  root.flush()
  let done = host.node_by_testid("settings-done").unwrap()
  assert_eq(host.prop_of(done, "opacity"), Some(Opacity(0.0)))
  root.send(@ui.CardMsg::SetHintsVisible(true))
  root.flush()
  ignore(root.advance_frame_ms(200.0))
  root.flush()
  assert_eq(host.prop_of(done, "opacity"), Some(Opacity(1.0)))

  // Recording fallback: the card is a capsule with the elapsed time.
  let mut rec : @core.World = {
    ..drafting,
    mode: Recording(closed=[], draft, dest=IntoStack, latched=false, down_ms=0L),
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
    @ui.CardMsg::SyncWorld({
      ..rec,
      mode: Transcribing(closed=[], draft, dest=IntoStack),
    }),
  )
  root.flush()
  assert_eq(
    host.text_of(host.node_by_testid("voice-status").unwrap()),
    "Transcribing",
  )

  // The capsule has no footer.
  root.send(@ui.CardMsg::SyncWorld(rec))
  root.flush()
  assert_true(host.node_by_testid("card-footer") is None)
  assert_eq(
    host.text_of(host.node_by_testid("capsule-label").unwrap()),
    "New note",
  )
  root.send(
    @ui.CardMsg::SyncWorld({
      ..rec,
      mode: Recording(
        closed=[],
        @core.Draft::new(target=Passage("first line\nsecond line"), body=""),
        dest=IntoStack,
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

  // Settings has a Done hint in its footer.
  root.send(
    @ui.CardMsg::SyncWorld({
      ..drafting,
      mode: Drafting(draft, queue_open=false, view=Settings),
    }),
  )
  root.flush()
  assert_true(host.node_by_testid("settings-done") is Some(_))
  root.dispose()
}

///|
test "note size follows the passage and the text" {
  // 13.5 pt text advances 20 pt a line; 9 pt padding above and below
  // keeps the text clear of the ceramic lip.
  assert_eq(@ui.note_height(content_h=0.0, excerpt=false), 38.0)
  assert_eq(@ui.note_height(content_h=20.0, excerpt=false), 38.0)
  assert_eq(@ui.note_height(content_h=40.0, excerpt=false), 58.0)
  // Past `note_max_lines` the editor scrolls instead of growing.
  assert_eq(@ui.note_height(content_h=500.0, excerpt=false), 78.0)
  // The pointer excerpt adds one mono row above the editor.
  assert_eq(@ui.note_height(content_h=20.0, excerpt=true), 54.0)

  assert_eq(@ui.note_width(None), @ui.note_max_width)
  // The passage plus 14 pt either side.
  assert_eq(@ui.note_width(Some(300.0)), 328.0)
  assert_eq(@ui.note_width(Some(40.0)), 260.0)
  assert_eq(@ui.note_width(Some(900.0)), @ui.note_max_width)

  let quoted = @core.Draft::new(target=Passage("q"), body="")
  let drafting = (d : @core.Draft) => {
    ..@core.World::default(),
    mode: Drafting(d, queue_open=false, view=Capture),
  }
  // The quote shows above the note only with no passage on screen.
  assert_eq(@ui.note_excerpt(drafting(quoted), beside_passage=false), Some("q"))
  assert_eq(@ui.note_excerpt(drafting(quoted), beside_passage=true), None)
  assert_eq(
    @ui.note_excerpt(drafting(@core.Draft::new()), beside_passage=false),
    None,
  )
  // A point note has no line: the ring names its element.
  let share : @core.ElementAnchor = {
    app: "Finder",
    role: "button",
    label: "Share",
    help: "",
    window: "texoport",
    page: "",
    link: "",
    file: "",
    dom: "",
    frame: { x: 0.0, y: 0.0, w: 1.0, h: 1.0, },
  }
  assert_eq(
    @ui.note_excerpt(
      drafting(@core.Draft::new(target=Element(share))),
      beside_passage=false,
    ),
    None,
  )

  assert_true(@ui.is_note(Drafting(quoted, queue_open=false, view=Capture)))
  assert_true(@ui.is_note(Drafting(quoted, queue_open=true, view=Capture)))
  assert_true(!@ui.is_note(Drafting(quoted, queue_open=false, view=Settings)))
}

///|
test "toggling queue_open keeps the note mounted without bumping focus_seq" {
  let draft = @core.Draft::new(body="")
  let note : @core.World = {
    ..@core.World::default(),
    mode: Drafting(draft, queue_open=false, view=Capture),
  }
  let m0 = @ui.CardModel::new(@core.World::default())
  let (m1, _) = @ui.update_model(m0, SyncWorld(note))
  let (m2, _) = @ui.update_model(m1, SyncWorld(note))
  let (m3, _) = @ui.update_model(
    m2,
    SyncWorld({ ..note, mode: Drafting(draft, queue_open=true, view=Capture), }),
  )
  assert_eq(m1.focus_seq, m0.focus_seq + 1)
  assert_eq(m2.focus_seq, m1.focus_seq)
  assert_eq(m3.focus_seq, m2.focus_seq)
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
test "beside a passage, preview and voice setup are the note" {
  let props : Map[String, @Ui.PropValue] = Map([])
  let app = @ui.card_app(emit=fn(_out) { () })
  let host = @UiNativeTesting.MockNativeHost::new()
  host.define_view(
    "note-editor",
    @UiNativeReconciler.CustomViewSpec::make(
      create=fn() { host.alloc_custom_node("note-editor") },
      set_prop=fn(_node, prop) {
        match prop {
          Value(s) => props.set("value", Str(s))
          Placeholder(s) => props.set("placeholder", Str(s))
          CustomProp(k, v) => props.set(k, v)
          _ => ()
        }
      },
      measure_leaf=fn(_node, _aw, _ah) { (150.0, 22.0) },
    ),
  )
  let root = @UiNativeReconciler.mount_root(host.host_ops(), app, ())
  let base = @core.World::default()
  let note = @core.Note::new(
    anchor=Passage("the passage"),
    body="Ship it on Friday",
  )
  let preview : @core.World = {
    ..base.with_active_stack(fn(s) { s.push_note(note) }),
    mode: VoicePreview(
      stack=@core.StackId::from_int(0).unwrap(),
      index=0,
      preview_id=1,
    ),
  }
  let setup : @core.World = {
    ..base,
    voice: Downloading(64),
    mode: VoiceSetup(@core.Draft::new(target=Passage("the passage")), save=true),
  }

  // At the pointer (no passage on screen) the capsules stay.
  assert_true(!@ui.shows_note(preview, false))
  assert_true(!@ui.shows_note(setup, false))
  root.send(@ui.CardMsg::SyncWorld(preview))
  root.flush()
  assert_true(host.node_by_testid("voice-preview-banner") is Some(_))
  assert_true(host.node_by_testid("note-editor") is None)

  // Approximate with usable underline: preview uses the slim note while
  // keeping the copied-quote excerpt; upgrading to Exact hides the excerpt.
  root.send(@ui.CardMsg::SetPassageTie(@core.Approximate(underline=true)))
  root.send(@ui.CardMsg::SyncWorld(preview))
  root.flush()
  assert_true(host.node_by_testid("voice-preview-banner") is None)
  assert_eq(
    host.text_of(host.node_by_testid("excerpt-text").unwrap()),
    "the passage",
  )
  assert_eq(
    host.text_of(host.node_by_testid("voice-preview-hint").unwrap()),
    "␣ edit",
  )

  // Beside the passage (Exact): the transcript in the read-only note,
  // `␣ edit` at the right, no quote, no footer.
  assert_true(@ui.shows_note(preview, true))
  root.send(@ui.CardMsg::SetPassageTie(@core.Exact))
  root.flush()
  assert_true(host.node_by_testid("voice-preview-banner") is None)
  assert_true(host.node_by_testid("excerpt-chip") is None)
  assert_true(host.node_by_testid("card-footer") is None)
  assert_eq(
    host.text_of(host.node_by_testid("voice-preview-hint").unwrap()),
    "␣ edit",
  )
  assert_eq(props.get("value"), Some(Str("Ship it on Friday")))
  assert_eq(props.get("editable"), Some(Bool(false)))

  // The voice model download: an empty note to type into instead (without
  // excerpt for Exact, with excerpt for usable Approximate; Unavailable keeps
  // the fallback card).
  assert_true(@ui.shows_note(setup, true))
  assert_true(
    !@ui.shows_note({ ..setup, voice: Unavailable("Microphone denied"), }, true),
  )
  root.send(@ui.CardMsg::SyncWorld(setup))
  root.flush()
  assert_true(host.node_by_testid("voice-setup-body") is None)
  assert_eq(props.get("placeholder"), Some(Str("Type instead…")))
  assert_eq(props.get("editable"), Some(Bool(true)))

  root.send(@ui.CardMsg::SetPassageTie(@core.Approximate(underline=true)))
  root.flush()
  assert_true(host.node_by_testid("voice-setup-body") is None)
  assert_true(host.node_by_testid("note-editor") is Some(_))
  assert_eq(
    host.text_of(host.node_by_testid("excerpt-text").unwrap()),
    "the passage",
  )

  root.send(
    @ui.CardMsg::SyncWorld({ ..setup, voice: Unavailable("Mic denied"), }),
  )
  root.flush()
  assert_true(host.node_by_testid("voice-setup-body") is Some(_))
  assert_true(host.node_by_testid("excerpt-chip") is Some(_))

  // Unusable approximate keeps fallback preview capsule.
  root.send(@ui.CardMsg::SetPassageTie(@core.Approximate(underline=false)))
  root.send(@ui.CardMsg::SyncWorld(preview))
  root.flush()
  assert_true(host.node_by_testid("voice-preview-banner") is Some(_))
  assert_true(host.node_by_testid("note-editor") is None)
  root.dispose()
}

///|
test "typing into the voice setup note types instead" {
  let setup : @core.World = {
    ..@core.World::default(),
    voice: Downloading(10),
    mode: VoiceSetup(@core.Draft::new(target=Passage("q")), save=true),
  }
  let m0 = {
    ..@ui.CardModel::new(@core.World::default()),
    passage_tie: @core.Exact,
  }
  let (m1, _) = @ui.update_model(m0, SyncWorld(setup))
  // Entering the setup note focuses its editor; progress updates do not.
  assert_eq(m1.focus_seq, m0.focus_seq + 1)
  let (m2, _) = @ui.update_model(
    m1,
    SyncWorld({ ..setup, voice: Downloading(20), }),
  )
  assert_eq(m2.focus_seq, m1.focus_seq)
  let (_, outs) = @ui.update_model(m2, EditorInput("h"))
  assert_eq(outs, [Core(EditVoiceSetup), Core(Edit("h"))])
  // At the pointer the setup card has no editor to focus.
  let (m3, _) = @ui.update_model(
    { ..m0, passage_tie: @core.Pointer, },
    SyncWorld(setup),
  )
  assert_eq(m3.focus_seq, m0.focus_seq)

  // Usable approximate tie focuses the setup note editor; upgrading to Exact
  // keeps the note mounted without re-bumping focus_seq.
  let approx_m0 = {
    ..@ui.CardModel::new(@core.World::default()),
    passage_tie: @core.Approximate(underline=true),
  }
  let (approx_m1, _) = @ui.update_model(approx_m0, SyncWorld(setup))
  assert_eq(approx_m1.focus_seq, approx_m0.focus_seq + 1)
  let (approx_m2, _) = @ui.update_model(approx_m1, SetPassageTie(@core.Exact))
  assert_eq(approx_m2.focus_seq, approx_m1.focus_seq)

  // Pointer -> usable approximate -> Exact while already in VoiceSetup focuses
  // the editor once on transition from fallback card to slim note.
  let (up1, _) = @ui.update_model(
    m3,
    SetPassageTie(@core.Approximate(underline=true)),
  )
  assert_eq(up1.focus_seq, m3.focus_seq + 1)
  let (up2, _) = @ui.update_model(up1, SetPassageTie(@core.Exact))
  assert_eq(up2.focus_seq, up1.focus_seq)
}

///|
test "slips_app renders notes, hover-only delete, clear, and scroll" {
  let emitted : Array[@ui.Out] = []
  let app = @ui.slips_app(emit=fn(out) { emitted.push(out) })
  let host = @UiNativeTesting.MockNativeHost::new()
  let root = @UiNativeReconciler.mount_root(host.host_ops(), app, ())

  let world = @core.World::default().with_stack(sid(0), fn(_) {
    @core.Stack::with_notes([
      @core.Note::new(
        anchor=Passage("Cache tokens in localStorage"),
        body="Use an HttpOnly cookie.",
      ),
      @core.Note::new(body="Cap retries at 2 and add jitter."),
      @core.Note::new(body="Check alignment"),
      @core.Note::new(
        body="Wrong label",
        anchor=Element({
          app: "Finder",
          role: "button",
          label: "Share",
          help: "",
          window: "texoport",
          page: "",
          link: "",
          file: "",
          dom: "",
          frame: { x: 0.0, y: 0.0, w: 1.0, h: 1.0, },
        }),
      ),
    ])
  })
  root.send(@ui.CardMsg::SyncWorld(world))
  root.flush()
  assert_eq(
    host.text_of(host.node_by_testid("slip-quote-3").unwrap()),
    "Finder · texoport · button \"Share\"",
  )

  // One slip per note: quote only when present, body, Clear.
  assert_eq(
    host.text_of(host.node_by_testid("slip-quote-0").unwrap()),
    "Cache tokens in localStorage",
  )
  assert_true(host.node_by_testid("slip-quote-1") is None)
  assert_true(host.node_by_testid("slip-body-0") is Some(_))
  assert_true(host.node_by_testid("slip-body-1") is Some(_))
  assert_true(host.node_by_testid("slip-body-2") is Some(_))
  assert_true(host.node_by_testid("slips-clear-btn") is Some(_))
  assert_true(host.node_by_testid("slips-list") is Some(_))
  assert_true(host.node_by_testid("slips-scroll") is None)

  // Every slip always has its delete `×`, hovered or not.
  for i in 0..<3 {
    assert_true(host.node_by_testid("slip-delete-\{i}") is Some(_))
  }
  root.send(@ui.CardMsg::HoverSlip(0, true))
  root.flush()
  assert_true(host.node_by_testid("slip-delete-1") is Some(_))

  // Moving hover to slip 1 and receiving a stale exit on slip 0 keeps slip 1 hovered.
  root.send(@ui.CardMsg::HoverSlip(1, true))
  root.send(@ui.CardMsg::HoverSlip(0, false))
  root.flush()
  assert_true(host.node_by_testid("slip-delete-0") is Some(_))
  assert_true(host.node_by_testid("slip-delete-1") is Some(_))

  // Interactions emit the existing CardMsg / Out events.
  emitted.clear()
  host.edit_text(host.node_by_testid("slip-body-0").unwrap(), "Updated body")
  host.click(host.node_by_testid("slip-delete-1").unwrap())
  host.click(host.node_by_testid("slips-clear-btn").unwrap())
  root.flush()

  assert_eq(emitted, [
    Core(@core.EditNote(index=0, body="Updated body")),
    Core(@core.DeleteNote(index=1)),
    Core(@core.Clear),
  ])

  // Overflow switches the list to a scrolling container.
  root.send(@ui.CardMsg::SetSlipsLayout(200.0, true))
  root.flush()
  assert_true(host.node_by_testid("slips-scroll") is Some(_))
  assert_true(host.node_by_testid("slips-list") is None)

  root.dispose()
}

///|
test "card material: smoked while recording, clear while transcribing, else ceramic" {
  let world = @core.World::default()
  let draft = @core.Draft::new(target=Passage("q"), body="")
  assert_eq(@ui.card_material(world), @ui.Ceramic)
  assert_eq(
    @ui.card_material({
      ..world,
      mode: Recording(
        closed=[],
        draft,
        dest=@core.IntoStack,
        latched=false,
        down_ms=0L,
      ),
    }),
    @ui.Smoke,
  )
  assert_eq(
    @ui.card_material({
      ..world,
      mode: Transcribing(closed=[], draft, dest=@core.IntoStack),
    }),
    @ui.Clear,
  )
  for m in [@ui.Ceramic, @ui.Smoke, @ui.Clear, @ui.Key, @ui.Well, @ui.Sphere] {
    assert_eq(@ui.Material::from_name(m.name()), m)
  }
}

///|
test "theme: SetTheme recasts the card; names round-trip; dark inks are light on dark" {
  let m = @ui.CardModel::new(@core.World::default())
  assert_eq(m.theme, @ui.Light)
  let (dark, _) = @ui.update_model(m, @ui.SetTheme(@ui.Dark))
  assert_eq(dark.theme, @ui.Dark)
  for t in [@ui.Light, @ui.Dark] {
    assert_eq(@ui.Theme::from_name(t.name()), t)
  }
  let light_k = @ui.Light.inks()
  let dark_k = @ui.Dark.inks()
  assert_true(light_k.primary != dark_k.primary)
  // Light mode has no dark surfaces: type on acting glass is graphite too.
  assert_eq(light_k.act, light_k.primary)
}

///|
test "appearance track: picking a segment asks core to keep that appearance" {
  let m = @ui.CardModel::new(@core.World::default())
  let (_, outs) = @ui.update_model(m, @ui.SetAppearance(@core.Dark))
  assert_eq(outs, [@ui.Core(@core.SetAppearance(@core.Dark))])
}

///|
test "second tap track: picking a segment asks core to keep it" {
  let m = @ui.CardModel::new(@core.World::default())
  let (_, outs) = @ui.update_model(m, @ui.SetDictateTap(@core.TapKeeps))
  assert_eq(outs, [@ui.Core(@core.SetDictateTap(@core.TapKeeps))])
}
