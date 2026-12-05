/* Focused native OS/audio/ASR C stub (non-ARC) for Carbon hotkeys, AX selection, CGEvent keystrokes, fonts, and Qwen3-ASR. */

#include <moonbit.h>
#import <AVFoundation/AVFoundation.h>
#import <ApplicationServices/ApplicationServices.h>
#import <AudioToolbox/AudioToolbox.h>
#import <Carbon/Carbon.h>
#import <CoreAudio/CoreAudio.h>
#import <CoreText/CoreText.h>
#import <Foundation/Foundation.h>
#include <dlfcn.h>
#include <mach-o/dyld.h>
#include <math.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>

extern void *objc2_cstr_to_bytes(const char *utf8);
extern int32_t objc2_gil_release(void);
extern void objc2_gil_restore(int32_t token);

/* -------------------------------------------------------------------------- */
/* Thread-safe MPSC event queue -> main-thread NSNotification wakeup          */
/* -------------------------------------------------------------------------- */

enum {
  SP_EVT_NONE = 0,
  SP_EVT_HOTKEY = 1,
  SP_EVT_KEY_PROBLEM = 2,
  SP_EVT_VOICE_STATE = 3,
  SP_EVT_SPEECH_FINAL = 4,
};

typedef struct {
  int32_t kind;
  int32_t arg1;
  int32_t arg2;
  char *text;
} sp_evt_t;

#define SP_EVT_CAP 1024
static sp_evt_t sp_evt_ring[SP_EVT_CAP];
static int sp_evt_head = 0;
static int sp_evt_tail = 0;
static pthread_mutex_t sp_evt_mu = PTHREAD_MUTEX_INITIALIZER;
static _Atomic int32_t sp_wake_pending = 0;
static sp_evt_t sp_cur_evt = {0, 0, 0, NULL};

static void sp_evt_push(int32_t kind, int32_t arg1, int32_t arg2, const char *text) {
  pthread_mutex_lock(&sp_evt_mu);
  int next = (sp_evt_tail + 1) % SP_EVT_CAP;
  if (next != sp_evt_head) {
    sp_evt_ring[sp_evt_tail].kind = kind;
    sp_evt_ring[sp_evt_tail].arg1 = arg1;
    sp_evt_ring[sp_evt_tail].arg2 = arg2;
    if (sp_evt_ring[sp_evt_tail].text != NULL) {
      free(sp_evt_ring[sp_evt_tail].text);
      sp_evt_ring[sp_evt_tail].text = NULL;
    }
    if (text != NULL) {
      sp_evt_ring[sp_evt_tail].text = strdup(text);
    }
    sp_evt_tail = next;
  }
  pthread_mutex_unlock(&sp_evt_mu);

  int32_t expected = 0;
  if (atomic_compare_exchange_strong(&sp_wake_pending, &expected, 1)) {
    dispatch_async(dispatch_get_main_queue(), ^{
      @autoreleasepool {
        atomic_store(&sp_wake_pending, 0);
        [[NSNotificationCenter defaultCenter]
            postNotificationName:@"SendpointBridgeEventsReady"
                          object:nil];
      }
    });
  }
}

int32_t mbt_sp_pop_event(void) {
  pthread_mutex_lock(&sp_evt_mu);
  if (sp_cur_evt.text != NULL) {
    free(sp_cur_evt.text);
    sp_cur_evt.text = NULL;
  }
  if (sp_evt_head == sp_evt_tail) {
    sp_cur_evt.kind = 0;
    sp_cur_evt.arg1 = 0;
    sp_cur_evt.arg2 = 0;
    pthread_mutex_unlock(&sp_evt_mu);
    return 0;
  }
  sp_cur_evt = sp_evt_ring[sp_evt_head];
  sp_evt_ring[sp_evt_head].kind = 0;
  sp_evt_ring[sp_evt_head].text = NULL;
  sp_evt_head = (sp_evt_head + 1) % SP_EVT_CAP;
  pthread_mutex_unlock(&sp_evt_mu);
  return sp_cur_evt.kind;
}

