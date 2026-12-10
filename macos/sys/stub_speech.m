/* sherpa-onnx dlopen worker, NSURLSession model downloader, and AVAudioEngine 16 kHz capture (non-ARC). */

#include "sp_bridge.h"

#include <moonbit.h>
#include <sherpa-onnx/c-api/c-api.h>
#import <AVFoundation/AVFoundation.h>
#import <AudioToolbox/AudioToolbox.h>
#import <CoreAudio/CoreAudio.h>
#import <Foundation/Foundation.h>
#include <dispatch/dispatch.h>
#include <dlfcn.h>
#include <mach-o/dyld.h>
#include <math.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>

static void *s_onnx_handle = NULL;
static void *s_sherpa_handle = NULL;
static _Atomic(void *) s_sp_mtq = NULL;

void mbt_sp_set_event_queue(void *raw_q) {
  void *retained = raw_q != NULL ? objc2_mtq_retain(raw_q) : NULL;
  void *prev = atomic_exchange_explicit(&s_sp_mtq, retained, memory_order_acq_rel);
  if (prev != NULL) {
    objc2_mtq_release(prev);
  }
}

/* The smoke runner's live session reads speech events here instead. */
static void (*s_evt_tap)(int32_t, int32_t, int32_t, const char *) = NULL;

void sp_evt_push(int32_t kind, int32_t arg1, int32_t arg2, const char *text) {
  if (s_evt_tap != NULL) {
    s_evt_tap(kind, arg1, arg2, text);
    return;
  }
  void *q = atomic_load_explicit(&s_sp_mtq, memory_order_acquire);
  if (q != NULL) {
    (void)objc2_mtq_push(q, kind, arg1, arg2, text);
  }
}

static const SherpaOnnxOfflineRecognizer *(*fn_create_recognizer)(
    const SherpaOnnxOfflineRecognizerConfig *) = NULL;
static void (*fn_destroy_recognizer)(const SherpaOnnxOfflineRecognizer *) = NULL;
static const SherpaOnnxOfflineStream *(*fn_create_stream)(
    const SherpaOnnxOfflineRecognizer *) = NULL;
static void (*fn_destroy_stream)(const SherpaOnnxOfflineStream *) = NULL;
static void (*fn_accept_waveform)(const SherpaOnnxOfflineStream *, int32_t,
                                  const float *, int32_t) = NULL;
static void (*fn_decode_stream)(const SherpaOnnxOfflineRecognizer *,
                                const SherpaOnnxOfflineStream *) = NULL;
static const SherpaOnnxOfflineRecognizerResult *(*fn_get_result)(
    const SherpaOnnxOfflineStream *) = NULL;
static void (*fn_destroy_result)(
    const SherpaOnnxOfflineRecognizerResult *) = NULL;
static const SherpaOnnxVoiceActivityDetector *(*fn_create_vad)(
    const SherpaOnnxVadModelConfig *, float) = NULL;
static void (*fn_destroy_vad)(const SherpaOnnxVoiceActivityDetector *) = NULL;
static void (*fn_vad_accept)(const SherpaOnnxVoiceActivityDetector *,
                             const float *, int32_t) = NULL;
static int32_t (*fn_vad_empty)(const SherpaOnnxVoiceActivityDetector *) = NULL;
static const SherpaOnnxSpeechSegment *(*fn_vad_front)(
    const SherpaOnnxVoiceActivityDetector *) = NULL;
static void (*fn_vad_pop)(const SherpaOnnxVoiceActivityDetector *) = NULL;
static void (*fn_vad_flush)(const SherpaOnnxVoiceActivityDetector *) = NULL;
static void (*fn_vad_reset)(const SherpaOnnxVoiceActivityDetector *) = NULL;
static void (*fn_destroy_segment)(const SherpaOnnxSpeechSegment *) = NULL;

static int sp_file_exists(const char *path) {
  if (path == NULL || path[0] == '\0') return 0;
  struct stat st;
  return stat(path, &st) == 0 ? 1 : 0;
}

static void sp_try_load_sibling_onnx(const char *sherpa_path) {
  if (s_onnx_handle != NULL || sherpa_path == NULL) return;
  char dir[2048];
  strlcpy(dir, sherpa_path, sizeof(dir));
  char *slash = strrchr(dir, '/');
  if (slash == NULL) return;
  *slash = '\0';
  char onnx_path[2048];
  snprintf(onnx_path, sizeof(onnx_path), "%s/libonnxruntime.dylib", dir);
  if (sp_file_exists(onnx_path)) {
    s_onnx_handle = dlopen(onnx_path, RTLD_NOW | RTLD_GLOBAL);
  }
}

static int sp_ensure_asr_loaded(void) {
  if (s_sherpa_handle != NULL) return 1;

  char exe_path[2048];
  uint32_t size = sizeof(exe_path);
  if (_NSGetExecutablePath(exe_path, &size) != 0) exe_path[0] = '\0';
  char exe_dir[2048];
  strlcpy(exe_dir, exe_path, sizeof(exe_dir));
  char *slash = strrchr(exe_dir, '/');
  if (slash) *slash = '\0'; else exe_dir[0] = '\0';

  const char *cand = getenv("SENDPOINT_SHERPA_DYLIB");
  char buf[2048];
  if (cand == NULL || cand[0] == '\0') {
    if (exe_dir[0] != '\0') {
      snprintf(buf, sizeof(buf), "%s/../Frameworks/libsherpa-onnx-c-api.dylib", exe_dir);
      if (sp_file_exists(buf)) cand = buf;
    }
    if ((cand == NULL || cand[0] == '\0') &&
        sp_file_exists("./dist/Sendpoint.app/Contents/Frameworks/libsherpa-onnx-c-api.dylib")) {
      cand = "./dist/Sendpoint.app/Contents/Frameworks/libsherpa-onnx-c-api.dylib";
    }
    if ((cand == NULL || cand[0] == '\0') &&
        sp_file_exists("./vendor/sherpa-onnx/lib/libsherpa-onnx-c-api.dylib")) {
      cand = "./vendor/sherpa-onnx/lib/libsherpa-onnx-c-api.dylib";
    }
  }
  if (cand != NULL && cand[0] != '\0') {
    sp_try_load_sibling_onnx(cand);
    s_sherpa_handle = dlopen(cand, RTLD_NOW | RTLD_LOCAL);
  }
  if (s_sherpa_handle == NULL) {
    s_sherpa_handle = dlopen("libsherpa-onnx-c-api.dylib", RTLD_NOW | RTLD_LOCAL);
  }
  if (s_sherpa_handle == NULL) {
    fprintf(stderr, "Failed to load libsherpa-onnx-c-api.dylib: %s\n", dlerror());
    return 0;
  }

  fn_create_recognizer = (const SherpaOnnxOfflineRecognizer *(*)(
      const SherpaOnnxOfflineRecognizerConfig *))
      dlsym(s_sherpa_handle, "SherpaOnnxCreateOfflineRecognizer");
  fn_destroy_recognizer = (void (*)(const SherpaOnnxOfflineRecognizer *))
      dlsym(s_sherpa_handle, "SherpaOnnxDestroyOfflineRecognizer");
  fn_create_stream = (const SherpaOnnxOfflineStream *(*)(
      const SherpaOnnxOfflineRecognizer *))
      dlsym(s_sherpa_handle, "SherpaOnnxCreateOfflineStream");
  fn_destroy_stream = (void (*)(const SherpaOnnxOfflineStream *))
      dlsym(s_sherpa_handle, "SherpaOnnxDestroyOfflineStream");
  fn_accept_waveform = (void (*)(const SherpaOnnxOfflineStream *, int32_t,
                                 const float *, int32_t))
      dlsym(s_sherpa_handle, "SherpaOnnxAcceptWaveformOffline");
  fn_decode_stream = (void (*)(const SherpaOnnxOfflineRecognizer *,
                               const SherpaOnnxOfflineStream *))
      dlsym(s_sherpa_handle, "SherpaOnnxDecodeOfflineStream");
  fn_get_result = (const SherpaOnnxOfflineRecognizerResult *(*)(
      const SherpaOnnxOfflineStream *))
      dlsym(s_sherpa_handle, "SherpaOnnxGetOfflineStreamResult");
  fn_destroy_result = (void (*)(const SherpaOnnxOfflineRecognizerResult *))
      dlsym(s_sherpa_handle, "SherpaOnnxDestroyOfflineRecognizerResult");
  fn_create_vad = (const SherpaOnnxVoiceActivityDetector *(*)(
      const SherpaOnnxVadModelConfig *, float))
      dlsym(s_sherpa_handle, "SherpaOnnxCreateVoiceActivityDetector");
  fn_destroy_vad = (void (*)(const SherpaOnnxVoiceActivityDetector *))
      dlsym(s_sherpa_handle, "SherpaOnnxDestroyVoiceActivityDetector");
  fn_vad_accept = (void (*)(const SherpaOnnxVoiceActivityDetector *, const float *, int32_t))
      dlsym(s_sherpa_handle, "SherpaOnnxVoiceActivityDetectorAcceptWaveform");
  fn_vad_empty = (int32_t (*)(const SherpaOnnxVoiceActivityDetector *))
      dlsym(s_sherpa_handle, "SherpaOnnxVoiceActivityDetectorEmpty");
  fn_vad_front = (const SherpaOnnxSpeechSegment *(*)(const SherpaOnnxVoiceActivityDetector *))
      dlsym(s_sherpa_handle, "SherpaOnnxVoiceActivityDetectorFront");
  fn_vad_pop = (void (*)(const SherpaOnnxVoiceActivityDetector *))
      dlsym(s_sherpa_handle, "SherpaOnnxVoiceActivityDetectorPop");
  fn_vad_flush = (void (*)(const SherpaOnnxVoiceActivityDetector *))
      dlsym(s_sherpa_handle, "SherpaOnnxVoiceActivityDetectorFlush");
  fn_vad_reset = (void (*)(const SherpaOnnxVoiceActivityDetector *))
      dlsym(s_sherpa_handle, "SherpaOnnxVoiceActivityDetectorReset");
  fn_destroy_segment = (void (*)(const SherpaOnnxSpeechSegment *))
      dlsym(s_sherpa_handle, "SherpaOnnxDestroySpeechSegment");

  return (fn_create_recognizer && fn_destroy_recognizer && fn_create_stream &&
          fn_destroy_stream && fn_accept_waveform && fn_decode_stream &&
          fn_get_result && fn_destroy_result)
             ? 1
             : 0;
}

int32_t mbt_sp_asr_check(void) {
  return sp_ensure_asr_loaded() ? 1 : 0;
}

/* ---- Capture ----
 *
 * One AVAudioEngine tap converts the microphone to 16 kHz mono float. Every
 * converted sample goes into a 10 s ring; while a take is capturing it is also
 * appended to the take buffer. With the microphone kept warm (voice ready,
 * `keep_mic_warm`, input not Bluetooth) the engine runs between takes, so a
 * take starts with 450 ms of pre-roll from the ring. Otherwise each take
 * starts the engine cold and stops it when it finishes, draining the
 * converter so no tail frames are lost.
 *
 * Engine state is main-thread only; the tap runs on the audio thread and only
 * touches the converter (s_conv_mu) and the sample buffers (s_samples_mu). */

#define SP_RATE 16000
#define SP_FRAME 320
#define SP_RING_CAP (SP_RATE * 10)
#define SP_PRE_ROLL (SP_RATE * 450 / 1000)

static AVAudioEngine *s_audio_engine = nil;
static AVAudioFormat *s_target_format = nil;
static AudioDeviceID s_audio_dev = kAudioObjectUnknown;
static int s_engine_running = 0;
static int s_warm_wanted = 0;
static int s_route_listening = 0;

