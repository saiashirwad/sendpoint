///|
/// SelectionWatch tests: a reselect counts once two reads in a row agree.

///|
test "an unchanged, empty or missing read never emits and clears pending" {
  let watch = @core.SelectionWatch::new(seen="first")
  let (watch, ev) = watch.read(read=Some("second"), frame=100)
  assert_eq(ev, None)
  let (_, ev) = watch.read(read=Some(" first "), frame=110)
  assert_eq(ev, None)
  let (watch, _) = watch.read(read=None, frame=120)
  let (_, ev) = watch.read(read=Some(""), frame=130)
  assert_eq(ev, None)
}

///|
test "two agreeing reads emit at the first read's frame, once" {
  let watch = @core.SelectionWatch::new(seen="first")
  let (watch, ev) = watch.read(read=Some("second"), frame=100)
  assert_eq(ev, None)
  let (watch, ev) = watch.read(read=Some("second"), frame=150)
  assert_eq(ev, Some(@core.Reselect(selection="second", frame=100)))
  let (_, ev) = watch.read(read=Some("second"), frame=200)
  assert_eq(ev, None)
}

///|
test "a drag is dated to its first read and counts once it settles" {
  let watch = @core.SelectionWatch::new(seen="first")
  let (watch, _) = watch.read(read=Some("se"), frame=100)
  let (watch, ev) = watch.read(read=Some("sec"), frame=150)
  assert_eq(ev, None)
  let (_, ev) = watch.read(read=Some("sec"), frame=200)
  assert_eq(ev, Some(@core.Reselect(selection="sec", frame=100)))
}

///|
test "a cleared selection restarts the pending change" {
  let watch = @core.SelectionWatch::new(seen="first")
  let (watch, _) = watch.read(read=Some("second"), frame=100)
  let (watch, ev) = watch.read(read=None, frame=150)
  assert_eq(ev, None)
  let (watch, ev) = watch.read(read=Some("second"), frame=200)
  assert_eq(ev, None)
  let (_, ev) = watch.read(read=Some("second"), frame=250)
  assert_eq(ev, Some(@core.Reselect(selection="second", frame=200)))
}

///|
test "a watch with no known selection takes its first read as the baseline" {
  let watch = @core.SelectionWatch::new()
  let (watch, ev) = watch.read(read=None, frame=50)
  assert_eq(ev, None)
  let (watch, ev) = watch.read(read=Some("there"), frame=100)
  assert_eq(ev, None)
  let (watch, ev) = watch.read(read=Some("there"), frame=150)
  assert_eq(ev, None)
  let (watch, _) = watch.read(read=Some("next"), frame=200)
  let (_, ev) = watch.read(read=Some("next"), frame=250)
  assert_eq(ev, Some(@core.Reselect(selection="next", frame=200)))
}

///|
test "clearing a selection and making it again is not a change" {
  let watch = @core.SelectionWatch::new(seen="first")
  let (watch, _) = watch.read(read=Some(""), frame=100)
  let (watch, _) = watch.read(read=Some("first"), frame=150)
  let (_, ev) = watch.read(read=Some("first"), frame=200)
  assert_eq(ev, None)
}
