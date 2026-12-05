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
  for f in [@core.ease_out, @core.ease_in, @core.ease_in_out] {
    assert_true(near(f(0.0), 0.0))
    assert_true(near(f(1.0), 1.0))
    assert_true(near(f(-1.0), 0.0))
    assert_true(near(f(2.0), 1.0))
  }
  // ease-out starts fast, ease-in starts slow
  assert_true(@core.ease_out(0.25) > 0.25)
  assert_true(@core.ease_in(0.25) < 0.25)
  assert_true(near(@core.ease_in_out(0.5), 0.5))
  assert_true(@core.ease_in_out(0.25) < 0.25)
  assert_true(@core.ease_in_out(0.75) > 0.75)
}

///|
test "spring overshoots slightly and lands exactly" {
  assert_true(near(@core.spring(0.0), 0.0))
  assert_true(near(@core.spring(1.0), 1.0))
  let mut peak = 0.0
  for i in 0..<100 {
    let v = @core.spring(i.to_double() / 100.0)
    if v > peak {
      peak = v
    }
  }
  assert_true(peak > 1.0)
  assert_true(peak < 1.08)
  // settled within 1% just before the end
  assert_true((@core.spring(0.99) - 1.0).abs() < 0.02)
  // critically damped never overshoots
  for i in 0..<100 {
    assert_true(@core.spring(i.to_double() / 100.0, damping_ratio=1.0) <= 1.0)
  }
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
  assert_eq(classify(draft_mode(), toast, 3, 0), @core.SpringMorph)
  assert_eq(classify(toast, draft_mode(), 0, 3), @core.SpringMorph)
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
    lip=19.0,
  )
  assert_eq(collapse[0].to, { x: 0.0, y: 44.0, w: 460.0, h: 27.0, })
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

  let spring = @core.plan_transition(
    @core.SpringMorph,
    current=rest,
    current_alpha=1.0,
    target=pill,
  )
  assert_eq(spring[0].curve, @core.Spring)
  assert_eq(spring[0].sample(spring[0].duration_ms).0, pill)
}

///|
test "reduce motion is an instant geometry change plus a fade" {
  let a : @core.PanelFrame = { x: 0.0, y: 44.0, w: 460.0, h: 148.0, }
  let b = a.bottom_anchored(172.0, 36.0)
  for t in [@core.Summon, @core.Morph, @core.SpringMorph, @core.ShakeThenMorph] {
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
test "history sampling interpolates and clamps" {
  let h = [0.0, 1.0, 0.5]
  assert_true(near(@core.history_at(h, 0.5), 0.5))
  assert_true(near(@core.history_at(h, 1.5), 0.75))
  assert_true(near(@core.history_at(h, -3.0), 0.0))
  assert_true(near(@core.history_at(h, 9.0), 0.5))
  assert_true(near(@core.history_at([], 1.0), 0.0))
}

///|
test "ribbon is flat in silence, tapered, and gently undulating" {
  for i in 0..<=100 {
    let u = i.to_double() / 100.0
    assert_eq(@core.ribbon_offset(u, 0.0, 1.3), 0.0)
  }
  assert_true(near(@core.ribbon_offset(0.0, 1.0, 0.7), 0.0))
  assert_true(near(@core.ribbon_offset(1.0, 1.0, 0.7), 0.0))
  // count zero crossings: about 2 per hump
  let mut crossings = 0
  let mut prev = @core.ribbon_offset(0.001, 1.0, 0.3)
  for i in 1..<1000 {
    let v = @core.ribbon_offset(i.to_double() / 1000.0, 1.0, 0.3)
    if (v > 0.0) != (prev > 0.0) {
      crossings += 1
    }
    prev = v
  }
  assert_true(crossings >= 8 && crossings <= 10)
  for i in 0..<=100 {
    assert_true(
      @core.ribbon_offset(i.to_double() / 100.0, 1.0, 0.0).abs() <= 1.0,
    )
  }
}

///|
test "speech_amp keeps silence flat and boosts speech" {
  assert_eq(@core.speech_amp(0.0), 0.0)
  assert_true(@core.speech_amp(0.3) > 0.3)
  assert_eq(@core.speech_amp(1.0), 1.0)
}

///|
test "particle field is deterministic and in range" {
  let a = @core.particle_field(120)
  let b = @core.particle_field(120)
  assert_eq(a, b)
  assert_eq(a.length(), 120)
  for p in a {
    assert_true(p.u >= 0.0 && p.u <= 1.0)
    assert_true(p.lane >= -1.0 && p.lane <= 1.0)
    assert_true(p.shade >= 0 && p.shade < 4)
    assert_true(p.radius >= 0.8 && p.radius <= 1.9)
  }
}

///|
test "particles rest on the baseline in silence" {
  for p in @core.particle_field(40) {
    assert_eq(@core.particle_offset(p, 0.0, 1.3, 2.0), 0.0)
  }
  let moved = @core.particle_field(40)
    .iter()
    .any(fn(p) { @core.particle_offset(p, 0.8, 0.0, 0.0).abs() > 0.05 })
  assert_true(moved)
}
