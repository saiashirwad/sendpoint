///|
/// Files the readers are tried on. `data_size` overrides the size field the way
/// a writer that never seeks back leaves it.
struct WavCase {
  name : String
  tag : Int32
  bits : Int32
  channels : Int32
  extensible : Bool
  odd_chunk : Bool
  data_size : UInt32?
}

///|
fn WavCase::pcm(
  name : String,
  tag~ : Int32 = 1,
  bits~ : Int32 = 16,
  channels~ : Int32 = 1,
  extensible~ : Bool = false,
  odd_chunk~ : Bool = false,
  data_size? : UInt32,
) -> WavCase {
  { name, tag, bits, channels, extensible, odd_chunk, data_size, }
}

///|
fn put(out : Array[Byte], value : UInt64, bytes : Int32) -> Unit {
  for i in 0..<bytes {
    out.push((value >> (8 * i)).to_byte())
  }
}

///|
fn put_tag(out : Array[Byte], tag : Bytes) -> Unit {
  for b in tag {
    out.push(b)
  }
}

///|
/// One channel of `mono`, then silence in any others, at 16 kHz.
fn WavCase::bytes(self : WavCase, mono : ArrayView[Float]) -> Bytes {
  let data : Array[Byte] = []
  for x in mono {
    for c in 0..<self.channels {
      let x = if c == 0 { x.to_double() } else { 0.0 }
      if self.tag == 3 && self.bits == 64 {
        put(data, x.reinterpret_as_uint64(), 8)
      } else if self.tag == 3 {
        put(data, Float::from_double(x).reinterpret_as_uint().to_uint64(), 4)
      } else if self.bits == 8 {
        put(data, ((x * 128.0).round().to_int() + 128).to_uint64(), 1)
      } else {
        let peak = @math.pow(2.0, (self.bits - 1).to_double())
        let v = (x * peak).round().to_int64()
        put(data, v.reinterpret_as_uint64(), self.bits / 8)
      }
    }
  }
  let out : Array[Byte] = []
  put_tag(out, b"WAVEfmt ")
  put(out, if self.extensible { 40UL } else { 16UL }, 4)
  put(out, if self.extensible { 0xFFFEUL } else { self.tag.to_uint64() }, 2)
  put(out, self.channels.to_uint64(), 2)
  put(out, 16000UL, 4)
  let align = self.channels * self.bits / 8
  put(out, (16000 * align).to_uint64(), 4)
  put(out, align.to_uint64(), 2)
  put(out, self.bits.to_uint64(), 2)
  if self.extensible {
    put(out, 22UL, 2)
    put(out, self.bits.to_uint64(), 2)
    put(out, 4UL, 4)
    put(out, self.tag.to_uint64(), 2)
    put_tag(out, b"\x00\x00\x00\x00\x10\x00\x80\x00\x00\xaa\x00\x38\x9b\x71")
  }
  if self.odd_chunk {
    put_tag(out, b"LIST")
    put(out, 5UL, 4)
    put_tag(out, b"INFOx\x00")
  }
  put_tag(out, b"data")
  put(
    out,
    self.data_size.unwrap_or(data.length().reinterpret_as_uint()).to_uint64(),
    4,
  )
  out.append(data)
  let file : Array[Byte] = []
  put_tag(file, b"RIFF")
  put(file, out.length().to_uint64(), 4)
  file.append(out)
  Bytes::from_array(file[:])
}

///|
/// How close a reader came to the samples that were written.
fn verdict(read : FixedArray[Float], wrote : ArrayView[Float]) -> String {
  if read.is_empty() {
    return "refused"
  }
  let mut worst = 0.0
  for i in 0..<read.length().min(wrote.length()) {
    worst = worst.max((read[i] - wrote[i]).to_double().abs())
  }
  let error = if worst == 0.0 {
    "exact"
  } else if worst > 0.1 {
    "wrong samples"
  } else {
    "\{fixed(db(worst), 0)} dBFS"
  }
  if read.length() == wrote.length() {
    error
  } else {
    "\{read.length()} of \{wrote.length()} frames, \{error}"
  }
}

