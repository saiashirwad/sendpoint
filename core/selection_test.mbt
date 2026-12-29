///|
/// Tests for `PassageTie` and voice-tab placement policy.

///|
test "PassageTie separates beside_passage (exact only) from uses_underline" {
  let free = @core.PassageTie::classify(
    has_quote=false,
    has_geometry=true,
    approximate=false,
  )
  assert_eq(free, @core.Free)
  assert_false(free.beside_passage())
  assert_false(free.uses_underline())
  assert_false(free.has_geometry())
  assert_false(free.should_follow(awaiting_exact=true))

  let pointer = @core.PassageTie::classify(
    has_quote=true,
    has_geometry=false,
    approximate=false,
  )
  assert_eq(pointer, @core.Pointer)
  assert_false(pointer.beside_passage())
  assert_false(pointer.uses_underline())
  assert_false(pointer.has_geometry())
  assert_false(pointer.should_follow(awaiting_exact=false))
  assert_true(pointer.should_follow(awaiting_exact=true))

  let approx_ok = @core.PassageTie::classify(
    has_quote=true,
    has_geometry=true,
    approximate=true,
    underline_usable=true,
  )
  assert_eq(approx_ok, @core.Approximate(underline=true))
  assert_false(approx_ok.beside_passage())
  assert_true(approx_ok.uses_underline())
  assert_true(approx_ok.has_geometry())
  assert_true(approx_ok.should_follow(awaiting_exact=false))
  assert_true(approx_ok.should_follow(awaiting_exact=true))

  let approx_bad = @core.PassageTie::classify(
    has_quote=true,
    has_geometry=true,
    approximate=true,
    underline_usable=false,
  )
  assert_eq(approx_bad, @core.Approximate(underline=false))
  assert_false(approx_bad.beside_passage())
  assert_false(approx_bad.uses_underline())
  assert_true(approx_bad.has_geometry())
  assert_true(approx_bad.should_follow(awaiting_exact=false))
  assert_true(approx_bad.should_follow(awaiting_exact=true))

  let exact = @core.PassageTie::classify(
    has_quote=true,
    has_geometry=true,
    approximate=false,
  )
  assert_eq(exact, @core.Exact)
  assert_true(exact.beside_passage())
  assert_true(exact.uses_underline())
  assert_true(exact.has_geometry())
  assert_true(exact.should_follow(awaiting_exact=false))
}

///|
test "approx_underline_usable accepts normal elements and rejects bad rects" {
  let primary : @core.PanelFrame = { x: 0.0, y: 0.0, w: 1512.0, h: 950.0, }
  let secondary : @core.PanelFrame = {
    x: -1920.0,
    y: 0.0,
    w: 1920.0,
    h: 1080.0,
  }
  let screens = [primary, secondary]
  let usable = (line : @core.PanelFrame) => {
    @core.approx_underline_usable(last_line=line, source_h=line.h, screens~)
  }
  let usable_h = (line : @core.PanelFrame, source_h : Double) => {
    @core.approx_underline_usable(last_line=line, source_h~, screens~)
  }

  // Short single-word element, Chromium 3-line paragraph, 320 pt cap, secondary display.
  let word : @core.PanelFrame = { x: 200.0, y: 500.0, w: 24.0, h: 19.0, }
  assert_true(usable(word))
  assert_true(usable_h({ x: 467.0, y: 645.0, w: 1061.0, h: 20.0, }, 73.0))
  assert_true(usable_h({ x: 200.0, y: 300.0, w: 720.0, h: 20.0, }, 320.0))
  assert_true(usable_h({ x: -1400.0, y: 500.0, w: 480.0, h: 20.0, }, 64.0))

  // Zero-sized, 1 pt sliver, or hairline rects are rejected.
  assert_false(usable({ x: 200.0, y: 500.0, w: 0.0, h: 20.0, }))
  assert_false(usable({ x: 200.0, y: 500.0, w: 200.0, h: 0.0, }))
  assert_false(usable({ x: 200.0, y: 500.0, w: 1.0, h: 20.0, }))
  assert_false(usable({ x: 200.0, y: 500.0, w: 200.0, h: 2.0, }))

  // NaN and infinity are rejected.
  let nan = 0.0 / 0.0
  let inf = 1.0 / 0.0
  assert_false(usable_h(word, nan))
  assert_false(usable({ x: 200.0, y: inf, w: 200.0, h: 20.0, }))

  // Tall container (> 320 pt) and shorter screen 45% height cap (< 320 pt).
  assert_false(usable_h({ x: 200.0, y: 120.0, w: 680.0, h: 20.0, }, 600.0))
  let short_screen : @core.PanelFrame = { x: 0.0, y: 0.0, w: 1280.0, h: 600.0, }
  assert_false(
    @core.approx_underline_usable(
      last_line={ x: 100.0, y: 200.0, w: 500.0, h: 20.0, },
      source_h=280.0,
      screens=[short_screen],
    ),
  )

  // Full-width container (> 85% of screen width) and raw tall last_line (> 80 pt).
  assert_false(usable({ x: 0.0, y: 500.0, w: 1400.0, h: 24.0, }))
  assert_false(usable({ x: 200.0, y: 400.0, w: 300.0, h: 120.0, }))

  // Off screen vertically (below, gap-clipped at bottom, above) or horizontally (< 50% visible).
  assert_false(usable_h({ x: 200.0, y: -40.0, w: 400.0, h: 20.0, }, 60.0))
  assert_false(usable({ x: 200.0, y: 2.0, w: 400.0, h: 20.0, }))
  assert_false(usable({ x: 200.0, y: 980.0, w: 400.0, h: 20.0, }))
  assert_false(usable({ x: 1600.0, y: 500.0, w: 400.0, h: 20.0, }))
  assert_false(usable({ x: 1480.0, y: 500.0, w: 400.0, h: 20.0, }))

  // No screens -> unusable.
  assert_false(
    @core.approx_underline_usable(last_line=word, source_h=word.h, screens=[]),
  )
}
