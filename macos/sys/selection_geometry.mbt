///|
/// Bounded Accessibility query for the focused text selection's bounding box
/// and last-line rectangle, using generated `ApplicationServices` bindings.

///|
/// Per-call Accessibility IPC timeout (seconds) for queries on the focused
/// element. Must stay strictly positive because `0.0` resets
/// `AXUIElementSetMessagingTimeout` to the 6 s default.
let ax_call_timeout_s : Double = 0.05

///|
/// Per-call Accessibility IPC timeout (seconds) for the initial
/// `AXFocusedUIElement` lookup on a capture (and one-time app-level
/// accessibility attributes). Some apps such as terminal emulators take
/// 38–49 ms for that first IPC round-trip.
let ax_focus_timeout_s : Double = 0.15

///|
/// Overall wall-clock deadline (seconds) for one full capture (including the
/// focused-element lookup), checked between Accessibility calls.
let ax_capture_deadline_s : Double = 0.3

///|
/// Overall wall-clock deadline (seconds) for one cached-element refresh,
/// checked between Accessibility calls.
let ax_refresh_deadline_s : Double = 0.15

///|
/// Per-pid cache of whether `AXManualAccessibility` succeeded (Electron).
let manual_ax_supported : Map[Int32, Bool] = Map([])

///|
/// Per-pid record of `AXEnhancedUserInterface` handling.
priv enum EnhancedUiState {
  /// Already enabled before Sendpoint ran, or unsupported: do not restore.
  Untouched
  /// Changed by Sendpoint from `prev` to `true`: restore to `prev` on quit.
  Changed(Bool)
}

///|
/// Pids for which Sendpoint has already checked or switched
/// `AXEnhancedUserInterface` (at most once per pid).
let enhanced_ui_pids : Map[Int32, EnhancedUiState] = Map([])

///|
/// Screen rectangle in macOS Accessibility coordinates (points, top-left
/// origin of the primary screen).
#derive(Eq)
pub(all) struct ScreenRect {
  x : Double
  y : Double
  w : Double
  h : Double
}

///|
/// Bounding box and last-line rectangle of the focused text selection, in
/// Accessibility screen coordinates (top-left origin of the primary screen).
/// When `approximate` is true, the rectangles were derived from start/end
/// element frames rather than exact text-box bounds.
#derive(Eq)
pub(all) struct SelectionGeometry {
  bounds : ScreenRect
  last_line : ScreenRect
  approximate : Bool
}

///|
fn screen_rect_of(r : @core.AxRect) -> ScreenRect {
  { x: r.x, y: r.y, w: r.w, h: r.h, }
}

///|
priv enum AxCall[T] {
  Ok(T)
  Unavailable
  Abort
}

///|
priv struct AxQuery {
  deadline : Double
  mut calls : Int32
  mut aborted : Bool
  /// True when a non-empty selection was found via `AXSelectedTextMarkerRange`
  /// whose exact bounds were empty (the Chromium basic-mode signature).
  mut needs_enhanced_ui : Bool
}

///|
fn AxQuery::new(deadline_s : Double) -> AxQuery {
  {
    deadline: @QuartzCore.ca_current_media_time() + deadline_s,
    calls: 0,
    aborted: false,
    needs_enhanced_ui: false,
  }
}

///|
fn AxQuery::expired(self : AxQuery) -> Bool {
  self.aborted || @QuartzCore.ca_current_media_time() >= self.deadline
}

///|
fn is_abort_ax_error(code : Int32) -> Bool {
  code == @ApplicationServices.kAXErrorCannotComplete ||
  code == @ApplicationServices.kAXErrorAPIDisabled ||
  code == @ApplicationServices.kAXErrorInvalidUIElement ||
  code == @ApplicationServices.kAXErrorNotImplemented
}

///|
fn cf_str(s : String) -> @Objc2Runtime.CFRetained[@CoreFoundation.CFString]? {
  @CoreFoundation.cf_string_from_utf8(@utf8.encode(s))
}

///|
fn AxQuery::copy_attr(
  self : AxQuery,
  el : @ApplicationServices.AXUIElement,
  attr_name : String,
) -> AxCall[@Objc2Runtime.CFRetained[@Objc2Runtime.CFType]] {
  if self.expired() {
    self.aborted = true
    return Abort
  }
  guard cf_str(attr_name) is Some(attr) else { return Unavailable }
  self.calls += 1
  attr.with_raw(fn(raw_attr) {
    let res = @ApplicationServices.axui_element_copy_attribute_value(
      el, raw_attr,
    ) catch {
      _ => {
        self.aborted = true
        return Abort
      }
    }
    match res {
      Some(v) => Ok(v)
      None =>
        if is_abort_ax_error(@Objc2Runtime.last_status()) {
          self.aborted = true
          Abort
        } else {
          Unavailable
        }
    }
  })
}

