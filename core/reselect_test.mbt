///|
/// SelectionWatch tests: a reselect counts once two reads in a row agree.

///|
test "an unchanged, missing or unbelieved empty read never emits and clears pending" {
  let watch = @core.SelectionWatch::new()
  let (watch, ev) = watch.read(current="first", read=Some("second"), frame=100)
  assert_eq(ev, None)
  for read in [Some(" first "), None, Some("")] {
    let (after, ev) = watch.read(current="first", read~, frame=110)
    assert_eq(ev, None)
    assert_eq(after.pending, None)
  }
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

///|
/// The events of feeding `reads` to a part about "first", 10 frames apart.
fn watched(reads : Array[String?]) -> Array[@core.Event] {
  let mut watch = @core.SelectionWatch::new()
  let events = []
  for i, read in reads {
    let (next, ev) = watch.read(current="first", read~, frame=(i + 1) * 10)
    watch = next
    if ev is Some(event) {
      events.push(event)
    }
  }
  events
}

///|
test "deselecting counts once three reads agree, dated to the first" {
  let first : String? = Some("first")
  let none : String? = Some("")
  assert_eq(watched([first, none, none]), [])
  assert_eq(watched([first, none, none, none]), [
    @core.Reselect(selection="", frame=20),
  ])
  // An app that never reported the passage says nothing by reporting none.
  assert_eq(watched([none, none, none, none]), [])
  assert_eq(watched([first, none, none, None, none]), [])
  // The click that begins the next selection is not a deselect, nor its start.
  assert_eq(watched([first, none, Some("second"), Some("second")]), [
    @core.Reselect(selection="second", frame=30),
  ])
}
