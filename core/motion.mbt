///|
/// Pure motion math: easing curves, panel frame interpolation, the notice
/// shake, and the transition classifier the macOS host turns into window
/// tweens. Platform-free.

///|
/// Clamp `t` into `0.0..=1.0`.
pub fn clamp01(t : Double) -> Double {
  if t < 0.0 {
    0.0
  } else if t > 1.0 {
    1.0
  } else {
    t
  }
}

///|
/// Cubic ease-out: starts fast, decelerates (entrances).
pub fn ease_out(t : Double) -> Double {
  let u = 1.0 - clamp01(t)
  1.0 - u * u * u
}

///|
/// Cubic ease-in: starts slow, accelerates (exits).
pub fn ease_in(t : Double) -> Double {
  let t = clamp01(t)
  t * t * t
}

///|
/// Linear interpolation from `a` to `b`.
pub fn lerp(a : Double, b : Double, t : Double) -> Double {
  a + (b - a) * t
}

///|
/// Timing curve of one tween.
#derive(Eq, Debug)
pub(all) enum Curve {
  Linear
  EaseOut
  EaseIn
}

///|
/// Eased progress at normalised time `t`.
pub fn Curve::at(self : Curve, t : Double) -> Double {
  match self {
    Linear => clamp01(t)
    EaseOut => ease_out(t)
    EaseIn => ease_in(t)
  }
}

///|
/// A window frame in screen points, origin at the bottom-left (AppKit).
#derive(Eq, Debug)
pub(all) struct PanelFrame {
  x : Double
  y : Double
  w : Double
  h : Double
}

///|
/// Interpolate every edge of a frame.
pub fn PanelFrame::lerp(
  a : PanelFrame,
  b : PanelFrame,
  t : Double,
) -> PanelFrame {
  {
    x: lerp(a.x, b.x, t),
    y: lerp(a.y, b.y, t),
    w: lerp(a.w, b.w, t),
    h: lerp(a.h, b.h, t),
  }
}

///|
/// Resize `rest` to `w`×`h` keeping its bottom edge and horizontal centre.
pub fn PanelFrame::bottom_anchored(
  rest : PanelFrame,
  w : Double,
  h : Double,
) -> PanelFrame {
  { x: rest.x + (rest.w - w) * 0.5, y: rest.y, w, h, }
}

///|
/// The same frame moved by `dx`, `dy`.
pub fn PanelFrame::offset(
  self : PanelFrame,
  dx : Double,
  dy : Double,
) -> PanelFrame {
  { ..self, x: self.x + dx, y: self.y + dy, }
}

///|
/// The point of the card that stays fixed on screen while it changes size.
#derive(Eq, Debug)
pub(all) enum Pin {
  /// Bottom edge and horizontal centre: the free-standing card.
  BottomCentre
  /// Top-left corner: a card hanging under a passage grows down and right.
  TopLeft
  /// Bottom-left corner: a card sitting above a passage grows up and right.
  BottomLeft
}

///|
/// Where a `w`×`h` card rests inside a canvas with a clear `margin`.
pub fn Pin::rest(
  self : Pin,
  canvas_w~ : Double,
  canvas_h~ : Double,
  margin~ : Double,
  w~ : Double,
  h~ : Double,
) -> PanelFrame {
  match self {
    BottomCentre => { x: (canvas_w - w) * 0.5, y: margin, w, h, }
    TopLeft => { x: margin, y: canvas_h - margin - h, w, h, }
    BottomLeft => { x: margin, y: margin, w, h, }
  }
}

///|
/// How far the canvas origin moves when the canvas grows by `dw`, `dh` so the
/// pinned point stays still on screen. Contents move by the opposite amount.
pub fn Pin::grow_shift(
  self : Pin,
  dw : Double,
  dh : Double,
) -> (Double, Double) {
  match self {
    BottomCentre => (-dw * 0.5, 0.0)
    TopLeft => (0.0, -dh)
    BottomLeft => (0.0, 0.0)
  }
}

///|
/// Gap between a passage and the card tied to it.
pub let passage_gap : Double = 8.0

///|
/// Clear space kept between a passage-tied card and the screen edge.
pub let screen_edge : Double = 8.0

///|
/// Pin for a card tied to `passage` on `screen` (both in AppKit screen
/// points, `screen` the visible frame): hang below the passage when a card
/// `reserve_h` tall fits there, sit above when it only fits there.
pub fn pin_for_passage(
  passage : PanelFrame,
  reserve_h~ : Double,
  screen~ : PanelFrame,
) -> Pin {
  let need = passage_gap + reserve_h + screen_edge
  let below = passage.y - need >= screen.y
  let above = passage.y + passage.h + need <= screen.y + screen.h
  if below || !above {
    TopLeft
  } else {
    BottomLeft
  }
}

