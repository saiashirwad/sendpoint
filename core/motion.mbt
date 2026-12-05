///|
/// Pure motion math for the "one card, no cuts" redesign: easing curves, a
/// spring, panel frame interpolation, the notice shake and the transition
/// classifier the macOS host turns into window tweens. Platform-free.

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
/// Cubic ease-in-out.
pub fn ease_in_out(t : Double) -> Double {
  let t = clamp01(t)
  if t < 0.5 {
    4.0 * t * t * t
  } else {
    let u = -2.0 * t + 2.0
    1.0 - u * u * u / 2.0
  }
}

///|
/// Step response of a unit spring at normalised time `t` (0..1), released
/// from 0 at rest toward 1. `damping_ratio` below 1 overshoots slightly;
/// 1 or more is critically damped. `omega` is the natural frequency per unit
/// of normalised time; the default settles within 1% by `t = 1`. Returns
/// exactly 1.0 from `t >= 1` so a tween always lands on its target.
pub fn spring(
  t : Double,
  damping_ratio~ : Double = 0.7,
  omega~ : Double = 6.6,
) -> Double {
  if t <= 0.0 {
    return 0.0
  }
  if t >= 1.0 {
    return 1.0
  }
  let z = damping_ratio
  if z >= 1.0 {
    let wt = omega * t
    return 1.0 - @math.exp(-wt) * (1.0 + wt)
  }
  let wd = omega * (1.0 - z * z).sqrt()
  let decay = @math.exp(-z * omega * t)
  1.0 - decay * (@math.cos(wd * t) + z * omega / wd * @math.sin(wd * t))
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
  EaseInOut
  Spring
}

///|
/// Eased progress at normalised time `t`.
pub fn Curve::at(self : Curve, t : Double) -> Double {
  match self {
    Linear => clamp01(t)
    EaseOut => ease_out(t)
    EaseIn => ease_in(t)
    EaseInOut => ease_in_out(t)
    Spring => spring(t)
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
  /// Morph into or out of the paste toast: spring with slight overshoot.
  SpringMorph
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
  mode is (Idle | Annotating(..))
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
  } else if next is PasteToast(_, ..) || prev is PasteToast(_, ..) {
    SpringMorph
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
/// alpha to the resting `target` frame. `lip` is the deck-lip strip under
/// the card body, kept while collapsing so the card folds onto it. With
/// `reduce_motion`, geometry changes instantly and only opacity fades.
pub fn plan_transition(
  transition : PanelTransition,
  current~ : PanelFrame,
  current_alpha~ : Double,
  target~ : PanelFrame,
  lip~ : Double = 0.0,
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
      Summon | Morph | SpringMorph | ShakeThenMorph =>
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
    SpringMorph => [tween(current, target, current_alpha, 1.0, 380.0, Spring)]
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
      let edge = PanelFrame::bottom_anchored(
        current,
        current.w,
        lip + collapse_edge,
      )
      [tween(current, edge, current_alpha, 0.0, 180.0, EaseIn)]
    }
  }
}

///|
/// Meter level (0..1 for -55..-10 dBFS RMS, see `sp_speech_level`) below
/// which the voice ribbon treats input as room noise: about -46 dBFS, above
/// a quiet room or laptop fan, well under conversational speech.
pub let speech_floor : Double = 0.2

///|
/// Noise gate for the voice ribbon: levels at or below `floor` become 0,
/// the rest is rescaled to 0..1, so silence draws a perfectly flat line.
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
/// `history` sampled at fractional index `pos` (linear, clamped to its ends;
/// 0 when empty).
pub fn history_at(history : Array[Double], pos : Double) -> Double {
  let n = history.length()
  if n == 0 {
    return 0.0
  }
  if pos <= 0.0 {
    return history[0]
  }
  if pos >= (n - 1).to_double() {
    return history[n - 1]
  }
  let i = pos.floor().to_int()
  lerp(history[i], history[i + 1], pos - i.to_double())
}

///|
/// Gentle undulations across the voice ribbon's width.
pub let ribbon_humps : Double = 7.0

///|
/// End taper of the ribbon at `u` in 0..1: 0 at both ends, 1 in the middle.
pub fn ribbon_taper(u : Double) -> Double {
  @math.pow(@math.sin(3.141592653589793 * clamp01(u)), 0.7)
}

///|
/// Vertical offset of the ribbon at `u` (0..1 across), in units of the
/// maximum amplitude: a low-frequency carrier (`humps` across the width,
/// shifted by `phase`) scaled only by the gated, eased speech amplitude
/// `amp` and the end taper. Silence (`amp == 0`) is exactly flat.
pub fn ribbon_offset(
  u : Double,
  amp : Double,
  phase : Double,
  humps~ : Double = ribbon_humps,
) -> Double {
  if amp <= 0.0 {
    return 0.0
  }
  amp * ribbon_taper(u) * @math.sin(2.0 * 3.141592653589793 * humps * u + phase)
}
