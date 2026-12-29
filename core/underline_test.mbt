///|
/// Tests for the voice tab's pure geometry and text in `underline.mbt`.

///|
test "underline_for: voice states beside a passage" {
  let d = @core.Draft::new(target=Passage("q"))
  let meter : @core.Meter = { levels: [0.5, 0.9], ticks: 61, }
  let under = (mode : @core.Mode, voice : @core.Voice) => {
    @core.underline_for(mode, voice, meter)
  }
  assert_eq(
    under(
      Recording(closed=[], d, dest=IntoStack, latched=false, down_ms=0L),
      Ready,
    ),
    Some(Wave([0.5, 0.9], seconds=2)),
  )
  assert_eq(
    under(Transcribing(closed=[], d, dest=IntoStack), Ready),
    Some(Flat),
  )
  assert_eq(
    under(VoiceSetup(d, save=true), Downloading(64)),
    Some(Progress(Some(64))),
  )
  assert_eq(
    under(VoiceSetup(d, save=true), Downloading(140)),
    Some(Progress(Some(100))),
  )
  assert_eq(under(VoiceSetup(d, save=true), Preparing), Some(Progress(None)))
  // A model that cannot load keeps the card with Retry / Settings.
  assert_eq(under(VoiceSetup(d, save=true), Unavailable("Microphone")), None)
  assert_eq(under(Drafting(d, queue_open=false, view=Capture), Ready), None)
  assert_eq(under(Notice("x", notice_id=1), Ready), None)
}

///|
test "underline: card, label and fill" {
  assert_true(@core.Wave([], seconds=0).hides_card())
  assert_true(@core.Flat.hides_card())
  assert_true(@core.Ended("nothing heard").hides_card())
  assert_true(!@core.Progress(Some(3)).hides_card())
  assert_eq(@core.Wave([], seconds=4).label(), "0:04")
  assert_eq(@core.Wave([], seconds=75).label(), "1:15")
  assert_eq(@core.Flat.label(), "transcribing")
  assert_eq(@core.Progress(Some(64)).label(), "voice model · 64%")
  assert_eq(@core.Progress(None).label(), "voice model")
  assert_eq(@core.underline_ended("Nothing recorded").label(), "nothing heard")
  assert_eq(
    @core.underline_ended("Microphone didn't start").label(),
    "microphone didn't start",
  )
  assert_eq(@core.Progress(Some(64)).fill(), 0.64)
  assert_eq(@core.Progress(None).fill(), 0.0)
  assert_eq(@core.Flat.fill(), 1.0)
  assert_eq(@core.elapsed_label(0), "0:00")
  assert_eq(@core.elapsed_label(600), "10:00")
  assert_eq(@core.nothing_heard_ms(), 1160.0)
}

///|
test "voice tab: parts per state set its width" {
  let bars = @core.voice_tab_bars_w()
  assert_eq(bars, 12.0 * 2.5 + 11.0 * 2.0)
  // Recording: pad, sphere, gap, bars, gap, timer, pad.
  assert_eq(
    @core.voice_tab_width(Wave([], seconds=4), label_w=28.0),
    (22.0 + 9.0 + 8.0 + bars + 8.0 + 28.0).round(),
  )
  // Transcribing: no dot.
  assert_eq(
    @core.voice_tab_width(Flat, label_w=70.0),
    (22.0 + bars + 8.0 + 70.0).round(),
  )
  // Nothing heard: the label alone.
  assert_eq(@core.voice_tab_width(Ended("nothing heard"), label_w=80.0), 102.0)
  // The download tab keeps room for a visible fill.
  assert_eq(
    @core.voice_tab_width(Progress(Some(3)), label_w=60.0),
    @core.voice_tab_progress_min_w,
  )
}

