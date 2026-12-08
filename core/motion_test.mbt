///|
/// Tests for the pure motion math in `motion.mbt`.

///|
fn near(a : Double, b : Double) -> Bool {
  (a - b).abs() < 1.0e-9
}

///|
fn draft_mode() -> @core.Mode {
  @core.Drafting(@core.Draft::new(quote=""), queue_open=false, view=Capture)
}

///|
test "easing curves pin their endpoints and shape" {
  for f in [@core.ease_out, @core.ease_in] {
    assert_true(near(f(0.0), 0.0))
    assert_true(near(f(1.0), 1.0))
    assert_true(near(f(-1.0), 0.0))
    assert_true(near(f(2.0), 1.0))
  }
  // ease-out starts fast, ease-in starts slow
  assert_true(@core.ease_out(0.25) > 0.25)
  assert_true(@core.ease_in(0.25) < 0.25)
}

///|
test "frames interpolate and stay bottom anchored" {
  let a : @core.PanelFrame = { x: 100.0, y: 44.0, w: 460.0, h: 148.0, }
  let b = a.bottom_anchored(172.0, 36.0)
  assert_eq(b, { x: 244.0, y: 44.0, w: 172.0, h: 36.0, })
  let mid = @core.PanelFrame::lerp(a, b, 0.5)
  assert_eq(mid, { x: 172.0, y: 44.0, w: 316.0, h: 92.0, })
  assert_eq(a.offset(0.0, -10.0).y, 34.0)
}

///|
test "a pinned card keeps its pin while the canvas grows" {
  for pin in [@core.Pin::BottomCentre, TopLeft, BottomLeft] {
    let before = pin.rest(
      canvas_w=400.0,
      canvas_h=300.0,
      margin=72.0,
      w=200.0,
      h=44.0,
    )
    let (ox, oy) = pin.grow_shift(100.0, 60.0)
    let after = pin.rest(
      canvas_w=500.0,
      canvas_h=360.0,
      margin=72.0,
      w=200.0,
      h=44.0,
    )
    // Screen position = canvas origin + rest; the pinned point must not move.
    match pin {
      BottomCentre => {
        assert_true(near(ox + after.x + 100.0, before.x + 100.0))
        assert_true(near(oy + after.y, before.y))
      }
      TopLeft => {
        assert_true(near(ox + after.x, before.x))
        assert_true(near(oy + after.y + 44.0, before.y + 44.0))
      }
      BottomLeft => {
        assert_true(near(ox + after.x, before.x))
        assert_true(near(oy + after.y, before.y))
      }
    }
  }
}

///|
test "a card hangs under its passage, or sits above when there is no room" {
  let screen : @core.PanelFrame = { x: 0.0, y: 0.0, w: 1512.0, h: 950.0, }
  let mid : @core.PanelFrame = { x: 300.0, y: 500.0, w: 420.0, h: 60.0, }
  let pin = @core.pin_for_passage(mid, reserve_h=160.0, screen~)
  assert_eq(pin, TopLeft)
  let card = @core.card_by_passage(
    pin,
    mid,
    w=460.0,
    h=148.0,
    inset=18.0,
    screen~,
  )
  assert_true(near(card.x, 282.0))
  // Top edge sits one gap under the passage's bottom edge.
  assert_true(near(card.y + card.h, 500.0 - @core.passage_gap))
  // Passage near the bottom of the screen: the card goes above it.
  let low : @core.PanelFrame = { x: 300.0, y: 40.0, w: 420.0, h: 20.0, }
  let pin = @core.pin_for_passage(low, reserve_h=160.0, screen~)
  assert_eq(pin, BottomLeft)
  let card = @core.card_by_passage(
    pin,
    low,
    w=460.0,
    h=148.0,
    inset=18.0,
    screen~,
  )
  assert_true(near(card.y, 60.0 + @core.passage_gap))
  // No room either way: stay below and let the screen clamp place it.
  let tiny : @core.PanelFrame = { x: 0.0, y: 0.0, w: 800.0, h: 200.0, }
  let tall : @core.PanelFrame = { x: 10.0, y: 60.0, w: 300.0, h: 80.0, }
  assert_eq(@core.pin_for_passage(tall, reserve_h=160.0, screen=tiny), TopLeft)
}