static pthread_mutex_t s_conv_mu = PTHREAD_MUTEX_INITIALIZER;
static AVAudioConverter *s_converter = nil;

static pthread_mutex_t s_samples_mu = PTHREAD_MUTEX_INITIALIZER;
static float s_ring[SP_RING_CAP];
static size_t s_ring_head = 0;
static size_t s_ring_fill = 0;
static int s_capturing = 0;
static float *s_samples = NULL;
static size_t s_sample_len = 0;
static size_t s_sample_cap = 0;
static size_t s_press_samples = 0;
static size_t s_release_samples = 0;
static double *s_frame_db = NULL;
static size_t s_frame_count = 0;
static size_t s_frame_cap = 0;

static _Atomic uint32_t s_meter_bits = 0;
static _Atomic int s_meter_live = 0;
/* The take whose audio s_samples holds while s_capturing; under s_samples_mu. */
static int32_t s_capture_take = 0;
static int32_t s_has_active_take = 0;
static int32_t s_active_take = 0;
static int s_take_cold = 0;

static pthread_mutex_t s_engine_mu = PTHREAD_MUTEX_INITIALIZER;
static const SherpaOnnxOfflineRecognizer *s_asr_engine = NULL;
static int s_asr_is_qwen3 = 0;
/* Silero VAD next to the recognizer, under s_engine_mu; NULL when its model
   could not be fetched (then only takes that pass the fixed level threshold
   are transcribed, as Hex does without a speech detector). */
static const SherpaOnnxVoiceActivityDetector *s_vad = NULL;
static _Atomic int32_t s_load_gen = 0;

static void sp_take_append_locked(const float *data, size_t count) {
  if (s_sample_len + count > s_sample_cap) {
    size_t next_cap = s_sample_cap ? s_sample_cap : 16384;
    while (next_cap < s_sample_len + count) next_cap *= 2;
    float *next = (float *)realloc(s_samples, next_cap * sizeof(float));
    if (next == NULL) return;
    s_samples = next;
    s_sample_cap = next_cap;
  }
  memcpy(s_samples + s_sample_len, data, count * sizeof(float));
  s_sample_len += count;
}

static void sp_capture_push(const float *data, size_t count) {
  if (count == 0 || data == NULL) return;
  pthread_mutex_lock(&s_samples_mu);
  for (size_t i = 0; i < count; i++) {
    s_ring[s_ring_head] = data[i];
    s_ring_head = (s_ring_head + 1) % SP_RING_CAP;
  }
  s_ring_fill = s_ring_fill + count > SP_RING_CAP ? SP_RING_CAP : s_ring_fill + count;
  if (s_capturing) sp_take_append_locked(data, count);
  pthread_mutex_unlock(&s_samples_mu);
}

/* Starts a take buffer with the last `pre` ring samples. */
static void sp_take_begin_locked(size_t pre) {
  s_sample_len = 0;
  s_frame_count = 0;
  s_release_samples = 0;
  if (pre > s_ring_fill) pre = s_ring_fill;
  size_t start = (s_ring_head + SP_RING_CAP - pre) % SP_RING_CAP;
  size_t first = SP_RING_CAP - start < pre ? SP_RING_CAP - start : pre;
  if (pre > 0) {
    sp_take_append_locked(s_ring + start, first);
    sp_take_append_locked(s_ring, pre - first);
  }
  s_press_samples = s_sample_len;
  s_capturing = 1;
}

/* DC-removed level of one 20 ms frame in dBFS; non-finite audio reads loud so
   it never counts as quiet. */
static double sp_frame_level_db(const float *frame) {
  double mean = 0.0;
  for (int i = 0; i < SP_FRAME; i++) mean += frame[i];
  mean /= SP_FRAME;
  double energy = 0.0;
  for (int i = 0; i < SP_FRAME; i++) {
    double d = frame[i] - mean;
    energy += d * d;
  }
  energy /= SP_FRAME;
  if (!isfinite(energy)) return 0.0;
  return 10.0 * log10(energy > 1e-18 ? energy : 1e-18);
}

static void sp_frames_update_locked(void) {
  size_t frames = s_sample_len / SP_FRAME;
  if (frames > s_frame_cap) {
    size_t next_cap = s_frame_cap ? s_frame_cap : 512;
    while (next_cap < frames) next_cap *= 2;
    double *next = (double *)realloc(s_frame_db, next_cap * sizeof(double));
    if (next == NULL) return;
    s_frame_db = next;
    s_frame_cap = next_cap;
  }
  for (; s_frame_count < frames; s_frame_count++) {
    s_frame_db[s_frame_count] = sp_frame_level_db(s_samples + s_frame_count * SP_FRAME);
  }
}

static void sp_meter_set(float level) {
  uint32_t bits = 0;
  memcpy(&bits, &level, sizeof(bits));
  atomic_store_explicit(&s_meter_bits, bits, memory_order_relaxed);
}

double mbt_sp_speech_level(void) {
  uint32_t bits = atomic_load_explicit(&s_meter_bits, memory_order_relaxed);
  float v = 0.0f;
  memcpy(&v, &bits, sizeof(v));
  return (double)v;
}

static AudioDeviceID sp_default_input_device(void) {
  AudioDeviceID dev = kAudioObjectUnknown;
  UInt32 size = sizeof(dev);
  AudioObjectPropertyAddress addr = {
    kAudioHardwarePropertyDefaultInputDevice,
    kAudioObjectPropertyScopeGlobal,
    kAudioObjectPropertyElementMain,
  };
  AudioObjectGetPropertyData(kAudioObjectSystemObject, &addr, 0, NULL, &size, &dev);
  return dev;
}

/* Keeping a Bluetooth headset's microphone open switches it to its hands-free
   profile, which degrades its audio output for as long as it stays open, so
   Bluetooth inputs are never kept warm. */
static int sp_input_is_bluetooth(AudioDeviceID dev) {
  if (dev == kAudioObjectUnknown) return 0;
  UInt32 transport = 0;
  UInt32 size = sizeof(transport);
  AudioObjectPropertyAddress addr = {
    kAudioDevicePropertyTransportType,
    kAudioObjectPropertyScopeGlobal,
    kAudioObjectPropertyElementMain,
  };
  if (AudioObjectGetPropertyData(dev, &addr, 0, NULL, &size, &transport) != noErr) return 0;
  return transport == kAudioDeviceTransportTypeBluetooth ||
         transport == kAudioDeviceTransportTypeBluetoothLE;
}

static void sp_use_default_input(void) {
  if (s_engine_running) return;
  AudioDeviceID now = sp_default_input_device();
  if (s_audio_engine != nil && now == s_audio_dev) return;
  if (s_audio_engine != nil) {
    [s_audio_engine release];
    s_audio_engine = nil;
  }
  s_audio_engine = [[AVAudioEngine alloc] init];
  if (s_target_format == nil) {
    s_target_format = [[AVAudioFormat alloc] initWithCommonFormat:AVAudioPCMFormatFloat32
                                                       sampleRate:16000.0
                                                         channels:1
                                                      interleaved:NO];
  }
  AudioUnit unit = [[s_audio_engine inputNode] audioUnit];
  if (unit != NULL && now != kAudioObjectUnknown) {
    AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice,
                         kAudioUnitScope_Global, 0, &now, sizeof(now));
  }
  s_audio_dev = now;
  [s_audio_engine prepare];
}

static void sp_tap_buffer(AVAudioPCMBuffer *buffer, AVAudioConverter *converter) {
  float *const *ch = [buffer floatChannelData];
  AVAudioFrameCount frames = [buffer frameLength];
  if (atomic_load(&s_meter_live) && ch != NULL && ch[0] != NULL && frames > 0) {
    double sum = 0.0;
    for (AVAudioFrameCount i = 0; i < frames; i++) {
      double s = (double)ch[0][i];
      sum += s * s;
    }
    double db = 10.0 * log10(sum / (double)frames > 1e-10 ? sum / (double)frames : 1e-10);
    float norm = (float)((db + 55.0) / 45.0);
    if (norm < 0.0f) norm = 0.0f;
    if (norm > 1.0f) norm = 1.0f;
    sp_meter_set(norm);
  }
  double ratio = 16000.0 / [[buffer format] sampleRate];
  AVAudioFrameCount cap = (AVAudioFrameCount)((double)frames * ratio) + 64;
  AVAudioPCMBuffer *outBuf = [[AVAudioPCMBuffer alloc] initWithPCMFormat:s_target_format frameCapacity:cap];
  if (outBuf == nil) return;
  NSError *err = nil;
  pthread_mutex_lock(&s_conv_mu);
  if (s_converter == converter) {
    __block BOOL supplied = NO;
    [converter convertToBuffer:outBuf error:&err withInputFromBlock:^AVAudioBuffer *(AVAudioPacketCount inPackets, AVAudioConverterInputStatus *outStatus) {
      (void)inPackets;
      if (supplied) {
        *outStatus = AVAudioConverterInputStatus_NoDataNow;
        return nil;
      }
      supplied = YES;
      *outStatus = AVAudioConverterInputStatus_HaveData;
      return buffer;
    }];
    /* Pushed under the converter lock so a final drain never lands first. */
    float *const *outCh = [outBuf floatChannelData];
    if (err == nil && [outBuf frameLength] > 0 && outCh != NULL && outCh[0] != NULL) {
      sp_capture_push(outCh[0], (size_t)[outBuf frameLength]);
    }
  }
  pthread_mutex_unlock(&s_conv_mu);
  [outBuf release];
}

/* Flushes the frames a sample-rate converter still holds at end of stream.
   Caller holds s_conv_mu. */
static void sp_drain_converter_locked(AVAudioConverter *converter) {
  for (int i = 0; i < 16; i++) {
    AVAudioPCMBuffer *out = [[AVAudioPCMBuffer alloc] initWithPCMFormat:s_target_format frameCapacity:4096];
    if (out == nil) return;
    NSError *err = nil;
    AVAudioConverterOutputStatus status = [converter convertToBuffer:out error:&err withInputFromBlock:^AVAudioBuffer *(AVAudioPacketCount inPackets, AVAudioConverterInputStatus *outStatus) {
      (void)inPackets;
      *outStatus = AVAudioConverterInputStatus_EndOfStream;
      return nil;
    }];
    AVAudioFrameCount got = [out frameLength];
    float *const *ch = [out floatChannelData];
    if (err == nil && got > 0 && ch != NULL && ch[0] != NULL) sp_capture_push(ch[0], got);
    [out release];
    if (err != nil || got == 0 || status != AVAudioConverterOutputStatus_HaveData) return;
  }
}

/* Stops the engine; with `drain`, the converter's last frames reach the take. */
static void sp_engine_stop(int drain) {
  if (!s_engine_running) return;
  [s_audio_engine stop];
  [[s_audio_engine inputNode] removeTapOnBus:0];
  pthread_mutex_lock(&s_conv_mu);
  AVAudioConverter *converter = s_converter;
  s_converter = nil;
  if (drain && converter != nil) sp_drain_converter_locked(converter);
  pthread_mutex_unlock(&s_conv_mu);
  [converter release];
  s_engine_running = 0;
}

static void sp_apply_warm(void);

static OSStatus sp_default_input_changed(AudioObjectID obj, UInt32 count,
                                         const AudioObjectPropertyAddress *addrs,
                                         void *ctx) {
  (void)obj;
  (void)count;
  (void)addrs;
  (void)ctx;
  dispatch_async(dispatch_get_main_queue(), ^{
    sp_apply_warm();
  });
  return noErr;
}

/* A new default input, or an engine the system stopped (its device went away
   or changed format), rebuilds the warm engine once no take is running. */
