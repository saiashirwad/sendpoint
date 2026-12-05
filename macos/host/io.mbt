///|
/// Typed file I/O and macOS platform helpers.

///|
#derive(Eq, Debug)
pub suberror IoError {
  EmptyPath
  MkdirFailed(String)
  WriteFailed(String)
}

///|
pub impl Show for IoError with fn output(self, logger) {
  match self {
    EmptyPath => logger.write_string("empty path")
    MkdirFailed(p) => logger.write_string("failed to create directory '\{p}'")
    WriteFailed(p) => logger.write_string("failed to write file '\{p}'")
  }
}

///|
let temp_dir_seq : Ref[Int32] = { val: 0, }

///|
pub fn default_data_dir() -> String {
  "\{@Foundation.ns_home_directory()}/Library/Application Support/Sendpoint"
}

///|
pub fn default_config_path() -> String {
  let env_dict = @Foundation.NSProcessInfo::process_info().environment()
  let xdg_opt = env_dict.object_for_key(
    @Foundation.NSString::of("XDG_CONFIG_HOME"),
  )
  let base = match xdg_opt {
    Some(s) if !s.to_string().is_empty() => s.to_string()
    _ => "\{@Foundation.ns_home_directory()}/.config"
  }
  "\{base}/sendpoint/config.toml"
}

///|
fn parent_dir_of(path : String) -> String {
  let parts : Array[String] = []
  for p in path.split("/") {
    parts.push(p.to_owned())
  }
  guard parts.length() > 1 else { return "" }
  let buf : Array[String] = []
  for i in 0..<(parts.length() - 1) {
    buf.push(parts[i])
  }
  let joined = buf.join("/")
  if path.has_prefix("/") && !joined.has_prefix("/") {
    "/\{joined}"
  } else {
    joined
  }
}

///|
pub fn mkdir_p(path : String) -> Unit raise IoError {
  guard !path.is_empty() else { raise EmptyPath }
  let fm = @Foundation.NSFileManager::default_manager()
  fm.create_directory_at_path_with_intermediate_directories(path, true) catch {
    _ => raise MkdirFailed(path)
  }
}

///|
pub fn read_text_file(path : String) -> String? {
  guard !path.is_empty() else { return None }
  let fm = @Foundation.NSFileManager::default_manager()
  guard fm.file_exists_at_path(path) else { return None }
  match @Foundation.NSData::data_with_contents_of_file(path) {
    Some(data) => Some(@utf8.decode_lossy(data.to_bytes()[:]))
    None => None
  }
}

///|
/// Atomically write UTF-8 text to `path`, skipping the write if disk content
/// already matches. Raises `IoError` on failure instead of silently succeeding.
pub fn write_text_atomic(path : String, content : String) -> Unit raise IoError {
  guard !path.is_empty() else { raise EmptyPath }
  let raw = @utf8.encode(content)
  let new_data = @Foundation.NSData::data_with_bytes(
    raw,
    length=raw.length().to_uint64(),
  )
  if @Foundation.NSData::data_with_contents_of_file(path) is Some(existing) &&
    existing.is_equal_to_data(new_data) {
    return
  }
  let parent = parent_dir_of(path)
  if !parent.is_empty() {
    mkdir_p(parent)
  }
  guard new_data.write_to_file(path, atomically=true) else {
    raise WriteFailed(path)
  }
}

///|
pub fn file_mtime_ms(path : String) -> Int64 {
  guard !path.is_empty() else { return -1L }
  let fm = @Foundation.NSFileManager::default_manager()
  guard fm.file_exists_at_path(path) else { return -1L }
  let key = @Foundation.ns_file_modification_date().unwrap_or(
    "NSFileModificationDate",
  )
  let attrs = fm.attributes_of_item_at_path(path) catch { _ => return -1L }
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
pub fn mkdtemp(prefix : String) -> String raise IoError {
  temp_dir_seq.val += 1
  let ts = (@Foundation.NSDate::new().time_interval_since1970() * 1000.0).to_int64()
  let base = @Foundation.ns_temporary_directory()
  let sep = if base.has_suffix("/") { "" } else { "/" }
  let path = "\{base}\{sep}\{prefix}-\{ts}-\{temp_dir_seq.val}"
  mkdir_p(path)
  path
}

///|
pub fn rm_rf(path : String) -> Unit {
  guard !path.is_empty() else { return }
  let fm = @Foundation.NSFileManager::default_manager()
  fm.remove_item_at_path(path) catch {
    _ => ()
  }
}

///|
pub fn open_in_editor(path : String) -> Unit {
  guard !path.is_empty() else { return }
  let ws = @AppKit.NSWorkspace::shared_workspace()
  let file_url = @Foundation.NSURL::file_url_with_path(path)
  let app_url = ws
    .url_for_application_to_open_url(file_url)
    .unwrap_or(
      @Foundation.NSURL::file_url_with_path("/System/Applications/TextEdit.app"),
    )
  let urls = @Foundation.NSArrayOf::from_array([file_url])
  let cfg = @AppKit.NSWorkspaceOpenConfiguration::configuration()
  ws.open_urls_with_application_at_url_configuration(urls, app_url, cfg, fn(
    _app,
    _err,
  ) {
    ()
  })
}

///|
pub fn open_accessibility_settings() -> Unit {
  if @Foundation.NSURL::url_with_string(
      "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility",
    )
    is Some(url) {
    ignore(@AppKit.NSWorkspace::shared_workspace().open_url(url))
  }
}

///|
pub fn open_microphone_settings() -> Unit {
  if @Foundation.NSURL::url_with_string(
      "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone",
    )
    is Some(url) {
    ignore(@AppKit.NSWorkspace::shared_workspace().open_url(url))
  }
}
