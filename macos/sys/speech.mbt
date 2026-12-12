///|
/// Sendpoint owns filesystem policy. The bundled frameworks take precedence
/// over development fallbacks unless an explicit library override is set.
pub fn speech_cache() -> @speech.Cache {
  let bundled = @Foundation.NSBundle::main_bundle().private_frameworks_path()
  let fm = @Foundation.NSFileManager::default_manager()
  let library = match @env.get_env_var("SENDPOINT_SHERPA_DYLIB") {
    Some(file) if file.rev_split_once("/") is Some((dir, _)) => dir.to_owned()
    _ =>
      match bundled {
        Some(dir) if fm.file_exists_at_path(dir + "/libsherpa-onnx-c-api.dylib") =>
          dir
        _ =>
          if fm.file_exists_at_path(
              "vendor/sherpa-onnx/lib/libsherpa-onnx-c-api.dylib",
            ) {
            "vendor/sherpa-onnx/lib"
          } else {
            "dist/Sendpoint.app/Contents/Frameworks"
          }
      }
  }
  {
    library,
    root: @Foundation.ns_home_directory() +
    "/Library/Caches/app.sendpoint/models",
  }
}

///|
pub fn speech_marks(frames : ArrayView[Int32]) -> Array[Int32] {
  frames
  .iter()
  .map(n => {
    n.max(0).min(2147483647 / @detect.voice_frame_samples) *
    @detect.voice_frame_samples
  })
  .collect()
}