static void sp_listen_for_route_changes(void) {
  if (s_route_listening) return;
  s_route_listening = 1;
  AudioObjectPropertyAddress addr = {
    kAudioHardwarePropertyDefaultInputDevice,
    kAudioObjectPropertyScopeGlobal,
    kAudioObjectPropertyElementMain,
  };
  AudioObjectAddPropertyListener(kAudioObjectSystemObject, &addr, sp_default_input_changed, NULL);
  [[NSNotificationCenter defaultCenter] addObserverForName:AVAudioEngineConfigurationChangeNotification
                                                    object:nil
                                                     queue:[NSOperationQueue mainQueue]
                                                usingBlock:^(NSNotification *note) {
    (void)note;
    sp_apply_warm();
  }];
}

static int sp_engine_start(char *err, size_t err_cap) {
  if (s_engine_running) return 1;
  sp_use_default_input();
  if (s_audio_dev == kAudioObjectUnknown) {
    snprintf(err, err_cap, "no input device");
    return 0;
  }
  AVAudioInputNode *input = [s_audio_engine inputNode];
  AVAudioFormat *micFormat = [input inputFormatForBus:0];
  if (micFormat == nil || [micFormat sampleRate] <= 0.0 || [micFormat channelCount] == 0) {
    snprintf(err, err_cap, "input device has no audio format");
    return 0;
  }
  AVAudioConverter *converter = [[AVAudioConverter alloc] initFromFormat:micFormat toFormat:s_target_format];
  if (converter == nil) {
    snprintf(err, err_cap, "cannot convert the input format");
    return 0;
  }
  pthread_mutex_lock(&s_samples_mu);
  s_ring_head = 0;
  s_ring_fill = 0;
  pthread_mutex_unlock(&s_samples_mu);
  pthread_mutex_lock(&s_conv_mu);
  s_converter = converter;
  pthread_mutex_unlock(&s_conv_mu);
  [input removeTapOnBus:0];
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
  [input installTapOnBus:0 bufferSize:1024 format:micFormat block:^(AVAudioPCMBuffer *buffer, AVAudioTime *when) {
    (void)when;
    sp_tap_buffer(buffer, converter);
  }];
#pragma clang diagnostic pop
  NSError *startErr = nil;
  if (![s_audio_engine startAndReturnError:&startErr]) {
    [input removeTapOnBus:0];
    pthread_mutex_lock(&s_conv_mu);
    s_converter = nil;
    pthread_mutex_unlock(&s_conv_mu);
    [converter release];
    snprintf(err, err_cap, "%s",
             startErr ? [[startErr localizedDescription] UTF8String] : "audio engine did not start");
    return 0;
  }
  s_engine_running = 1;
  return 1;
}

/* Runs the engine between takes exactly when it should stay warm, rebuilding
   it after a route change. A running take is left alone; finishing or
   cancelling it calls this again. */
static void sp_apply_warm(void) {
  if (s_has_active_take) return;
  AudioDeviceID dev = sp_default_input_device();
  if (s_engine_running && (dev != s_audio_dev || ![s_audio_engine isRunning])) {
    sp_engine_stop(0);
  }
  if (s_warm_wanted && !sp_input_is_bluetooth(dev)) {
    char err[256];
    if (!sp_engine_start(err, sizeof(err))) {
      fprintf(stderr, "Microphone not kept warm: %s\n", err);
    }
  } else {
    sp_engine_stop(0);
  }
}

void mbt_sp_mic_set_warm(int32_t want) {
  int wanted = want != 0;
  if (wanted == s_warm_wanted) return;
  int32_t tok = objc2_gil_release();
  @autoreleasepool {
    s_warm_wanted = wanted;
    if (wanted) sp_listen_for_route_changes();
    sp_apply_warm();
  }
  objc2_gil_restore(tok);
}

typedef struct {
  const char *id;
  const char *url;
  int is_qwen3;
} sp_model_spec_t;

#define SP_VAD_FILE "silero_vad.onnx"
#define SP_VAD_URL "https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models/silero_vad.onnx"

static sp_model_spec_t sp_resolve_model_spec(const char *model_id) {
  if (model_id != NULL && strstr(model_id, "qwen3") != NULL) {
    sp_model_spec_t s = {
      "qwen3-asr-0.6b-int8",
      "https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models/sherpa-onnx-qwen3-asr-0.6B-int8-2026-03-25.tar.bz2",
      1,
    };
    return s;
  }
  sp_model_spec_t s = {
    "parakeet-unified-en-0.6b-int8",
    "https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models/sherpa-onnx-nemo-parakeet-unified-en-0.6b-int8-non-streaming.tar.bz2",
    0,
  };
  return s;
}

static int sp_model_dir_ready(const char *dir, int is_qwen3) {
  char p[2048];
  if (is_qwen3) {
    snprintf(p, sizeof(p), "%s/conv_frontend.onnx", dir);
    if (!sp_file_exists(p)) return 0;
    snprintf(p, sizeof(p), "%s/encoder.int8.onnx", dir);
    if (!sp_file_exists(p)) return 0;
    snprintf(p, sizeof(p), "%s/decoder.int8.onnx", dir);
    if (!sp_file_exists(p)) return 0;
    snprintf(p, sizeof(p), "%s/tokenizer/vocab.json", dir);
    return sp_file_exists(p);
  }
  snprintf(p, sizeof(p), "%s/encoder.int8.onnx", dir);
  if (!sp_file_exists(p)) return 0;
  snprintf(p, sizeof(p), "%s/decoder.int8.onnx", dir);
  if (!sp_file_exists(p)) return 0;
  snprintf(p, sizeof(p), "%s/joiner.int8.onnx", dir);
  if (!sp_file_exists(p)) return 0;
  snprintf(p, sizeof(p), "%s/tokens.txt", dir);
  return sp_file_exists(p);
}

@interface SpModelDownloader : NSObject <NSURLSessionDownloadDelegate> {
 @public
  int32_t _gen;
  int32_t _lastPct;
  BOOL _report;
  dispatch_semaphore_t _sem;
  NSString *_destArchivePath;
  NSString *_errorMsg;
  BOOL _ok;
}
@end

@implementation SpModelDownloader

- (void)URLSession:(NSURLSession *)session
      downloadTask:(NSURLSessionDownloadTask *)downloadTask
      didWriteData:(int64_t)bytesWritten
 totalBytesWritten:(int64_t)totalBytesWritten
totalBytesExpectedToWrite:(int64_t)totalBytesExpectedToWrite {
  (void)session;
  (void)bytesWritten;
  if (atomic_load(&s_load_gen) != _gen) {
    [downloadTask cancel];
    return;
  }
  if (totalBytesExpectedToWrite > 0) {
    int32_t pct = (int32_t)((totalBytesWritten * 100) / totalBytesExpectedToWrite);
    if (pct < 0) pct = 0;
    if (pct > 100) pct = 100;
    if (_report && pct != _lastPct) {
      _lastPct = pct;
      sp_evt_push(SP_EVT_VOICE_STATE, 1, pct, "");
    }
  }
}

- (void)URLSession:(NSURLSession *)session
      downloadTask:(NSURLSessionDownloadTask *)downloadTask
didFinishDownloadingToURL:(NSURL *)location {
  (void)session;
  NSHTTPURLResponse *http = [downloadTask.response isKindOfClass:[NSHTTPURLResponse class]]
                                ? (NSHTTPURLResponse *)downloadTask.response
                                : nil;
  if (http != nil && http.statusCode != 200) {
    _errorMsg = [[NSString stringWithFormat:@"Download failed (HTTP %ld)", (long)http.statusCode] retain];
    return;
  }
  NSFileManager *fm = [NSFileManager defaultManager];
  [fm removeItemAtPath:_destArchivePath error:nil];
  NSError *err = nil;
  if (![fm moveItemAtURL:location toURL:[NSURL fileURLWithPath:_destArchivePath] error:&err]) {
    _errorMsg = [[NSString stringWithFormat:@"Download save failed: %@", err.localizedDescription] retain];
    return;
  }
  _ok = YES;
}

- (void)URLSession:(NSURLSession *)session
              task:(NSURLSessionTask *)task
didCompleteWithError:(NSError *)error {
  (void)session;
  (void)task;
  if (error != nil && _errorMsg == nil) {
    _errorMsg = [[NSString stringWithFormat:@"Download failed: %@", error.localizedDescription] retain];
  }
  dispatch_semaphore_signal(_sem);
}

@end

/* Downloads `url` to `dest_path`, reporting progress when `report`. Returns 0 with
   `err_buf` set on failure, or with it empty when a newer load superseded
   this one. */
static int sp_download_url(const char *url_str,
                           NSString *dest_path,
                           int32_t gen,
                           BOOL report,
                           char *err_buf,
                           size_t err_cap) {
  NSFileManager *fm = [NSFileManager defaultManager];
  [fm removeItemAtPath:dest_path error:nil];
  if (report) sp_evt_push(SP_EVT_VOICE_STATE, 1, 0, "");

  SpModelDownloader *dl = [[SpModelDownloader alloc] init];
  dl->_gen = gen;
  dl->_lastPct = 0;
  dl->_report = report;
  dl->_sem = dispatch_semaphore_create(0);
  dl->_destArchivePath = [dest_path retain];
  dl->_errorMsg = nil;
  dl->_ok = NO;

  NSOperationQueue *q = [[NSOperationQueue alloc] init];
  q.maxConcurrentOperationCount = 1;
  NSURLSessionConfiguration *cfg = [NSURLSessionConfiguration ephemeralSessionConfiguration];
  cfg.timeoutIntervalForRequest = 30.0;
  cfg.timeoutIntervalForResource = 1800.0;
  NSURLSession *sess = [NSURLSession sessionWithConfiguration:cfg delegate:dl delegateQueue:q];
  NSURL *url = [NSURL URLWithString:[NSString stringWithUTF8String:url_str]];
  NSURLSessionDownloadTask *task = [sess downloadTaskWithURL:url];
  [task resume];

  dispatch_semaphore_wait(dl->_sem, DISPATCH_TIME_FOREVER);
  [sess finishTasksAndInvalidate];
  [q release];

  BOOL ok = dl->_ok;
  NSString *errMsg = dl->_errorMsg ? [dl->_errorMsg autorelease] : nil;
  [dl->_destArchivePath release];
  dispatch_release(dl->_sem);
  [dl release];

  if (atomic_load(&s_load_gen) != gen) {
    [fm removeItemAtPath:dest_path error:nil];
    return 0;
  }
  if (!ok) {
    [fm removeItemAtPath:dest_path error:nil];
    snprintf(err_buf, err_cap, "%s",
             errMsg ? [errMsg UTF8String] : "Voice model download failed");
    return 0;
  }
  return 1;
}