///|
/// Screen frame of a `w`×`h` card tied to `passage` with `pin`: its left edge
/// `inset` left of the passage so the card's text lines up with the passage
/// text, moved only as far as needed to stay inside `screen`.
pub fn card_by_passage(
  pin : Pin,
  passage : PanelFrame,
  w~ : Double,
  h~ : Double,
  inset~ : Double,
  screen~ : PanelFrame,
) -> PanelFrame {
  let fit = (v : Double, lo : Double, hi : Double) => {
    if hi < lo {
      lo
    } else {
      v.max(lo).min(hi)
    }
  }
  let y = if pin is BottomLeft {
    passage.y + passage.h + passage_gap
  } else {
    passage.y - passage_gap - h
  }
  {
    x: fit(
      passage.x - inset,
      screen.x + screen_edge,
      screen.x + screen.w - w - screen_edge,
    ),
    y: fit(y, screen.y + screen_edge, screen.y + screen.h - h - screen_edge),
    w,
    h,
  }
}

///|
/// Duration of the "Nothing recorded" shake.
pub let shake_ms : Double = 360.0

///|
let shake_keys : Array[Double] = [0.0, -4.0, 4.0, -3.0, 2.0, 0.0]

///|
/// Horizontal offset of the one-shot notice shake at `ms` into it: linear
/// through -4, +4, -3, +2 and back to 0 over `shake_ms`.
pub fn shake_offset(ms : Double) -> Double {
  if ms <= 0.0 || ms >= shake_ms {
    return 0.0
  }
  let segments = (shake_keys.length() - 1).to_double()
  let pos = ms / shake_ms * segments
  let i = pos.floor().to_int()
  lerp(shake_keys[i], shake_keys[i + 1], pos - i.to_double())
}

///|
/// How the card window moves between two rendered worlds.
#derive(Eq, Debug)
pub(all) enum PanelTransition {
  /// Hidden before and after: nothing to animate.
  Stay
  /// Card appears: fade in while rising 10px into its resting frame.
  Summon
  /// Visible to visible: frame tween, bottom-anchored, ease-out.
  Morph
  /// Morph into the notice pill, then one horizontal shake.
  ShakeThenMorph
  /// Card closes without a save: fade out and drop 6px.
  Dismiss
  /// Card closes into the deck after a save: collapse to a thin edge.
  CollapseToDeck
}

///|
/// Whether the card window is hidden in `mode`.
pub fn mode_hides_card(mode : Mode) -> Bool {
  mode is (Idle | Annotating(..) | PasteToast(_, ..))
}

///|
/// Modes that end a note (or are not one): the selection snapshot is dropped.
pub fn mode_ends_note(mode : Mode) -> Bool {
  mode is (Idle | PasteToast(_, ..) | Notice(_, ..) | Annotating(..))
}

///|
/// Whether rendering `next` after true previous mode `prev` starts a new note
/// (and therefore should capture the frontmost selection and tie the card to
/// it). Decided purely from modes, never from window visibility.
pub fn note_starts(prev~ : Mode, next~ : Mode) -> Bool {
  mode_ends_note(prev) && !mode_ends_note(next)
}

///|
/// Maximum follow-poll ticks to skip after a slow selection query (~60 s at a
/// 0.25 s period), keeping even multi-second Accessibility queries under ~5%
/// of main-thread time.
pub let follow_max_skip : Int32 = 240

///|
/// Number of follow-poll ticks of length `period_s` to skip after a query that
/// took `cost_s` seconds, keeping Accessibility polling under ~5% of the main
/// thread.
pub fn follow_skip_ticks(cost_s : Double, period_s~ : Double) -> Int32 {
  if cost_s <= 0.0 || period_s <= 0.0 {
    return 0
  }
  (cost_s * 20.0 / period_s).to_int().max(0).min(follow_max_skip)
}

///|
/// Classify the window motion between `prev` and `next` given the active
/// stack's note count before and after.
pub fn classify_transition(
  prev~ : Mode,
  next~ : Mode,
  prev_count~ : Int32,
  next_count~ : Int32,
) -> PanelTransition {
  let was_hidden = mode_hides_card(prev)
  let now_hidden = mode_hides_card(next)
  if was_hidden && now_hidden {
    Stay
  } else if was_hidden {
    Summon
  } else if now_hidden {
    if next_count > prev_count {
      CollapseToDeck
    } else {
      Dismiss
    }
  } else if next is Notice(_, ..) &&
    prev is (Recording(_, ..) | Transcribing(_, ..) | AnnotateTranscribing(..)) {
    ShakeThenMorph
  } else {
    Morph
  }
}

