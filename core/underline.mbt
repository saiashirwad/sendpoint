///|
/// Voice beside a passage: the glass voice tab hanging under the passage's
/// last line while a voice note records, transcribes, or finds nothing, and
/// beside it while the voice model downloads. Pure geometry and text; the
/// host draws it.

///|
/// What the voice tab shows.
#derive(Eq, Debug)
pub(all) enum Underline {
  /// Recording: the meter levels (oldest first) and the elapsed seconds.
  Wave(Array[Double], seconds~ : Int32)
  /// Transcribing: still bars with a shimmer travelling across them.
  Flat
  /// A take with no passage transcribing: the recording tab held still, so
  /// nothing moves or resizes. The bars stop at their last levels under the shimmer,
  /// a spinner takes the dot's place and the timer stops.
  Busy(Array[Double], seconds~ : Int32)
  /// Voice model download: the tab fills, `None` before a percentage is known.
  Progress(Int32?)
  /// The recording ended with nothing to keep, or failed: the tab shakes and
  /// fades with this label.
  Ended(String)
}

///|
/// Where the voice tab sits.
#derive(Eq, Debug)
pub(all) enum TabAnchor {
  /// Under the passage whose last line is this frame (AppKit screen points,
  /// y up).
  Under(PanelFrame)
  /// Centred at the bottom of the screen: a take with no passage (dictation,
  /// or Speak with nothing selected).
  Floor
}

///|
/// A take with no passage (dictation, or Speak with nothing selected) floats
/// its tab at the bottom of the screen; every other voice tab hangs under its
/// passage.
pub fn floats_voice_tab(mode : Mode) -> Bool {
  match mode {
    Recording(d, ..) | Transcribing(d, ..) => d.target is (Free | Seeking)
    _ => false
  }
}

///|
/// Gap between the bottom of the screen and a floating tab, the same as a
/// bottom-centre card's.
pub let voice_tab_floor_gap : Double = 44.0

///|
/// Height of the voice tab.
pub let voice_tab_h : Double = 24.0

///|
/// Gap from the passage's last line down to the tab's top edge.
pub let voice_tab_drop : Double = 4.0

///|
/// Inset of the tab's content from its left and right ends.
pub let voice_tab_pad_x : Double = 11.0

///|
/// Gap between the tab's parts (dot, bars, label).
pub let voice_tab_gap : Double = 8.0

///|
/// The live-recording dot: the crimson sphere.
pub let voice_tab_dot : Double = 9.0

///|
/// The sphere glows only while you talk: it stays lit while any of this many
/// newest meter levels (about a quarter second) clears the speech floor, so
/// it holds through the short gaps between words.
pub let voice_dot_hold : Int32 = 4

///|
/// Opacity of the sphere between words: dimmed, not gone, so the tab still
/// reads as recording.
pub let voice_dot_dim : Double = 0.3

///|
/// The sphere's opacity for the newest `levels` (oldest first): full while
/// you talk, dimmed otherwise.
pub fn voice_dot_opacity(levels : Array[Double]) -> Double {
  let n = levels.length()
  for i in (n - voice_dot_hold).max(0)..<n {
    if gate_level(levels[i]) > 0.0 {
      return 1.0
    }
  }
  voice_dot_dim
}

///|
/// Level bars in the tab: the newest levels, oldest at the left.
pub let voice_tab_bars : Int32 = 12

///|
pub let voice_tab_bar_w : Double = 2.5

///|
pub let voice_tab_bar_gap : Double = 2.0

///|
/// Tallest bar (a full-scale level) and the resting height of a quiet one.
pub let voice_tab_bar_max_h : Double = 14.0

///|
pub let voice_tab_bar_min_h : Double = 3.0

///|
/// The model-download tab: wide enough for its label and a visible fill.
pub let voice_tab_progress_min_w : Double = 168.0

///|
/// Gap between the passage's last line and the download tab beside it.
pub let voice_tab_beside_gap : Double = 10.0

///|
/// One pass of the shimmer across the bars while transcribing.
pub let voice_tab_shimmer_ms : Double = 900.0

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
    Transcribing(_, ..) if floats_voice_tab(mode) =>
      Some(Busy(meter.levels, seconds=meter.elapsed_seconds()))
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
/// The tab replaces the card (recording, transcribing, ended); the
/// voice model's download tab sits beside the note instead.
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
/// The tab's text.
pub fn Underline::label(self : Underline) -> String {
  match self {
    Wave(_, seconds~) | Busy(_, seconds~) => elapsed_label(seconds)
    Flat => "transcribing"
    Progress(Some(pct)) => "voice model · \{pct}%"
    Progress(None) => "voice model"
    Ended(label) => label
  }
}

///|
/// The tab a passage-tied take ends with when the note turns into `notice`:
/// `nothing heard` for an empty take, otherwise the notice itself, lowercased
/// to sit beside the passage like the other labels.
pub fn underline_ended(notice : String) -> Underline {
  if notice == nothing_recorded {
    return Ended("nothing heard")
  }
  let rest = notice.clamped_view(start=1)
  let first = notice.clamped_view(end=1).to_owned().to_lower()
  Ended("\{first}\{rest}")
}