static int sp_download_and_extract(const sp_model_spec_t *spec,
                                   const char *models_root,
                                   const char *final_dir,
                                   int32_t gen,
                                   char *err_buf,
                                   size_t err_cap) {
  @autoreleasepool {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *rootPath = [NSString stringWithUTF8String:models_root];
    NSError *mkdirErr = nil;
    if (![fm createDirectoryAtPath:rootPath
        withIntermediateDirectories:YES
                         attributes:nil
                              error:&mkdirErr]) {
      snprintf(err_buf, err_cap, "Cannot create cache directory");
      return 0;
    }

    NSString *archivePath = [rootPath stringByAppendingPathComponent:
        [NSString stringWithFormat:@".download-%d.tar.bz2", gen]];
    NSString *stagePath = [rootPath stringByAppendingPathComponent:
        [NSString stringWithFormat:@".stage-%d", gen]];
    [fm removeItemAtPath:stagePath error:nil];
    if (!sp_download_url(spec->url, archivePath, gen, YES, err_buf, err_cap)) return 0;

    sp_evt_push(SP_EVT_VOICE_STATE, 0, 0, "");
    [fm createDirectoryAtPath:stagePath withIntermediateDirectories:YES attributes:nil error:nil];

    NSTask *tar = [[NSTask alloc] init];
    tar.executableURL = [NSURL fileURLWithPath:@"/usr/bin/tar"];
    tar.arguments = @[ @"-xjf", archivePath, @"--strip-components=1", @"-C", stagePath ];
    NSError *tarErr = nil;
    BOOL launched = [tar launchAndReturnError:&tarErr];
    if (launched) {
      [tar waitUntilExit];
    }
    int status = launched ? tar.terminationStatus : -1;
    [tar release];
    [fm removeItemAtPath:archivePath error:nil];

    if (status != 0 || atomic_load(&s_load_gen) != gen) {
      [fm removeItemAtPath:stagePath error:nil];
      snprintf(err_buf, err_cap, "Voice model extraction failed");
      return 0;
    }

    NSString *finalPath = [NSString stringWithUTF8String:final_dir];
    [fm removeItemAtPath:finalPath error:nil];
    NSError *mvErr = nil;
    if (![fm moveItemAtPath:stagePath toPath:finalPath error:&mvErr]) {
      [fm removeItemAtPath:stagePath error:nil];
      snprintf(err_buf, err_cap, "Voice model install failed");
      return 0;
    }
    return 1;
  }
}

static const SherpaOnnxOfflineRecognizer *sp_create_recognizer(
    const sp_model_spec_t *spec,
    const char *dir) {
  SherpaOnnxOfflineRecognizerConfig cfg;
  memset(&cfg, 0, sizeof(cfg));
  cfg.feat_config.sample_rate = 16000;
  cfg.feat_config.feature_dim = 80;
  cfg.model_config.provider = "cpu";
  cfg.model_config.num_threads = 4;
  cfg.model_config.debug = 0;
  cfg.decoding_method = "greedy_search";

  char p1[2048], p2[2048], p3[2048], p4[2048];
  if (spec->is_qwen3) {
    snprintf(p1, sizeof(p1), "%s/conv_frontend.onnx", dir);
    snprintf(p2, sizeof(p2), "%s/encoder.int8.onnx", dir);
    snprintf(p3, sizeof(p3), "%s/decoder.int8.onnx", dir);
    snprintf(p4, sizeof(p4), "%s/tokenizer", dir);
    cfg.model_config.qwen3_asr.conv_frontend = p1;
    cfg.model_config.qwen3_asr.encoder = p2;
    cfg.model_config.qwen3_asr.decoder = p3;
    cfg.model_config.qwen3_asr.tokenizer = p4;
    cfg.model_config.qwen3_asr.max_total_len = 512;
    cfg.model_config.qwen3_asr.max_new_tokens = 128;
    cfg.model_config.qwen3_asr.temperature = 0.0f;
    cfg.model_config.qwen3_asr.top_p = 1.0f;
    cfg.model_config.qwen3_asr.seed = 42;
  } else {
    snprintf(p1, sizeof(p1), "%s/encoder.int8.onnx", dir);
    snprintf(p2, sizeof(p2), "%s/decoder.int8.onnx", dir);
    snprintf(p3, sizeof(p3), "%s/joiner.int8.onnx", dir);
    snprintf(p4, sizeof(p4), "%s/tokens.txt", dir);
    cfg.model_config.transducer.encoder = p1;
    cfg.model_config.transducer.decoder = p2;
    cfg.model_config.transducer.joiner = p3;
    cfg.model_config.tokens = p4;
    cfg.model_config.model_type = "nemo_transducer";
  }

  return fn_create_recognizer(&cfg);
}


typedef struct {
  int32_t gen;
  char *repo;
} sp_load_ctx_t;

static void sp_models_root(char *out, size_t cap) {
  const char *home = getenv("HOME");
  if (home == NULL || home[0] == '\0') home = "/tmp";
  snprintf(out, cap, "%s/Library/Caches/app.sendpoint/models", home);
}

/* Silero VAD as Hex tunes it for dictation: speech above 0.4, at least
   160 ms of it. Segments close after 100 ms of silence so the pause chunker
   sees every pause; long runs are pushed to split near 20 s. */
static const SherpaOnnxVoiceActivityDetector *sp_load_vad(const char *models_root, int32_t gen) {
  if (fn_create_vad == NULL || fn_destroy_vad == NULL || fn_vad_accept == NULL ||
      fn_vad_empty == NULL || fn_vad_front == NULL || fn_vad_pop == NULL ||
      fn_vad_flush == NULL || fn_vad_reset == NULL || fn_destroy_segment == NULL) {
    return NULL;
  }
  char path[2048];
  snprintf(path, sizeof(path), "%s/%s", models_root, SP_VAD_FILE);
  if (!sp_file_exists(path)) {
    char err[512];
    err[0] = '\0';
    @autoreleasepool {
      NSString *part = [NSString stringWithFormat:@"%s/.%s-%d.part", models_root, SP_VAD_FILE, gen];
      if (sp_download_url(SP_VAD_URL, part, gen, NO, err, sizeof(err))) {
        [[NSFileManager defaultManager] moveItemAtPath:part
                                                toPath:[NSString stringWithUTF8String:path]
                                                 error:nil];
      }
      [[NSFileManager defaultManager] removeItemAtPath:part error:nil];
    }
    if (!sp_file_exists(path)) {
      fprintf(stderr, "Voice activity model unavailable: %s\n", err[0] ? err : "download failed");
      return NULL;
    }
  }
  SherpaOnnxVadModelConfig cfg;
  memset(&cfg, 0, sizeof(cfg));
  cfg.silero_vad.model = path;
  cfg.silero_vad.threshold = 0.4f;
  cfg.silero_vad.min_silence_duration = 0.1f;
  cfg.silero_vad.min_speech_duration = 0.16f;
  cfg.silero_vad.window_size = 512;
  cfg.silero_vad.max_speech_duration = 20.0f;
  cfg.sample_rate = SP_RATE;
  cfg.num_threads = 1;
  cfg.provider = "cpu";
  return fn_create_vad(&cfg, 120.0f);
}

/* Loads `repo` (downloading it first when missing) as the active recognizer.
   Returns 0 with `err` set on failure, or with `err` empty when a newer load
   superseded this one. */
static int sp_load_model_sync(const char *repo, int32_t gen, char *err, size_t err_cap) {
  err[0] = '\0';
  if (!sp_ensure_asr_loaded()) {
    snprintf(err, err_cap, "Voice engine unavailable: libsherpa-onnx-c-api.dylib missing");
    return 0;
  }
  sp_model_spec_t spec = sp_resolve_model_spec(repo);
  char models_root[2048];
  char model_dir[2048];
  sp_models_root(models_root, sizeof(models_root));
  snprintf(model_dir, sizeof(model_dir), "%s/%s", models_root, spec.id);

  if (!sp_model_dir_ready(model_dir, spec.is_qwen3) &&
      !sp_download_and_extract(&spec, models_root, model_dir, gen, err, err_cap)) {
    if (atomic_load(&s_load_gen) == gen && err[0] == '\0') {
      snprintf(err, err_cap, "Voice model download failed");
    }
    return 0;
  }
  if (atomic_load(&s_load_gen) != gen) return 0;

  const SherpaOnnxOfflineRecognizer *engine = sp_create_recognizer(&spec, model_dir);
  if (engine == NULL) {
    snprintf(err, err_cap, "Voice model unavailable: load failed");
    return 0;
  }
  const SherpaOnnxVoiceActivityDetector *vad = sp_load_vad(models_root, gen);
  if (atomic_load(&s_load_gen) != gen) {
    fn_destroy_recognizer(engine);
    if (vad != NULL) fn_destroy_vad(vad);
    return 0;
  }
  pthread_mutex_lock(&s_engine_mu);
  if (s_asr_engine != NULL) fn_destroy_recognizer(s_asr_engine);
  if (s_vad != NULL) fn_destroy_vad(s_vad);
  s_asr_engine = engine;
  s_asr_is_qwen3 = spec.is_qwen3;
  s_vad = vad;
  pthread_mutex_unlock(&s_engine_mu);
  return 1;
}

static void *sp_load_worker(void *arg) {
  sp_load_ctx_t *ctx = (sp_load_ctx_t *)arg;
  char err[512];
  if (sp_load_model_sync(ctx->repo, ctx->gen, err, sizeof(err))) {
    sp_evt_push(SP_EVT_VOICE_STATE, 2, 0, "");
  } else if (err[0] != '\0' && atomic_load(&s_load_gen) == ctx->gen) {
    sp_evt_push(SP_EVT_VOICE_STATE, 3, 0, err);
  }
  free(ctx->repo);
  free(ctx);
  return NULL;
}

int32_t mbt_sp_speech_model_cached(const char *repo) {
  sp_model_spec_t spec = sp_resolve_model_spec(repo);
  char models_root[2048];
  char model_dir[2048];
  sp_models_root(models_root, sizeof(models_root));
  snprintf(model_dir, sizeof(model_dir), "%s/%s", models_root, spec.id);
  char vad_path[2048];
  snprintf(vad_path, sizeof(vad_path), "%s/%s", models_root, SP_VAD_FILE);
  return sp_model_dir_ready(model_dir, spec.is_qwen3) && sp_file_exists(vad_path) ? 1 : 0;
}

void *mbt_sp_default_voice_model(void) {
  int32_t tok = objc2_gil_release();
  const char *chosen = "parakeet-unified-en-0.6b-int8";
  @autoreleasepool {
    NSArray<NSString *> *langs = [NSLocale preferredLanguages];
    if (langs != nil && [langs count] > 0) {
      NSString *primary = [[langs objectAtIndex:0] lowercaseString];
      if (![primary hasPrefix:@"en"]) {
        chosen = "qwen3-asr-0.6b-int8";
      }
    }
  }
  objc2_gil_restore(tok);
  return objc2_cstr_to_bytes(chosen);
}

void mbt_sp_speech_load_model(const char *repo) {
  int32_t gen = atomic_fetch_add(&s_load_gen, 1) + 1;
  char *repo_copy = strdup(repo ? repo : "parakeet-unified-en-0.6b-int8");
  int32_t tok = objc2_gil_release();
  @autoreleasepool {
    [AVCaptureDevice requestAccessForMediaType:AVMediaTypeAudio completionHandler:^(BOOL granted) {
      if (!granted) {
        if (atomic_load(&s_load_gen) == gen) {
          sp_evt_push(SP_EVT_VOICE_STATE, 3, 0, "Microphone access denied");
        }
        free(repo_copy);
        return;
      }
      if (atomic_load(&s_load_gen) != gen) {
        free(repo_copy);
        return;
      }
      dispatch_async(dispatch_get_main_queue(), ^{
        sp_use_default_input();
        sp_evt_push(SP_EVT_VOICE_STATE, 0, 0, "");
        sp_load_ctx_t *ctx = (sp_load_ctx_t *)calloc(1, sizeof(sp_load_ctx_t));
        ctx->gen = gen;
        ctx->repo = repo_copy;
        pthread_t th;
        pthread_create(&th, NULL, sp_load_worker, ctx);
        pthread_detach(th);
      });
    }];
  }
  objc2_gil_restore(tok);
}


/* ---- Takes ----
 *
 * start → (release → tail frames decided by the host from frame levels) →
 * stop(tail) → transcribe on a worker thread. */

