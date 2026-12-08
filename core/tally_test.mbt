///|
/// Tests for the edge tally's pure tick sizing, tab geometry and world mapping.

///|
test "tick_width scales with note body length and clamps to 6..15" {
  let w_empty = @core.tick_width(@core.Note::new(body=""))
  let w_short = @core.tick_width(@core.Note::new(body="Fix typo"))
  let w_mid = @core.tick_width(
    @core.Note::new(body="Cap retries at 2 and add jitter."),
  )
  let w_long = @core.tick_width(
    @core.Note::new(
      body="Keep Redis for rate limits; workers don't share memory across processes.",
    ),
  )
  assert_eq(w_empty, 6.0)
  assert_eq(w_short, 7.0)
  assert_eq(w_mid, 11.0)
  assert_eq(w_long, 15.0)
  assert_true(w_empty <= w_short && w_short < w_mid && w_mid < w_long)
  // Quote length does not affect tick width: only the note body does.
  assert_eq(
    @core.tick_width(
      @core.Note::new(
        quote="a very long quoted passage from the document",
        body="",
      ),
    ),
    6.0,
  )
  let widths = @core.tick_widths([
    @core.Note::new(body=""),
    @core.Note::new(body="Cap retries at 2 and add jitter."),
    @core.Note::new(
      body="Keep Redis for rate limits; workers don't share memory across processes.",
    ),
  ])
  assert_eq(widths, [6.0, 11.0, 15.0])
}

///|
test "tally_size and tally_frame sit flush right and vertically centred" {
  assert_eq(@core.tally_size(0), (0.0, 0.0))
  assert_eq(@core.tally_size(-1), (0.0, 0.0))
  // 1 tick: 7 + 2.5 + 7 = 16.5; width = 6 + 15 + 5 = 26
  assert_eq(@core.tally_size(1), (26.0, 16.5))
  // 3 ticks: 14 + 3*2.5 + 2*4 = 29.5
  assert_eq(@core.tally_size(3), (26.0, 29.5))

  let screen : @core.PanelFrame = { x: 0.0, y: 0.0, w: 1440.0, h: 900.0, }
  let f = @core.tally_frame(screen, 3)
  assert_eq(f, { x: 1414.0, y: 435.25, w: 26.0, h: 29.5, })
  assert_eq(f.x + f.w, screen.x + screen.w)
  assert_eq(f.y + f.h * 0.5, screen.y + screen.h * 0.5)

  // Secondary display with negative origin and menu/dock insets.
  let left : @core.PanelFrame = { x: -1920.0, y: 70.0, w: 1920.0, h: 980.0, }
  let fl = @core.tally_frame(left, 2)
  assert_eq(fl, { x: -26.0, y: 548.5, w: 26.0, h: 23.0, })
  assert_eq(fl.x + fl.w, left.x + left.w)
  assert_eq(fl.y + fl.h * 0.5, left.y + left.h * 0.5)
}

///|
test "tally_tick_frame lays ticks top to bottom, right-aligned, 4 pt apart" {
  let (_, tab_h) = @core.tally_size(3)
  let t0 = @core.tally_tick_frame(0, 7.0, tab_h~)
  let t1 = @core.tally_tick_frame(1, 15.0, tab_h~)
  let t2 = @core.tally_tick_frame(2, 11.0, tab_h~)
  // Top tick sits 7 pt below the tab's top edge; bottom tick 7 pt above bottom.
  assert_eq(tab_h - (t0.y + t0.h), 7.0)
  assert_eq(t2.y, 7.0)
  // Consecutive ticks are 4 pt apart, top to bottom (y decreases).
  assert_eq(t0.y - (t1.y + t1.h), 4.0)
  assert_eq(t1.y - (t2.y + t2.h), 4.0)
  // Every tick's right edge sits 5 pt left of the tab's right edge.
  assert_eq(t0.x + t0.w, @core.tally_tab_w - 5.0)
  assert_eq(t1.x + t1.w, @core.tally_tab_w - 5.0)
  assert_eq(t2.x + t2.w, @core.tally_tab_w - 5.0)
  // The widest tick (15 pt) starts 6 pt from the tab's left edge.
  assert_eq(t1.x, 6.0)
}