///|
test "a passage-tied card stays on screen" {
  let screen : @core.PanelFrame = { x: 0.0, y: 0.0, w: 1512.0, h: 950.0, }
  // Terminal text starts at the window edge: the card cannot go off the left.
  let edge : @core.PanelFrame = { x: 9.0, y: 500.0, w: 500.0, h: 19.0, }
  let card = @core.card_by_passage(
    TopLeft,
    edge,
    w=460.0,
    h=148.0,
    inset=18.0,
    screen~,
  )
  assert_true(near(card.x, @core.screen_edge))
  // Passage at the far right: the card shifts left to fit.
  let right : @core.PanelFrame = { x: 1400.0, y: 500.0, w: 80.0, h: 19.0, }
  let card = @core.card_by_passage(
    TopLeft,
    right,
    w=460.0,
    h=148.0,
    inset=18.0,
    screen~,
  )
  assert_true(near(card.x + card.w, 1512.0 - @core.screen_edge))
  // A card that grew past the bottom is pushed back up.
  let low : @core.PanelFrame = { x: 300.0, y: 200.0, w: 80.0, h: 19.0, }
  let card = @core.card_by_passage(
    TopLeft,
    low,
    w=540.0,
    h=400.0,
    inset=18.0,
    screen~,
  )
  assert_true(near(card.y, @core.screen_edge))
  // A second display left of the primary keeps its own bounds.
  let second : @core.PanelFrame = {
    x: -1920.0,
    y: 100.0,
    w: 1920.0,
    h: 1080.0,
  }
  let p : @core.PanelFrame = { x: -1900.0, y: 600.0, w: 300.0, h: 19.0, }
  let card = @core.card_by_passage(
    TopLeft,
    p,
    w=460.0,
    h=148.0,
    inset=18.0,
    screen=second,
  )
  assert_true(near(card.x, -1920.0 + @core.screen_edge))
}

///|
test "shake runs -4 +4 -3 +2 0 over 360ms" {
  assert_true(near(@core.shake_offset(0.0), 0.0))
  assert_true(near(@core.shake_offset(72.0), -4.0))
  assert_true(near(@core.shake_offset(144.0), 4.0))
  assert_true(near(@core.shake_offset(216.0), -3.0))
  assert_true(near(@core.shake_offset(288.0), 2.0))
  assert_true(near(@core.shake_offset(360.0), 0.0))
  assert_true(near(@core.shake_offset(500.0), 0.0))
  assert_true(near(@core.shake_offset(36.0), -2.0))
}

///|
test "classifier maps mode changes to beats" {
  let rec = @core.Recording(
    @core.Draft::new(quote=""),
    save=true,
    latched=true,
    down_ms=0L,
  )
  let trans = @core.Transcribing(@core.Draft::new(quote=""), save=true)
  let notice = @core.Notice("Nothing recorded", notice_id=1)
  let classify = (p, n, pc, nc) => {
    @core.classify_transition(prev=p, next=n, prev_count=pc, next_count=nc)
  }
  assert_eq(classify(@core.Idle, @core.Idle, 0, 0), @core.Stay)
  assert_eq(classify(@core.Idle, rec, 0, 0), @core.Summon)
  assert_eq(
    classify(@core.Annotating(recording=false), draft_mode(), 0, 0),
    @core.Summon,
  )
  assert_eq(classify(draft_mode(), @core.Idle, 2, 2), @core.Dismiss)
  assert_eq(classify(draft_mode(), @core.Idle, 2, 3), @core.CollapseToDeck)
  assert_eq(
    classify(draft_mode(), @core.Annotating(recording=true), 0, 0),
    @core.Dismiss,
  )
  assert_eq(classify(rec, notice, 0, 0), @core.ShakeThenMorph)
  assert_eq(classify(trans, notice, 0, 0), @core.ShakeThenMorph)
  assert_eq(classify(draft_mode(), notice, 0, 0), @core.Morph)
  assert_eq(classify(rec, trans, 0, 0), @core.Morph)
  let toast = @core.PasteToast(
    { stack: @core.StackId::from_int(0).unwrap(), notes: [], cleared: false, },
    toast_id=1,
  )
  assert_true(@core.mode_hides_card(toast))
  assert_eq(classify(@core.Idle, toast, 0, 0), @core.Stay)
  assert_eq(classify(toast, @core.Idle, 0, 0), @core.Stay)
  assert_eq(classify(draft_mode(), toast, 3, 0), @core.Dismiss)
  assert_eq(classify(toast, draft_mode(), 0, 3), @core.Summon)
}