void mbt_sp_speech_start(int32_t take) {
  int32_t tok = objc2_gil_release();
  @autoreleasepool {
    if (s_engine_running &&
        (sp_default_input_device() != s_audio_dev || ![s_audio_engine isRunning])) {
      sp_engine_stop(0);
    }
    int warm = s_engine_running;
    pthread_mutex_lock(&s_samples_mu);
    sp_take_begin_locked(warm ? SP_PRE_ROLL : 0);
    s_capture_take = take;
    pthread_mutex_unlock(&s_samples_mu);
    s_has_active_take = 1;
    s_active_take = take;
    s_take_cold = !warm;
    atomic_store(&s_meter_live, 1);
    char err[256];
    if (!warm && !sp_engine_start(err, sizeof(err))) {
      fprintf(stderr, "Microphone did not start: %s\n", err);
      pthread_mutex_lock(&s_samples_mu);
      s_capturing = 0;
      s_sample_len = 0;
      pthread_mutex_unlock(&s_samples_mu);
      s_has_active_take = 0;
      atomic_store(&s_meter_live, 0);
      sp_evt_push(SP_EVT_SPEECH_FAILED, take, SP_FAIL_MIC, err);
    }
  }
  objc2_gil_restore(tok);
}

/* Marks the key release; returns the frame it falls in, or -1 when `take` is
   not the running take. */
int32_t mbt_sp_speech_release(int32_t take) {
  if (!s_has_active_take || s_active_take != take) return -1;
  atomic_store(&s_meter_live, 0);
  sp_meter_set(0.0f);
  pthread_mutex_lock(&s_samples_mu);
  s_release_samples = s_sample_len;
  pthread_mutex_unlock(&s_samples_mu);
  return (int32_t)(s_release_samples / SP_FRAME);
}

/* The frame the key went down in: the pre-roll before it. */
int32_t mbt_sp_speech_press_frame(void) {
  pthread_mutex_lock(&s_samples_mu);
  int32_t frame = (int32_t)(s_press_samples / SP_FRAME);
  pthread_mutex_unlock(&s_samples_mu);
  return frame;
}

int32_t mbt_sp_speech_frame_count(void) {
  pthread_mutex_lock(&s_samples_mu);
  int32_t n = (int32_t)(s_sample_len / SP_FRAME);
  pthread_mutex_unlock(&s_samples_mu);
  return n;
}

/* Copies up to `cap` frame levels (dBFS) of the running take into `out`;
   returns how many. */
int32_t mbt_sp_speech_frame_levels(double *out, int32_t cap) {
  pthread_mutex_lock(&s_samples_mu);
  sp_frames_update_locked();
  size_t n = s_frame_count < (size_t)cap ? s_frame_count : (size_t)cap;
  memcpy(out, s_frame_db, n * sizeof(double));
  pthread_mutex_unlock(&s_samples_mu);
  return (int32_t)n;
}

/* Ends the running take without transcribing it. */
static void sp_take_end(int drain) {
  if (s_has_active_take && s_take_cold) sp_engine_stop(drain);
  pthread_mutex_lock(&s_samples_mu);
  s_capturing = 0;
  pthread_mutex_unlock(&s_samples_mu);
  s_has_active_take = 0;
  atomic_store(&s_meter_live, 0);
  sp_meter_set(0.0f);
}

/* Parakeet and Qwen3-ASR read the clip whole; shorter clips are padded with
   silence to 1.5 s, and Parakeet Unified English needs 400 ms of trailing
   silence or it drops the last word. */
#define SP_MIN_DECODE_SAMPLES (SP_RATE * 3 / 2)
#define SP_PARAKEET_TRAILING (SP_RATE * 400 / 1000)

/* Decodes one clip with the active recognizer; caller holds s_engine_mu.
   Returns the trimmed text (malloc'd) or NULL. */
static char *sp_decode_clip_locked(const float *samples, size_t len) {
  size_t padded = len < SP_MIN_DECODE_SAMPLES ? SP_MIN_DECODE_SAMPLES : len;
  if (!s_asr_is_qwen3) padded += SP_PARAKEET_TRAILING;
  float *buf = (float *)calloc(padded, sizeof(float));
  if (buf == NULL) return NULL;
  memcpy(buf, samples, len * sizeof(float));

  char *trimmed = NULL;
  const SherpaOnnxOfflineStream *stream = fn_create_stream(s_asr_engine);
  if (stream != NULL) {
    fn_accept_waveform(stream, SP_RATE, buf, (int32_t)padded);
    fn_decode_stream(s_asr_engine, stream);
    const SherpaOnnxOfflineRecognizerResult *res = fn_get_result(stream);
    if (res != NULL && res->text != NULL) {
      const char *start = res->text;
      while (*start == ' ' || *start == '\t' || *start == '\n' || *start == '\r') start++;
      size_t n = strlen(start);
      while (n > 0 && (start[n - 1] == ' ' || start[n - 1] == '\t' ||
                       start[n - 1] == '\n' || start[n - 1] == '\r')) {
        n--;
      }
      trimmed = (char *)malloc(n + 1);
      if (trimmed != NULL) {
        memcpy(trimmed, start, n);
        trimmed[n] = '\0';
      }
    }
    if (res != NULL) fn_destroy_result(res);
    fn_destroy_stream(stream);
  }
  free(buf);
  return trimmed;
}

/* Hex's level gate over 30 ms windows: a take is worth transcribing when its
   loudest window reaches -50 dBFS, or when it holds 180 ms of energy 12 dB
   over its own noise floor (then only if the VAD also hears speech). */
#define SP_GATE_WINDOW 480
#define SP_GATE_FIXED_DBFS (-50.0)
#define SP_GATE_RELATIVE_MARGIN_DB 12.0
#define SP_GATE_RELATIVE_FLOOR_DBFS (-66.0)
#define SP_GATE_SUSTAINED_WINDOWS 6
#define SP_GATE_LEVEL_FLOOR_DBFS (-120.0)

typedef enum { SP_GATE_SILENT, SP_GATE_RELATIVE, SP_GATE_LOUD } sp_gate_t;

static int sp_cmp_double(const void *a, const void *b) {
  double x = *(const double *)a, y = *(const double *)b;
  return x < y ? -1 : x > y ? 1 : 0;
}

static sp_gate_t sp_level_gate(const float *samples, size_t len) {
  size_t n = (len + SP_GATE_WINDOW - 1) / SP_GATE_WINDOW;
  if (n == 0) return SP_GATE_SILENT;
  double *levels = (double *)malloc(n * sizeof(double));
  double *audible = (double *)malloc(n * sizeof(double));
  if (levels == NULL || audible == NULL) {
    free(levels);
    free(audible);
    return SP_GATE_LOUD;
  }
  double loudest = SP_GATE_LEVEL_FLOOR_DBFS;
  size_t n_audible = 0;
  for (size_t w = 0; w < n; w++) {
    size_t start = w * SP_GATE_WINDOW;
    size_t count = len - start < SP_GATE_WINDOW ? len - start : SP_GATE_WINDOW;
    double mean = 0.0;
    for (size_t i = 0; i < count; i++) mean += samples[start + i];
    mean /= (double)count;
    double var = 0.0;
    for (size_t i = 0; i < count; i++) {
      double d = samples[start + i] - mean;
      var += d * d;
    }
    double rms = sqrt(var / (double)count);
    double db = 20.0 * log10(rms > 1e-6 ? rms : 1e-6);
    if (!isfinite(db) || db < SP_GATE_LEVEL_FLOOR_DBFS) db = SP_GATE_LEVEL_FLOOR_DBFS;
    levels[w] = db;
    if (db > loudest) loudest = db;
    if (db > SP_GATE_LEVEL_FLOOR_DBFS) audible[n_audible++] = db;
  }
  sp_gate_t gate = SP_GATE_SILENT;
  if (loudest >= SP_GATE_FIXED_DBFS) {
    gate = SP_GATE_LOUD;
  } else if (n_audible > 0) {
    qsort(audible, n_audible, sizeof(double), sp_cmp_double);
    double floor_db = audible[(n_audible - 1) / 10];
    double threshold = floor_db + SP_GATE_RELATIVE_MARGIN_DB;
    if (threshold < SP_GATE_RELATIVE_FLOOR_DBFS) threshold = SP_GATE_RELATIVE_FLOOR_DBFS;
    /* One quiet window inside a run is bridged but not counted; two end it. */
    size_t run = 0, longest = 0;
    int bridged = 0;
    for (size_t w = 0; w < n; w++) {
      if (levels[w] >= threshold) {
        run++;
        if (run > longest) longest = run;
        bridged = 0;
      } else if (run == 0) {
        bridged = 0;
      } else if (bridged) {
        run = 0;
        bridged = 0;
      } else {
        bridged = 1;
      }
    }
    if (longest >= SP_GATE_SUSTAINED_WINDOWS) gate = SP_GATE_RELATIVE;
  }
  free(levels);
  free(audible);
  return gate;
}

typedef struct {
  size_t start;
  size_t end;
} sp_span_t;

/* Speech segments the VAD hears in the clip; caller holds s_engine_mu and
   frees the array. Returns -1 when no VAD is loaded. */
static int sp_vad_segments_locked(const float *samples, size_t len, sp_span_t **out) {
  *out = NULL;
  if (s_vad == NULL) return -1;
  fn_vad_reset(s_vad);
  for (size_t i = 0; i < len; i += 512) {
    size_t n = len - i < 512 ? len - i : 512;
    fn_vad_accept(s_vad, samples + i, (int32_t)n);
  }
  fn_vad_flush(s_vad);
  int count = 0, cap = 0;
  sp_span_t *spans = NULL;
  while (!fn_vad_empty(s_vad)) {
    const SherpaOnnxSpeechSegment *seg = fn_vad_front(s_vad);
    if (seg != NULL && seg->start >= 0 && seg->n > 0) {
      if (count == cap) {
        cap = cap ? cap * 2 : 16;
        sp_span_t *next = (sp_span_t *)realloc(spans, (size_t)cap * sizeof(sp_span_t));
        if (next == NULL) break;
        spans = next;
      }
      size_t start = (size_t)seg->start;
      size_t end = start + (size_t)seg->n;
      spans[count].start = start < len ? start : len;
      spans[count].end = end < len ? end : len;
      count++;
    }
    if (seg != NULL) fn_destroy_segment(seg);
    fn_vad_pop(s_vad);
  }
  fn_vad_reset(s_vad);
  *out = spans;
  return count;
}

/* Pause chunks: a long take is cut mid-pause into pieces decoded one by one.
   Qwen3-ASR answers in at most 128 tokens, so it follows Hex's dictation
   chunks: takes under 5 s decode whole; longer ones cut at pauses of 650 ms
   (480 ms once a piece reaches 18 s), and at any pause before a piece would
   pass 20 s. Parakeet has no answer cap and punctuates better seeing the
   whole take, but its memory grows with the clip (about 4 GB for 3 min), so
   it decodes takes up to 60 s whole and cuts longer ones the same way at
   30 s / 45 s / 60 s. Cuts land mid-pause; no audio is trimmed, since the
   VAD can miss a quiet word. */
typedef struct {
  size_t whole_below;
  size_t min_piece;
  size_t pause;
  size_t long_piece;
  size_t long_pause;
  size_t max_piece;
} sp_chunk_rules_t;

static const sp_chunk_rules_t SP_QWEN_CHUNKS = {
  SP_RATE * 5, SP_RATE * 5, SP_RATE * 650 / 1000, SP_RATE * 18, SP_RATE * 480 / 1000, SP_RATE * 20,
};
static const sp_chunk_rules_t SP_PARAKEET_CHUNKS = {
  SP_RATE * 60, SP_RATE * 30, SP_RATE * 650 / 1000, SP_RATE * 45, SP_RATE * 480 / 1000, SP_RATE * 60,
};

/* Splits the clip into chunks over `segs`; returns how many were written to
   `chunks` (room for n_segs + 1). */