int32_t mbt_sp_event_arg1(void) { return sp_cur_evt.arg1; }
int32_t mbt_sp_event_arg2(void) { return sp_cur_evt.arg2; }
void *mbt_sp_event_text(void) {
  return objc2_cstr_to_bytes(sp_cur_evt.text ? sp_cur_evt.text : "");
}

/* -------------------------------------------------------------------------- */
/* Bundled Fonts                                                              */
/* -------------------------------------------------------------------------- */

static void sp_register_fonts_dir(NSURL *dirURL) {
  if (dirURL == nil) return;
  NSArray *contents = [[NSFileManager defaultManager]
      contentsOfDirectoryAtURL:dirURL
    includingPropertiesForKeys:nil
                       options:0
                         error:nil];
  for (NSURL *fileURL in contents) {
    NSString *ext = [[fileURL pathExtension] lowercaseString];
    if ([ext isEqualToString:@"ttf"] || [ext isEqualToString:@"otf"]) {
      CTFontManagerRegisterFontsForURL((CFURLRef)fileURL, kCTFontManagerScopeProcess, NULL);
    }
  }
}

__attribute__((constructor)) static void sp_register_fonts(void) {
  @autoreleasepool {
    NSURL *resURL = [[NSBundle mainBundle] resourceURL];
    if (resURL != nil) {
      sp_register_fonts_dir([resURL URLByAppendingPathComponent:@"Fonts"]);
    }
    sp_register_fonts_dir([NSURL fileURLWithPath:@"./Resources/Fonts"]);
  }
}

/* -------------------------------------------------------------------------- */
/* Accessibility Selection & CGEvent Keystrokes                               */
/* -------------------------------------------------------------------------- */

int32_t mbt_sp_ax_trusted(int32_t prompt) {
  int32_t tok = objc2_gil_release();
  Boolean trusted = false;
  @autoreleasepool {
    NSDictionary *opts = @{ (id)kAXTrustedCheckOptionPrompt : @(prompt != 0) };
    trusted = AXIsProcessTrustedWithOptions((CFDictionaryRef)opts);
  }
  objc2_gil_restore(tok);
  return trusted ? 1 : 0;
}

void *mbt_sp_selection_read_tagged(void) {
  if (!AXIsProcessTrusted()) {
    return objc2_cstr_to_bytes("0");
  }
  int32_t tok = objc2_gil_release();
  void *result_bytes = NULL;
  @autoreleasepool {
    AXUIElementRef sys = AXUIElementCreateSystemWide();
    AXUIElementSetMessagingTimeout(sys, 0.1f);
    CFTypeRef focusedRef = NULL;
    AXError err = AXUIElementCopyAttributeValue(sys, kAXFocusedUIElementAttribute, &focusedRef);
    CFRelease(sys);
    if (err == kAXErrorSuccess && focusedRef != NULL) {
      AXUIElementRef focused = (AXUIElementRef)focusedRef;
      AXUIElementSetMessagingTimeout(focused, 0.1f);
      CFTypeRef selRef = NULL;
      if (AXUIElementCopyAttributeValue(focused, kAXSelectedTextAttribute, &selRef) == kAXErrorSuccess &&
          selRef != NULL && CFGetTypeID(selRef) == CFStringGetTypeID()) {
        NSString *selStr = (NSString *)selRef;
        if ([selStr length] > 0) {
          const char *utf8 = [selStr UTF8String];
          if (utf8 != NULL) {
            size_t len = strlen(utf8);
            char *buf = (char *)malloc(len + 2);
            if (buf != NULL) {
              buf[0] = '1';
              memcpy(buf + 1, utf8, len + 1);
              objc2_gil_restore(tok);
              result_bytes = objc2_cstr_to_bytes(buf);
              free(buf);
              CFRelease(selRef);
              CFRelease(focusedRef);
              return result_bytes;
            }
          }
        } else {
          CFTypeRef countRef = NULL;
          CFTypeRef rangeRef = NULL;
          int64_t count = 0;
          if (AXUIElementCopyAttributeValue(focused, kAXNumberOfCharactersAttribute, &countRef) == kAXErrorSuccess &&
              countRef != NULL && CFGetTypeID(countRef) == CFNumberGetTypeID()) {
            CFNumberGetValue((CFNumberRef)countRef, kCFNumberSInt64Type, &count);
          }
          if (countRef != NULL) CFRelease(countRef);
          if (count > 0 &&
              AXUIElementCopyAttributeValue(focused, kAXSelectedTextRangeAttribute, &rangeRef) == kAXErrorSuccess &&
              rangeRef != NULL) {
            CFRange r = CFRangeMake(0, 0);
            if (AXValueGetValue((AXValueRef)rangeRef, kAXValueTypeCFRange, &r) && r.length == 0) {
              CFRelease(rangeRef);
              CFRelease(selRef);
              CFRelease(focusedRef);
              objc2_gil_restore(tok);
              return objc2_cstr_to_bytes("1");
            }
          }
          if (rangeRef != NULL) CFRelease(rangeRef);
        }
      }
      if (selRef != NULL) CFRelease(selRef);
      CFRelease(focusedRef);
    }
  }
  objc2_gil_restore(tok);
  return objc2_cstr_to_bytes("0");
}

