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
/// Minimum width (points) for an approximate last-line rectangle to host the
/// voice underline (rejects zero/negative/1 pt slivers while keeping
/// single-word selections).
let approx_underline_min_w : Double = 2.0

///|
/// Minimum height (points) for an approximate element/last-line rectangle to
/// host the voice underline (rejects zero/negative/hairline rects).
let approx_underline_min_h : Double = 4.0

///|
/// Maximum height (points) of the source element frame from which an
/// approximate `last_line` is derived (~14 lines of body text). Taller
/// elements are usually page or article containers whose bottom edge can sit
/// far from the selected text.
let approx_underline_max_source_h : Double = 320.0

///|
/// Maximum height (points) of the approximate `last_line` rectangle itself.
let approx_underline_max_line_h : Double = 80.0

///|
/// Maximum fraction of a screen's visible height that an approximate source
/// element may span and still host the voice underline.
let approx_underline_max_screen_h_ratio : Double = 0.45

///|
/// Maximum fraction of a screen's visible width that an approximate last line
/// may span and still host the voice underline.
let approx_underline_max_screen_w_ratio : Double = 0.85

///|
fn finite(v : Double) -> Bool {
  !v.is_nan() && !v.is_inf()
}

///|
fn frame_finite(f : PanelFrame) -> Bool {
  finite(f.x) && finite(f.y) && finite(f.w) && finite(f.h)
}

///|
/// Whether an approximate selection's `last_line` (in AppKit screen points, y
/// up; derived from an element `source_h` points tall, defaulting to
/// `last_line.h`) is usable for drawing the voice underline on any display in
/// `screens`.
///
/// Rejects non-finite, zero/degenerate, off-screen, or page-sized rectangles
/// where the underline would be invisible or sit far from the selected text.
pub fn approx_underline_usable(
  last_line~ : PanelFrame,
  source_h? : Double,
  screens~ : Array[PanelFrame],
) -> Bool {
  let src_h = source_h.unwrap_or(last_line.h)
  if !frame_finite(last_line) || !finite(src_h) {
    return false
  }
  if last_line.w < approx_underline_min_w ||
    last_line.h < approx_underline_min_h ||
    src_h < approx_underline_min_h ||
    last_line.h > approx_underline_max_line_h ||
    src_h > approx_underline_max_source_h {
    return false
  }
  let underline_y = last_line.y - voice_tab_drop - voice_tab_h
  for screen in screens {
    if !frame_finite(screen) || screen.w <= 0.0 || screen.h <= 0.0 {
      continue
    }
    if src_h > screen.h * approx_underline_max_screen_h_ratio ||
      last_line.w > screen.w * approx_underline_max_screen_w_ratio {
      continue
    }
    if underline_y < screen.y || last_line.y > screen.y + screen.h {
      continue
    }
    let overlap_left = last_line.x.max(screen.x)
    let overlap_right = (last_line.x + last_line.w).min(screen.x + screen.w)
    if overlap_right - overlap_left >= last_line.w * 0.5 {
      return true
    }
  }
  false
}

///|
/// How a note is tied to the selected passage on screen. Single place deciding
/// both `beside_passage` (exact geometry only: hides copied quote, matches note
/// width) and `uses_underline` (exact geometry, or usable approximate geometry:
/// voice uses the live underline instead of the fallback capsule).
#derive(Eq, Debug)
pub(all) enum PassageTie {
  /// No quote: card stands alone at bottom centre.
  Free
  /// Quote exists, but no screen bounds were reported: card opens at pointer.
  Pointer
  /// Approximate element-frame bounds: placed, bracketed, and followed like a
  /// passage-tied note, while the copied-quote line stays visible and note
  /// width stays `config.width`. When `underline` is true (the approximate
  /// `last_line` rectangle passed usability checks), voice modes use the live
  /// underline instead of the capsule; when false, voice keeps the capsule.
  Approximate(underline~ : Bool)
  /// Exact selection bounds: placed, bracketed, followed, quote hidden, note
  /// width matches passage, and voice uses the live underline.
  Exact
}

///|
/// Classify how a note is anchored from whether it has a quote, whether
/// Accessibility reported passage geometry, whether that geometry is
/// approximate, and (when approximate) whether its `last_line` is usable for
/// the voice underline.
pub fn PassageTie::classify(
  has_quote~ : Bool,
  has_geometry~ : Bool,
  approximate~ : Bool,
  underline_usable~ : Bool = true,
) -> PassageTie {
  if !has_quote {
    Free
  } else if !has_geometry {
    Pointer
  } else if approximate {
    Approximate(underline=underline_usable)
  } else {
    Exact
  }
}

///|
/// Only exact geometry sets `beside_passage` (hides the copied-quote line and
/// matches note width to passage width).
pub fn PassageTie::beside_passage(self : PassageTie) -> Bool {
  self is Exact
}

///|
/// Whether voice modes use the live underline under the passage's last line
/// (and the slim note for voice setup / transcript preview) instead of the
/// fallback capsule: true for exact bounds and usable approximate bounds.
pub fn PassageTie::uses_underline(self : PassageTie) -> Bool {
  self is (Exact | Approximate(underline=true))
}

///|
/// Whether the note sits beside reported passage geometry (exact or
/// approximate), so the bracket extends to it and follow polls track it.
pub fn PassageTie::has_geometry(self : PassageTie) -> Bool {
  self is (Exact | Approximate(..))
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