///|
test "note_starts decides selection capture purely from true mode transitions" {
  let rec = @core.Recording(
    @core.Draft::new(quote="selected passage"),
    save=true,
    latched=true,
    down_ms=0L,
  )
  let trans = @core.Transcribing(
    @core.Draft::new(quote="selected passage"),
    save=true,
  )
  let preview = @core.VoicePreview(
    @core.Note::new(quote="selected passage", body="spoken"),
    preview_id=1,
  )
  let notice = @core.Notice("Nothing recorded", notice_id=1)
  let toast = @core.PasteToast(
    { stack: @core.StackId::from_int(0).unwrap(), notes: [], cleared: false, },
    toast_id=1,
  )
  // Entering a note from any non-note mode starts a note.
  assert_true(@core.note_starts(prev=@core.Idle, next=rec))
  assert_true(@core.note_starts(prev=@core.Idle, next=draft_mode()))
  assert_true(@core.note_starts(prev=toast, next=rec))
  assert_true(@core.note_starts(prev=notice, next=draft_mode()))
  assert_true(
    @core.note_starts(prev=@core.Annotating(recording=true), next=rec),
  )
  // Continuing the same note (e.g. MeterTick re-renders, Recording -> Transcribing
  // -> VoicePreview -> Drafting) never starts a new note.
  assert_false(@core.note_starts(prev=rec, next=rec))
  assert_false(@core.note_starts(prev=rec, next=trans))
  assert_false(@core.note_starts(prev=trans, next=preview))
  assert_false(@core.note_starts(prev=preview, next=draft_mode()))
  assert_false(@core.note_starts(prev=draft_mode(), next=draft_mode()))
  // Leaving a note or staying outside a note never starts a note.
  assert_false(@core.note_starts(prev=rec, next=@core.Idle))
  assert_false(@core.note_starts(prev=rec, next=notice))
  assert_false(@core.note_starts(prev=@core.Idle, next=@core.Idle))
  assert_false(@core.note_starts(prev=@core.Idle, next=toast))
  assert_false(@core.note_starts(prev=@core.Idle, next=notice))
}

///|
test "follow_skip_ticks backs off slow queries up to follow_max_skip" {
  assert_eq(@core.follow_skip_ticks(0.0, period_s=0.25), 0)
  assert_eq(@core.follow_skip_ticks(-0.1, period_s=0.25), 0)
  // 40 ms query at 0.25 s period -> skip 3 ticks (~1 s interval, <5% CPU).
  assert_eq(@core.follow_skip_ticks(0.04, period_s=0.25), 3)
  // 1 s query -> skip 80 ticks (20 s interval, <5% CPU); previously capped at 20.
  assert_eq(@core.follow_skip_ticks(1.0, period_s=0.25), 80)
  // Very slow queries clamp at follow_max_skip (240 ticks = 60 s).
  assert_eq(@core.follow_skip_ticks(10.0, period_s=0.25), @core.follow_max_skip)
  assert_eq(@core.follow_max_skip, 240)
}