///|
/// How much of the tab the download fills, 0 … 1.
pub fn Underline::fill(self : Underline) -> Double {
  match self {
    Progress(Some(pct)) => clamp01(pct.to_double() / 100.0)
    Progress(None) => 0.0
    _ => 1.0
  }
}

///|
/// Width of the row of level bars.
pub fn voice_tab_bars_w() -> Double {
  let n = voice_tab_bars.to_double()
  n * voice_tab_bar_w + (n - 1.0) * voice_tab_bar_gap
}

///|
/// The tab shows the live dot while recording.
pub fn Underline::shows_dot(self : Underline) -> Bool {
  self is Wave(_, ..)
}

///|
/// A floating tab shows a spinner in the dot's place while it transcribes.
pub fn Underline::shows_spinner(self : Underline) -> Bool {
  self is Busy(_, ..)
}

///|
/// The tab shows level bars while recording (live) and transcribing (still,
/// with a shimmer running across them).
pub fn Underline::shows_bars(self : Underline) -> Bool {
  self is (Wave(_, ..) | Flat | Busy(_, ..))
}

///|
/// Width of the tab for `state` whose label text is `label_w` wide.
pub fn voice_tab_width(state : Underline, label_w~ : Double) -> Double {
  let parts : Array[Double] = []
  if state.shows_dot() || state.shows_spinner() {
    parts.push(voice_tab_dot)
  }
  if state.shows_bars() {
    parts.push(voice_tab_bars_w())
  }
  if label_w > 0.0 {
    parts.push(label_w)
  }
  let mut w = 2.0 * voice_tab_pad_x
  for i, p in parts {
    w += p
    if i > 0 {
      w += voice_tab_gap
    }
  }
  if state is Progress(_) {
    w = w.max(voice_tab_progress_min_w)
  }
  w.round()
}

///|
/// Least gap kept between the tab and the edge of the screen.
pub let voice_tab_screen_margin : Double = 8.0

///|
/// Where the tab sits on `screen` (AppKit screen points, y up). Under a
/// passage's last `line`, it hangs just under the line's start, or, for the
/// model download (the note already hangs under the passage), just past the
/// line's end and centred on it; when that runs off the screen, the download
/// tab sits just above the line's end instead. On the floor it is centred
/// near the bottom of the screen. Either way it is kept inside the screen's
/// width.
pub fn voice_tab_frame(
  state : Underline,
  anchor : TabAnchor,
  label_w~ : Double,
  screen~ : PanelFrame,
) -> PanelFrame {
  let w = voice_tab_width(state, label_w~)
  let h = voice_tab_h
  let right = screen.x + screen.w - voice_tab_screen_margin
  guard anchor is Under(line) else {
    return {
      x: (screen.x + (screen.w - w) * 0.5).round(),
      y: screen.y + voice_tab_floor_gap,
      w,
      h,
    }
  }
  let (x, y) = if state is Progress(_) {
    let beside_x = line.x + line.w + voice_tab_beside_gap
    if beside_x + w <= right {
      (beside_x, (line.y + line.h * 0.5 - h * 0.5).round())
    } else {
      (line.x + line.w - w, line.y + line.h + voice_tab_drop)
    }
  } else {
    let below = line.y - voice_tab_drop - h
    // At the bottom of the screen it goes above the line instead.
    let y = if below < screen.y {
      line.y + line.h + voice_tab_drop
    } else {
      below
    }
    (line.x, y)
  }
  let x = x.min(right - w).max(screen.x + voice_tab_screen_margin)
  { x, y, w, h, }
}

///|
/// Heights of the tab's level bars: the newest `voice_tab_bars` levels
/// (missing ones at rest on the left), noise gated, from the resting height
/// up to the full height.
pub fn voice_tab_bar_heights(levels : Array[Double]) -> Array[Double] {
  let n = voice_tab_bars
  let start = levels.length() - n
  Array::makei(n, fn(k) {
    let i = start + k
    let v = if i >= 0 { gate_level(levels[i]) } else { 0.0 }
    lerp(voice_tab_bar_min_h, voice_tab_bar_max_h, v)
  })
}

///|
/// Opacity of bar `i` of the transcribing shimmer at `phase` (0 … 1, one
/// pass left to right): dim bars with a soft bright crest travelling along.
pub fn voice_tab_shimmer_alpha(i : Int32, phase : Double) -> Double {
  let n = voice_tab_bars.to_double()
  let p = phase - phase.floor()
  // The crest enters before the first bar and leaves after the last.
  let crest = lerp(-2.0, n + 1.0, p)
  let d = (i.to_double() - crest).abs()
  let lift = (1.0 - d / 2.5).max(0.0)
  0.35 + 0.65 * lift
}
