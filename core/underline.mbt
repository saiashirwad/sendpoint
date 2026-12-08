///|
/// Voice beside a passage: the line drawn under the passage's last line
/// while a voice note records, transcribes, finds nothing, or waits for the
/// voice model. Pure geometry and text; the host draws it.

///|
/// What the underline shows.
#derive(Eq, Debug)
pub(all) enum Underline {
  /// Recording: the meter levels (oldest first) and the elapsed seconds.
  Wave(Array[Double], seconds~ : Int32)
  /// Transcribing: a flat dim line with a short bright dash travelling along.
  Flat
  /// Voice model download: a progress bar, `None` before a percentage is known.
  Progress(Int32?)
  /// The recording ended with nothing to keep: the line shakes and fades.
  NothingHeard
}

///|
/// Narrowest underline under a short last line.
pub let underline_min_w : Double = 120.0

///|
/// Largest swing of the waveform either side of its centre line.
pub let underline_amp : Double = 7.0

///|
/// The line's centre sits this far below the last line of text.
pub let underline_gap : Double = 3.0

///|
/// Gap between the line's right end and its label (timer or status).
pub let underline_label_gap : Double = 10.0

///|
/// Length of the bright dash that travels along the line while transcribing.
pub let underline_dash : Double = 38.0

///|
/// One pass of the transcribing dash, left to right.
pub let underline_dash_ms : Double = 900.0

///|
/// "Nothing heard": the shake, a still beat, then the fade.
pub let nothing_heard_hold_ms : Double = 500.0

///|
pub let nothing_heard_fade_ms : Double = 300.0

///|
/// Whole "nothing heard" beat, after which the passage is let go.
pub fn nothing_heard_ms() -> Double {
  shake_ms + nothing_heard_hold_ms + nothing_heard_fade_ms
}

///|
/// The underline a voice note in `mode` shows beside its passage, or `None`
/// when the mode is not a voice state the underline replaces. A voice model
/// that cannot load keeps the card, which carries Retry and Settings.
pub fn underline_for(mode : Mode, voice : Voice, meter : Meter) -> Underline? {
  match mode {
    Recording(_, ..) =>
      Some(Wave(meter.levels, seconds=meter.elapsed_seconds()))
    Transcribing(_, ..) => Some(Flat)
    VoiceSetup(_, ..) =>
      match voice {
        Downloading(pct) => Some(Progress(Some(pct.max(0).min(100))))
        Unavailable(_) => None
        _ => Some(Progress(None))
      }
    _ => None
  }
}

///|
/// The underline replaces the card (recording, transcribing, nothing heard);
/// the voice model's progress bar sits beside the note instead.
pub fn Underline::hides_card(self : Underline) -> Bool {
  !(self is Progress(_))
}

///|
/// `m:ss` for `seconds` of recording.
pub fn elapsed_label(seconds : Int32) -> String {
  let s = seconds.max(0)
  let rem = s % 60
  let pad = if rem < 10 { "0" } else { "" }
  "\{s / 60}:\{pad}\{rem}"
}

///|
/// Text past the line's right end.
pub fn Underline::label(self : Underline) -> String {
  match self {
    Wave(_, seconds~) => elapsed_label(seconds)
    Flat => ""
    Progress(Some(pct)) => "voice model · \{pct}%"
    Progress(None) => "voice model"
    NothingHeard => "nothing heard"
  }
}

///|
/// Length of the line under a last line `line_w` wide.
pub fn underline_width(line_w : Double) -> Double {
  line_w.max(underline_min_w)
}

///|
/// How much of the line the progress bar fills, 0 … 1.
pub fn Underline::fill(self : Underline) -> Double {
  match self {
    Progress(Some(pct)) => clamp01(pct.to_double() / 100.0)
    Progress(None) => 0.0
    _ => 1.0
  }
}

///|
/// One step of a path, in points; y is the offset from the centre line.
#derive(Eq, Debug)
pub(all) enum PathStep {
  MoveTo(Double, Double)
  QuadTo(Double, Double, Double, Double)
  LineTo(Double, Double)
}

///|
/// The waveform as one smooth path `width` long: the last `meter_bars`
/// levels (newest at the right, missing ones flat at the left), each noise
/// gated, alternately above and below the centre line by at most `amp`.
/// Consecutive points are joined by quadratic curves through their
/// midpoints.
pub fn wave_path(
  levels : Array[Double],
  width~ : Double,
  amp~ : Double = underline_amp,
) -> Array[PathStep] {
  let n = meter_bars
  let start = levels.length() - n
  let pts : Array[(Double, Double)] = []
  for k in 0..<n {
    let i = start + k
    let v = if i >= 0 { gate_level(levels[i]) } else { 0.0 }
    let side = if k % 2 == 1 { 1.0 } else { -1.0 }
    pts.push(
      (width * k.to_double() / (n - 1).to_double(), side * clamp01(v) * amp),
    )
  }
  let steps = [MoveTo(pts[0].0, pts[0].1)]
  for i in 1..<(n - 1) {
    let (x, y) = pts[i]
    let (nx, ny) = pts[i + 1]
    steps.push(QuadTo(x, y, (x + nx) * 0.5, (y + ny) * 0.5))
  }
  let (lx, ly) = pts[n - 1]
  steps.push(LineTo(lx, ly))
  steps
}