///|
fn[P : @Objc2Runtime.IsCFType] AxQuery::copy_param_attr(
  self : AxQuery,
  el : @ApplicationServices.AXUIElement,
  attr_name : String,
  param : P,
) -> AxCall[@Objc2Runtime.CFRetained[@Objc2Runtime.CFType]] {
  if self.expired() {
    self.aborted = true
    return Abort
  }
  guard cf_str(attr_name) is Some(attr) else { return Unavailable }
  self.calls += 1
  attr.with_raw(fn(raw_attr) {
    let res = @ApplicationServices.axui_element_copy_parameterized_attribute_value(
      el, raw_attr, param,
    ) catch {
      _ => {
        self.aborted = true
        return Abort
      }
    }
    match res {
      Some(v) => Ok(v)
      None =>
        if is_abort_ax_error(@Objc2Runtime.last_status()) {
          self.aborted = true
          Abort
        } else {
          Unavailable
        }
    }
  })
}

///|
/// Try `AXManualAccessibility = true` once per pid (Electron). Returns
/// `(ok_to_continue, manual_ax_was_supported)`.
fn AxQuery::enable_manual_ax(
  self : AxQuery,
  app : @ApplicationServices.AXUIElement,
  pid : Int32,
) -> (Bool, Bool) {
  if pid <= 0 {
    return (true, false)
  }
  if manual_ax_supported.get(pid) is Some(supported) {
    return (true, supported)
  }
  if self.expired() {
    self.aborted = true
    return (false, false)
  }
  guard cf_str("AXManualAccessibility") is Some(attr) else {
    return (true, false)
  }
  self.calls += 1
  let err = attr.with_raw(fn(raw_attr) {
    @ApplicationServices.axui_element_set_attribute_value(
      app,
      raw_attr,
      @CoreFoundation.cf_boolean(true),
    ) catch {
      _ => @ApplicationServices.AXError::cannot_complete()
    }
  })
  if err.0 == @ApplicationServices.kAXErrorCannotComplete ||
    err.0 == @ApplicationServices.kAXErrorAPIDisabled {
    self.aborted = true
    return (false, false)
  }
  let supported = err.0 == @ApplicationServices.kAXErrorSuccess
  manual_ax_supported[pid] = supported
  (true, supported)
}

///|
/// Set `AXEnhancedUserInterface = true` once per pid for Chromium-family apps
/// that expose `AXSelectedTextMarkerRange` with empty exact bounds, recording
/// the prior value for restoration on quit. Never touches Sendpoint's own pid,
/// apps that support `AXManualAccessibility`, or apps that already returned
/// exact bounds.
fn AxQuery::maybe_enable_enhanced_ui(
  self : AxQuery,
  app : @ApplicationServices.AXUIElement,
  pid : Int32,
  self_pid : Int32,
  manual_supported : Bool,
) -> Bool {
  if pid <= 0 || pid == self_pid || manual_supported || !self.needs_enhanced_ui {
    return false
  }
  if enhanced_ui_pids.get(pid) is Some(state) {
    return state is Changed(_)
  }
  if self.expired() {
    self.aborted = true
    return false
  }
  let prior : Bool? = match self.copy_attr(app, "AXEnhancedUserInterface") {
    Abort => return false
    Unavailable => None
    Ok(cf) =>
      cf.with_raw(fn(raw_cf) {
        @CoreFoundation.CFBoolean::try_from_cftype(raw_cf).map(fn(b) {
          b.value()
        })
      })
  }
  if prior == Some(true) {
    enhanced_ui_pids[pid] = Untouched
    return false
  }
  if self.expired() {
    self.aborted = true
    return false
  }
  guard cf_str("AXEnhancedUserInterface") is Some(attr) else { return false }
  self.calls += 1
  let err = attr.with_raw(fn(raw_attr) {
    @ApplicationServices.axui_element_set_attribute_value(
      app,
      raw_attr,
      @CoreFoundation.cf_boolean(true),
    ) catch {
      _ => @ApplicationServices.AXError::cannot_complete()
    }
  })
  if err.0 == @ApplicationServices.kAXErrorCannotComplete ||
    err.0 == @ApplicationServices.kAXErrorAPIDisabled {
    self.aborted = true
    return false
  }
  // Chromium applies AXEnhancedUserInterface = true while returning
  // kAXErrorNotImplemented (-25208). Accept Success, or NotImplemented when
  // the attribute was confirmed present (prior == Some(false)) or reads back
  // as true.
  let switched = if err.0 == @ApplicationServices.kAXErrorSuccess {
    true
  } else if err.0 == @ApplicationServices.kAXErrorNotImplemented {
    if prior == Some(false) {
      true
    } else {
      match self.copy_attr(app, "AXEnhancedUserInterface") {
        Ok(cf) =>
          cf.with_raw(fn(raw_cf) {
            @CoreFoundation.CFBoolean::try_from_cftype(raw_cf)
            .map(fn(b) { b.value() })
            .unwrap_or(false)
          })
        Unavailable | Abort => false
      }
    }
  } else {
    false
  }
  if switched {
    enhanced_ui_pids[pid] = Changed(prior.unwrap_or(false))
    true
  } else {
    enhanced_ui_pids[pid] = Untouched
    false
  }
}

