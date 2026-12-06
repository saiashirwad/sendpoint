/* sherpa-onnx dlopen worker, NSURLSession model downloader, and AVAudioEngine 16 kHz capture (non-ARC). */

#include "sp_bridge.h"

#include <moonbit.h>
#include <sherpa-onnx/c-api/c-api.h>
#import <AVFoundation/AVFoundation.h>
#import <AudioToolbox/AudioToolbox.h>
#import <CoreAudio/CoreAudio.h>
#import <Foundation/Foundation.h>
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

void sp_evt_push(int32_t kind, int32_t arg1, int32_t arg2, const char *text) {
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

  return (fn_create_recognizer && fn_destroy_recognizer && fn_create_stream &&
          fn_destroy_stream && fn_accept_waveform && fn_decode_stream &&
          fn_get_result && fn_destroy_result)
             ? 1
             : 0;
}

int32_t mbt_sp_asr_check(void) {
  return sp_ensure_asr_loaded() ? 1 : 0;
}

static AVAudioEngine *s_audio_engine = nil;
static AVAudioFormat *s_target_format = nil;
static AudioDeviceID s_audio_dev = kAudioObjectUnknown;
static pthread_mutex_t s_samples_mu = PTHREAD_MUTEX_INITIALIZER;
static float *s_samples = NULL;
static size_t s_sample_len = 0;
static size_t s_sample_cap = 0;
static _Atomic uint32_t s_meter_bits = 0;
static int32_t s_has_active_take = 0;
static int32_t s_active_take = 0;

static pthread_mutex_t s_engine_mu = PTHREAD_MUTEX_INITIALIZER;
static const SherpaOnnxOfflineRecognizer *s_asr_engine = NULL;
static _Atomic int32_t s_load_gen = 0;

static void sp_samples_clear(void) {
  pthread_mutex_lock(&s_samples_mu);
  s_sample_len = 0;
  pthread_mutex_unlock(&s_samples_mu);
}

