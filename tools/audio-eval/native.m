// Drives the shipped capture code with buffers from memory. Including the file
// reaches its static functions, so nothing here is a copy that could drift.
// The audio engine is never created and no input device is opened.
#include "../../vendor/mbt-speech/SpeechMacOS/capture.m"

/* What a live take records when the tap delivers `pcm` (interleaved) in buffers
   of `chunk` frames. `meters` gets the voice tab's level after each buffer.
   `best` asks the same converter for its best quality; the app leaves the
   default. */
float *audio_eval_tap_take(float *pcm, int32_t rate, int32_t channels,
                           int32_t chunk, int32_t best, double *meters) {
  int32_t frames = Moonbit_array_length(pcm) / channels;
  float *out = NULL;
  @autoreleasepool {
    if (s_target_format == nil)
      s_target_format =
          [[AVAudioFormat alloc] initWithCommonFormat:AVAudioPCMFormatFloat32
                                           sampleRate:16000.0
                                             channels:1
                                          interleaved:NO];
    AVAudioFormat *mic = [[[AVAudioFormat alloc]
        initWithCommonFormat:AVAudioPCMFormatFloat32
                  sampleRate:rate
                    channels:(AVAudioChannelCount)channels
                 interleaved:NO] autorelease];
    AVAudioConverter *converter =
        [[AVAudioConverter alloc] initFromFormat:mic toFormat:s_target_format];
    if (best) {
      [converter setSampleRateConverterAlgorithm:
                     AVSampleRateConverterAlgorithm_Mastering];
      [converter setSampleRateConverterQuality:AVAudioQualityMax];
    }
    s_converter = converter;
    sp_take_begin_locked(0);
    atomic_store(&s_meter_live, 1);
    for (int32_t at = 0, tap = 0; at < frames; at += chunk, tap++) {
      @autoreleasepool {
        int32_t n = frames - at < chunk ? frames - at : chunk;
        AVAudioPCMBuffer *buffer = [[[AVAudioPCMBuffer alloc]
            initWithPCMFormat:mic
                frameCapacity:(AVAudioFrameCount)n] autorelease];
        [buffer setFrameLength:(AVAudioFrameCount)n];
        for (int32_t c = 0; c < channels; c++)
          for (int32_t i = 0; i < n; i++)
            [buffer floatChannelData][c][i] = pcm[(at + i) * channels + c];
        sp_tap_buffer(buffer, converter);
        if (tap < Moonbit_array_length(meters))
          meters[tap] = mbt_speech_mac_speech_level();
      }
    }
    atomic_store(&s_meter_live, 0);
    s_converter = nil;
    sp_drain_converter_locked(converter);
    s_capturing = 0;
    [converter release];
    out = moonbit_make_float_array_raw((int32_t)s_sample_len);
    memcpy(out, s_samples, s_sample_len * sizeof(float));
  }
  return out;
}