///|
/// Whether Sendpoint enabled `AXEnhancedUserInterface` on `pid`.
pub fn sp_enhanced_ui_used_for_pid(pid : Int32) -> Bool {
  pid > 0 && enhanced_ui_pids.get(pid) is Some(Changed(_))
}

///|
/// Restore `AXEnhancedUserInterface` to its prior value on every application
/// pid that Sendpoint modified, skipping any process that has already exited.
pub fn sp_restore_enhanced_ui() -> Unit {
  if enhanced_ui_pids.is_empty() {
    return
  }
  let entries : Array[(Int32, Bool)] = []
  enhanced_ui_pids.each(fn(pid, state) {
    if state is Changed(prev) {
      entries.push((pid, prev))
    }
  })
  enhanced_ui_pids.clear()
  guard cf_str("AXEnhancedUserInterface") is Some(attr) else { return }
  for entry in entries {
    let (pid, prev) = entry
    match
      @AppKit.NSRunningApplication::running_application_with_process_identifier(
        pid,
      ) {
      Some(running) if !running.is_terminated() => {
        let app_opt = @ApplicationServices.axui_element_create_application(pid) catch {
          _ => None
        }
        if app_opt is Some(app) {
          app.with_raw(fn(raw_app) {
            ignore(
              @ApplicationServices.axui_element_set_messaging_timeout(
                raw_app, ax_focus_timeout_s,
              ) catch {
                _ => @ApplicationServices.AXError::failure()
              },
            )
            attr.with_raw(fn(raw_attr) {
              ignore(
                @ApplicationServices.axui_element_set_attribute_value(
                  raw_app,
                  raw_attr,
                  @CoreFoundation.cf_boolean(prev),
                ) catch {
                  _ => @ApplicationServices.AXError::cannot_complete()
                },
              )
            })
          })
        }
      }
      _ => ()
    }
  }
}

///|
fn read_le_u64(b : Bytes, off : Int32) -> UInt64 {
  b[off].to_uint64() |
  (b[off + 1].to_uint64() << 8) |
  (b[off + 2].to_uint64() << 16) |
  (b[off + 3].to_uint64() << 24) |
  (b[off + 4].to_uint64() << 32) |
  (b[off + 5].to_uint64() << 40) |
  (b[off + 6].to_uint64() << 48) |
  (b[off + 7].to_uint64() << 56)
}

///|
fn read_le_i64(b : Bytes, off : Int32) -> Int64 {
  read_le_u64(b, off).reinterpret_as_int64()
}

///|
fn read_le_f64(b : Bytes, off : Int32) -> Double {
  read_le_u64(b, off).reinterpret_as_double()
}

///|
fn make_cf_range_ax_value(
  location : Int64,
  length : Int64,
) -> @Objc2Runtime.CFRetained[@ApplicationServices.AXValue]? {
  guard @CoreFoundation.cf_data_create_mutable(16L) is Some(buf) else {
    return None
  }
  buf.with_raw(fn(raw_buf) {
    @CoreFoundation.cf_data_set_length(raw_buf, 16L)
    let ptr = @CoreFoundation.cf_data_get_mutable_byte_ptr(raw_buf)
    ptr.write_i64(location, offset=0L)
    ptr.write_i64(length, offset=8L)
    @ApplicationServices.ax_value_create(
      @ApplicationServices.AXValueType::cf_range(),
      ptr,
    ) catch {
      _ => None
    }
  })
}