int32_t mbt_sp_held_modifiers(void) {
  CGEventFlags flags = CGEventSourceFlagsState(kCGEventSourceStateCombinedSessionState);
  CGEventFlags held = flags & (kCGEventFlagMaskControl | kCGEventFlagMaskAlternate | kCGEventFlagMaskShift);
  return held != 0 ? 1 : 0;
}

void mbt_sp_post_command_key(int32_t keycode) {
  int32_t tok = objc2_gil_release();
  CGEventSourceRef src = CGEventSourceCreate(kCGEventSourceStateCombinedSessionState);
  for (int i = 0; i < 2; i++) {
    CGEventRef ev = CGEventCreateKeyboardEvent(src, (CGKeyCode)keycode, i == 0);
    if (ev != NULL) {
      CGEventSetFlags(ev, kCGEventFlagMaskCommand);
      CGEventPost(kCGAnnotatedSessionEventTap, ev);
      CFRelease(ev);
    }
  }
  if (src != NULL) CFRelease(src);
  objc2_gil_restore(tok);
}

/* -------------------------------------------------------------------------- */
/* Carbon Global Hotkeys (Press + Release)                                    */
/* -------------------------------------------------------------------------- */

static const OSType SP_HOTKEY_SIG = 0x53445054u; /* 'SDPT' */
static EventHandlerRef s_hk_handler = NULL;
static EventHotKeyRef s_hk_refs[16];
static int s_hk_ref_count = 0;
static int32_t s_bind_codes[16];
static int32_t s_bind_mods[16];
static char *s_bind_names[16];

static OSStatus sp_hotkey_cb(EventHandlerCallRef next, EventRef event, void *user) {
  (void)next;
  (void)user;
  EventHotKeyID hk_id = {0, 0};
  if (GetEventParameter(event, kEventParamDirectObject, typeEventHotKeyID,
                        NULL, sizeof(hk_id), NULL, &hk_id) != noErr) {
    return eventNotHandledErr;
  }
  if (hk_id.signature != SP_HOTKEY_SIG || hk_id.id == 0) {
    return eventNotHandledErr;
  }
  int32_t action = (int32_t)(hk_id.id - 1);
  bool down = GetEventKind(event) == kEventHotKeyPressed;
  sp_evt_push(SP_EVT_HOTKEY, action, down ? 1 : 0, NULL);
  return noErr;
}

void mbt_sp_keys_install(void) {
  if (s_hk_handler != NULL) return;
  EventTypeSpec specs[2] = {
    {kEventClassKeyboard, kEventHotKeyPressed},
    {kEventClassKeyboard, kEventHotKeyReleased},
  };
  int32_t tok = objc2_gil_release();
  InstallEventHandler(GetApplicationEventTarget(), sp_hotkey_cb, 2, specs, NULL, &s_hk_handler);
  objc2_gil_restore(tok);
}

void mbt_sp_keys_bind_begin(void) {
  for (int i = 0; i < 16; i++) {
    s_bind_codes[i] = -1;
    s_bind_mods[i] = 0;
    if (s_bind_names[i] != NULL) {
      free(s_bind_names[i]);
      s_bind_names[i] = NULL;
    }
  }
}