static int sp_plan_chunks(size_t len, const sp_span_t *segs, int n_segs,
                          const sp_chunk_rules_t *rules, sp_span_t *chunks) {
  int count = 0;
  size_t piece_start = 0;
  if (len >= rules->whole_below) {
    for (int i = 0; i + 1 < n_segs; i++) {
      size_t gap_start = segs[i].end;
      size_t gap_end = segs[i + 1].start > gap_start ? segs[i + 1].start : gap_start;
      size_t gap = gap_end - gap_start;
      size_t mid = gap_start + gap / 2;
      size_t piece = mid > piece_start ? mid - piece_start : 0;
      if ((piece >= rules->min_piece && gap >= rules->pause) ||
          (piece >= rules->long_piece && gap >= rules->long_pause) ||
          segs[i + 1].end - piece_start > rules->max_piece) {
        chunks[count].start = piece_start;
        chunks[count].end = mid;
        count++;
        piece_start = mid;
      }
    }
  }
  chunks[count].start = piece_start;
  chunks[count].end = len;
  return count + 1;
}

/* Appends `piece` to the growing transcript, space separated. */
static char *sp_join_text(char *text, const char *piece) {
  if (piece == NULL || piece[0] == '\0') return text;
  size_t a = text ? strlen(text) : 0;
  size_t b = strlen(piece);
  char *next = (char *)realloc(text, a + b + 2);
  if (next == NULL) return text;
  if (a > 0) next[a++] = ' ';
  memcpy(next + a, piece, b + 1);
  return next;
}

/* A pause this long around a cut is the pause the selection was made in. */
#define SP_CUT_OWN_PAUSE (SP_RATE * 300 / 1000)

/* Snaps each cut (sample marks) to a pause. A cut that falls inside a VAD
   gap of 300 ms or more lands at that gap's midpoint: nothing was being said
   when the selection changed. Otherwise, among the gaps (leading and
   trailing included) overlapping `[cut - 2 s, cut + 1 s]`, the longest wins
   and the cut lands at its midpoint; when none overlaps, the midpoint of the
   gap nearest the cut. Snapped cuts stay non-decreasing. With no segments
   the marks are used as given (clamped). */
static void sp_snap_cuts(size_t len, const sp_span_t *segs, int n_segs,
                         const size_t *cuts, int n_cuts, size_t *snapped) {
  size_t prev = 0;
  for (int i = 0; i < n_cuts; i++) {
    size_t cut = cuts[i] < len ? cuts[i] : len;
    size_t at = cut;
    if (n_segs > 0) {
      size_t win_lo = cut > (size_t)SP_RATE * 2 ? cut - (size_t)SP_RATE * 2 : 0;
      size_t win_hi = cut + (size_t)SP_RATE < len ? cut + (size_t)SP_RATE : len;
      int found = 0;
      size_t best_len = 0;
      size_t best_mid = cut;
      int have_near = 0;
      size_t near_dist = 0;
      size_t near_mid = cut;
      for (int g = 0; g <= n_segs; g++) {
        size_t gs = g == 0 ? 0 : segs[g - 1].end;
        size_t ge = g < n_segs ? segs[g].start : len;
        if (ge < gs) ge = gs;
        size_t mid = gs + (ge - gs) / 2;
        if (cut >= gs && cut <= ge && ge - gs >= (size_t)SP_CUT_OWN_PAUSE) {
          found = 1;
          best_mid = mid;
          break;
        }
        if (gs < win_hi && ge > win_lo && (!found || ge - gs > best_len)) {
          found = 1;
          best_len = ge - gs;
          best_mid = mid;
        }
        size_t dist = cut < gs ? gs - cut : (cut > ge ? cut - ge : 0);
        if (!have_near || dist < near_dist) {
          have_near = 1;
          near_dist = dist;
          near_mid = mid;
        }
      }
      at = found ? best_mid : near_mid;
    }
    if (at < prev) at = prev;
    if (at > len) at = len;
    prev = at;
    snapped[i] = at;
  }
}

/* The whole post-capture path for one take's 16 kHz samples: level gate and
   VAD once over the whole take, then one transcript per part between the
   snapped cuts (always `n_cuts + 1` parts; a part holding no VAD segment
   stays empty and is never decoded). With no cuts this is exactly the
   unsplit path. Returns 0 when no voice model is loaded; otherwise
   `*parts_out` holds the parts (malloc'd array of malloc'd strings) and
   `*heard_out` whether the VAD heard speech (1 when no VAD is loaded).
   `snapped_out` (room for `n_cuts`, or NULL) gets where each cut landed. */
static int sp_transcribe(const float *samples, size_t len, const size_t *cuts,
                         int n_cuts, char ***parts_out, int *n_parts_out,
                         int *heard_out, size_t *snapped_out) {
  *parts_out = NULL;
  *n_parts_out = n_cuts + 1;
  *heard_out = 0;
  pthread_mutex_lock(&s_engine_mu);
  if (s_asr_engine == NULL || !sp_ensure_asr_loaded()) {
    pthread_mutex_unlock(&s_engine_mu);
    return 0;
  }
  int n_parts = n_cuts + 1;
  char **parts = (char **)calloc((size_t)n_parts, sizeof(char *));
  if (parts == NULL) {
    pthread_mutex_unlock(&s_engine_mu);
    return 0;
  }
  for (int i = 0; i < n_parts; i++) parts[i] = strdup("");
  if (snapped_out != NULL) {
    for (int i = 0; i < n_cuts; i++) snapped_out[i] = cuts[i] < len ? cuts[i] : len;
  }
  sp_gate_t gate = sp_level_gate(samples, len);
  sp_span_t *segs = NULL;
  int n_segs = gate == SP_GATE_SILENT ? 0 : sp_vad_segments_locked(samples, len, &segs);
  *heard_out = n_segs != 0;
  if (gate == SP_GATE_LOUD || (gate == SP_GATE_RELATIVE && n_segs > 0)) {
    size_t *snapped = n_cuts > 0 ? (size_t *)malloc((size_t)n_cuts * sizeof(size_t)) : NULL;
    if (n_cuts == 0 || snapped != NULL) {
      if (n_cuts > 0) sp_snap_cuts(len, segs, n_segs > 0 ? n_segs : 0, cuts, n_cuts, snapped);
      if (snapped_out != NULL && n_cuts > 0) memcpy(snapped_out, snapped, (size_t)n_cuts * sizeof(size_t));
      const sp_chunk_rules_t *rules = s_asr_is_qwen3 ? &SP_QWEN_CHUNKS : &SP_PARAKEET_CHUNKS;
      for (int p = 0; p < n_parts; p++) {
        size_t a = p == 0 ? 0 : snapped[p - 1];
        size_t b = p < n_cuts ? snapped[p] : len;
        if (b < a) b = a;
        /* This part's own segments (midpoint inside), shifted to its start. */
        sp_span_t *part_segs =
            (sp_span_t *)malloc((size_t)(n_segs > 0 ? n_segs : 1) * sizeof(sp_span_t));
        int n_part_segs = 0;
        if (part_segs == NULL) continue;
        if (n_segs > 0) {
          for (int i = 0; i < n_segs; i++) {
            size_t mid = segs[i].start + (segs[i].end - segs[i].start) / 2;
            if (mid >= a && mid < b) {
              size_t s0 = segs[i].start > a ? segs[i].start - a : 0;
              size_t s1 = segs[i].end > a ? segs[i].end - a : 0;
              if (s1 > b - a) s1 = b - a;
              part_segs[n_part_segs].start = s0;
              part_segs[n_part_segs].end = s1 < s0 ? s0 : s1;
              n_part_segs++;
            }
          }
          /* Speech the VAD heard, but none of it in this part: stay empty. */
          if (n_part_segs == 0) {
            free(part_segs);
            continue;
          }
        }
        sp_span_t *chunks =
            (sp_span_t *)malloc((size_t)(n_part_segs + 1) * sizeof(sp_span_t));
        if (chunks != NULL) {
          int n_chunks = sp_plan_chunks(b - a, part_segs, n_part_segs, rules, chunks);
          char *text = NULL;
          for (int i = 0; i < n_chunks; i++) {
            char *piece = sp_decode_clip_locked(samples + a + chunks[i].start,
                                                chunks[i].end - chunks[i].start);
            text = sp_join_text(text, piece);
            free(piece);
          }
          free(chunks);
          if (text != NULL) {
            free(parts[p]);
            parts[p] = text;
          }
        }
        free(part_segs);
      }
    }
    free(snapped);
  }
  free(segs);
  *parts_out = parts;
  pthread_mutex_unlock(&s_engine_mu);
  return 1;
}

/* Joins `n` parts with the ASCII unit separator; caller frees the result. */
static char *sp_join_parts(char **parts, int n) {
  size_t total = 1;
  for (int i = 0; i < n; i++) total += strlen(parts[i]) + 1;
  char *joined = (char *)malloc(total);
  if (joined == NULL) return NULL;
  joined[0] = '\0';
  size_t at = 0;
  for (int i = 0; i < n; i++) {
    if (i > 0) joined[at++] = '\x1f';
    size_t len = strlen(parts[i]);
    memcpy(joined + at, parts[i], len);
    at += len;
  }
  joined[at] = '\0';
  return joined;
}

/* ---- Spooling the take to disk ----
 *
 * Once a second the running take's new audio is appended to the spool file
 * as 16 kHz mono int16 (and once more when it stops), so a take the app never
 * finishes can be decoded on the next launch (`core/recovery.mbt`). Each take
 * starts the file over. Only the spool queue touches the file; the host
 * deletes it once the take's notes are saved. */
static char *s_spool_path = NULL;
static FILE *s_spool = NULL;
static int32_t s_spool_take = 0;
static size_t s_spool_written = 0;

static dispatch_queue_t sp_spool_queue(void) {
  static dispatch_queue_t q = NULL;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    q = dispatch_queue_create("app.sendpoint.spool", DISPATCH_QUEUE_SERIAL);
  });
  return q;
}

static void sp_spool_tick(void *unused) {
  (void)unused;
  pthread_mutex_lock(&s_samples_mu);
  if (!s_capturing || s_spool_path == NULL) {
    pthread_mutex_unlock(&s_samples_mu);
    return;
  }
  int32_t take = s_capture_take;
  size_t from = take == s_spool_take ? s_spool_written : 0;
  if (from > s_sample_len) from = s_sample_len;
  size_t n = s_sample_len - from;
  int16_t *pcm = n > 0 ? (int16_t *)malloc(n * sizeof(int16_t)) : NULL;
  if (pcm != NULL) {
    for (size_t i = 0; i < n; i++) {
      float v = s_samples[from + i];
      v = v > 1.0f ? 1.0f : (v < -1.0f ? -1.0f : v);
      pcm[i] = (int16_t)lrintf(v * 32767.0f);
    }
  }
  pthread_mutex_unlock(&s_samples_mu);
  if (take != s_spool_take) {
    if (s_spool != NULL) fclose(s_spool);
    s_spool = fopen(s_spool_path, "wb");
    s_spool_take = take;
    s_spool_written = 0;
  }
  if (s_spool != NULL && pcm != NULL &&
      fwrite(pcm, sizeof(int16_t), n, s_spool) == n) {
    fflush(s_spool);
    s_spool_written = from + n;
  }
  free(pcm);
}

/* Writes what the running take has not spooled yet, before it ends. */
static void sp_spool_flush(void) {
  if (s_spool_path != NULL) dispatch_sync_f(sp_spool_queue(), NULL, sp_spool_tick);
}

