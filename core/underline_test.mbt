///|
/// Tests for the voice underline's pure geometry and text in `underline.mbt`.

///|
test "underline_for: voice states beside a passage" {
  let d = @core.Draft::new(quote="q")
  let meter : @core.Meter = { levels: [0.5, 0.9], ticks: 61, }
  let under = (mode : @core.Mode, voice : @core.Voice) => {
    @core.underline_for(mode, voice, meter)
  }
  assert_eq(
    under(Recording(d, save=true, latched=false, down_ms=0L), Ready),
    Some(Wave([0.5, 0.9], seconds=2)),
  )
  assert_eq(under(Transcribing(d, save=true), Ready), Some(Flat))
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
  assert_true(@core.NothingHeard.hides_card())
  assert_true(!@core.Progress(Some(3)).hides_card())
  assert_eq(@core.Wave([], seconds=4).label(), "0:04")
  assert_eq(@core.Wave([], seconds=75).label(), "1:15")
  assert_eq(@core.Flat.label(), "")
  assert_eq(@core.Progress(Some(64)).label(), "voice model · 64%")
  assert_eq(@core.Progress(None).label(), "voice model")
  assert_eq(@core.NothingHeard.label(), "nothing heard")
  assert_eq(@core.Progress(Some(64)).fill(), 0.64)
  assert_eq(@core.Progress(None).fill(), 0.0)
  assert_eq(@core.Flat.fill(), 1.0)
  assert_eq(@core.elapsed_label(0), "0:00")
  assert_eq(@core.elapsed_label(600), "10:00")
  assert_eq(@core.underline_width(40.0), 120.0)
  assert_eq(@core.underline_width(300.0), 300.0)
  assert_eq(@core.nothing_heard_ms(), 1160.0)
}

///|
test "wave_path: 44 points across the line, newest at the right" {
  let n = @core.meter_bars
  // Silence (and missing history) draws a flat line.
  let flat = @core.wave_path([], width=430.0)
  assert_eq(flat.length(), n)
  assert_eq(flat[0], MoveTo(0.0, 0.0))
  assert_eq(flat[n - 1], LineTo(430.0, 0.0))
  for s in flat {
    match s {
      MoveTo(_, y) | LineTo(_, y) => assert_eq(y, 0.0)
      QuadTo(_, cy, _, y) => {
        assert_eq(cy, 0.0)
        assert_eq(y, 0.0)
      }
    }
  }
  // One loud level, the newest: the last point swings a full amplitude
  // (odd index: above), everything before it stays flat.
  let loud = @core.wave_path([1.0], width=430.0)
  assert_eq(loud[n - 1], LineTo(430.0, 7.0))
  assert_eq(loud[n - 3], QuadTo(410.0, 0.0, 415.0, 0.0))
  assert_eq(loud[n - 2], QuadTo(420.0, 0.0, 425.0, 3.5))
  // Only the newest `meter_bars` levels count; gated quiet levels are flat.
  let levels : Array[Double] = Array::make(60, 1.0)
  levels[16] = 0.1
  let full = @core.wave_path(levels, width=430.0, amp=5.0)
  assert_eq(full[0], MoveTo(0.0, 0.0))
  assert_eq(full[1], QuadTo(10.0, 5.0, 15.0, 0.0))
  assert_eq(full[n - 1], LineTo(430.0, 5.0))
}
