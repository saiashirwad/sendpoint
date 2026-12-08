///|
/// Pure selection-geometry helpers and note-anchoring policy (platform-free).

///|
/// Screen rectangle in top-left origin points (macOS Accessibility coordinates).
#derive(Eq, Debug)
pub(all) struct AxRect {
  x : Double
  y : Double
  w : Double
  h : Double
}

///|
/// Element height below which the whole element frame is treated as a single
/// line for approximate last-line estimation (points).
pub let approx_single_line_max_h : Double = 30.0

///|
/// Height of the bottom strip taken from taller elements when estimating the
/// last line of an approximate selection (points).
pub let approx_last_line_h : Double = 20.0

///|
/// Union of two top-left-origin rectangles.
pub fn AxRect::union(a : AxRect, b : AxRect) -> AxRect {
  let left = a.x.min(b.x)
  let top = a.y.min(b.y)
  let right = (a.x + a.w).max(b.x + b.w)
  let bottom = (a.y + a.h).max(b.y + b.h)
  { x: left, y: top, w: right - left, h: bottom - top, }
}

///|
/// Bottom line-height strip of `self` (top-left origin): uses the full frame
/// when shorter than `approx_single_line_max_h` (30 pt), otherwise a strip
/// `approx_last_line_h` (20 pt) tall at its bottom edge.
pub fn AxRect::approx_last_line(self : AxRect) -> AxRect {
  if self.h < approx_single_line_max_h {
    self
  } else {
    {
      x: self.x,
      y: self.y + self.h - approx_last_line_h,
      w: self.w,
      h: approx_last_line_h,
    }
  }
}

///|
/// Derive approximate `(bounds, last_line)` from the start and end element
/// frames of a selection (top-left origin):
/// - `bounds`: union of the available start and end frames
/// - `last_line`: bottom strip of the end frame (or start frame if end is absent).
pub fn approx_selection_rects(
  start : AxRect?,
  end : AxRect?,
) -> (AxRect, AxRect)? {
  match (start, end) {
    (Some(s), Some(e)) => Some((AxRect::union(s, e), e.approx_last_line()))
    (None, Some(e)) => Some((e, e.approx_last_line()))
    (Some(s), None) => Some((s, s.approx_last_line()))
    (None, None) => None
  }
}

///|
/// How a note is tied to the selected passage on screen. Single place deciding
/// whether geometry sets `beside_passage` (exact geometry only).
#derive(Eq, Debug)
pub(all) enum PassageTie {
  /// No quote: card stands alone at bottom centre.
  Free
  /// Quote exists, but no screen bounds were reported: card opens at pointer.
  Pointer
  /// Approximate element-frame bounds: placed, bracketed, and followed like a
  /// passage-tied note, but the copied-quote line stays visible and voice keeps
  /// the capsule.
  Approximate
  /// Exact selection bounds: placed, bracketed, followed, quote hidden, and
  /// voice uses the live underline.
  Exact
}

///|
/// Classify how a note is anchored from whether it has a quote, whether
/// Accessibility reported passage geometry, and whether that geometry is
/// approximate.
pub fn PassageTie::classify(
  has_quote~ : Bool,
  has_geometry~ : Bool,
  approximate~ : Bool,
) -> PassageTie {
  if !has_quote {
    Free
  } else if !has_geometry {
    Pointer
  } else if approximate {
    Approximate
  } else {
    Exact
  }
}

///|
/// Only exact geometry sets `beside_passage` (hides the copied-quote line,
/// matches note width to passage width, and switches voice to the underline).
pub fn PassageTie::beside_passage(self : PassageTie) -> Bool {
  self is Exact
}

///|
/// Whether the note sits beside reported passage geometry (exact or
/// approximate), so the bracket extends to it and follow polls track it.
pub fn PassageTie::has_geometry(self : PassageTie) -> Bool {
  self is (Exact | Approximate)
}

///|
/// Whether follow polling should run: any reported passage geometry, or pointer
/// fallback while waiting for enhanced accessibility to produce exact bounds.
pub fn PassageTie::should_follow(
  self : PassageTie,
  awaiting_exact~ : Bool,
) -> Bool {
  self.has_geometry() || (self is Pointer && awaiting_exact)
}
