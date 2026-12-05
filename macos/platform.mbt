let temp_dir_seq : Ref[Int] = { val: 0 }

///|
pub fn sp_default_data_dir() -> String {
  @Foundation.ns_home_directory() + "/Library/Application Support/Sendpoint"
}

///|
pub fn sp_default_config_path() -> String {
  let env_dict = @Foundation.NSProcessInfo::process_info().environment()
  let xdg_opt = env_dict.object_for_key(@Foundation.NSString::of("XDG_CONFIG_HOME"))
  let base = match xdg_opt {
    Some(s) if !s.to_string().is_empty() => s.to_string()
    _ => @Foundation.ns_home_directory() + "/.config"
  }
  base + "/sendpoint/config.toml"
}

///|
fn parent_dir_of(path : String) -> String {
  let parts : Array[String] = []
  for p in path.split("/") {
    parts.push(p.to_owned())
  }
  if parts.length() <= 1 {
    return ""
  }
  let buf : Array[String] = []
  for i = 0; i < parts.length() - 1; i = i + 1 {
    buf.push(parts[i])
  }
  let joined = buf.join("/")
  if path.has_prefix("/") && !joined.has_prefix("/") {
    "/" + joined
  } else {
    joined
  }
}

///|
pub fn sp_mkdir_p(path : String) -> Bool {
  if path.is_empty() {
    return false
  }
  let fm = @Foundation.NSFileManager::default_manager()
  try {
    fm.create_directory_at_path_with_intermediate_directories(path, true)
    true
  } catch {
    _ => false
  }
}

///|
pub fn sp_read_text_file(path : String) -> String? {
  if path.is_empty() {
    return None
  }
  let fm = @Foundation.NSFileManager::default_manager()
  if !fm.file_exists_at_path(path) {
    return None
  }
  match @Foundation.NSData::data_with_contents_of_file(path) {
    Some(data) => Some(@utf8.decode_lossy(data.to_bytes()[:]))
    None => None
  }
}

///|
pub fn sp_write_text_atomic(path : String, content : String) -> Bool {
  if path.is_empty() {
    return false
  }
  let raw = @utf8.encode(content)
  let new_data = @Foundation.NSData::data_with_bytes(raw, length=raw.length().to_uint64())
  match @Foundation.NSData::data_with_contents_of_file(path) {
    Some(existing) =>
      if existing.is_equal_to_data(new_data) {
        return true
      }
    None => ()
  }
  let parent = parent_dir_of(path)
  if !parent.is_empty() {
    ignore(sp_mkdir_p(parent))
  }
  new_data.write_to_file(path, atomically=true)
}

///|
pub fn sp_file_mtime_ms(path : String) -> Int64 {
  if path.is_empty() {
    return -1L
  }
  let fm = @Foundation.NSFileManager::default_manager()
  if !fm.file_exists_at_path(path) {
    return -1L
  }
  let key = @Foundation.ns_file_modification_date().unwrap_or("NSFileModificationDate")
  let attrs = try {
    fm.attributes_of_item_at_path(path)
  } catch {
    _ => return -1L
  }
  match attrs.object_for_key(@Foundation.NSString::of(key)) {
    Some(obj) =>
      match @Foundation.NSDate::cast(obj) {
        Some(d) => (d.time_interval_since1970() * 1000.0).to_int64()
        None => -1L
      }
    None => -1L
  }
}

///|
pub fn sp_mkdtemp(prefix : String) -> String? {
  temp_dir_seq.val = temp_dir_seq.val + 1
  let ts = (@Foundation.NSDate::new().time_interval_since1970() * 1000.0).to_int64()
  let base = @Foundation.ns_temporary_directory()
  let sep = if base.has_suffix("/") { "" } else { "/" }
  let path = base + sep + prefix + "-" + ts.to_string() + "-" + temp_dir_seq.val.to_string()
  if sp_mkdir_p(path) {
    Some(path)
  } else {
    None
  }
}

///|
pub fn sp_rm_rf(path : String) -> Unit {
  if path.is_empty() {
    return
  }
  let fm = @Foundation.NSFileManager::default_manager()
  try {
    fm.remove_item_at_path(path)
  } catch {
    _ => ()
  }
}

///|
pub fn sp_open_in_editor(path : String) -> Unit {
  if path.is_empty() {
    return
  }
  let ws = @AppKit.NSWorkspace::shared_workspace()
  let file_url = @Foundation.NSURL::file_url_with_path(path)
  let app_url = ws.url_for_application_to_open_url(file_url).unwrap_or(
    @Foundation.NSURL::file_url_with_path("/System/Applications/TextEdit.app"),
  )
  let urls = @Foundation.NSArrayOf::from_array([file_url])
  let cfg = @AppKit.NSWorkspaceOpenConfiguration::configuration()
  ws.open_urls_with_application_at_url_configuration(urls, app_url, cfg, fn(_app, _err) {
    ()
  })
}

///|
pub fn sp_open_accessibility_settings() -> Unit {
  match
    @Foundation.NSURL::url_with_string(
      "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility",
    ) {
    Some(url) => ignore(@AppKit.NSWorkspace::shared_workspace().open_url(url))
    None => ()
  }
}
