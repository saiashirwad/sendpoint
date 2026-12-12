///|
#borrow(pcm, meters)
extern "C" fn tap_take(
  pcm : FixedArray[Float],
  rate : Int32,
  channels : Int32,
  chunk : Int32,
  best : Int32,
  meters : FixedArray[Double],
) -> FixedArray[Float] = "audio_eval_tap_take"

///|
/// The reader behind `--transcribe-wav`.
#borrow(path)
extern "C" fn audio_file(path : Bytes) -> FixedArray[Float] = "mbt_speech_mac_audio_file"

///|
/// 20 ms levels of the take `tap_take` last recorded.
#borrow(out)
extern "C" fn frame_levels(out : FixedArray[Double], cap : Int32) -> Int32 = "mbt_speech_mac_speech_frame_levels"

///|
/// Milliseconds, monotonic.
extern "C" fn now() -> Double = "mbt_speech_now"

///|
/// SpeechSherpa's engine. Its MoonBit wrapper exposes no detector on its own and
/// takes no outside spans, so the evaluation calls the same C entry points.
type Engine

///|
#borrow(lib, folder, vad)
extern "C" fn speech_open(
  lib : Bytes,
  folder : Bytes,
  vad : Bytes,
  qwen : Int32,
  boost : Double,
) -> Engine = "speech_open"

///|
#borrow(h)
extern "C" fn speech_status(h : Engine) -> Int32 = "speech_status"

///|
#borrow(h)
extern "C" fn speech_close(h : Engine) -> Unit = "speech_close"

///|
#borrow(h, path)
extern "C" fn speech_wave(h : Engine, path : Bytes) -> FixedArray[Float] = "speech_wave"

///|
#borrow(h, pcm)
extern "C" fn speech_detect(
  h : Engine,
  pcm : FixedArray[Float],
) -> FixedArray[Int32] = "speech_detect"

///|
#borrow(h, pcm, hints)
extern "C" fn speech_decode(
  h : Engine,
  pcm : FixedArray[Float],
  start : Int32,
  end : Int32,
  extra : Int32,
  hints : Bytes,
) -> Int32 = "speech_decode"

///|
#borrow(h)
extern "C" fn speech_text(h : Engine, index : Int32) -> Bytes = "speech_text"

///|
fn cstr(s : String) -> Bytes {
  @utf8.encode(s + "\u{00}")
}

///|
/// Sherpa's library directory and the app's model cache. Nothing is downloaded.
struct Assets {
  library : String
  models : String
}

///|
fn Assets::vad(self : Assets) -> String {
  self.models + "/silero_vad.onnx"
}

///|
fn Assets::folder(self : Assets, model : @core.VoiceModel) -> String {
  "\{self.models}/\{model.id()}"
}

///|
fn Assets::open(
  self : Assets,
  model : @core.VoiceModel,
) -> Engine raise Failure {
  let h = speech_open(
    cstr(self.library),
    cstr(self.folder(model)),
    cstr(self.vad()),
    if model == Qwen3 {
      1
    } else {
      0
    },
    0.0,
  )
  let status = speech_status(h)
  if status != 0 {
    fail(
      "\{model.id()} did not open (status \{status}); is it in \{self.models}?",
    )
  }
  h
}
