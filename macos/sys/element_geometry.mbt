///|
/// Element notes: the Accessibility element under a screen point. The app is
/// found by window (front to back through the on-screen window list, never
/// Sendpoint's own panels), then that app is hit-tested and the chain read
/// from the leaf up to its `AXWindow` in `stub_element.m` (one
/// `AXUIElementCopyMultipleAttributeValues` per node).

///|
#borrow(out, layers)
extern "C" fn cc_sp_window_pids_at(
  x : Double,
  y : Double,
  self_pid : Int32,
  out : FixedArray[Int32],
  layers : FixedArray[Int32],
  cap : Int32,
) -> Int32 = "mbt_sp_window_pids_at"

///|
extern "C" fn cc_sp_element_chain(
  pid : Int32,
  x : Double,
  y : Double,
  deadline_s : Double,
  full_depth : Int32,
  max_depth : Int32,
) -> Bytes = "mbt_sp_element_chain"

///|
/// Nodes read with every attribute; higher ancestors get only role, ids,
/// classes, URLs, title and frame (enough for the web area, its URL and the
/// window title).
let element_full_depth : Int32 = 8

///|
/// Longest chain read, leaf to window.
let element_max_depth : Int32 = 30

///|
/// Apps tried under the point, front to back: an overlay window that answers
/// with no element (a screen recorder's transparent sheet) passes the hit to
/// the next, and several can be stacked.
let element_max_apps : Int32 = 8

///|
/// The element under a point: the app's pid and name, and its Accessibility
/// chain (leaf first, ending at the `AXWindow` when reached).
pub(all) struct ElementHit {
  pid : Int32
  app : String
  chain : Array[@core.AxNode]
  /// Accessibility calls made, and wall time in ms, over every app tried.
  calls : Int32
  elapsed_ms : Double
}

///|
fn parse_ax_frame(s : String) -> @core.AxRect? {
  let parts : Array[StringView] = s.split(",").collect()
  guard parts.length() == 4 else { return None }
  let r : @core.AxRect = {
    x: @string.parse_double(parts[0]),
    y: @string.parse_double(parts[1]),
    w: @string.parse_double(parts[2]),
    h: @string.parse_double(parts[3]),
  } catch {
    _ => return None
  }
  if rect_valid(r) {
    Some(r)
  } else {
    None
  }
}

///|
fn parse_ax_node(rec : StringView) -> @core.AxNode? {
  let f : Array[String] = rec.split("\u{1f}").map(v => v.to_owned()).collect()
  guard f.length() == 15 else { return None }
  let classes : Array[String] = if f[10].is_empty() {
    []
  } else {
    f[10].split("\u{1d}").map(v => v.to_owned()).collect()
  }
  Some({
    role: f[0],
    subrole: f[1],
    role_description: f[2],
    description: f[3],
    title: f[4],
    value: f[5],
    placeholder: f[6],
    help: f[7],
    identifier: f[8],
    dom_id: f[9],
    classes,
    url: f[11],
    document: f[12],
    filename: f[13],
    frame: parse_ax_frame(f[14]),
  })
}

///|
/// `(status, calls, elapsed_ms, chain)` from the stub's serialized chain.
fn parse_element_chain(
  s : String,
) -> (Int32, Int32, Double, Array[@core.AxNode]) {
  let records : Array[StringView] = s.split("\u{1e}").collect()
  guard !records.is_empty() else { return (3, 0, 0.0, []) }
  let head : Array[StringView] = records[0].split("\u{1f}").collect()
  let status = @string.parse_int(head[0]) catch { _ => 3 }
  let calls = if head.length() > 1 {
    @string.parse_int(head[1]) catch {
      _ => 0
    }
  } else {
    0
  }
  let ms = if head.length() > 2 {
    @string.parse_double(head[2]) catch {
      _ => 0.0
    }
  } else {
    0.0
  }
  let chain : Array[@core.AxNode] = []
  for i in 1..<records.length() {
    if parse_ax_node(records[i]) is Some(n) {
      chain.push(n)
    }
  }
  (status, calls, ms, chain)
}

///|
/// Front-to-back pids of the windows under `(x, y)` (top-left global
/// coordinates), Sendpoint's own excluded.
pub fn sp_window_pids_at(x : Double, y : Double) -> Array[Int32] {
  window_owners_at(x, y).map(o => o.0)
}