///|
fn unpack_cf_range(cf : @Objc2Runtime.CFType) -> (Int64, Int64)? {
  guard @ApplicationServices.AXValue::try_from_cftype(cf) is Some(axval) else {
    return None
  }
  let buf = Bytes::make(16, b'\x00')
  let ok = @ApplicationServices.ax_value_get_value(
    axval,
    @ApplicationServices.AXValueType::cf_range(),
    buf,
  ) catch {
    _ => false
  }
  if !ok {
    return None
  }
  Some((read_le_i64(buf, 0), read_le_i64(buf, 8)))
}

///|
fn unpack_cg_rect(cf : @Objc2Runtime.CFType) -> ScreenRect? {
  guard @ApplicationServices.AXValue::try_from_cftype(cf) is Some(axval) else {
    return None
  }
  let buf = Bytes::make(32, b'\x00')
  let ok = @ApplicationServices.ax_value_get_value(
    axval,
    @ApplicationServices.AXValueType::cg_rect(),
    buf,
  ) catch {
    _ => false
  }
  if !ok {
    return None
  }
  Some({
    x: read_le_f64(buf, 0),
    y: read_le_f64(buf, 8),
    w: read_le_f64(buf, 16),
    h: read_le_f64(buf, 24),
  })
}

///|
fn rect_valid(r : ScreenRect) -> Bool {
  !r.x.is_nan() &&
  !r.y.is_nan() &&
  !r.w.is_nan() &&
  !r.h.is_nan() &&
  r.w > 1.0 &&
  r.h > 0.0
}

///|
fn rect_union(a : ScreenRect, b : ScreenRect) -> ScreenRect {
  let left = a.x.min(b.x)
  let top = a.y.min(b.y)
  let right = (a.x + a.w).max(b.x + b.w)
  let bottom = (a.y + a.h).max(b.y + b.h)
  { x: left, y: top, w: right - left, h: bottom - top, }
}

///|
fn AxQuery::line_for_index(
  self : AxQuery,
  el : @ApplicationServices.AXUIElement,
  index : Int64,
) -> AxCall[Int64] {
  guard @CoreFoundation.cf_number_i64(index) is Some(num) else {
    return Unavailable
  }
  match
    num.with_raw(fn(raw_num) {
      self.copy_param_attr(el, "AXLineForIndex", raw_num)
    }) {
    Abort => Abort
    Unavailable => Unavailable
    Ok(cf) =>
      cf.with_raw(fn(raw_cf) {
        match @CoreFoundation.CFNumber::try_from_cftype(raw_cf) {
          Some(n) => Ok(@CoreFoundation.cf_number_get_i64(n))
          None => Unavailable
        }
      })
  }
}

///|
fn AxQuery::range_for_line(
  self : AxQuery,
  el : @ApplicationServices.AXUIElement,
  line : Int64,
) -> AxCall[(Int64, Int64)] {
  guard @CoreFoundation.cf_number_i64(line) is Some(num) else {
    return Unavailable
  }
  match
    num.with_raw(fn(raw_num) {
      self.copy_param_attr(el, "AXRangeForLine", raw_num)
    }) {
    Abort => Abort
    Unavailable => Unavailable
    Ok(cf) =>
      cf.with_raw(fn(raw_cf) {
        match unpack_cf_range(raw_cf) {
          Some(r) => Ok(r)
          None => Unavailable
        }
      })
  }
}

///|
fn AxQuery::bounds_for_range(
  self : AxQuery,
  el : @ApplicationServices.AXUIElement,
  location : Int64,
  length : Int64,
) -> AxCall[ScreenRect] {
  if length <= 0L {
    return Unavailable
  }
  guard make_cf_range_ax_value(location, length) is Some(range_val) else {
    return Unavailable
  }
  match
    range_val.with_raw(fn(raw_range) {
      self.copy_param_attr(el, "AXBoundsForRange", raw_range)
    }) {
    Abort => Abort
    Unavailable => Unavailable
    Ok(cf) =>
      cf.with_raw(fn(raw_cf) {
        match unpack_cg_rect(raw_cf) {
          Some(r) if rect_valid(r) => Ok(r)
          _ => Unavailable
        }
      })
  }
}

