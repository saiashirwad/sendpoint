///|
/// SelectionWatch tests: a reselect counts once two reads in a row agree.

///|
test "an unchanged, empty or missing read never emits and clears pending" {
  let watch = @core.SelectionWatch::new()
  let (watch, ev) = @core.SelectionWatch::read(
    watch,
    current="first",
    read=Some("second"),
    frame=100,
  )
  assert_eq(ev, None)
  let (_, ev) = watch.read(current="first", read=Some(" first "), frame=110)
  assert_eq(ev, None)
  let (watch, _) = watch.read(current="first", read=None, frame=120)
  let (_, ev) = watch.read(current="first", read=Some(""), frame=130)
  assert_eq(ev, None)
}

///|
test "two agreeing reads emit at the first read's frame, once" {
  let watch = @core.SelectionWatch::new()
  let (watch, ev) = watch.read(current="first", read=Some("second"), frame=100)
  assert_eq(ev, None)
  let (watch, ev) = watch.read(current="first", read=Some("second"), frame=150)
  assert_eq(ev, Some(@core.Reselect(selection="second", frame=100)))
  let (_, ev) = watch.read(current="second", read=Some("second"), frame=200)
  assert_eq(ev, None)
}

///|
test "a drag is dated to its first read and counts once it settles" {
  let watch = @core.SelectionWatch::new()
  let (watch, _) = watch.read(current="first", read=Some("se"), frame=100)
  let (watch, ev) = watch.read(current="first", read=Some("sec"), frame=150)
  assert_eq(ev, None)
  let (_, ev) = watch.read(current="first", read=Some("sec"), frame=200)
  assert_eq(ev, Some(@core.Reselect(selection="sec", frame=100)))
}

///|
test "a cleared selection restarts the pending change" {
  let watch = @core.SelectionWatch::new()
  let (watch, _) = watch.read(current="first", read=Some("second"), frame=100)
  let (watch, ev) = watch.read(current="first", read=None, frame=150)
  assert_eq(ev, None)
  let (watch, ev) = watch.read(current="first", read=Some("second"), frame=200)
  assert_eq(ev, None)
  let (_, ev) = watch.read(current="first", read=Some("second"), frame=250)
  assert_eq(ev, Some(@core.Reselect(selection="second", frame=200)))
}