///|
async fn eval_wav(
  report : Report,
  dir : String,
  h : Engine,
  speech : FixedArray[Float],
) -> Unit {
  report.heading("WAV reading")
  let mono = tone(440.0, 0.5, 16000, 16000)
  let cases : Array[WavCase] = [
    WavCase::pcm("PCM16"),
    WavCase::pcm("PCM24", bits=24),
    WavCase::pcm("PCM32", bits=32),
    WavCase::pcm("float32", tag=3, bits=32),
    WavCase::pcm("PCM8", bits=8),
    WavCase::pcm("PCM16 stereo, right silent", channels=2),
    WavCase::pcm("PCM16 after an odd-sized LIST chunk", odd_chunk=true),
    WavCase::pcm("PCM16, WAVE_FORMAT_EXTENSIBLE header", extensible=true),
    WavCase::pcm("float64", tag=3, bits=64),
    WavCase::pcm("PCM16, streamed size 0xFFFFFFFF", data_size=0xFFFFFFFFU),
    WavCase::pcm("PCM16, size field past the end", data_size=99999U),
  ]
  let rows = []
  for one in cases {
    let path = "\{dir}/case.wav"
    let bytes = one.bytes(mono[:])
    @fs.write_binary(path, bytes[:], create_mode=CreateOrTruncate)
    let planar = @WebAudio.decode_wav_bytes(bytes[:]).get_channel_data(0) catch {
      _ => []
    }
    let s16 = try {
      let wav = @WebAudioPcm.decode_wav(bytes[:])
      let all = wav.to_f32_interleaved()
      FixedArray::makei(wav.frames, i => all[i * wav.channels])
    } catch {
      _ => []
    }
    rows.push([
      one.name,
      verdict(audio_file(cstr(path)), mono[:]),
      verdict(planar, mono[:]),
      verdict(s16, mono[:]),
      verdict(speech_wave(h, cstr(path)), mono[:]),
    ])
  }
  // Same speech in the containers people actually have lying around.
  let source = "\{dir}/speech.wav"
  let wav = WavCase::pcm("", tag=3, bits=32).bytes(speech[:])
  @fs.write_binary(source, wav[:], create_mode=CreateOrTruncate)
  for
    kind in [
      ("AIFF", "AIFF", "BEI16", "aiff"),
      ("AAC in M4A", "m4af", "aac", "m4a"),
    ] {
    let path = "\{dir}/case.\{kind.3}"
    ignore(
      @process.run("afconvert", ["-f", kind.1, "-d", kind.2, source, path]),
    )
    let bytes = @fs.read_binary(path)
    let planar = @WebAudio.decode_wav_bytes(bytes[:]).get_channel_data(0) catch {
      _ => []
    }
    let opens = s => if s == 0 { "refused" } else { "reads" }
    rows.push([
      kind.0,
      opens(audio_file(cstr(path)).length()),
      opens(planar.length()),
      "refused",
      opens(speech_wave(h, cstr(path)).length()),
    ])
  }
  report.table(
    "Worst sample error against what was written (first channel)",
    [
      "file", "AVAudioFile (today)", "WebAudio.decode_wav_bytes", "WebAudioPcm.decode_wav",
      "sherpa ReadWave",
    ],
    rows,
  )
  let long = FixedArray::makei(16000 * 60, i => speech[i % speech.length()])
  let bytes = WavCase::pcm("").bytes(long[:])
  let path = "\{dir}/minute.wav"
  @fs.write_binary(path, bytes[:], create_mode=CreateOrTruncate)
  let apple = median_ms(() => audio_file(cstr(path)).length())
  let web = median_ms(() => @WebAudio.decode_wav_bytes(bytes[:]).length())
  let sherpa = median_ms(() => speech_wave(h, cstr(path)).length())
  report.line("")
  report.line(
    "One minute of 16 kHz PCM16: AVAudioFile \{fixed(apple, 1)} ms, WebAudio \{fixed(web, 1)} ms (bytes already in memory), sherpa \{fixed(sherpa, 1)} ms.",
  )
}