///|
test "tally_for maps empty, kept notes across modes, paste undo, and expiry" {
  let empty = @core.World::default()
  assert_eq(@core.tally_for(empty), None)

  let notes = [
    @core.Note::new(body="Fix typo"),
    @core.Note::new(body="Cap retries at 2 and add jitter."),
  ]
  let with_notes = empty.with_active_stack(fn(s) { s.with_notes(notes) })
  let expected_w = @core.tick_widths(notes)

  // Shown in every mode when the active stack has notes.
  assert_eq(@core.tally_for(with_notes), Some(@core.Ticks(expected_w)))
  let drafting : @core.World = {
    ..with_notes,
    mode: Drafting(
      @core.Draft::new(quote="q", body="b"),
      queue_open=false,
      view=Capture,
    ),
  }
  assert_eq(@core.tally_for(drafting), Some(@core.Ticks(expected_w)))
  let recording : @core.World = {
    ..with_notes,
    mode: Recording(
      @core.Draft::new(quote="q"),
      save=true,
      latched=true,
      down_ms=0L,
    ),
  }
  assert_eq(@core.tally_for(recording), Some(@core.Ticks(expected_w)))

  // Paste empties the stack and enters PasteToast -> Undo with archived ticks.
  let (pasted, _) = @core.step(with_notes, @core.Paste(target_editable=true))
  assert_eq(@core.tally_for(pasted), Some(@core.Undo(expected_w)))
  assert_true(@core.tally_for(pasted).unwrap().is_undo())
  assert_eq(@core.tally_for(pasted).unwrap().widths(), expected_w)

  // UndoPaste restores the solid ticks.
  let (undone, _) = @core.step(pasted, @core.UndoPaste)
  assert_eq(@core.tally_for(undone), Some(@core.Ticks(expected_w)))

  // ToastElapsed with empty stack hides the tally.
  let toast_id = match pasted.mode {
    PasteToast(_, toast_id~) => toast_id
    _ => -1
  }
  let (expired, _) = @core.step(pasted, @core.ToastElapsed(toast_id))
  assert_eq(@core.tally_for(expired), None)
}

///|
test "tally_should_pop only fires when the same stack grows by one solid tick" {
  let one = Some(@core.Ticks([8.0]))
  let two = Some(@core.Ticks([8.0, 12.0]))
  let three = Some(@core.Ticks([8.0, 12.0, 15.0]))
  let undo1 = Some(@core.Undo([8.0]))
  // 0 -> 1 and 1 -> 2 on the same stack pop.
  assert_true(@core.tally_should_pop(prev=None, next=one, same_stack=true))
  assert_true(@core.tally_should_pop(prev=one, next=two, same_stack=true))
  // Jumping by 2, shrinking, staying equal, or switching stacks never pop.
  assert_false(@core.tally_should_pop(prev=one, next=three, same_stack=true))
  assert_false(@core.tally_should_pop(prev=two, next=one, same_stack=true))
  assert_false(@core.tally_should_pop(prev=two, next=two, same_stack=true))
  assert_false(@core.tally_should_pop(prev=one, next=two, same_stack=false))
  // Entering or restoring from undo never pops.
  assert_false(@core.tally_should_pop(prev=one, next=undo1, same_stack=true))
  assert_false(@core.tally_should_pop(prev=undo1, next=one, same_stack=true))
  assert_false(@core.tally_should_pop(prev=one, next=None, same_stack=true))
}