static void sp_samples_append(const float *data, size_t count) {
  if (count == 0 || data == NULL) return;
  pthread_mutex_lock(&s_samples_mu);
  if (s_sample_len + count > s_sample_cap) {
    size_t next_cap = s_sample_cap ? s_sample_cap : 16384;
    while (next_cap < s_sample_len + count) next_cap *= 2;
    float *next = (float *)realloc(s_samples, next_cap * sizeof(float));
    if (next != NULL) {
      s_samples = next;
      s_sample_cap = next_cap;
    }
  }
  if (s_samples != NULL && s_sample_len + count <= s_sample_cap) {
    memcpy(s_samples + s_sample_len, data, count * sizeof(float));
    s_sample_len += count;
  }
  pthread_mutex_unlock(&s_samples_mu);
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

static void sp_use_default_input(void) {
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

typedef struct {
  const char *id;
  const char *url;
  int is_qwen3;
} sp_model_spec_t;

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
    if (pct != _lastPct) {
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
    [fm removeItemAtPath:archivePath error:nil];
    [fm removeItemAtPath:stagePath error:nil];

    sp_evt_push(SP_EVT_VOICE_STATE, 1, 0, "");

    SpModelDownloader *dl = [[SpModelDownloader alloc] init];
    dl->_gen = gen;
    dl->_lastPct = 0;
    dl->_sem = dispatch_semaphore_create(0);
    dl->_destArchivePath = [archivePath retain];
    dl->_errorMsg = nil;
    dl->_ok = NO;

    NSOperationQueue *q = [[NSOperationQueue alloc] init];
    q.maxConcurrentOperationCount = 1;
    NSURLSessionConfiguration *cfg = [NSURLSessionConfiguration ephemeralSessionConfiguration];
    cfg.timeoutIntervalForRequest = 30.0;
    cfg.timeoutIntervalForResource = 1800.0;
    NSURLSession *sess = [NSURLSession sessionWithConfiguration:cfg delegate:dl delegateQueue:q];
    NSURL *url = [NSURL URLWithString:[NSString stringWithUTF8String:spec->url]];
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
      [fm removeItemAtPath:archivePath error:nil];
      return 0;
    }
    if (!ok) {
      [fm removeItemAtPath:archivePath error:nil];
      snprintf(err_buf, err_cap, "%s",
               errMsg ? [errMsg UTF8String] : "Voice model download failed");
      return 0;
    }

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

static void *sp_load_worker(void *arg) {
  sp_load_ctx_t *ctx = (sp_load_ctx_t *)arg;
  if (!sp_ensure_asr_loaded()) {
    if (atomic_load(&s_load_gen) == ctx->gen) {
      sp_evt_push(SP_EVT_VOICE_STATE, 3, 0,
                  "Voice engine unavailable: libsherpa-onnx-c-api.dylib missing");
    }
    free(ctx->repo);
    free(ctx);
    return NULL;
  }

  sp_model_spec_t spec = sp_resolve_model_spec(ctx->repo);
  const char *home = getenv("HOME");
  if (home == NULL || home[0] == '\0') home = "/tmp";
  char models_root[2048];
  char model_dir[2048];
  snprintf(models_root, sizeof(models_root),
           "%s/Library/Caches/app.sendpoint/models", home);
  snprintf(model_dir, sizeof(model_dir), "%s/%s", models_root, spec.id);

  if (!sp_model_dir_ready(model_dir, spec.is_qwen3)) {
    char err_buf[512];
    err_buf[0] = '\0';
    if (!sp_download_and_extract(&spec, models_root, model_dir, ctx->gen,
                                 err_buf, sizeof(err_buf))) {
      if (atomic_load(&s_load_gen) == ctx->gen) {
        sp_evt_push(SP_EVT_VOICE_STATE, 3, 0,
                    err_buf[0] ? err_buf : "Voice model download failed");
      }
      free(ctx->repo);
      free(ctx);
      return NULL;
    }
  }

  if (atomic_load(&s_load_gen) != ctx->gen) {
    free(ctx->repo);
    free(ctx);
    return NULL;
  }

  const SherpaOnnxOfflineRecognizer *engine = sp_create_recognizer(&spec, model_dir);
  if (atomic_load(&s_load_gen) != ctx->gen) {
    if (engine != NULL) fn_destroy_recognizer(engine);
  } else if (engine != NULL) {
    pthread_mutex_lock(&s_engine_mu);
    if (s_asr_engine != NULL) fn_destroy_recognizer(s_asr_engine);
    s_asr_engine = engine;
    pthread_mutex_unlock(&s_engine_mu);
    sp_evt_push(SP_EVT_VOICE_STATE, 2, 0, "");
  } else {
    sp_evt_push(SP_EVT_VOICE_STATE, 3, 0, "Voice model unavailable: load failed");
  }
  free(ctx->repo);
  free(ctx);
  return NULL;
}

int32_t mbt_sp_speech_model_cached(const char *repo) {
  sp_model_spec_t spec = sp_resolve_model_spec(repo);
  const char *home = getenv("HOME");
  if (home == NULL || home[0] == '\0') home = "/tmp";
  char model_dir[2048];
  snprintf(model_dir, sizeof(model_dir),
           "%s/Library/Caches/app.sendpoint/models/%s", home, spec.id);
  return sp_model_dir_ready(model_dir, spec.is_qwen3) ? 1 : 0;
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

void mbt_sp_speech_start(int32_t take) {
  int32_t tok = objc2_gil_release();
  @autoreleasepool {
    sp_samples_clear();
    s_has_active_take = 1;
    s_active_take = take;
    sp_use_default_input();
    AVAudioInputNode *input = [s_audio_engine inputNode];
    AVAudioFormat *micFormat = [input inputFormatForBus:0];
    AVAudioConverter *converter = [[AVAudioConverter alloc] initFromFormat:micFormat toFormat:s_target_format];
    if (converter != nil) {
      [input removeTapOnBus:0];
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
      [input installTapOnBus:0 bufferSize:1024 format:micFormat block:^(AVAudioPCMBuffer *buffer, AVAudioTime *when) {
        (void)when;
        float *const *ch = [buffer floatChannelData];
        AVAudioFrameCount frames = [buffer frameLength];
        if (ch != NULL && ch[0] != NULL && frames > 0) {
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
        if (outBuf != nil) {
          __block BOOL supplied = NO;
          NSError *err = nil;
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
          float *const *outCh = [outBuf floatChannelData];
          if (err == nil && [outBuf frameLength] > 0 && outCh != NULL && outCh[0] != NULL) {
            sp_samples_append(outCh[0], (size_t)[outBuf frameLength]);
          }
          [outBuf release];
        }
      }];
#pragma clang diagnostic pop
      NSError *startErr = nil;
      if (![s_audio_engine startAndReturnError:&startErr]) {
        [input removeTapOnBus:0];
      }
      [converter release];
    }
  }
  objc2_gil_restore(tok);
}

static void sp_stop_mic(void) {
  if (s_audio_engine != nil) {
    [[s_audio_engine inputNode] removeTapOnBus:0];
    [s_audio_engine stop];
  }
  sp_meter_set(0.0f);
}

typedef struct {
  int32_t take;
  float *samples;
  size_t len;
  char *quote;
} sp_transcribe_ctx_t;

static void *sp_transcribe_worker(void *arg) {
  sp_transcribe_ctx_t *ctx = (sp_transcribe_ctx_t *)arg;
  pthread_mutex_lock(&s_engine_mu);
  const SherpaOnnxOfflineRecognizer *engine = s_asr_engine;
  if (engine == NULL || !sp_ensure_asr_loaded()) {
    pthread_mutex_unlock(&s_engine_mu);
    sp_evt_push(SP_EVT_SPEECH_FINAL, ctx->take, 0, "");
    free(ctx->samples);
    free(ctx->quote);
    free(ctx);
    return NULL;
  }

  const SherpaOnnxOfflineStream *stream = fn_create_stream(engine);
  char *trimmed = NULL;
  if (stream != NULL) {
    fn_accept_waveform(stream, 16000, ctx->samples, (int32_t)ctx->len);
    fn_decode_stream(engine, stream);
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
  pthread_mutex_unlock(&s_engine_mu);

  sp_evt_push(SP_EVT_SPEECH_FINAL, ctx->take, 0, trimmed ? trimmed : "");
  free(trimmed);
  free(ctx->samples);
  free(ctx->quote);
  free(ctx);
  return NULL;
}

void mbt_sp_speech_stop(int32_t take, const char *quote) {
  char *quote_copy = strdup(quote ? quote : "");
  int32_t tok = objc2_gil_release();
  @autoreleasepool {
    if (!s_has_active_take || s_active_take != take) {
      free(quote_copy);
      objc2_gil_restore(tok);
      return;
    }
    sp_stop_mic();
    s_has_active_take = 0;

    pthread_mutex_lock(&s_samples_mu);
    size_t len = s_sample_len;
    float *copied = NULL;
    if (len >= 800 && s_samples != NULL) {
      copied = (float *)malloc(len * sizeof(float));
      if (copied != NULL) memcpy(copied, s_samples, len * sizeof(float));
    }
    s_sample_len = 0;
    pthread_mutex_unlock(&s_samples_mu);

    if (copied == NULL || len < 800) {
      free(copied);
      free(quote_copy);
      sp_evt_push(SP_EVT_SPEECH_FINAL, take, 0, "");
    } else {
      sp_transcribe_ctx_t *ctx = (sp_transcribe_ctx_t *)calloc(1, sizeof(sp_transcribe_ctx_t));
      ctx->take = take;
      ctx->samples = copied;
      ctx->len = len;
      ctx->quote = quote_copy;
      pthread_t th;
      pthread_create(&th, NULL, sp_transcribe_worker, ctx);
      pthread_detach(th);
    }
  }
  objc2_gil_restore(tok);
}

void mbt_sp_speech_cancel(void) {
  int32_t tok = objc2_gil_release();
  @autoreleasepool {
    sp_stop_mic();
    s_has_active_take = 0;
    sp_samples_clear();
  }
  objc2_gil_restore(tok);
}