/* Spools every take to `path` from now on. */
void mbt_sp_spool_set_path(const char *path) {
  static dispatch_source_t timer = NULL;
  char *copy = strdup(path);
  dispatch_sync(sp_spool_queue(), ^{
    free(s_spool_path);
    s_spool_path = copy;
    s_spool_take = 0;
  });
  if (timer == NULL) {
    timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, sp_spool_queue());
    dispatch_source_set_timer(timer, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC),
                              NSEC_PER_SEC, NSEC_PER_SEC / 10);
    dispatch_source_set_event_handler_f(timer, sp_spool_tick);
    dispatch_resume(timer);
  }
}

/* ---- Decoding parts while the take runs ----
 *
 * A note session closes a part each time the selection changes. The part is
 * decoded on the decode queue as soon as the audio its cut snaps over has
 * arrived (1.5 s past the cut: the snap looks 1 s ahead, and the VAD closes a
 * segment 100 ms into a pause), and its transcript posts as
 * SP_EVT_SPEECH_PART. Each take's final job runs on the same serial queue
 * after its part jobs, so it decodes only the parts not done yet and leaves
 * those empty. The s_part_* state is touched only on the queue. */
#define SP_PART_LOOKAHEAD (SP_RATE * 3 / 2)

static int32_t s_part_take = 0;
static int s_parts_done = 0;
static size_t s_part_start = 0;

static dispatch_queue_t sp_decode_queue(void) {
  static dispatch_queue_t q = NULL;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    q = dispatch_queue_create("app.sendpoint.decode", DISPATCH_QUEUE_SERIAL);
  });
  return q;
}

/* Part state for `take`, fresh when the queue moves on to a new take. */
static void sp_parts_follow(int32_t take) {
  if (s_part_take != take) {
    s_part_take = take;
    s_parts_done = 0;
    s_part_start = 0;
  }
}

typedef struct {
  int32_t take;
  int32_t index;
  size_t cut;
} sp_part_job_t;

/* Posts part `index`'s transcript with the frame its cut landed on. */
static void sp_part_post(int32_t take, int32_t index, int heard, size_t end,
                         const char *text) {
  size_t n = strlen(text) + 24;
  char *msg = (char *)malloc(n);
  if (msg == NULL) return;
  snprintf(msg, n, "%zu\x1f%s", end / SP_FRAME, text);
  sp_evt_push(SP_EVT_SPEECH_PART, take, (index << 1) | (heard ? 1 : 0), msg);
  free(msg);
}

static void sp_part_job(void *arg) {
  sp_part_job_t *job = (sp_part_job_t *)arg;
  sp_parts_follow(job->take);
  size_t start = s_part_start;
  /* In order only: once a part is left to the final job, so are the rest. */
  if (job->index != s_parts_done) {
    free(job);
    return;
  }
  size_t need = job->cut + SP_PART_LOOKAHEAD;
  float *window = NULL;
  size_t len = 0;
  for (;;) {
    pthread_mutex_lock(&s_samples_mu);
    int live = s_capturing && s_capture_take == job->take;
    if (live && s_sample_len >= need) {
      len = need > start ? need - start : 0;
      window = len > 0 ? (float *)malloc(len * sizeof(float)) : NULL;
      if (window != NULL) memcpy(window, s_samples + start, len * sizeof(float));
      pthread_mutex_unlock(&s_samples_mu);
      break;
    }
    pthread_mutex_unlock(&s_samples_mu);
    /* The take ended first: its final job decodes this part. */
    if (!live) {
      free(job);
      return;
    }
    usleep(100 * 1000);
  }
  if (job->cut <= start) {
    /* The last cut snapped past this one: the part holds no audio. */
    sp_part_post(job->take, job->index, 0, start, "");
    s_parts_done++;
  } else if (window != NULL) {
    size_t rel = job->cut - start;
    size_t snapped = rel;
    char **parts = NULL;
    int n_parts = 0;
    int heard = 0;
    if (sp_transcribe(window, len, &rel, 1, &parts, &n_parts, &heard, &snapped)) {
      sp_part_post(job->take, job->index, heard, start + snapped, parts[0]);
      for (int i = 0; i < n_parts; i++) free(parts[i]);
      free(parts);
      s_parts_done++;
      s_part_start = start + snapped;
    }
  }
  free(window);
  free(job);
}

/* Closes part `index` of the running `take` at `frame` (20 ms frames, as
   counted by `mbt_sp_speech_frame_count`) and decodes it in the background. */
void mbt_sp_speech_close_part(int32_t take, int32_t index, int32_t frame) {
  sp_part_job_t *job = (sp_part_job_t *)calloc(1, sizeof(sp_part_job_t));
  if (job == NULL) return;
  job->take = take;
  job->index = index;
  job->cut = frame > 0 ? (size_t)frame * SP_FRAME : 0;
  dispatch_async_f(sp_decode_queue(), job, sp_part_job);
}

typedef struct {
  int32_t take;
  float *samples;
  size_t len;
  size_t *cuts;
  int n_cuts;
} sp_transcribe_ctx_t;

/* The take's last job: decodes from the first part its part jobs left, and
   posts every part, the ones already posted as empty. */
static void sp_final_job(void *arg) {
  sp_transcribe_ctx_t *ctx = (sp_transcribe_ctx_t *)arg;
  sp_parts_follow(ctx->take);
  int done = s_parts_done < ctx->n_cuts ? s_parts_done : ctx->n_cuts;
  size_t start = s_part_start < ctx->len ? s_part_start : ctx->len;
  int n_rest = ctx->n_cuts - done;
  size_t *rest = n_rest > 0 ? (size_t *)malloc((size_t)n_rest * sizeof(size_t)) : NULL;
  if (rest == NULL) n_rest = 0;
  for (int i = 0; i < n_rest; i++) {
    size_t c = ctx->cuts[done + i];
    rest[i] = c > start ? c - start : 0;
  }
  char **parts = NULL;
  int n_parts = 0;
  int heard = 0;
  if (sp_transcribe(ctx->samples != NULL ? ctx->samples + start : NULL, ctx->len - start,
                    rest, n_rest, &parts, &n_parts, &heard, NULL)) {
    int total = done + n_parts;
    char **all = (char **)calloc((size_t)total, sizeof(char *));
    if (all != NULL) {
      for (int i = 0; i < done; i++) all[i] = "";
      for (int i = 0; i < n_parts; i++) all[done + i] = parts[i];
      char *joined = sp_join_parts(all, total);
      sp_evt_push(SP_EVT_SPEECH_FINAL, ctx->take, heard, joined ? joined : "");
      free(joined);
      free(all);
    }
    for (int i = 0; i < n_parts; i++) free(parts[i]);
    free(parts);
  } else {
    sp_evt_push(SP_EVT_SPEECH_FAILED, ctx->take, SP_FAIL_MODEL, "");
  }
  free(rest);
  free(ctx->cuts);
  free(ctx->samples);
  free(ctx);
}

/* Finishes `take` keeping `tail_frames` of audio after its release frame, and
   transcribes it, splitting at `cuts` (20 ms frames, as counted by
   `mbt_sp_speech_frame_count`). */
void mbt_sp_speech_stop(int32_t take, const char *quote, int32_t tail_frames,
                        const int32_t *cuts, int32_t n_cuts) {
  (void)quote;
  int32_t tok = objc2_gil_release();
  @autoreleasepool {
    if (s_has_active_take && s_active_take == take) {
      sp_spool_flush();
      sp_take_end(1);
      pthread_mutex_lock(&s_samples_mu);
      size_t keep = (s_release_samples / SP_FRAME + (size_t)(tail_frames > 0 ? tail_frames : 0)) * SP_FRAME;
      size_t len = keep < s_sample_len ? keep : s_sample_len;
      float *copied = len > 0 ? (float *)malloc(len * sizeof(float)) : NULL;
      if (copied != NULL) memcpy(copied, s_samples, len * sizeof(float));
      s_sample_len = 0;
      pthread_mutex_unlock(&s_samples_mu);
      sp_apply_warm();

      sp_transcribe_ctx_t *ctx = (sp_transcribe_ctx_t *)calloc(1, sizeof(sp_transcribe_ctx_t));
      ctx->take = take;
      ctx->samples = copied;
      ctx->len = copied != NULL ? len : 0;
      ctx->n_cuts = cuts != NULL && n_cuts > 0 ? n_cuts : 0;
      if (ctx->n_cuts > 0) {
        ctx->cuts = (size_t *)malloc((size_t)ctx->n_cuts * sizeof(size_t));
        for (int i = 0; i < ctx->n_cuts; i++) {
          ctx->cuts[i] = cuts[i] > 0 ? (size_t)cuts[i] * SP_FRAME : 0;
        }
      }
      dispatch_async_f(sp_decode_queue(), ctx, sp_final_job);
    }
  }
  objc2_gil_restore(tok);
}

void mbt_sp_speech_cancel(void) {
  int32_t tok = objc2_gil_release();
  @autoreleasepool {
    sp_take_end(0);
    pthread_mutex_lock(&s_samples_mu);
    s_sample_len = 0;
    pthread_mutex_unlock(&s_samples_mu);
    sp_apply_warm();
  }
  objc2_gil_restore(tok);
}

/* ---- Offscreen transcription of an audio file (smoke runner) ---- */

/* Reads `path` as 16 kHz mono float; returns malloc'd samples or NULL. */
static float *sp_read_audio_file(const char *path, size_t *len_out, char *err, size_t err_cap) {
  *len_out = 0;
  NSError *nsErr = nil;
  AVAudioFile *file = [[AVAudioFile alloc] initForReading:[NSURL fileURLWithPath:[NSString stringWithUTF8String:path]]
                                                    error:&nsErr];
  if (file == nil) {
    snprintf(err, err_cap, "cannot open %s", path);
    return NULL;
  }
  AVAudioFormat *fmt = [file processingFormat];
  AVAudioFrameCount frames = (AVAudioFrameCount)[file length];
  AVAudioPCMBuffer *in = [[AVAudioPCMBuffer alloc] initWithPCMFormat:fmt frameCapacity:frames];
  if (in == nil || ![file readIntoBuffer:in error:&nsErr]) {
    [in release];
    [file release];
    snprintf(err, err_cap, "cannot read %s", path);
    return NULL;
  }
  if (s_target_format == nil) {
    s_target_format = [[AVAudioFormat alloc] initWithCommonFormat:AVAudioPCMFormatFloat32
                                                       sampleRate:16000.0
                                                         channels:1
                                                      interleaved:NO];
  }
  AVAudioConverter *converter = [[AVAudioConverter alloc] initFromFormat:fmt toFormat:s_target_format];
  AVAudioFrameCount cap = (AVAudioFrameCount)((double)frames * 16000.0 / [fmt sampleRate]) + 4096;
  AVAudioPCMBuffer *out = [[AVAudioPCMBuffer alloc] initWithPCMFormat:s_target_format frameCapacity:cap];
  float *samples = NULL;
  if (converter != nil && out != nil) {
    __block BOOL supplied = NO;
    [converter convertToBuffer:out error:&nsErr withInputFromBlock:^AVAudioBuffer *(AVAudioPacketCount inPackets, AVAudioConverterInputStatus *outStatus) {
      (void)inPackets;
      if (supplied) {
        *outStatus = AVAudioConverterInputStatus_EndOfStream;
        return nil;
      }
      supplied = YES;
      *outStatus = AVAudioConverterInputStatus_HaveData;
      return in;
    }];
    AVAudioFrameCount got = [out frameLength];
    samples = (float *)malloc((got > 0 ? got : 1) * sizeof(float));
    if (samples != NULL) {
      memcpy(samples, [out floatChannelData][0], got * sizeof(float));
      *len_out = got;
    }
  } else {
    snprintf(err, err_cap, "cannot convert %s to 16 kHz", path);
  }
  [out release];
  [converter release];
  [in release];
  [file release];
  return samples;
}