///|
test "slip_body_lines and slip_height account for wrapping, quotes, and frames" {
  assert_eq(@core.slip_body_lines(""), 1)
  assert_eq(@core.slip_body_lines("Fix typo"), 1)
  assert_eq(@core.slip_body_lines("Line one\nLine two"), 2)
  assert_true(
    @core.slip_body_lines(
      "Keep Redis for rate limits; workers don't share memory across processes.",
    ) >=
    3,
  )

  let plain = @core.Note::new(body="Fix typo")
  let quoted = @core.Note::new(quote="const x = 1", body="Fix typo")
  let framed = @core.Note::new(body="Fix typo", frames=[
    @core.Frame::new(path="/tmp/a.png", elapsed="0:00"),
    @core.Frame::new(path="/tmp/b.png", elapsed="0:02"),
    @core.Frame::new(path="/tmp/c.png", elapsed="0:04"),
  ])
  // Plain 1-line slip: 7 top + 17 body + 8 bottom = 32
  assert_eq(@core.slip_height(plain), 32.0)
  // Quote adds 14 + 2 = 16 pt
  assert_eq(@core.slip_height(quoted), 48.0)
  // Frames row adds thumbnail + captions + count height
  assert_true(@core.slip_height(framed) > @core.slip_height(plain) + 70.0)

  // Every thumbnail row layout fits inside the 226 pt inner content width.
  for total in 1..<=6 {
    let (shown, tile_w, _tile_h, gap) = @core.slip_frame_tile_spec(total)
    let pill_w = if total > shown { 34.0 + gap } else { 0.0 }
    let row_w = shown.to_double() * tile_w +
      (shown - 1).max(0).to_double() * gap +
      pill_w
    assert_true(row_w <= @core.slip_text_width)
  }
}

///|
test "slips_layout sits 7 pt left of tab, vertically centred, and scrolls past screen-40" {
  let screen : @core.PanelFrame = { x: 0.0, y: 0.0, w: 1440.0, h: 900.0, }
  let empty = @core.slips_layout([], screen, @core.tally_frame(screen, 0))
  assert_eq(empty.frame, { x: 0.0, y: 0.0, w: 0.0, h: 0.0, })
  assert_false(empty.scrolls)

  let notes = [
    @core.Note::new(quote="let x = 1", body="Fix typo"),
    @core.Note::new(body="Cap retries at 2 and add jitter."),
    @core.Note::new(body="Look here", frames=[
      @core.Frame::new(path="/tmp/a.png"),
    ]),
  ]
  let tab = @core.tally_frame(screen, notes.length())
  let layout = @core.slips_layout(notes, screen, tab)
  assert_false(layout.scrolls)
  assert_eq(layout.frame.w, 262.0)
  // 7 pt gap between slips right edge and tab left edge
  assert_eq(tab.x - (layout.frame.x + layout.frame.w), 7.0)
  // Vertically centred on the tab
  let slips_mid = layout.frame.y + layout.frame.h * 0.5
  let tab_mid = tab.y + tab.h * 0.5
  assert_true((slips_mid - tab_mid).abs() < 0.001)
  // 5 pt between slips + footer height below last slip
  let expected_content = layout.slip_heights[0] +
    layout.slip_heights[1] +
    layout.slip_heights[2] +
    10.0
  assert_eq(layout.content_h, expected_content)
  assert_eq(layout.scroll_h, expected_content)
  assert_eq(
    layout.frame.h,
    expected_content + @core.slip_clear_gap + @core.slip_clear_h,
  )

  // Bridge covers the 7 pt gap cleanly.
  let bridge = @core.slips_bridge_frame(layout.frame, tab)
  assert_eq(bridge.x, layout.frame.x + layout.frame.w)
  assert_eq(bridge.w, 7.0)

  // Many notes exceed screen.h - 40 and trigger scrolling.
  let many : Array[@core.Note] = []
  for i in 0..<25 {
    many.push(
      @core.Note::new(
        quote="quote line \{i}",
        body="Note body \{i} with enough text to take two lines in the slip.",
      ),
    )
  }
  let short_screen : @core.PanelFrame = {
    x: 0.0,
    y: 25.0,
    w: 1440.0,
    h: 400.0,
  }
  let short_tab = @core.tally_frame(short_screen, many.length())
  let scrolled = @core.slips_layout(many, short_screen, short_tab)
  assert_true(scrolled.scrolls)
  assert_eq(scrolled.frame.h, short_screen.h - 40.0)
  assert_eq(scrolled.frame.y, short_screen.y + 20.0)
  assert_true(scrolled.content_h > scrolled.scroll_h)
}