///|
/// One window tween: frame and alpha from/to over `duration_ms`. With
/// `shake`, the frame holds still and wobbles horizontally instead.
#derive(Eq, Debug)
pub(all) struct Tween {
  from : PanelFrame
  to : PanelFrame
  from_alpha : Double
  to_alpha : Double
  duration_ms : Double
  curve : Curve
  shake : Bool
}

///|
/// Frame and alpha `elapsed_ms` into the tween (clamped to its end).
pub fn Tween::sample(self : Tween, elapsed_ms : Double) -> (PanelFrame, Double) {
  let t = if self.duration_ms <= 0.0 {
    1.0
  } else {
    clamp01(elapsed_ms / self.duration_ms)
  }
  let p = self.curve.at(t)
  let frame = PanelFrame::lerp(self.from, self.to, p)
  let frame = if self.shake {
    frame.offset(shake_offset(elapsed_ms), 0.0)
  } else {
    frame
  }
  (frame, clamp01(lerp(self.from_alpha, self.to_alpha, p)))
}

///|
/// Short opacity fade used for every transition under "Reduce motion".
pub let reduced_fade_ms : Double = 120.0

///|
/// Height a saved card collapses to before it disappears into the deck.
pub let collapse_edge : Double = 8.0

///|
/// Plan the tweens for `transition` from the presented `current` frame and
/// alpha to the resting `target` frame. With `reduce_motion`, geometry changes
/// instantly and only opacity fades.
pub fn plan_transition(
  transition : PanelTransition,
  current~ : PanelFrame,
  current_alpha~ : Double,
  target~ : PanelFrame,
  reduce_motion~ : Bool = false,
) -> Array[Tween] {
  let tween = (
    from : PanelFrame,
    to : PanelFrame,
    a0 : Double,
    a1 : Double,
    ms : Double,
    curve : Curve,
  ) => {
    from,
    to,
    from_alpha: a0,
    to_alpha: a1,
    duration_ms: ms,
    curve,
    shake: false,
  }
  if reduce_motion {
    return match transition {
      Stay => []
      Summon | Morph | ShakeThenMorph =>
        [tween(target, target, current_alpha, 1.0, reduced_fade_ms, Linear)]
      Dismiss | CollapseToDeck =>
        [tween(current, current, current_alpha, 0.0, reduced_fade_ms, Linear)]
    }
  }
  match transition {
    Stay => []
    Summon =>
      [tween(target.offset(0.0, -10.0), target, 0.0, 1.0, 220.0, EaseOut)]
    Morph => [tween(current, target, current_alpha, 1.0, 260.0, EaseOut)]
    ShakeThenMorph =>
      [
        tween(current, target, current_alpha, 1.0, 260.0, EaseOut),
        { ..tween(target, target, 1.0, 1.0, shake_ms, Linear), shake: true, },
      ]
    Dismiss =>
      [
        tween(
          current,
          current.offset(0.0, -6.0),
          current_alpha,
          0.0,
          160.0,
          EaseIn,
        ),
      ]
    CollapseToDeck => {
      let edge = PanelFrame::bottom_anchored(current, current.w, collapse_edge)
      [tween(current, edge, current_alpha, 0.0, 180.0, EaseIn)]
    }
  }
}

///|
/// Meter level (0..1 for -55..-10 dBFS RMS, see `sp_speech_level`) below
/// which the voice underline treats input as room noise: about -46 dBFS, above
/// a quiet room or laptop fan, well under conversational speech.
pub let speech_floor : Double = 0.2

///|
/// Noise gate for voice input: levels at or below `floor` become 0, the rest
/// is rescaled to 0..1, so silence draws a perfectly flat line.
pub fn gate_level(level : Double, floor~ : Double = speech_floor) -> Double {
  if level <= floor || floor >= 1.0 {
    0.0
  } else {
    clamp01((level - floor) / (1.0 - floor))
  }
}

///|
/// Move `current` toward `target` over `dt_ms` with exponential easing:
/// fast attack when rising, slower release when falling. Frame-rate
/// independent (two half steps equal one full step).
pub fn ease_toward(
  current : Double,
  target : Double,
  dt_ms : Double,
  attack_ms~ : Double = 60.0,
  release_ms~ : Double = 180.0,
) -> Double {
  if dt_ms <= 0.0 {
    return current
  }
  let tau = if target > current { attack_ms } else { release_ms }
  current + (target - current) * (1.0 - @math.exp(-dt_ms / tau))
}

///|
/// Display amplitude for a gated level: a gentle boost so ordinary speech
/// fills most of the range (0 stays 0, 1 stays 1).
pub fn speech_amp(gated : Double) -> Double {
  if gated <= 0.0 {
    0.0
  } else {
    clamp01(@math.pow(gated, 0.6) * 1.15)
  }
}