///|
test "voice tab: hangs under the line's start, download sits past its end" {
  let screen : @core.PanelFrame = { x: 0.0, y: 0.0, w: 1440.0, h: 900.0, }
  let line : @core.PanelFrame = { x: 100.0, y: 500.0, w: 300.0, h: 18.0, }
  let rec = @core.voice_tab_frame(
    Wave([], seconds=0),
    Under(line),
    label_w=28.0,
    screen~,
  )
  assert_eq(rec.x, 100.0)
  assert_eq(rec.y + rec.h, 500.0 - @core.voice_tab_drop)
  assert_eq(rec.h, @core.voice_tab_h)
  let dl = @core.voice_tab_frame(
    Progress(Some(40)),
    Under(line),
    label_w=90.0,
    screen~,
  )
  assert_eq(dl.x, 400.0 + @core.voice_tab_beside_gap)
  assert_eq(dl.y, 497.0)
}

///|
test "voice tab: stays on screen" {
  let screen : @core.PanelFrame = { x: 0.0, y: 0.0, w: 1440.0, h: 900.0, }
  // A line running to the screen's right edge: the download tab moves just
  // above the line's end.
  let wide : @core.PanelFrame = { x: 900.0, y: 500.0, w: 520.0, h: 18.0, }
  let dl = @core.voice_tab_frame(
    Progress(Some(40)),
    Under(wide),
    label_w=90.0,
    screen~,
  )
  assert_eq(dl.x + dl.w, 1420.0)
  assert_eq(dl.y, 518.0 + @core.voice_tab_drop)
  // A passage starting near the right edge keeps the whole tab on screen.
  let late : @core.PanelFrame = { x: 1400.0, y: 500.0, w: 30.0, h: 18.0, }
  let rec = @core.voice_tab_frame(
    Ended("nothing heard"),
    Under(late),
    label_w=80.0,
    screen~,
  )
  assert_eq(rec.x + rec.w, 1440.0 - @core.voice_tab_screen_margin)
  // Under the last line of the screen there is no room: it goes above.
  let last : @core.PanelFrame = { x: 100.0, y: 10.0, w: 300.0, h: 18.0, }
  let rec = @core.voice_tab_frame(
    Wave([], seconds=0),
    Under(last),
    label_w=28.0,
    screen~,
  )
  assert_eq(rec.y, 28.0 + @core.voice_tab_drop)
}

///|
test "voice tab: a take with no passage floats centred at the bottom of the screen" {
  let screen : @core.PanelFrame = { x: 1440.0, y: 0.0, w: 1200.0, h: 800.0, }
  let f = @core.voice_tab_frame(
    Wave([], seconds=0),
    Floor,
    label_w=28.0,
    screen~,
  )
  assert_true((f.x + f.w * 0.5 - 2040.0).abs() <= 0.5)
  assert_eq(f.y, @core.voice_tab_floor_gap)
  let draft = @core.Draft::new(body="")
  assert_true(
    @core.floats_voice_tab(
      Recording(
        closed=[],
        draft,
        dest=IntoApp(editable=true),
        latched=false,
        down_ms=0L,
      ),
    ),
  )
  assert_true(
    @core.floats_voice_tab(
      Transcribing(closed=[], draft, dest=IntoApp(editable=false)),
    ),
  )
  // Speak with nothing selected floats too; a take on a passage does not.
  assert_true(
    @core.floats_voice_tab(
      Recording(closed=[], draft, dest=IntoStack, latched=false, down_ms=0L),
    ),
  )
  assert_true(
    @core.floats_voice_tab(Transcribing(closed=[], draft, dest=IntoNote)),
  )
  let quoted = @core.Draft::new(target=Passage("q"), body="")
  assert_false(
    @core.floats_voice_tab(
      Recording(closed=[], quoted, dest=IntoStack, latched=false, down_ms=0L),
    ),
  )
  assert_false(
    @core.floats_voice_tab(Transcribing(closed=[], quoted, dest=IntoStack)),
  )
  assert_false(
    @core.floats_voice_tab(Drafting(draft, queue_open=false, view=Capture)),
  )
}

