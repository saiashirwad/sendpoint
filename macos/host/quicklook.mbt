///|
/// Native macOS Quick Look (`QLPreviewPanel`) controller for multi-frame
/// attachment previews without leaving Sendpoint for Preview.app.

///|
priv struct QuickLookState {
  mut paths : Array[String]
  mut urls : Array[@Foundation.NSURL]
  mut data_source : @QuickLookUI.QLPreviewPanelDataSource?
  mut on_select : ((String?) -> Unit)?
  mut kvo_sub : @Objc2Runtime.Subscription?
  mut close_sub : @Objc2Runtime.Subscription?
  mut last_notified : String?
}

///|
let ql_state : QuickLookState = {
  paths: [],
  urls: [],
  data_source: None,
  on_select: None,
  kvo_sub: None,
  close_sub: None,
  last_notified: None,
}

///|
fn ql_emit_selection(path : String?) -> Unit {
  if ql_state.last_notified == path {
    return
  }
  ql_state.last_notified = path
  if ql_state.on_select is Some(cb) {
    cb(path)
  }
}

///|
fn ql_sync_from_panel(panel : @QuickLookUI.QLPreviewPanel) -> Unit {
  if !panel.as_nswindow().is_visible() {
    ql_emit_selection(None)
    return
  }
  let idx = panel.current_preview_item_index().to_int()
  if idx >= 0 && idx < ql_state.paths.length() {
    ql_emit_selection(Some(ql_state.paths[idx]))
  } else {
    ql_emit_selection(None)
  }
}

///|
fn ensure_ql_observers(panel : @QuickLookUI.QLPreviewPanel) -> Unit {
  if ql_state.kvo_sub is None {
    ql_state.kvo_sub = Some(
      panel
      .as_nsobject()
      .observe_key_path("currentPreviewItemIndex", fn(_) {
        ql_sync_from_panel(panel)
      }),
    )
  }
  if ql_state.close_sub is None {
    let close_name = @AppKit.ns_window_will_close_notification().unwrap_or(
      "NSWindowWillCloseNotification",
    )
    ql_state.close_sub = Some(
      @Foundation.NSNotificationCenter::default_center().on_notification(
        close_name,
        object=panel.as_nswindow().as_nsobject(),
        fn(_) { ql_emit_selection(None) },
      ),
    )
  }
}

///|
fn ensure_ql_data_source() -> @QuickLookUI.QLPreviewPanelDataSource? {
  if ql_state.data_source is Some(ds) {
    return Some(ds)
  }
  let decl = @Objc2Runtime.ClassDecl::anonymous()
    |> @QuickLookUI.QLPreviewPanelDataSource::on_number_of_preview_items_in_preview_panel(fn(
        _self,
        _panel,
      ) {
        ql_state.urls.length().to_int64()
      },
    )
    |> @QuickLookUI.QLPreviewPanelDataSource::on_preview_item_at_index(fn(
      _self,
      _panel,
      index,
    ) {
      let i = index.to_int()
      if i >= 0 && i < ql_state.urls.length() {
        Some(
          @QuickLookUI.QLPreviewItem::from_object(ql_state.urls[i].as_object()),
        )
      } else {
        None
      }
    })
  match decl.instance() {
    Some(obj) => {
      let ds = @QuickLookUI.QLPreviewPanelDataSource::from_object(obj)
      ql_state.data_source = Some(ds)
      Some(ds)
    }
    None => None
  }
}

///|
fn ql_begin_control(panel : @QuickLookUI.QLPreviewPanel) -> Unit {
  if ensure_ql_data_source() is Some(ds) {
    ensure_ql_observers(panel)
    panel.set_data_source(ds)
    panel.reload_data()
  }
}

///|
fn ql_end_control(_panel : @QuickLookUI.QLPreviewPanel) -> Unit {
  ql_state.paths = []
  ql_state.urls = []
  ql_emit_selection(None)
}

///|
fn ql_is_visible() -> Bool {
  if !@QuickLookUI.QLPreviewPanel::shared_preview_panel_exists() {
    return false
  }
  match @QuickLookUI.QLPreviewPanel::shared_preview_panel() {
    Some(p) => p.as_nswindow().is_visible()
    None => false
  }
}

///|
fn ql_close_if_open() -> Unit {
  ql_emit_selection(None)
  if !@QuickLookUI.QLPreviewPanel::shared_preview_panel_exists() {
    return
  }
  if @QuickLookUI.QLPreviewPanel::shared_preview_panel() is Some(p) {
    if p.as_nswindow().is_visible() {
      p.as_nswindow().order_out()
    }
  }
}

///|
/// Present macOS Quick Look for `paths`, starting at `initial_index`.
/// Missing paths are skipped; returns `false` when no readable file exists.
fn ql_show_paths(
  card_win : @AppKit.NSWindow,
  paths : Array[String],
  initial_index : Int32,
  on_select~ : (String?) -> Unit,
) -> Bool {
  let fm = @Foundation.NSFileManager::default()
  let valid_paths : Array[String] = []
  let urls : Array[@Foundation.NSURL] = []
  let mut target_idx : Int32 = 0
  for i, p in paths {
    if !p.is_empty() && fm.file_exists_at_path(p) {
      if i == initial_index {
        target_idx = urls.length()
      }
      valid_paths.push(p)
      urls.push(@Foundation.NSURL::file_url_with_path(p))
    }
  }
  guard !urls.is_empty() else { return false }
  ql_state.paths = valid_paths
  ql_state.urls = urls
  ql_state.on_select = Some(on_select)
  guard @QuickLookUI.QLPreviewPanel::shared_preview_panel() is Some(panel) else {
    return false
  }
  guard ensure_ql_data_source() is Some(ds) else { return false }
  ensure_ql_observers(panel)
  card_win.make_key_and_order_front()
  panel.update_controller()
  panel.set_data_source(ds)
  panel.reload_data()
  panel.set_current_preview_item_index(target_idx.to_int64())
  let pwin = panel.as_nswindow()
  pwin.set_level(4L) // Float above the level-3 Sendpoint card
  pwin.set_collection_behavior(
    @AppKit.NSWindowCollectionBehavior::can_join_all_spaces() |
    @AppKit.NSWindowCollectionBehavior::full_screen_auxiliary(),
  )
  @AppKit.ns_app().activate()
  pwin.make_key_and_order_front()
  ql_emit_selection(Some(valid_paths[target_idx]))
  true
}
