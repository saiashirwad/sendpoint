///|
/// Typed file I/O and macOS platform helpers.

///|
#derive(Eq, Debug)
pub suberror IoError {
  MkdirFailed(String)
}

///|
pub impl Show for IoError with fn output(self, logger) {
  match self {
    MkdirFailed(p) => logger.write_string("failed to create directory '\{p}'")
  }
}

///|
pub fn default_data_dir() -> String {
  "\{@Foundation.ns_home_directory()}/Library/Application Support/Sendpoint"
}

///|
pub fn mkdir_p(path : String) -> Unit raise IoError {
  let fm = @Foundation.NSFileManager::default_manager()
  fm.create_directory_at_path_with_intermediate_directories(path, true) catch {
    _ => raise MkdirFailed(path)
  }
}

///|
pub fn read_text_file(path : String) -> String? {
  guard !path.is_empty() else { return None }
  match @Foundation.NSData::data_with_contents_of_file(path) {
    Some(data) => Some(@utf8.decode_lossy(data.to_bytes()[:]))
    None => None
  }
}

///|
pub fn mkdtemp(prefix : String) -> String raise IoError {
  let ts = (@Foundation.NSDate::new().time_interval_since1970() * 1000.0).to_int64()
  let base = @Foundation.ns_temporary_directory()
  let sep = if base.has_suffix("/") { "" } else { "/" }
  let path = "\{base}\{sep}\{prefix}-\{ts}"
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
/// Open one pane of Privacy & Security in System Settings.
pub fn open_privacy_settings(pane : String) -> Unit {
  if @Foundation.NSURL::url_with_string(
      "x-apple.systempreferences:com.apple.preference.security?Privacy_\{pane}",
    )
    is Some(url) {
    ignore(@AppKit.NSWorkspace::shared_workspace().open_url(url))
  }
}