///|
test "voice tab: a floating take transcribes in the recording tab, unchanged in size" {
  let draft = @core.Draft::new(body="")
  let meter = @core.Meter::empty().push(0.5).push(0.25)
  let busy = @core.underline_for(
    Transcribing(closed=[], draft, dest=IntoApp(editable=true)),
    Ready,
    meter,
  )
  assert_eq(busy, Some(Busy(meter.levels, seconds=meter.elapsed_seconds())))
  assert_eq(
    @core.underline_for(
      Transcribing(closed=[], draft, dest=IntoStack),
      Ready,
      meter,
    ),
    Some(Busy(meter.levels, seconds=meter.elapsed_seconds())),
  )
  // A take on a passage clears its glass instead.
  assert_eq(
    @core.underline_for(
      Transcribing(
        closed=[],
        @core.Draft::new(target=Passage("q"), body=""),
        dest=IntoStack,
      ),
      Ready,
      meter,
    ),
    Some(Flat),
  )
  let wave = @core.underline_for(
    Recording(
      closed=[],
      draft,
      dest=IntoApp(editable=true),
      latched=false,
      down_ms=0L,
    ),
    Ready,
    meter,
  )
  assert_eq(busy.map(u => u.label()), wave.map(u => u.label()))
  assert_eq(
    @core.voice_tab_width(busy.unwrap(), label_w=28.0),
    @core.voice_tab_width(wave.unwrap(), label_w=28.0),
  )
  assert_true(busy.unwrap().shows_spinner() && !busy.unwrap().shows_dot())
}

///|
test "voice dot: lit while talking, held through short gaps, dim in silence" {
  let quiet = 0.1
  let talk = 0.6
  let dim = @core.voice_dot_dim
  assert_eq(@core.voice_dot_opacity([]), dim)
  assert_eq(@core.voice_dot_opacity([quiet, quiet, quiet]), dim)
  assert_eq(@core.voice_dot_opacity([quiet, quiet, talk]), 1.0)
  // A word a few levels back still holds the dot on...
  assert_eq(@core.voice_dot_opacity([talk, quiet, quiet, quiet]), 1.0)
  // ...until it falls out of the hold window.
  assert_eq(@core.voice_dot_opacity([talk, quiet, quiet, quiet, quiet]), dim)
}

///|
test "voice tab bars: newest levels at the right, gated, at rest when quiet" {
  let n = @core.voice_tab_bars
  let rest = @core.voice_tab_bar_min_h
  let full = @core.voice_tab_bar_max_h
  // Silence and missing history rest at the minimum height.
  let quiet = @core.voice_tab_bar_heights([])
  assert_eq(quiet.length(), n)
  for h in quiet {
    assert_eq(h, rest)
  }
  // One loud level, the newest: only the last bar stands up.
  let loud = @core.voice_tab_bar_heights([1.0])
  assert_eq(loud[n - 1], full)
  assert_eq(loud[n - 2], rest)
  // Only the newest bars' worth of levels count; quiet ones are gated.
  let levels : Array[Double] = Array::make(60, 1.0)
  levels[59] = 0.1
  let hs = @core.voice_tab_bar_heights(levels)
  assert_eq(hs[0], full)
  assert_eq(hs[n - 1], rest)
}

///|
test "voice tab shimmer: a bright crest travels left to right" {
  // At the start the crest is before the first bar: everything dim.
  assert_eq(@core.voice_tab_shimmer_alpha(5, 0.0), 0.35)
  // Midway it lights the middle bars and leaves the ends dim.
  let mid = 0.5
  let lit = @core.voice_tab_shimmer_alpha(5, mid)
  assert_true(lit > 0.8)
  assert_eq(@core.voice_tab_shimmer_alpha(0, mid), 0.35)
  assert_eq(@core.voice_tab_shimmer_alpha(11, mid), 0.35)
  // The phase wraps.
  assert_eq(
    @core.voice_tab_shimmer_alpha(5, 1.5),
    @core.voice_tab_shimmer_alpha(5, 0.5),
  )
}