///|
fn AxQuery::line_selected_bounds(
  self : AxQuery,
  el : @ApplicationServices.AXUIElement,
  line : Int64,
  sel_start : Int64,
  sel_end : Int64,
) -> AxCall[ScreenRect] {
  match self.range_for_line(el, line) {
    Abort => Abort
    Unavailable => Unavailable
    Ok((lr_loc, lr_len)) => {
      let s = if lr_loc > sel_start { lr_loc } else { sel_start }
      let lr_end = lr_loc + lr_len
      let e = if lr_end < sel_end { lr_end } else { sel_end }
      if e <= s {
        Unavailable
      } else {
        self.bounds_for_range(el, s, e - s)
      }
    }
  }
}

///|
fn AxQuery::element_frame(
  self : AxQuery,
  cf : @Objc2Runtime.CFRetained[@Objc2Runtime.CFType],
) -> @core.AxRect? {
  cf.with_raw(fn(raw) {
    guard @ApplicationServices.AXUIElement::try_from_cftype(raw) is Some(sub_el) else {
      return None
    }
    ignore(
      @ApplicationServices.axui_element_set_messaging_timeout(
        sub_el, ax_call_timeout_s,
      ) catch {
        _ => @ApplicationServices.AXError::failure()
      },
    )
    match self.copy_attr(sub_el, "AXFrame") {
      Abort | Unavailable => None
      Ok(frame_cf) =>
        frame_cf.with_raw(fn(raw_frame) {
          match unpack_cg_rect(raw_frame) {
            Some(r) if rect_valid(r) =>
              Some({ x: r.x, y: r.y, w: r.w, h: r.h, })
            _ => None
          }
        })
    }
  })
}

///|
fn AxQuery::marker_geometry(
  self : AxQuery,
  el : @ApplicationServices.AXUIElement,
) -> SelectionGeometry? {
  match self.copy_attr(el, "AXSelectedTextMarkerRange") {
    Abort | Unavailable => None
    Ok(marker) =>
      marker.with_raw(fn(raw_marker) {
        // 1. Exact marker bounds first.
        match
          self.copy_param_attr(el, "AXBoundsForTextMarkerRange", raw_marker) {
          Abort => return None
          Unavailable => ()
          Ok(cf) => {
            let exact = cf.with_raw(fn(raw_cf) {
              match unpack_cg_rect(raw_cf) {
                Some(r) if rect_valid(r) => Some(r)
                _ => None
              }
            })
            if exact is Some(r) {
              return Some({ bounds: r, last_line: r, approximate: false, })
            }
          }
        }
        // 2. Exact bounds are empty/unavailable. Extract start/end markers
        // in-process and verify the selection is non-empty.
        guard @ApplicationServices.AXTextMarkerRange::try_from_cftype(
            raw_marker,
          )
          is Some(mr) else {
          return None
        }
        let start_opt = mr.copy_start_marker() catch { _ => None }
        let end_opt = mr.copy_end_marker() catch { _ => None }
        guard start_opt is Some(start_m) && end_opt is Some(end_m) else {
          return None
        }
        let collapsed = start_m.with_raw(fn(s) {
          end_m.with_raw(fn(e) { s.equal(e) })
        })
        if collapsed {
          return None
        }
        match
          self.copy_param_attr(el, "AXLengthForTextMarkerRange", raw_marker) {
          Abort => return None
          Unavailable => ()
          Ok(len_cf) => {
            let empty = len_cf.with_raw(fn(raw_len) {
              match @CoreFoundation.CFNumber::try_from_cftype(raw_len) {
                Some(n) => @CoreFoundation.cf_number_get_i64(n) <= 0L
                None => false
              }
            })
            if empty {
              return None
            }
          }
        }
        // Non-empty selection with empty exact bounds in an
        // AXSelectedTextMarkerRange app (Chromium basic-mode signature).
        self.needs_enhanced_ui = true
        // 3. Immediate approximate geometry from start/end element AXFrames.
        let start_el_opt : @Objc2Runtime.CFRetained[@Objc2Runtime.CFType]? = match
          start_m.with_raw(fn(s) {
            self.copy_param_attr(el, "AXUIElementForTextMarker", s)
          }) {
          Abort => return None
          Unavailable => None
          Ok(cf) => Some(cf)
        }
        let end_el_opt : @Objc2Runtime.CFRetained[@Objc2Runtime.CFType]? = match
          end_m.with_raw(fn(e) {
            self.copy_param_attr(el, "AXUIElementForTextMarker", e)
          }) {
          Abort => return None
          Unavailable => None
          Ok(cf) => Some(cf)
        }
        let start_rect = match start_el_opt {
          Some(scf) => self.element_frame(scf)
          None => None
        }
        if self.aborted {
          return None
        }
        let same_el = match (start_el_opt, end_el_opt) {
          (Some(scf), Some(ecf)) =>
            scf.with_raw(fn(sr) {
              ecf.with_raw(fn(er) {
                match
                  (
                    @ApplicationServices.AXUIElement::try_from_cftype(sr),
                    @ApplicationServices.AXUIElement::try_from_cftype(er),
                  ) {
                  (Some(se), Some(ee)) => se.equal(ee)
                  _ => false
                }
              })
            })
          _ => false
        }
        let end_rect = if same_el {
          start_rect
        } else {
          match end_el_opt {
            Some(ecf) => self.element_frame(ecf)
            None => None
          }
        }
        if self.aborted {
          return None
        }
        match @core.approx_selection_rects(start_rect, end_rect) {
          Some((bounds, last_line)) =>
            Some({
              bounds: screen_rect_of(bounds),
              last_line: screen_rect_of(last_line),
              approximate: true,
            })
          None => None
        }
      })
  }
}