///|
test "plans follow the beat timings" {
  let rest : @core.PanelFrame = { x: 0.0, y: 44.0, w: 460.0, h: 148.0, }
  let summon = @core.plan_transition(
    @core.Summon,
    current=rest,
    current_alpha=0.0,
    target=rest,
  )
  assert_eq(summon.length(), 1)
  assert_eq(summon[0].from.y, 34.0)
  assert_eq(summon[0].duration_ms, 220.0)
  assert_eq(summon[0].curve, @core.EaseOut)
  let (f0, a0) = summon[0].sample(0.0)
  assert_eq(f0.y, 34.0)
  assert_true(near(a0, 0.0))
  let (f1, a1) = summon[0].sample(220.0)
  assert_eq(f1, rest)
  assert_true(near(a1, 1.0))

  let dismiss = @core.plan_transition(
    @core.Dismiss,
    current=rest,
    current_alpha=1.0,
    target=rest,
  )
  assert_eq(dismiss[0].to.y, 38.0)
  assert_eq(dismiss[0].to_alpha, 0.0)
  assert_eq(dismiss[0].curve, @core.EaseIn)
  assert_eq(dismiss[0].duration_ms, 160.0)

  let collapse = @core.plan_transition(
    @core.CollapseToDeck,
    current=rest,
    current_alpha=1.0,
    target=rest,
  )
  assert_eq(collapse[0].to, { x: 0.0, y: 44.0, w: 460.0, h: 8.0, })
  assert_eq(collapse[0].duration_ms, 180.0)

  let pill = rest.bottom_anchored(172.0, 36.0)
  let shake = @core.plan_transition(
    @core.ShakeThenMorph,
    current=rest,
    current_alpha=1.0,
    target=pill,
  )
  assert_eq(shake.length(), 2)
  assert_eq(shake[0].to, pill)
  assert_true(shake[1].shake)
  assert_eq(shake[1].sample(72.0).0.x, pill.x - 4.0)
  assert_eq(shake[1].sample(360.0).0, pill)
}

///|
test "reduce motion is an instant geometry change plus a fade" {
  let a : @core.PanelFrame = { x: 0.0, y: 44.0, w: 460.0, h: 148.0, }
  let b = a.bottom_anchored(172.0, 36.0)
  for t in [@core.Summon, @core.Morph, @core.ShakeThenMorph] {
    let plan = @core.plan_transition(
      t,
      current=a,
      current_alpha=0.5,
      target=b,
      reduce_motion=true,
    )
    assert_eq(plan.length(), 1)
    assert_eq(plan[0].from, b)
    assert_eq(plan[0].to, b)
    assert_false(plan[0].shake)
    assert_eq(plan[0].duration_ms, @core.reduced_fade_ms)
  }
  let out = @core.plan_transition(
    @core.CollapseToDeck,
    current=a,
    current_alpha=1.0,
    target=a,
    reduce_motion=true,
  )
  assert_eq(out[0].to, a)
  assert_eq(out[0].to_alpha, 0.0)
  assert_eq(
    @core.plan_transition(@core.Stay, current=a, current_alpha=1.0, target=a),
    [],
  )
}

///|
test "noise gate flattens silence and rescales speech" {
  assert_true(near(@core.gate_level(0.0), 0.0))
  assert_true(near(@core.gate_level(0.12), 0.0))
  assert_true(near(@core.gate_level(@core.speech_floor), 0.0))
  assert_true(near(@core.gate_level(1.0), 1.0))
  assert_true(near(@core.gate_level(0.6), 0.5))
  assert_true(near(@core.gate_level(0.5, floor=0.0), 0.5))
}

///|
test "eased amplitude attacks fast, releases slower, frame-rate independent" {
  let up = @core.ease_toward(0.0, 1.0, 60.0)
  let down = 1.0 - @core.ease_toward(1.0, 0.0, 60.0)
  assert_true(up > 0.6)
  assert_true(down < 0.3)
  assert_true(up > down)
  // two 8ms steps == one 16ms step
  let a = @core.ease_toward(@core.ease_toward(0.2, 0.9, 8.0), 0.9, 8.0)
  let b = @core.ease_toward(0.2, 0.9, 16.0)
  assert_true((a - b).abs() < 1.0e-9)
  assert_true(near(@core.ease_toward(0.3, 0.8, 0.0), 0.3))
  // settles
  let mut v = 0.0
  for _ in 0..<120 {
    v = @core.ease_toward(v, 1.0, 16.0)
  }
  assert_true((v - 1.0).abs() < 1.0e-6)
}

///|
test "speech_amp keeps silence flat and boosts speech" {
  assert_eq(@core.speech_amp(0.0), 0.0)
  assert_true(@core.speech_amp(0.3) > 0.3)
  assert_eq(@core.speech_amp(1.0), 1.0)
}
