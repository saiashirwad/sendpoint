///|
/// How long a take keeps recording after its key is released (Hex's adaptive
/// release tail). The capture supplies one DC-removed level per 20 ms frame of
/// 16 kHz audio; each frame is judged against an adaptive noise floor. The
/// tail is 200 ms, shrinks toward 40 ms when the release follows verified
/// quiet, and grows up to 600 ms while speech carries on past it.

///|
/// Samples in one 20 ms frame of 16 kHz audio.
pub let voice_frame_samples : Int32 = 320

///|
/// Milliseconds in one frame.
pub let voice_frame_ms : Int32 = 20

///|
/// Base tail: 200 ms.
let tail_base_frames : Int32 = 10

///|
/// Longest tail while speech continues: 600 ms.
let tail_max_frames : Int32 = 30

///|
/// Shortest tail after verified quiet: 40 ms of fresh audio.
let tail_min_frames : Int32 = 2

///|
/// Extra wait for the microphone to deliver a tail before finishing with what
/// arrived.
let tail_delivery_grace_ms : Int32 = 100

///|
/// Speech frames (100 ms) that must lead up to the base tail's end for the
/// tail to grow.
let tail_speech_frames : Int32 = 5

///|
/// Non-speech frames (160 ms) in a row that end a grown tail.
let tail_quiet_frames : Int32 = 8

///|
/// Longest gap (40 ms) inside a run of speech, a syllable break.
let tail_speech_gap_frames : Int32 = 2

///|
/// Quiet frames (60 ms) right before the release needed to shorten the tail.
let quiet_before_release : Int32 = 3

///|
/// A take shorter than 250 ms before its release never shortens its tail: too
/// little audio to tell a finished phrase from a breath.
let minimum_quiet_credit_frames : Int32 = 13

///|
let speech_margin_db : Double = 12.0

///|
let quiet_margin_db : Double = 4.0

///|
let minimum_speech_db : Double = -55.0

///|
let quiet_minimum_db : Double = -70.0

///|
let lowest_floor_db : Double = -90.0

///|
/// About 3 dB per second at 50 frames per second.
let floor_rise_db_per_frame : Double = 0.06

///|
/// One frame against the noise floor: quiet, speech, or neither.
priv struct FrameClass {
  quiet : Bool
  speech : Bool
}

///|
/// Classify each frame level against a floor that starts at the first frame,
/// falls at once, and rises slowly, so word gaps cannot drag it up to speech.
fn classify_frames(levels_db : ArrayView[Double]) -> Array[FrameClass] {
  let out : Array[FrameClass] = []
  let mut floor : Double? = None
  for level in levels_db {
    let f = match floor {
      Some(f) if level >= f => f + floor_rise_db_per_frame
      _ => level.max(lowest_floor_db)
    }
    floor = Some(f)
    out.push({
      quiet: level <=
      (f.max(lowest_floor_db) + quiet_margin_db).max(quiet_minimum_db),
      speech: level > (f + speech_margin_db).max(minimum_speech_db),
    })
  }
  out
}

///|
fn is_speech(frames : Array[FrameClass], i : Int32) -> Bool {
  i >= 0 && i < frames.length() && frames[i].speech
}

///|
/// Missing frames are never quiet.
fn is_quiet(frames : Array[FrameClass], i : Int32) -> Bool {
  i >= 0 && i < frames.length() && frames[i].quiet
}

///|
/// Whether speech runs up to frame `end` (exclusive): at least
/// `tail_speech_frames` speech frames lead up to it, with no gap longer than a
/// syllable's.
fn talking_until(frames : Array[FrameClass], end : Int32) -> Bool {
  let mut speech = 0
  let mut gap = 0
  let mut i = end
  while i > 0 {
    i -= 1
    if is_speech(frames, i) {
      speech += 1
      gap = 0
      if speech >= tail_speech_frames {
        return true
      }
    } else {
      gap += 1
      if gap > tail_speech_gap_frames {
        return false
      }
    }
  }
  false
}

///|
/// The first frame at or after `from` that ends `tail_quiet_frames`
/// non-speech frames in a row.
fn quiet_end(frames : Array[FrameClass], from : Int32) -> Int32? {
  let mut quiet = 0
  for i in from..<frames.length() {
    if is_speech(frames, i) {
      quiet = 0
    } else {
      quiet += 1
      if quiet == tail_quiet_frames {
        return Some(i + 1)
      }
    }
  }
  None
}

///|
/// A shortened tail when the release follows verified quiet: every frame from
/// the release through the shortened deadline must be quiet too.
fn quiet_release_tail(
  frames : Array[FrameClass],
  press : Int32,
  release : Int32,
) -> Int32? {
  guard frames.iter().any(fn(f) { f.speech }) &&
    release - press >= minimum_quiet_credit_frames else {
    return None
  }
  let mut quiet = 0
  while quiet < tail_base_frames && is_quiet(frames, release - 1 - quiet) {
    quiet += 1
  }
  guard quiet >= quiet_before_release else { return None }
  let tail = (tail_base_frames - quiet).max(tail_min_frames)
  // Include the frame holding the deadline.
  let end = release + tail + 1
  guard end <= frames.length() else { return None }
  for i in release..<end {
    guard is_quiet(frames, i) else { return None }
  }
  Some(tail)
}

///|
/// The tail decided from the audio so far, or `Waiting` for more.
priv enum TailDecision {
  Waiting(growing~ : Bool)
  Through(Int32)
}

///|
fn decide_tail(
  frames : Array[FrameClass],
  press : Int32,
  release : Int32,
) -> TailDecision {
  if quiet_release_tail(frames, press, release) is Some(tail) {
    return Through(tail)
  }
  let base = release + tail_base_frames
  let heard = frames.length()
  guard heard >= base else { return Waiting(growing=false) }
  guard talking_until(frames, base) else { return Through(tail_base_frames) }
  match quiet_end(frames, base) {
    Some(end) =>
      Through((end - release).max(tail_base_frames).min(tail_max_frames))
    None if heard >= release + tail_max_frames => Through(tail_max_frames)
    None => Waiting(growing=true)
  }
}

///|
/// Frames of audio to keep after the release frame, or `None` while the tail
/// still needs audio. `levels_db` holds one DC-removed level per 20 ms frame of
/// the take so far (pre-roll included); `press` and `release` are the frames
/// where the key went down and up; `waited_ms` is the time since the release.
/// A wait past the tail's bound plus a delivery grace finishes with the bound.
///
/// ```mbt check
/// test {
///   // Silence: the base 200 ms tail once enough audio has arrived.
///   let quiet = FixedArray::make(40, -80.0)
///   let early = @core.release_tail_frames(
///     quiet[:5],
///     press=0,
///     release=4,
///     waited_ms=0,
///   )
///   assert_eq(early, None)
///   let base = @core.release_tail_frames(
///     quiet[:],
///     press=0,
///     release=4,
///     waited_ms=200,
///   )
///   assert_eq(base, Some(10))
/// }
/// ```
pub fn release_tail_frames(
  levels_db : ArrayView[Double],
  press~ : Int32,
  release~ : Int32,
  waited_ms~ : Int32,
) -> Int32? {
  match decide_tail(classify_frames(levels_db), press, release) {
    Through(tail) => Some(tail)
    Waiting(growing~) => {
      let bound = if growing { tail_max_frames } else { tail_base_frames }
      if waited_ms >= bound * voice_frame_ms + tail_delivery_grace_ms {
        Some(bound)
      } else {
        None
      }
    }
  }
}