///|
fn AxQuery::range_geometry(
  self : AxQuery,
  el : @ApplicationServices.AXUIElement,
  loc : Int64,
  len : Int64,
) -> SelectionGeometry? {
  let end = loc + len
  let first_line = match self.line_for_index(el, loc) {
    Abort => return None
    Unavailable =>
      return match self.bounds_for_range(el, loc, len) {
        Ok(r) => Some({ bounds: r, last_line: r, approximate: false, })
        Unavailable | Abort => None
      }
    Ok(l) => l
  }
  let last_line = if len == 1L {
    first_line
  } else {
    match self.line_for_index(el, end - 1L) {
      Abort => return None
      Unavailable =>
        return match self.bounds_for_range(el, loc, len) {
          Ok(r) => Some({ bounds: r, last_line: r, approximate: false, })
          Unavailable | Abort => None
        }
      Ok(l) => l
    }
  }
  if last_line < first_line {
    return None
  }
  if first_line == last_line {
    return match self.bounds_for_range(el, loc, len) {
      Ok(r) => Some({ bounds: r, last_line: r, approximate: false, })
      Unavailable | Abort => None
    }
  }
  // Multi-line selection: query last line's selected rect, then whole-selection
  // bounding box (falling back to union of first-line and last-line rects if
  // whole-selection bounds is unavailable or empty).
  let last_rect : ScreenRect? = match
    self.line_selected_bounds(el, last_line, loc, end) {
    Abort => return None
    Unavailable => None
    Ok(r) => Some(r)
  }
  match self.bounds_for_range(el, loc, len) {
    Abort => None
    Ok(whole) =>
      match last_rect {
        Some(lr) => Some({ bounds: whole, last_line: lr, approximate: false, })
        None => Some({ bounds: whole, last_line: whole, approximate: false, })
      }
    Unavailable =>
      match self.line_selected_bounds(el, first_line, loc, end) {
        Abort => None
        Ok(first_r) =>
          match last_rect {
            Some(last_r) =>
              Some({
                bounds: rect_union(first_r, last_r),
                last_line: last_r,
                approximate: false,
              })
            None =>
              Some({ bounds: first_r, last_line: first_r, approximate: false, })
          }
        Unavailable =>
          match last_rect {
            Some(last_r) =>
              Some({ bounds: last_r, last_line: last_r, approximate: false, })
            None => None
          }
      }
  }
}

///|
fn AxQuery::focused_geometry(
  self : AxQuery,
  el : @ApplicationServices.AXUIElement,
) -> SelectionGeometry? {
  let sel : (Int64, Int64)? = match self.copy_attr(el, "AXSelectedTextRange") {
    Abort => return None
    Unavailable => return self.marker_geometry(el)
    Ok(cf) => cf.with_raw(fn(raw_cf) { unpack_cf_range(raw_cf) })
  }
  match sel {
    Some((loc, len)) if len > 0L =>
      match self.range_geometry(el, loc, len) {
        Some(g) => Some(g)
        None => if self.aborted { None } else { self.marker_geometry(el) }
      }
    _ => self.marker_geometry(el)
  }
}

///|
/// Retained Accessibility element captured with a selection, reused on follow
/// refreshes to skip the focused-element IPC lookup.
pub struct SelectionTarget {
  priv mut elem : @Objc2Runtime.CFRetained[@ApplicationServices.AXUIElement]?
}

///|
/// Deterministically release the retained Accessibility element.
pub fn SelectionTarget::release(self : SelectionTarget) -> Unit {
  if self.elem is Some(el) {
    el.release()
    self.elem = None
  }
}

