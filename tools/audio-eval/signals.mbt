///|
/// Every sound here is synthetic: arithmetic, or macOS `say` voices.

///|
let mic_rate : Int32 = 48000

///|
let voices : ReadOnlyArray[String] = ["Samantha", "Daniel", "Karen", "Rishi"]

///|
/// Sibilant-heavy, since aliasing hits fricatives first. No digits or words
/// with two common spellings, so word errors are about hearing.
let sentences : ReadOnlyArray[String] = [
  "Please check the sixth section and wish them success.", "The session list should show fewer suggestions.",
  "Do not delete the notes that have not synced yet.", "Merge the two fields and then refresh the page.",
  "This switch uses a short delay which seems risky.", "Move the microphone settings into a separate package.",
  "She says the fixes ship this Thursday.", "Can we keep the first message visible while the rest loads?",
]

///|
struct Clip {
  voice : String
  text : String
  /// 48 kHz mono, trimmed to the speech.
  pcm : FixedArray[Float]
}

///|
fn rms(pcm : ArrayView[Float]) -> Double {
  let mut sum = 0.0
  for x in pcm {
    let x = x.to_double()
    sum += x * x
  }
  (sum / pcm.length().max(1).to_double()).sqrt()
}

///|
fn db(ratio : Double) -> Double {
  20.0 * @math.log10(ratio.max(1.0e-10))
}

///|
/// Cut the silence `say` puts around a clip, so that word gaps and speech edges
/// in a built take are known. 10 ms frames over -50 dBFS count as speech.
fn trim(pcm : FixedArray[Float]) -> FixedArray[Float] {
  let frame = mic_rate / 100
  let mut first = pcm.length()
  let mut last = 0
  for at = 0; at + frame <= pcm.length(); at = at + frame {
    if db(rms(pcm[at:at + frame])) > -50.0 {
      first = first.min(at)
      last = at + frame
    }
  }
  FixedArray::makei((last - first).max(0), i => pcm[first + i])
}

///|
async fn make_clips(dir : String) -> Array[Clip] {
  let clips = []
  for voice in voices {
    for i, text in sentences {
      let path = "\{dir}/\{voice}-\{i}.wav"
      ignore(
        @process.run("say", [
          "-v", voice, "-o", path, "--data-format=LEF32@48000", text,
        ]),
      )
      let audio = @WebAudio.decode_wav_bytes(@fs.read_binary(path)[:])
      clips.push({ voice, text, pcm: trim(audio.get_channel_data(0)), })
    }
  }
  clips
}

///|
/// Deterministic noise in [-1, 1).
struct Noise {
  mut state : UInt64
}

///|
fn Noise::next(self : Noise) -> Double {
  self.state = self.state * 6364136223846793005UL + 1442695040888963407UL
  (self.state >> 33).to_double() / 1073741824.0 - 1.0
}

///|
fn mix(pcm : FixedArray[Float], add : (Int32) -> Double) -> FixedArray[Float] {
  FixedArray::makei(pcm.length(), i => {
    Float::from_double(pcm[i].to_double() + add(i))
  })
}

///|
fn tone(
  freq : Double,
  amplitude : Double,
  rate : Int32,
  frames : Int32,
) -> FixedArray[Float] {
  let w = 2.0 * @math.PI * freq / rate.to_double()
  FixedArray::makei(frames, i => {
    Float::from_double(amplitude * @math.sin(w * i.to_double()))
  })
}

///|
enum Condition {
  Clean
  /// White noise across the whole 24 kHz band.
  Hiss(Double)
  /// A steady tone above 8 kHz, as from a power supply.
  Whine(Double)
}

///|
fn Condition::name(self : Condition) -> String {
  match self {
    Clean => "clean"
    Hiss(snr) => "hiss, \{fixed(snr, 0)} dB SNR"
    Whine(level) => "15 kHz whine, \{fixed(level, 0)} dBFS"
  }
}

///|
fn Condition::apply(
  self : Condition,
  pcm : FixedArray[Float],
) -> FixedArray[Float] {
  match self {
    Clean => pcm
    Hiss(snr) => {
      // Uniform noise of amplitude a has RMS a / sqrt(3).
      let a = rms(pcm[:]) * @math.pow(10.0, -snr / 20.0) * 3.0.sqrt()
      let noise = Noise::{ state: 7UL, }
      mix(pcm, _ => a * noise.next())
    }
    Whine(level) => {
      let a = @math.pow(10.0, level / 20.0) * 2.0.sqrt()
      let w = 2.0 * @math.PI * 15000.0 / mic_rate.to_double()
      mix(pcm, i => a * @math.sin(w * i.to_double()))
    }
  }
}

///|
/// A dictation take whose speech edges and part texts are known.
struct Take {
  name : String
  /// 48 kHz mono.
  pcm : FixedArray[Float]
  /// Where each sentence is, in 16 kHz samples.
  speech : Array[@detect.Span]
  texts : Array[String]
}

///|
fn build_take(
  name : String,
  clips : ArrayView[Clip],
  gaps_ms : ArrayView[Int32],
  tail_ms~ : Int32 = 600,
  gain~ : Double = 1.0,
) -> Take {
  let out : Array[Float] = Array::make(mic_rate / 2, 0.0)
  let speech : Array[@detect.Span] = []
  for i, clip in clips {
    let start = out.length() / 3
    for x in clip.pcm {
      out.push(Float::from_double(x.to_double() * gain))
    }
    speech.push({ start, end: out.length() / 3, })
    let gap = if i + 1 == clips.length() {
      tail_ms
    } else {
      gaps_ms[i % gaps_ms.length()]
    }
    for _ in 0..<(gap * mic_rate / 1000) {
      out.push(0.0)
    }
  }
  {
    name,
    pcm: FixedArray::from_array(out),
    speech,
    texts: clips.map(c => c.text),
  }
}

///|
/// A room floor. `say` renders digital silence between sentences, which no
/// microphone does.
fn Take::with_floor(self : Take, dbfs : Double) -> Take {
  let a = @math.pow(10.0, dbfs / 20.0) * 3.0.sqrt()
  let noise = Noise::{ state: 11UL, }
  { ..self, pcm: mix(self.pcm, _ => a * noise.next()), }
}

///|
/// Short decaying noise bursts: a keyboard, with nobody speaking.
fn keyboard(seconds : Int32) -> FixedArray[Float] {
  let noise = Noise::{ state: 5UL, }
  FixedArray::makei(seconds * mic_rate, i => {
    let t = (i % (mic_rate * 18 / 100)).to_double() / mic_rate.to_double()
    Float::from_double(0.3 * @math.exp(-t * 400.0) * noise.next())
  })
}

///|
/// FNV-1a over the sample bits, to tell whether two runs heard the same audio.
fn fingerprint(clips : ArrayView[Clip]) -> String {
  let mut h = 14695981039346656037UL
  for clip in clips {
    for x in clip.pcm {
      h = (h ^ x.reinterpret_as_uint().to_uint64()) * 1099511628211UL
    }
  }
  h.to_string(radix=16)
}