/* Loads `repo` and runs the post-capture path over the audio file at `path`,
   splitting at `cuts` (20 ms frames). Returns "<heard>T<parts>" (heard is 0
   or 1; parts joined by the unit separator) or "E<error>". */
void *mbt_sp_transcribe_file(const char *path, const char *repo,
                             const int32_t *cuts, int32_t n_cuts) {
  int32_t tok = objc2_gil_release();
  char err[512];
  char *result = NULL;
  @autoreleasepool {
    int32_t gen = atomic_fetch_add(&s_load_gen, 1) + 1;
    size_t len = 0;
    float *samples = NULL;
    char **parts = NULL;
    int n_parts = 0;
    int heard = 0;
    size_t *marks = NULL;
    int n_marks = cuts != NULL && n_cuts > 0 ? n_cuts : 0;
    if (n_marks > 0) {
      marks = (size_t *)malloc((size_t)n_marks * sizeof(size_t));
      if (marks != NULL) {
        for (int i = 0; i < n_marks; i++) {
          marks[i] = cuts[i] > 0 ? (size_t)cuts[i] * SP_FRAME : 0;
        }
      } else {
        n_marks = 0;
      }
    }
    if (!sp_load_model_sync(repo, gen, err, sizeof(err))) {
      if (err[0] == '\0') snprintf(err, sizeof(err), "voice model load superseded");
    } else if ((samples = sp_read_audio_file(path, &len, err, sizeof(err))) == NULL) {
    } else if (!sp_transcribe(samples, len, marks, n_marks, &parts, &n_parts, &heard, NULL)) {
      snprintf(err, sizeof(err), "voice model not loaded");
    } else {
      char *joined = sp_join_parts(parts, n_parts);
      size_t n = joined ? strlen(joined) : 0;
      result = (char *)malloc(n + 3);
      result[0] = heard ? '1' : '0';
      result[1] = 'T';
      memcpy(result + 2, joined ? joined : "", n + 1);
      free(joined);
    }
    if (parts != NULL) {
      for (int i = 0; i < n_parts; i++) free(parts[i]);
      free(parts);
    }
    free(marks);
    free(samples);
  }
  if (result == NULL) {
    result = (char *)malloc(strlen(err) + 2);
    result[0] = 'E';
    strcpy(result + 1, err);
  }
  objc2_gil_restore(tok);
  void *bytes = objc2_cstr_to_bytes(result);
  free(result);
  return bytes;
}

/* ---- Offscreen live session (smoke runner) ----
 *
 * Plays an audio file into the take buffer as a running take would, `speed`
 * times faster than real time, closing a part at each cut as the audio
 * reaches it (as a selection change would), then stops the take. Prints each
 * part as it arrives and how long the final transcript took after the stop.
 * With `early` 0 no part is closed before the stop (the old path). */
static double s_sim_t0 = 0;
static double s_sim_stop = 0;
static _Atomic int s_sim_done = 0;

static double sp_now_s(void) {
  struct timespec ts;
  clock_gettime(CLOCK_MONOTONIC, &ts);
  return (double)ts.tv_sec + (double)ts.tv_nsec / 1e9;
}

static void sp_sim_tap(int32_t kind, int32_t arg1, int32_t arg2, const char *text) {
  (void)arg1;
  double t = sp_now_s();
  if (kind == SP_EVT_SPEECH_PART) {
    const char *said = strchr(text, '\x1f');
    printf("%7.2fs  part %d decoded (heard %d, ends at frame %.*s): %s\n", t - s_sim_t0,
           arg2 >> 1, arg2 & 1, said ? (int)(said - text) : 0, text, said ? said + 1 : text);
  } else if (kind == SP_EVT_SPEECH_FINAL || kind == SP_EVT_RECOVERED) {
    printf("%s %.2fs after stop (heard %d)\n",
           kind == SP_EVT_RECOVERED ? "recovered" : "final", t - s_sim_stop, arg2);
    int idx = 0;
    const char *at = text;
    for (;;) {
      const char *end = strchr(at, '\x1f');
      size_t n = end ? (size_t)(end - at) : strlen(at);
      printf("  final[%d]: %.*s\n", idx++, (int)n, at);
      if (end == NULL) break;
      at = end + 1;
    }
    atomic_store(&s_sim_done, 1);
  } else if (kind == SP_EVT_SPEECH_FAILED) {
    printf("failed: %s\n", text);
    atomic_store(&s_sim_done, 1);
  }
  fflush(stdout);
}

int32_t mbt_sp_simulate_session(const char *path, const char *repo, const int32_t *cuts,
                                int32_t n_cuts, int32_t speed, int32_t early,
                                const char *spool_path, int32_t crash_frame) {
  int32_t tok = objc2_gil_release();
  int32_t ok = 0;
  @autoreleasepool {
    char err[512];
    size_t len = 0;
    float *samples = NULL;
    int32_t gen = atomic_fetch_add(&s_load_gen, 1) + 1;
    if (!sp_load_model_sync(repo, gen, err, sizeof(err))) {
      fprintf(stderr, "load failed: %s\n", err);
    } else if ((samples = sp_read_audio_file(path, &len, err, sizeof(err))) == NULL) {
      fprintf(stderr, "read failed: %s\n", err);
    } else {
      const int32_t take = 1;
      if (spool_path != NULL && spool_path[0] != '\0') mbt_sp_spool_set_path(spool_path);
      s_evt_tap = sp_sim_tap;
      atomic_store(&s_sim_done, 0);
      pthread_mutex_lock(&s_samples_mu);
      sp_take_begin_locked(0);
      s_capture_take = take;
      pthread_mutex_unlock(&s_samples_mu);
      s_has_active_take = 1;
      s_active_take = take;
      s_take_cold = 0;
      s_sim_t0 = sp_now_s();
      int next_cut = 0;
      size_t step = SP_RATE / 10; /* 100 ms of audio per step */
      for (size_t at = 0; at < len; at += step) {
        size_t n = len - at < step ? len - at : step;
        sp_capture_push(samples + at, n);
        while (early && next_cut < n_cuts && (size_t)cuts[next_cut] * SP_FRAME <= at + n) {
          mbt_sp_speech_close_part(take, next_cut, cuts[next_cut]);
          next_cut++;
        }
        usleep((useconds_t)(100000 / (speed > 0 ? speed : 1)));
        /* A crash: the process ends here with the take still running. */
        if (crash_frame > 0 && at + n >= (size_t)crash_frame * SP_FRAME) {
          printf("%7.2fs  crash at %.1f s of audio\n", sp_now_s() - s_sim_t0,
                 (double)(at + n) / SP_RATE);
          fflush(stdout);
          _exit(3);
        }
      }
      pthread_mutex_lock(&s_samples_mu);
      s_release_samples = s_sample_len;
      pthread_mutex_unlock(&s_samples_mu);
      s_sim_stop = sp_now_s();
      printf("%7.2fs  stop (%.0f s of audio, %d cuts)\n", s_sim_stop - s_sim_t0,
             (double)len / SP_RATE, n_cuts);
      fflush(stdout);
      mbt_sp_speech_stop(take, "", 0, cuts, n_cuts);
      while (!atomic_load(&s_sim_done)) usleep(20000);
      s_evt_tap = NULL;
      ok = 1;
    }
    free(samples);
  }
  objc2_gil_restore(tok);
  return ok;
}

/* ---- Recovering a spooled take ----
 *
 * Decodes the spool file at `path` (16 kHz mono int16) from `from_frame`,
 * split at `cuts` (absolute frames), on the decode queue, and posts
 * SP_EVT_RECOVERED. A missing or short file decodes to empty parts. */
typedef struct {
  char *path;
  size_t from;
  size_t *cuts;
  int n_cuts;
} sp_recover_job_t;

static float *sp_read_spool(const char *path, size_t *len_out) {
  *len_out = 0;
  FILE *f = fopen(path, "rb");
  if (f == NULL) return NULL;
  float *samples = NULL;
  if (fseek(f, 0, SEEK_END) == 0) {
    long bytes = ftell(f);
    size_t n = bytes > 0 ? (size_t)bytes / sizeof(int16_t) : 0;
    int16_t *pcm = n > 0 ? (int16_t *)malloc(n * sizeof(int16_t)) : NULL;
    if (pcm != NULL && fseek(f, 0, SEEK_SET) == 0 &&
        fread(pcm, sizeof(int16_t), n, f) == n) {
      samples = (float *)malloc(n * sizeof(float));
      if (samples != NULL) {
        for (size_t i = 0; i < n; i++) samples[i] = (float)pcm[i] / 32767.0f;
        *len_out = n;
      }
    }
    free(pcm);
  }
  fclose(f);
  return samples;
}

static void sp_recover_job(void *arg) {
  sp_recover_job_t *job = (sp_recover_job_t *)arg;
  size_t len = 0;
  float *samples = sp_read_spool(job->path, &len);
  size_t from = job->from < len ? job->from : len;
  for (int i = 0; i < job->n_cuts; i++) {
    job->cuts[i] = job->cuts[i] > from ? job->cuts[i] - from : 0;
  }
  char **parts = NULL;
  int n_parts = 0;
  int heard = 0;
  if (sp_transcribe(samples != NULL ? samples + from : NULL, len - from, job->cuts,
                    job->n_cuts, &parts, &n_parts, &heard, NULL)) {
    char *joined = sp_join_parts(parts, n_parts);
    sp_evt_push(SP_EVT_RECOVERED, 1, heard, joined ? joined : "");
    free(joined);
    for (int i = 0; i < n_parts; i++) free(parts[i]);
    free(parts);
  } else {
    sp_evt_push(SP_EVT_RECOVERED, 0, 0, "");
  }
  free(samples);
  free(job->cuts);
  free(job->path);
  free(job);
}

void mbt_sp_recover_take(const char *path, int32_t from_frame, const int32_t *cuts,
                         int32_t n_cuts) {
  sp_recover_job_t *job = (sp_recover_job_t *)calloc(1, sizeof(sp_recover_job_t));
  if (job == NULL) return;
  job->path = strdup(path);
  job->from = from_frame > 0 ? (size_t)from_frame * SP_FRAME : 0;
  job->n_cuts = cuts != NULL && n_cuts > 0 ? n_cuts : 0;
  if (job->n_cuts > 0) {
    job->cuts = (size_t *)malloc((size_t)job->n_cuts * sizeof(size_t));
    for (int i = 0; i < job->n_cuts; i++) {
      job->cuts[i] = cuts[i] > 0 ? (size_t)cuts[i] * SP_FRAME : 0;
    }
  }
  dispatch_async_f(sp_decode_queue(), job, sp_recover_job);
}

/* Smoke runner: loads `repo`, then recovers the spool at `path` as above and
   prints the parts. */
int32_t mbt_sp_simulate_recovery(const char *path, const char *repo, int32_t from_frame,
                                 const int32_t *cuts, int32_t n_cuts) {
  int32_t tok = objc2_gil_release();
  int32_t ok = 0;
  @autoreleasepool {
    char err[512];
    int32_t gen = atomic_fetch_add(&s_load_gen, 1) + 1;
    if (!sp_load_model_sync(repo, gen, err, sizeof(err))) {
      fprintf(stderr, "load failed: %s\n", err);
    } else {
      s_evt_tap = sp_sim_tap;
      atomic_store(&s_sim_done, 0);
      s_sim_stop = sp_now_s();
      mbt_sp_recover_take(path, from_frame, cuts, n_cuts);
      while (!atomic_load(&s_sim_done)) usleep(20000);
      s_evt_tap = NULL;
      ok = 1;
    }
  }
  objc2_gil_restore(tok);
  return ok;
}