void mbt_sp_keys_bind_set(int32_t idx, int32_t code, int32_t mods, const char *name_utf8) {
  if (idx < 0 || idx >= 16) return;
  s_bind_codes[idx] = code;
  s_bind_mods[idx] = mods;
  if (s_bind_names[idx] != NULL) free(s_bind_names[idx]);
  s_bind_names[idx] = strdup(name_utf8 ? name_utf8 : "");
}

void mbt_sp_keys_bind_commit(int32_t count) {
  int32_t tok = objc2_gil_release();
  for (int i = 0; i < s_hk_ref_count; i++) {
    if (s_hk_refs[i] != NULL) UnregisterEventHotKey(s_hk_refs[i]);
    s_hk_refs[i] = NULL;
  }
  s_hk_ref_count = 0;

  int n = count < 16 ? count : 16;
  EventTargetRef target = GetApplicationEventTarget();
  for (int i = 0; i < n; i++) {
    if (s_bind_codes[i] < 0) continue;
    EventHotKeyRef ref = NULL;
    EventHotKeyID hk_id = {SP_HOTKEY_SIG, (UInt32)(i + 1)};
    OSStatus err = RegisterEventHotKey((UInt32)s_bind_codes[i], (UInt32)s_bind_mods[i],
                                       hk_id, target, 0, &ref);
    if (err == noErr && ref != NULL) {
      s_hk_refs[s_hk_ref_count++] = ref;
    } else {
      char msg[256];
      const char *nm = (s_bind_names[i] && s_bind_names[i][0]) ? s_bind_names[i] : "shortcut";
      snprintf(msg, sizeof(msg), "%s shortcut is taken by another app", nm);
      sp_evt_push(SP_EVT_KEY_PROBLEM, 0, 0, msg);
    }
  }
  objc2_gil_restore(tok);
}

/* -------------------------------------------------------------------------- */
/* Qwen3-ASR Engine + AVAudioEngine 16 kHz Mono Capture                       */
/* -------------------------------------------------------------------------- */

static void *s_asr_handle = NULL;
static int32_t (*fn_asr_version)(void) = NULL;
static void *(*fn_asr_load)(const char *, char **) = NULL;
static char *(*fn_asr_transcribe)(void *, const float *, size_t, uint32_t, const char *, char **) = NULL;
static void (*fn_asr_free)(void *) = NULL;
static void (*fn_asr_string_free)(char *) = NULL;

static int sp_file_exists(const char *path) {
  if (path == NULL || path[0] == '\0') return 0;
  struct stat st;
  return stat(path, &st) == 0 ? 1 : 0;
}

static int sp_ensure_asr_loaded(void) {
  if (s_asr_handle != NULL) return 1;

  char exe_path[2048];
  uint32_t size = sizeof(exe_path);
  if (_NSGetExecutablePath(exe_path, &size) != 0) exe_path[0] = '\0';
  char exe_dir[2048];
  strlcpy(exe_dir, exe_path, sizeof(exe_dir));
  char *slash = strrchr(exe_dir, '/');
  if (slash) *slash = '\0'; else exe_dir[0] = '\0';

  const char *cand = getenv("SENDPOINT_ASR_DYLIB");
  char buf[2048];
  if (cand == NULL || cand[0] == '\0') {
    if (exe_dir[0] != '\0') {
      snprintf(buf, sizeof(buf), "%s/../Frameworks/libsendpoint_asr.dylib", exe_dir);
      if (sp_file_exists(buf)) cand = buf;
    }
    if ((cand == NULL || cand[0] == '\0') && sp_file_exists("./dist/Sendpoint.app/Contents/Frameworks/libsendpoint_asr.dylib")) {
      cand = "./dist/Sendpoint.app/Contents/Frameworks/libsendpoint_asr.dylib";
    }
    if ((cand == NULL || cand[0] == '\0') && sp_file_exists("./asr/target/release/libsendpoint_asr.dylib")) {
      cand = "./asr/target/release/libsendpoint_asr.dylib";
    }
    if ((cand == NULL || cand[0] == '\0') && sp_file_exists("./asr/target/debug/libsendpoint_asr.dylib")) {
      cand = "./asr/target/debug/libsendpoint_asr.dylib";
    }
  }
  if (cand != NULL && cand[0] != '\0') {
    s_asr_handle = dlopen(cand, RTLD_NOW | RTLD_LOCAL);
  }
  if (s_asr_handle == NULL) {
    s_asr_handle = dlopen("libsendpoint_asr.dylib", RTLD_NOW | RTLD_LOCAL);
  }
  if (s_asr_handle == NULL) {
    fprintf(stderr, "Failed to load libsendpoint_asr.dylib: %s\n", dlerror());
    return 0;
  }

  fn_asr_version = (int32_t (*)(void))dlsym(s_asr_handle, "sp_asr_version");
  fn_asr_load = (void *(*)(const char *, char **))dlsym(s_asr_handle, "sp_asr_load");
  fn_asr_transcribe = (char *(*)(void *, const float *, size_t, uint32_t, const char *, char **))
      dlsym(s_asr_handle, "sp_asr_transcribe");
  fn_asr_free = (void (*)(void *))dlsym(s_asr_handle, "sp_asr_free");
  fn_asr_string_free = (void (*)(char *))dlsym(s_asr_handle, "sp_asr_string_free");
  return (fn_asr_version && fn_asr_load && fn_asr_transcribe && fn_asr_free && fn_asr_string_free) ? 1 : 0;
}

