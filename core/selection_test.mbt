///|
/// Tests for pure approximate selection geometry and `PassageTie` policy.

///|
test "approx_selection_rects handles single-line and multi-line element frames" {
  // Single-line element (< 30 pt tall): bounds and last_line both equal frame.
  let short_el : @core.AxRect = { x: 100.0, y: 200.0, w: 240.0, h: 21.0, }
  assert_eq(
    @core.approx_selection_rects(Some(short_el), Some(short_el)),
    Some((short_el, short_el)),
  )

  // Tall element (>= 30 pt tall): last_line is a 20 pt strip at its bottom edge.
  let tall_el : @core.AxRect = { x: 467.0, y: 232.0, w: 1061.0, h: 73.0, }
  assert_eq(
    @core.approx_selection_rects(Some(tall_el), Some(tall_el)),
    Some((tall_el, { x: 467.0, y: 285.0, w: 1061.0, h: 20.0, })),
  )

  // Boundary at exactly 30 pt uses the 20 pt bottom strip.
  let boundary : @core.AxRect = { x: 10.0, y: 50.0, w: 120.0, h: 30.0, }
  assert_eq(boundary.approx_last_line(), {
    x: 10.0,
    y: 60.0,
    w: 120.0,
    h: 20.0,
  })
}

///|
test "approx_selection_rects unions distinct start and end element frames" {
  let start_el : @core.AxRect = { x: 120.0, y: 100.0, w: 300.0, h: 22.0, }
  let end_el : @core.AxRect = { x: 80.0, y: 180.0, w: 400.0, h: 48.0, }
  assert_eq(
    @core.approx_selection_rects(Some(start_el), Some(end_el)),
    Some(
      (
        { x: 80.0, y: 100.0, w: 400.0, h: 128.0, },
        { x: 80.0, y: 208.0, w: 400.0, h: 20.0, },
      ),
    ),
  )

  // Missing one endpoint falls back to the other; missing both returns None.
  assert_eq(
    @core.approx_selection_rects(Some(start_el), None),
    Some((start_el, start_el)),
  )
  assert_eq(
    @core.approx_selection_rects(None, Some(end_el)),
    Some((end_el, { x: 80.0, y: 208.0, w: 400.0, h: 20.0, })),
  )
  assert_eq(@core.approx_selection_rects(None, None), None)
}

///|
test "PassageTie sets beside_passage only for exact geometry" {
  let free = @core.PassageTie::classify(
    has_quote=false,
    has_geometry=true,
    approximate=false,
  )
  assert_eq(free, @core.Free)
  assert_false(free.beside_passage())
  assert_false(free.has_geometry())
  assert_false(free.should_follow(awaiting_exact=true))

  let pointer = @core.PassageTie::classify(
    has_quote=true,
    has_geometry=false,
    approximate=false,
  )
  assert_eq(pointer, @core.Pointer)
  assert_false(pointer.beside_passage())
  assert_false(pointer.has_geometry())
  assert_false(pointer.should_follow(awaiting_exact=false))
  assert_true(pointer.should_follow(awaiting_exact=true))

  let approx = @core.PassageTie::classify(
    has_quote=true,
    has_geometry=true,
    approximate=true,
  )
  assert_eq(approx, @core.Approximate)
  assert_false(approx.beside_passage())
  assert_true(approx.has_geometry())
  assert_true(approx.should_follow(awaiting_exact=false))
  assert_true(approx.should_follow(awaiting_exact=true))

  let exact = @core.PassageTie::classify(
    has_quote=true,
    has_geometry=true,
    approximate=false,
  )
  assert_eq(exact, @core.Exact)
  assert_true(exact.beside_passage())
  assert_true(exact.has_geometry())
  assert_true(exact.should_follow(awaiting_exact=false))
}