///|
/// Re-query selection geometry directly on the captured Accessibility element,
/// returning `(geometry, ax_call_count, aborted)`. Enforces tight refresh
/// limits (constant call count, 0.05 s per-call timeout, 0.15 s overall
/// deadline, stop at the first timeout).
pub fn SelectionTarget::refresh_checked(
  self : SelectionTarget,
) -> (SelectionGeometry?, Int32, Bool) {
  if !@ApplicationServices.ax_check_process_trusted() {
    return (None, 0, true)
  }
  guard self.elem is Some(el) && !el.is_released() else {
    return (None, 0, true)
  }
  let q = AxQuery::new(ax_refresh_deadline_s)
  let geom = el.with_raw(fn(focused) { q.focused_geometry(focused) })
  (geom, q.calls, q.aborted)
}

///|
/// Re-query selection geometry directly on the captured Accessibility element,
/// skipping `AXManualAccessibility` and `AXFocusedUIElement`.
pub fn SelectionTarget::refresh(
  self : SelectionTarget,
) -> (SelectionGeometry?, Int32) {
  let (geom, calls, _) = self.refresh_checked()
  (geom, calls)
}

///|
fn capture_for_pid_internal(
  pid : Int32,
  allow_enhanced_ui~ : Bool,
) -> (SelectionGeometry?, SelectionTarget?, Int32, Bool) {
  if !@ApplicationServices.ax_check_process_trusted() {
    return (None, None, 0, false)
  }
  let self_pid = @Foundation.NSProcessInfo::process_info().process_identifier()
  if pid > 0 && pid == self_pid {
    return (None, None, 0, false)
  }
  let q = AxQuery::new(ax_capture_deadline_s)
  let mut app_retained : @Objc2Runtime.CFRetained[
    @ApplicationServices.AXUIElement,
  ]? = None
  let mut manual_supported = false
  let focused_cf : @Objc2Runtime.CFRetained[@Objc2Runtime.CFType]? = if pid > 0 {
    let app_opt = @ApplicationServices.axui_element_create_application(pid) catch {
      _ => None
    }
    guard app_opt is Some(app) else { return (None, None, q.calls, false) }
    app_retained = Some(app)
    app.with_raw(fn(raw_app) {
      ignore(
        @ApplicationServices.axui_element_set_messaging_timeout(
          raw_app, ax_focus_timeout_s,
        ) catch {
          _ => @ApplicationServices.AXError::failure()
        },
      )
      let (ok, supported) = q.enable_manual_ax(raw_app, pid)
      manual_supported = supported
      if !ok {
        return None
      }
      match q.copy_attr(raw_app, "AXFocusedUIElement") {
        Ok(cf) => Some(cf)
        Unavailable | Abort => None
      }
    })
  } else {
    let sys_opt = @ApplicationServices.axui_element_create_system_wide() catch {
      _ => None
    }
    guard sys_opt is Some(sys) else { return (None, None, q.calls, false) }
    sys.with_raw(fn(raw_sys) {
      ignore(
        @ApplicationServices.axui_element_set_messaging_timeout(
          raw_sys, ax_focus_timeout_s,
        ) catch {
          _ => @ApplicationServices.AXError::failure()
        },
      )
      match q.copy_attr(raw_sys, "AXFocusedUIElement") {
        Ok(cf) => Some(cf)
        Unavailable | Abort => None
      }
    })
  }
  guard focused_cf is Some(cf) else { return (None, None, q.calls, false) }
  let target_pid : Ref[Int32] = { val: pid, }
  let (geom, retained) = cf.with_raw(fn(raw_cf) {
    guard @ApplicationServices.AXUIElement::try_from_cftype(raw_cf)
      is Some(focused) else {
      return (None, None)
    }
    if pid <= 0 {
      let focused_pid : Ref[Int32] = { val: 0, }
      let err = @ApplicationServices.axui_element_get_pid(focused, focused_pid) catch {
        _ => @ApplicationServices.AXError::failure()
      }
      if err.0 == @ApplicationServices.kAXErrorSuccess {
        if focused_pid.val == self_pid {
          return (None, None)
        }
        target_pid.val = focused_pid.val
      }
    }
    ignore(
      @ApplicationServices.axui_element_set_messaging_timeout(
        focused, ax_call_timeout_s,
      ) catch {
        _ => @ApplicationServices.AXError::failure()
      },
    )
    let geom = q.focused_geometry(focused)
    let retained = if q.aborted {
      None
    } else {
      @Objc2Runtime.CFRetained::retain(focused)
    }
    (geom, retained)
  })
  let mut awaiting_exact = false
  if allow_enhanced_ui &&
    q.needs_enhanced_ui &&
    !q.aborted &&
    target_pid.val > 0 &&
    target_pid.val != self_pid {
    match app_retained {
      Some(app) =>
        app.with_raw(fn(raw_app) {
          awaiting_exact = q.maybe_enable_enhanced_ui(
            raw_app,
            target_pid.val,
            self_pid,
            manual_supported,
          )
        })
      None => {
        let app_opt = @ApplicationServices.axui_element_create_application(
          target_pid.val,
        ) catch {
          _ => None
        }
        if app_opt is Some(app) {
          app.with_raw(fn(raw_app) {
            ignore(
              @ApplicationServices.axui_element_set_messaging_timeout(
                raw_app, ax_focus_timeout_s,
              ) catch {
                _ => @ApplicationServices.AXError::failure()
              },
            )
            let (ok, supported) = q.enable_manual_ax(raw_app, target_pid.val)
            if ok {
              awaiting_exact = q.maybe_enable_enhanced_ui(
                raw_app,
                target_pid.val,
                self_pid,
                supported,
              )
            }
          })
        }
      }
    }
  }
  let target : SelectionTarget? = retained.map(fn(el) { { elem: Some(el), } })
  (geom, target, q.calls, awaiting_exact)
}