int32_t mbt_sp_asr_check(void) {
  if (!sp_ensure_asr_loaded()) return 0;
  return fn_asr_version() == 1 ? 1 : 0;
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
static void *s_asr_engine = NULL;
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
  int32_t gen;
  char *repo;
} sp_load_ctx_t;

static void *sp_load_worker(void *arg) {
  sp_load_ctx_t *ctx = (sp_load_ctx_t *)arg;
  if (!sp_ensure_asr_loaded()) {
    if (atomic_load(&s_load_gen) == ctx->gen) {
      sp_evt_push(SP_EVT_VOICE_STATE, 3, 0, "Voice model unavailable: libsendpoint_asr.dylib missing");
    }
    free(ctx->repo);
    free(ctx);
    return NULL;
  }

  char *err = NULL;
  void *engine = fn_asr_load(ctx->repo ? ctx->repo : "", &err);
  if (err != NULL) {
    if (atomic_load(&s_load_gen) == ctx->gen) {
      sp_evt_push(SP_EVT_VOICE_STATE, 3, 0, err);
    }
    fn_asr_string_free(err);
    if (engine != NULL) fn_asr_free(engine);
  } else if (atomic_load(&s_load_gen) != ctx->gen) {
    if (engine != NULL) fn_asr_free(engine);
  } else if (engine != NULL) {
    pthread_mutex_lock(&s_engine_mu);
    if (s_asr_engine != NULL) fn_asr_free(s_asr_engine);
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

void mbt_sp_speech_load_model(const char *repo) {
  int32_t gen = atomic_fetch_add(&s_load_gen, 1) + 1;
  char *repo_copy = strdup(repo ? repo : "Qwen/Qwen3-ASR-1.7B");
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
  void *engine = s_asr_engine;
  if (engine == NULL || !sp_ensure_asr_loaded()) {
    pthread_mutex_unlock(&s_engine_mu);
    sp_evt_push(SP_EVT_SPEECH_FINAL, ctx->take, 0, "");
    free(ctx->samples);
    free(ctx->quote);
    free(ctx);
    return NULL;
  }
  char *err = NULL;
  char *text = fn_asr_transcribe(engine, ctx->samples, ctx->len, 16000u,
                                 ctx->quote ? ctx->quote : "", &err);
  pthread_mutex_unlock(&s_engine_mu);
  if (err != NULL) fn_asr_string_free(err);
  sp_evt_push(SP_EVT_SPEECH_FINAL, ctx->take, 0, text ? text : "");
  if (text != NULL) fn_asr_string_free(text);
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

void mbt_sp_exit(int32_t code) { exit(code); }
void mbt_sp_eprintln(const char *msg) { fprintf(stderr, "%s\n", msg ? msg : ""); }