///|
test "SlipsHoverState handles open dwell, close grace, editing lock, queue_open, and undo" {
  let mut st = @core.SlipsHoverState::closed()
  let mut open = false

  // Leaving the tab before 150 ms cancels the dwell and does not open.
  let (s1, o1) = st.step(
    dt_ms=100.0,
    can_show=true,
    queue_open=false,
    over_tab=true,
    over_slips=false,
    editing=false,
  )
  assert_false(o1)
  assert_eq(s1.open_dwell_ms, 100.0)
  let (s2, o2) = s1.step(
    dt_ms=50.0,
    can_show=true,
    queue_open=false,
    over_tab=false,
    over_slips=false,
    editing=false,
  )
  assert_false(o2)
  assert_eq(s2.open_dwell_ms, 0.0)

  // Resting on the tab for 150 ms opens the slips.
  st = s2
  for _ in 0..<3 {
    let (ns, no) = st.step(
      dt_ms=50.0,
      can_show=true,
      queue_open=false,
      over_tab=true,
      over_slips=false,
      editing=false,
    )
    st = ns
    open = no
  }
  assert_true(open)
  assert_true(st.hover_open)

  // Moving pointer over slips keeps them open and resets close idle timer.
  let (s3, o3) = st.step(
    dt_ms=200.0,
    can_show=true,
    queue_open=false,
    over_tab=false,
    over_slips=false,
    editing=false,
  )
  assert_true(o3)
  assert_eq(s3.close_idle_ms, 200.0)
  let (s4, o4) = s3.step(
    dt_ms=50.0,
    can_show=true,
    queue_open=false,
    over_tab=false,
    over_slips=true,
    editing=false,
  )
  assert_true(o4)
  assert_eq(s4.close_idle_ms, 0.0)

  // While editing a slip, leaving both tab and slips never closes.
  let (s5, o5) = s4.step(
    dt_ms=1000.0,
    can_show=true,
    queue_open=false,
    over_tab=false,
    over_slips=false,
    editing=true,
  )
  assert_true(o5)
  assert_eq(s5.close_idle_ms, 0.0)

  // Ending edit with pointer away closes after 300 ms.
  let (s6, o6) = s5.step(
    dt_ms=250.0,
    can_show=true,
    queue_open=false,
    over_tab=false,
    over_slips=false,
    editing=false,
  )
  assert_true(o6)
  let (s7, o7) = s6.step(
    dt_ms=50.0,
    can_show=true,
    queue_open=false,
    over_tab=false,
    over_slips=false,
    editing=false,
  )
  assert_false(o7)
  assert_false(s7.hover_open)

  // queue_open opens immediately and closes immediately when pointer is away.
  let (q1, qo1) = s7.step(
    dt_ms=0.0,
    can_show=true,
    queue_open=true,
    over_tab=false,
    over_slips=false,
    editing=false,
  )
  assert_true(qo1)
  let (_, qo2) = q1.step(
    dt_ms=0.0,
    can_show=true,
    queue_open=false,
    over_tab=false,
    over_slips=false,
    editing=false,
  )
  assert_false(qo2)

  // Paste-undo / empty stack (can_show=false) forces closed even if queue_open/editing.
  let (u1, uo1) = q1.step(
    dt_ms=0.0,
    can_show=false,
    queue_open=true,
    over_tab=true,
    over_slips=true,
    editing=true,
  )
  assert_false(uo1)
  assert_eq(u1, @core.SlipsHoverState::closed())
}