///|
/// Capture the focused Accessibility element and its selection geometry for
/// `pid` (or the system-wide focused element when `pid <= 0`), returning
/// `(geometry, target, ax_call_count)`.
///
/// Makes a small constant number of Accessibility calls with a 0.15 s timeout
/// for the initial `AXFocusedUIElement` lookup, a 0.05 s per-call timeout for
/// later queries on the focused element, and a 0.30 s overall deadline,
/// aborting on the first timeout or `kAXErrorCannotComplete`. Never queries
/// this process's own pid or when Accessibility is not granted.
///
/// When `allow_enhanced_ui` is true and a non-empty selection in an
/// `AXSelectedTextMarkerRange` app has empty exact bounds (Chromium basic
/// mode), sets `AXEnhancedUserInterface = true` once per pid (skipping apps
/// that support `AXManualAccessibility` and Sendpoint's own pid) and remembers
/// the prior value for restoration on quit.
pub fn sp_selection_capture_for_pid(
  pid : Int32,
  allow_enhanced_ui~ : Bool = true,
) -> (SelectionGeometry?, SelectionTarget?, Int32) {
  let (geom, target, calls, _) = capture_for_pid_internal(
    pid,
    allow_enhanced_ui~,
  )
  (geom, target, calls)
}

///|
/// Query the selection's bounding box and last-line rectangle (top-left origin
/// screen points) for `pid` (or the system-wide focused element when
/// `pid <= 0`), returning `(geometry, ax_call_count)`.
pub fn sp_selection_geometry_for_pid(
  pid : Int32,
  allow_enhanced_ui~ : Bool = true,
) -> (SelectionGeometry?, Int32) {
  let (geom, target, calls) = sp_selection_capture_for_pid(
    pid,
    allow_enhanced_ui~,
  )
  if target is Some(t) {
    t.release()
  }
  (geom, calls)
}

///|
/// Capture the frontmost app's text selection geometry along with a reusable
/// `SelectionTarget` for cheap follow refreshes and whether
/// `AXEnhancedUserInterface` is active for that pid (so a caller without exact
/// bounds yet can wait for exact bounds on follow refreshes). Drops the target
/// when neither geometry nor an enhanced-UI upgrade is pending.
pub fn sp_selection_capture(
  allow_enhanced_ui~ : Bool = true,
) -> (SelectionGeometry?, SelectionTarget?, Bool) {
  let (geom, target, _, awaiting_exact) = capture_for_pid_internal(
    frontmost_pid(),
    allow_enhanced_ui~,
  )
  if geom is Some(_) || awaiting_exact {
    (geom, target, awaiting_exact)
  } else {
    if target is Some(t) {
      t.release()
    }
    (None, None, false)
  }
}

///|
/// Query the frontmost app's text selection bounding box and last-line
/// rectangle in Accessibility screen coordinates (top-left origin).
pub fn sp_selection_geometry(
  allow_enhanced_ui~ : Bool = true,
) -> SelectionGeometry? {
  sp_selection_geometry_for_pid(frontmost_pid(), allow_enhanced_ui~).0
}