///|
/// Front-to-back `(pid, window layer)` of the windows under `(x, y)`; see
/// `mbt_sp_window_pids_at` for the windows skipped.
fn window_owners_at(x : Double, y : Double) -> Array[(Int32, Int32)] {
  let self_pid = @Foundation.NSProcessInfo::process_info().process_identifier()
  let pids = FixedArray::make(element_max_apps, 0)
  let layers = FixedArray::make(element_max_apps, 0)
  let n = cc_sp_window_pids_at(x, y, self_pid, pids, layers, element_max_apps)
  Array::makei(n.max(0).min(element_max_apps), i => (pids[i], layers[i]))
}

///|
/// Whether a hit into an app whose window at the point sits above normal
/// windows (`layer` not 0) found no content there: it landed on the window
/// or app itself, so the window is a transparent overlay (a screen
/// recorder's sheet or click halo) and the hit belongs to the app below.
fn overlay_miss(layer : Int32, chain : Array[@core.AxNode]) -> Bool {
  layer != 0 &&
  (
    chain.is_empty() ||
    chain[0].role == "AXWindow" ||
    chain[0].role == "AXApplication"
  )
}

///|
fn app_name(pid : Int32) -> String {
  match
    @AppKit.NSRunningApplication::running_application_with_process_identifier(
      pid,
    ) {
    Some(app) => app.localized_name().unwrap_or("")
    None => ""
  }
}

///|
/// Whether a Chromium-family page answered with its web area but nothing in
/// it: the page's tree is not built until assistive mode is switched on.
fn chain_needs_enhanced_ui(chain : Array[@core.AxNode]) -> Bool {
  chain.length() > 0 && chain[0].role == "AXWebArea"
}

///|
/// Whether any node of `chain` has a frame (so an anchor can be drawn).
fn chain_usable(chain : Array[@core.AxNode]) -> Bool {
  chain.iter().any(n => n.frame is Some(_))
}

///|
/// The Accessibility element under `(x, y)` (top-left global coordinates), or
/// `None` when Accessibility is not granted, the point is over Sendpoint's
/// own windows, the menu bar or nothing, or no app answers within
/// `deadline_s`. Turns on `AXManualAccessibility` (Electron) once per pid,
/// and, with `allow_enhanced_ui`, `AXEnhancedUserInterface` for a Chromium
/// page whose tree is not built yet (restored on quit); the next hit-test
/// then sees the page.
///
/// `pid` hit-tests that app alone (read-only probes of a window that is not
/// in front).
pub fn sp_element_at(
  x : Double,
  y : Double,
  deadline_s : Double,
  allow_enhanced_ui~ : Bool = true,
  pid? : Int32,
) -> ElementHit? {
  guard @ApplicationServices.ax_check_process_trusted() else { return None }
  let self_pid = @Foundation.NSProcessInfo::process_info().process_identifier()
  let q = AxQuery::new(deadline_s)
  let mut calls = 0
  let t0 = @QuartzCore.ca_current_media_time()
  let owners = match pid {
    Some(p) if p != self_pid => [(p, 0)]
    Some(_) => []
    None => window_owners_at(x, y)
  }
  for owner in owners {
    let (pid, layer) = owner
    if q.expired() {
      break
    }
    let app_opt = @ApplicationServices.axui_element_create_application(pid) catch {
      _ => None
    }
    guard app_opt is Some(app) else { continue }
    let manual = app.with_raw(fn(raw_app) {
      set_ax_timeout(raw_app, ax_call_timeout_s)
      let (_, supported) = q.enable_manual_ax(raw_app, pid)
      supported
    })
    let left = q.deadline - @QuartzCore.ca_current_media_time()
    if left <= 0.0 {
      break
    }
    let (_, n, _, chain) = parse_element_chain(
      @utf8.decode_lossy(
        cc_sp_element_chain(
          pid, x, y, left, element_full_depth, element_max_depth,
        )[:],
      ),
    )
    calls += n
    if allow_enhanced_ui && chain_needs_enhanced_ui(chain) && !q.expired() {
      q.needs_enhanced_ui = true
      app.with_raw(fn(raw_app) {
        ignore(q.maybe_enable_enhanced_ui(raw_app, pid, self_pid, manual))
      })
    }
    if chain_usable(chain) && !overlay_miss(layer, chain) {
      return Some({
        pid,
        app: app_name(pid),
        chain,
        calls: calls + q.calls,
        elapsed_ms: (@QuartzCore.ca_current_media_time() - t0) * 1000.0,
      })
    }
  }
  None
}
