/* Non-ARC Objective-C stub bridging MoonBit/UiAppKit to libSendpointBridge.dylib and AppKit panels. */

#include <moonbit.h>
#import <Cocoa/Cocoa.h>
#import <CoreText/CoreText.h>
#import <QuartzCore/QuartzCore.h>
#include <dlfcn.h>
#include <mach-o/dyld.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

extern void *objc2_wrap_returned(void *result, int32_t family);
extern void *objc2_unwrap(void *p);
extern void *objc2_cstr_to_bytes(const char *utf8);
extern int32_t objc2_gil_release(void);
extern void objc2_gil_restore(int32_t token);

#define SP_OBJC_FAMILY_ALLOC 0

/* -------------------------------------------------------------------------- */
/* Thread-safe MPSC event queue -> main-thread NSNotification wakeup          */
/* -------------------------------------------------------------------------- */

enum {
  SP_EVT_NONE = 0,
  SP_EVT_HOTKEY = 1,
  SP_EVT_KEY_PROBLEM = 2,
  SP_EVT_FALLBACK_QUOTE = 3,
  SP_EVT_VOICE_STATE = 4,
  SP_EVT_SPEECH_FINAL = 5,
  SP_EVT_EDITOR_INPUT = 6,
  SP_EVT_EDITOR_COMMIT = 7,
  SP_EVT_EDITOR_CANCEL = 8,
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
/* Dynamic loader for libSendpointBridge.dylib + libsendpoint_asr.dylib       */
/* -------------------------------------------------------------------------- */

static void *s_bridge_handle = NULL;
static int32_t (*fn_sp_bridge_version)(void) = NULL;
static void (*fn_sp_string_free)(char *) = NULL;
static bool (*fn_sp_ax_trusted)(bool) = NULL;
static void (*fn_sp_open_accessibility_settings)(void) = NULL;
static char *(*fn_sp_selection_read)(void) = NULL;
static void (*fn_sp_selection_copy_fallback)(double, void (*)(const char *)) = NULL;
static void (*fn_sp_selection_paste)(const char *) = NULL;
static void (*fn_sp_keys_install)(void (*)(int32_t, bool)) = NULL;
static void (*fn_sp_keys_bind)(const int32_t *, const int32_t *,
                               const char *const *, int32_t,
                               void (*)(const char *)) = NULL;
static void (*fn_sp_speech_init)(void (*)(int32_t, int32_t, const char *),
                                 void (*)(int32_t, const char *)) = NULL;
static void (*fn_sp_speech_load_model)(const char *) = NULL;
static void (*fn_sp_speech_start)(int32_t) = NULL;
static void (*fn_sp_speech_stop)(int32_t, const char *) = NULL;
static void (*fn_sp_speech_cancel)(void) = NULL;
static float (*fn_sp_speech_level)(void) = NULL;

static void bridge_keys_cb(int32_t action, bool down) {
  sp_evt_push(SP_EVT_HOTKEY, action, down ? 1 : 0, NULL);
}

static void bridge_problem_cb(const char *problem) {
  sp_evt_push(SP_EVT_KEY_PROBLEM, 0, 0, problem ? problem : "");
}

static void bridge_fallback_cb(const char *quote) {
  sp_evt_push(SP_EVT_FALLBACK_QUOTE, 0, 0, quote ? quote : "");
}

static void bridge_voice_cb(int32_t state, int32_t pct, const char *msg) {
  sp_evt_push(SP_EVT_VOICE_STATE, state, pct, msg ? msg : "");
}

static void bridge_final_cb(int32_t take, const char *text) {
  sp_evt_push(SP_EVT_SPEECH_FINAL, take, 0, text ? text : "");
}

static int sp_file_exists(const char *path) {
  if (path == NULL || path[0] == '\0') return 0;
  struct stat st;
  return stat(path, &st) == 0 ? 1 : 0;
}

static int sp_ensure_bridge_loaded(void) {
  if (s_bridge_handle != NULL) return 1;

  char exe_path[2048];
  uint32_t size = sizeof(exe_path);
  if (_NSGetExecutablePath(exe_path, &size) != 0) {
    exe_path[0] = '\0';
  }
  char exe_dir[2048];
  strlcpy(exe_dir, exe_path, sizeof(exe_dir));
  char *slash = strrchr(exe_dir, '/');
  if (slash != NULL) {
    *slash = '\0';
  } else {
    exe_dir[0] = '\0';
  }

  const char *asr_env = getenv("SENDPOINT_ASR_DYLIB");
  if (asr_env == NULL || asr_env[0] == '\0') {
    char candidate[2048];
    const char *found_asr = NULL;
    if (exe_dir[0] != '\0') {
      snprintf(candidate, sizeof(candidate), "%s/../Frameworks/libsendpoint_asr.dylib", exe_dir);
      if (sp_file_exists(candidate)) found_asr = candidate;
    }
    if (found_asr == NULL && sp_file_exists("./dist/Sendpoint.app/Contents/Frameworks/libsendpoint_asr.dylib")) {
      found_asr = "./dist/Sendpoint.app/Contents/Frameworks/libsendpoint_asr.dylib";
    }
    if (found_asr == NULL && sp_file_exists("./asr/target/release/libsendpoint_asr.dylib")) {
      found_asr = "./asr/target/release/libsendpoint_asr.dylib";
    }
    if (found_asr == NULL && sp_file_exists("./asr/target/debug/libsendpoint_asr.dylib")) {
      found_asr = "./asr/target/debug/libsendpoint_asr.dylib";
    }
    if (found_asr != NULL) {
      setenv("SENDPOINT_ASR_DYLIB", found_asr, 0);
    }
  }

  char bridge_candidate[2048];
  const char *bridge_path = getenv("SENDPOINT_BRIDGE_DYLIB");
  if (bridge_path == NULL || bridge_path[0] == '\0') {
    if (exe_dir[0] != '\0') {
      snprintf(bridge_candidate, sizeof(bridge_candidate), "%s/../Frameworks/libSendpointBridge.dylib", exe_dir);
      if (sp_file_exists(bridge_candidate)) bridge_path = bridge_candidate;
    }
    if ((bridge_path == NULL || bridge_path[0] == '\0') &&
        sp_file_exists("./dist/Sendpoint.app/Contents/Frameworks/libSendpointBridge.dylib")) {
      bridge_path = "./dist/Sendpoint.app/Contents/Frameworks/libSendpointBridge.dylib";
    }
    if ((bridge_path == NULL || bridge_path[0] == '\0') &&
        sp_file_exists("./bridge/.build/release/libSendpointBridge.dylib")) {
      bridge_path = "./bridge/.build/release/libSendpointBridge.dylib";
    }
    if ((bridge_path == NULL || bridge_path[0] == '\0') &&
        sp_file_exists("./bridge/.build/debug/libSendpointBridge.dylib")) {
      bridge_path = "./bridge/.build/debug/libSendpointBridge.dylib";
    }
  }

  if (bridge_path != NULL && bridge_path[0] != '\0') {
    s_bridge_handle = dlopen(bridge_path, RTLD_NOW | RTLD_LOCAL);
  }
  if (s_bridge_handle == NULL) {
    s_bridge_handle = dlopen("libSendpointBridge.dylib", RTLD_NOW | RTLD_LOCAL);
  }
  if (s_bridge_handle == NULL) {
    fprintf(stderr, "Failed to load libSendpointBridge.dylib: %s\n", dlerror());
    return 0;
  }

  fn_sp_bridge_version = (int32_t (*)(void))dlsym(s_bridge_handle, "sp_bridge_version");
  fn_sp_string_free = (void (*)(char *))dlsym(s_bridge_handle, "sp_string_free");
  fn_sp_ax_trusted = (bool (*)(bool))dlsym(s_bridge_handle, "sp_ax_trusted");
  fn_sp_open_accessibility_settings =
      (void (*)(void))dlsym(s_bridge_handle, "sp_open_accessibility_settings");
  fn_sp_selection_read = (char *(*)(void))dlsym(s_bridge_handle, "sp_selection_read");
  fn_sp_selection_copy_fallback = (void (*)(double, void (*)(const char *)))dlsym(
      s_bridge_handle, "sp_selection_copy_fallback");
  fn_sp_selection_paste = (void (*)(const char *))dlsym(s_bridge_handle, "sp_selection_paste");
  fn_sp_keys_install = (void (*)(void (*)(int32_t, bool)))dlsym(s_bridge_handle, "sp_keys_install");
  fn_sp_keys_bind = (void (*)(const int32_t *, const int32_t *, const char *const *, int32_t,
                              void (*)(const char *)))dlsym(s_bridge_handle, "sp_keys_bind");
  fn_sp_speech_init = (void (*)(void (*)(int32_t, int32_t, const char *),
                                void (*)(int32_t, const char *)))dlsym(s_bridge_handle, "sp_speech_init");
  fn_sp_speech_load_model =
      (void (*)(const char *))dlsym(s_bridge_handle, "sp_speech_load_model");
  fn_sp_speech_start = (void (*)(int32_t))dlsym(s_bridge_handle, "sp_speech_start");
  fn_sp_speech_stop =
      (void (*)(int32_t, const char *))dlsym(s_bridge_handle, "sp_speech_stop");
  fn_sp_speech_cancel = (void (*)(void))dlsym(s_bridge_handle, "sp_speech_cancel");
  fn_sp_speech_level = (float (*)(void))dlsym(s_bridge_handle, "sp_speech_level");
  return 1;
}

int32_t mbt_sp_bridge_check(void) {
  if (!sp_ensure_bridge_loaded()) return 0;
  if (fn_sp_bridge_version == NULL) return 0;
  return fn_sp_bridge_version() == 1 ? 1 : 0;
}

int32_t mbt_sp_ax_trusted(int32_t prompt) {
  if (!sp_ensure_bridge_loaded() || fn_sp_ax_trusted == NULL) return 0;
  int32_t tok = objc2_gil_release();
  bool trusted = fn_sp_ax_trusted(prompt != 0);
  objc2_gil_restore(tok);
  return trusted ? 1 : 0;
}

void mbt_sp_open_accessibility_settings(void) {
  if (!sp_ensure_bridge_loaded() || fn_sp_open_accessibility_settings == NULL) return;
  int32_t tok = objc2_gil_release();
  fn_sp_open_accessibility_settings();
  objc2_gil_restore(tok);
}

void *mbt_sp_selection_read_tagged(void) {
  if (!sp_ensure_bridge_loaded() || fn_sp_selection_read == NULL) {
    return objc2_cstr_to_bytes("0");
  }
  int32_t tok = objc2_gil_release();
  char *cstr = fn_sp_selection_read();
  objc2_gil_restore(tok);
  if (cstr == NULL) {
    return objc2_cstr_to_bytes("0");
  }
  size_t len = strlen(cstr);
  char *buf = (char *)malloc(len + 2);
  if (buf == NULL) {
    if (fn_sp_string_free != NULL) fn_sp_string_free(cstr);
    return objc2_cstr_to_bytes("0");
  }
  buf[0] = '1';
  memcpy(buf + 1, cstr, len + 1);
  void *res = objc2_cstr_to_bytes(buf);
  free(buf);
  if (fn_sp_string_free != NULL) fn_sp_string_free(cstr);
  return res;
}

void mbt_sp_selection_copy_fallback(double timeout) {
  if (!sp_ensure_bridge_loaded() || fn_sp_selection_copy_fallback == NULL) return;
  int32_t tok = objc2_gil_release();
  fn_sp_selection_copy_fallback(timeout, bridge_fallback_cb);
  objc2_gil_restore(tok);
}

void mbt_sp_selection_paste(const char *text) {
  if (!sp_ensure_bridge_loaded() || fn_sp_selection_paste == NULL) return;
  char *copy = strdup(text ? text : "");
  int32_t tok = objc2_gil_release();
  fn_sp_selection_paste(copy ? copy : "");
  objc2_gil_restore(tok);
  free(copy);
}

void mbt_sp_keys_install(void) {
  if (!sp_ensure_bridge_loaded() || fn_sp_keys_install == NULL) return;
  int32_t tok = objc2_gil_release();
  fn_sp_keys_install(bridge_keys_cb);
  objc2_gil_restore(tok);
}

#define SP_MAX_KEYS 16
static int32_t s_bind_codes[SP_MAX_KEYS];
static int32_t s_bind_mods[SP_MAX_KEYS];
static char *s_bind_names[SP_MAX_KEYS];

void mbt_sp_keys_bind_begin(void) {
  for (int i = 0; i < SP_MAX_KEYS; i++) {
    s_bind_codes[i] = -1;
    s_bind_mods[i] = 0;
    if (s_bind_names[i] != NULL) {
      free(s_bind_names[i]);
      s_bind_names[i] = NULL;
    }
  }
}

void mbt_sp_keys_bind_set(int32_t idx, int32_t code, int32_t mods, const char *name_utf8) {
  if (idx < 0 || idx >= SP_MAX_KEYS) return;
  s_bind_codes[idx] = code;
  s_bind_mods[idx] = mods;
  if (s_bind_names[idx] != NULL) {
    free(s_bind_names[idx]);
  }
  s_bind_names[idx] = strdup(name_utf8 ? name_utf8 : "");
}

void mbt_sp_keys_bind_commit(int32_t count) {
  if (!sp_ensure_bridge_loaded() || fn_sp_keys_bind == NULL || count <= 0) return;
  int32_t n = count < SP_MAX_KEYS ? count : SP_MAX_KEYS;
  const char *names[SP_MAX_KEYS];
  for (int i = 0; i < n; i++) {
    names[i] = s_bind_names[i] ? s_bind_names[i] : "";
  }
  int32_t tok = objc2_gil_release();
  fn_sp_keys_bind(s_bind_codes, s_bind_mods, names, n, bridge_problem_cb);
  objc2_gil_restore(tok);
}

void mbt_sp_speech_init(void) {
  if (!sp_ensure_bridge_loaded() || fn_sp_speech_init == NULL) return;
  int32_t tok = objc2_gil_release();
  fn_sp_speech_init(bridge_voice_cb, bridge_final_cb);
  objc2_gil_restore(tok);
}

void mbt_sp_speech_load_model(const char *repo) {
  if (!sp_ensure_bridge_loaded() || fn_sp_speech_load_model == NULL) return;
  char *copy = strdup(repo ? repo : "");
  int32_t tok = objc2_gil_release();
  fn_sp_speech_load_model(copy ? copy : "");
  objc2_gil_restore(tok);
  free(copy);
}

void mbt_sp_speech_start(int32_t take) {
  if (!sp_ensure_bridge_loaded() || fn_sp_speech_start == NULL) return;
  int32_t tok = objc2_gil_release();
  fn_sp_speech_start(take);
  objc2_gil_restore(tok);
}

void mbt_sp_speech_stop(int32_t take, const char *quote) {
  if (!sp_ensure_bridge_loaded() || fn_sp_speech_stop == NULL) return;
  char *copy = strdup(quote ? quote : "");
  int32_t tok = objc2_gil_release();
  fn_sp_speech_stop(take, copy ? copy : "");
  objc2_gil_restore(tok);
  free(copy);
}

void mbt_sp_speech_cancel(void) {
  if (!sp_ensure_bridge_loaded() || fn_sp_speech_cancel == NULL) return;
  int32_t tok = objc2_gil_release();
  fn_sp_speech_cancel();
  objc2_gil_restore(tok);
}

double mbt_sp_speech_level(void) {
  if (s_bridge_handle == NULL || fn_sp_speech_level == NULL) return 0.0;
  return (double)fn_sp_speech_level();
}

/* -------------------------------------------------------------------------- */
/* Bundled Font Registration                                                  */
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

static NSFont *sp_sans_font(CGFloat size, CGFloat weight) {
  NSString *name = (weight >= 0.2) ? @"Geist-Medium" : @"Geist-Regular";
  NSFont *font = [NSFont fontWithName:name size:size];
  if (font == nil) {
    font = [NSFont systemFontOfSize:size weight:weight];
  }
  return font;
}

/* -------------------------------------------------------------------------- */
/* Floating Card & Readout Panels                                             */
/* -------------------------------------------------------------------------- */

@interface SendpointCardPanel : NSPanel
@end

@implementation SendpointCardPanel
- (BOOL)canBecomeKeyWindow {
  return YES;
}
- (void)cancelOperation:(id)sender {
  (void)sender;
  sp_evt_push(SP_EVT_EDITOR_CANCEL, 0, 0, NULL);
}
@end

static NSView *sp_make_card_backdrop(NSRect frame, double opacity) {
  NSView *cv = [[NSView alloc] initWithFrame:frame];
  [cv setWantsLayer:YES];
  [cv layer].cornerRadius = 14.0;
  [cv layer].cornerCurve = kCACornerCurveContinuous;
  [cv layer].masksToBounds = YES;
  [cv layer].backgroundColor = [[NSColor colorWithWhite:0.06 alpha:opacity] CGColor];
  [cv layer].borderWidth = 0.5;
  [cv layer].borderColor = [[NSColor colorWithWhite:1.0 alpha:0.16] CGColor];
  return cv;
}

void *mbt_sp_create_card_panel(double width, double height, double opacity) {
  int32_t tok = objc2_gil_release();
  SendpointCardPanel *panel = nil;
  @autoreleasepool {
    NSRect frame = NSMakeRect(0.0, 0.0, width, height);
    NSWindowStyleMask style =
        NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel;
    panel = [[SendpointCardPanel alloc] initWithContentRect:frame
                                                  styleMask:style
                                                    backing:NSBackingStoreBuffered
                                                      defer:NO];
    [panel setLevel:NSFloatingWindowLevel];
    [panel setCollectionBehavior:NSWindowCollectionBehaviorCanJoinAllSpaces |
                                 NSWindowCollectionBehaviorFullScreenAuxiliary];
    [panel setOpaque:NO];
    [panel setBackgroundColor:[NSColor clearColor]];
    [panel setHasShadow:YES];
    [panel setHidesOnDeactivate:NO];
    [panel setReleasedWhenClosed:NO];
    [panel setAnimationBehavior:NSWindowAnimationBehaviorNone];
    [panel setAppearance:[NSAppearance appearanceNamed:NSAppearanceNameDarkAqua]];
    [panel setMovableByWindowBackground:YES];

    NSView *cv = sp_make_card_backdrop(frame, opacity);
    [panel setContentView:cv];
    [cv release];
  }
  objc2_gil_restore(tok);
  return objc2_wrap_returned((void *)panel, SP_OBJC_FAMILY_ALLOC);
}

void *mbt_sp_create_readout_panel(void) {
  int32_t tok = objc2_gil_release();
  SendpointCardPanel *panel = nil;
  @autoreleasepool {
    NSRect frame = NSMakeRect(0.0, 0.0, 320.0, 52.0);
    NSWindowStyleMask style =
        NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel;
    panel = [[SendpointCardPanel alloc] initWithContentRect:frame
                                                  styleMask:style
                                                    backing:NSBackingStoreBuffered
                                                      defer:NO];
    [panel setLevel:NSFloatingWindowLevel];
    [panel setCollectionBehavior:NSWindowCollectionBehaviorCanJoinAllSpaces |
                                 NSWindowCollectionBehaviorFullScreenAuxiliary];
    [panel setOpaque:NO];
    [panel setBackgroundColor:[NSColor clearColor]];
    [panel setHasShadow:YES];
    [panel setHidesOnDeactivate:NO];
    [panel setReleasedWhenClosed:NO];
    [panel setAnimationBehavior:NSWindowAnimationBehaviorNone];
    [panel setAppearance:[NSAppearance appearanceNamed:NSAppearanceNameDarkAqua]];
    [panel setIgnoresMouseEvents:YES];

    NSView *cv = sp_make_card_backdrop(frame, 0.94);
    [panel setContentView:cv];
    [cv release];
  }
  objc2_gil_restore(tok);
  return objc2_wrap_returned((void *)panel, SP_OBJC_FAMILY_ALLOC);
}

void mbt_sp_layout_card_panel(void *win_obj, double width, double height, double opacity) {
  NSWindow *panel = (NSWindow *)objc2_unwrap(win_obj);
  if (panel == nil) return;
  int32_t tok = objc2_gil_release();
  @autoreleasepool {
    [panel setContentSize:NSMakeSize(width, height)];
    NSView *cv = [panel contentView];
    if (cv != nil) {
      [cv setFrame:NSMakeRect(0.0, 0.0, width, height)];
      [cv setWantsLayer:YES];
      [cv layer].cornerRadius = 14.0;
      [cv layer].cornerCurve = kCACornerCurveContinuous;
      [cv layer].backgroundColor = [[NSColor colorWithWhite:0.06 alpha:opacity] CGColor];
      [cv layoutSubtreeIfNeeded];
    }
    [panel displayIfNeeded];
    [panel invalidateShadow];
  }
  objc2_gil_restore(tok);
}

void mbt_sp_present_panel_bottom_centre(void *win_obj, double width, double height, int32_t make_key) {
  NSWindow *panel = (NSWindow *)objc2_unwrap(win_obj);
  if (panel == nil) return;
  int32_t tok = objc2_gil_release();
  @autoreleasepool {
    NSPoint mouseLoc = [NSEvent mouseLocation];
    NSScreen *target = nil;
    for (NSScreen *screen in [NSScreen screens]) {
      if (NSPointInRect(mouseLoc, [screen frame])) {
        target = screen;
        break;
      }
    }
    if (target == nil) target = [NSScreen mainScreen];
    NSRect vf = target ? [target visibleFrame] : NSMakeRect(0.0, 0.0, 1440.0, 900.0);
    double x = vf.origin.x + (vf.size.width - width) * 0.5;
    double y = vf.origin.y + 44.0;
    [panel setFrame:NSMakeRect(x, y, width, height) display:YES];
    [panel setAlphaValue:1.0];
    if (make_key != 0) {
      [panel makeKeyAndOrderFront:nil];
    } else {
      [panel orderFrontRegardless];
    }
    NSView *cv = [panel contentView];
    if (cv != nil) [cv layoutSubtreeIfNeeded];
    [panel displayIfNeeded];
    [panel invalidateShadow];
  }
  objc2_gil_restore(tok);
}

void mbt_sp_hide_panel(void *win_obj) {
  NSWindow *panel = (NSWindow *)objc2_unwrap(win_obj);
  if (panel == nil) return;
  int32_t tok = objc2_gil_release();
  @autoreleasepool {
    [panel orderOut:nil];
  }
  objc2_gil_restore(tok);
}

/* -------------------------------------------------------------------------- */
/* Custom "note-editor" NSView + NSTextView                                   */
/* -------------------------------------------------------------------------- */

@interface SendpointTextView : NSTextView
@end

@implementation SendpointTextView
- (void)keyDown:(NSEvent *)event {
  unsigned short keyCode = [event keyCode];
  NSEventModifierFlags flags = [event modifierFlags] & NSEventModifierFlagDeviceIndependentFlagsMask;
  if ((keyCode == 36 || keyCode == 76) && flags == NSEventModifierFlagCommand) {
    sp_evt_push(SP_EVT_EDITOR_COMMIT, 0, 0, NULL);
    return;
  }
  if (keyCode == 53) {
    sp_evt_push(SP_EVT_EDITOR_CANCEL, 0, 0, NULL);
    return;
  }
  [super keyDown:event];
}

- (void)cancelOperation:(id)sender {
  (void)sender;
  sp_evt_push(SP_EVT_EDITOR_CANCEL, 0, 0, NULL);
}
@end

@interface SendpointNoteEditorView : NSView <NSTextViewDelegate> {
  NSScrollView *_scrollView;
  SendpointTextView *_textView;
  NSTextField *_placeholderField;
  BOOL _suppressCallback;
}
- (SendpointTextView *)textView;
- (NSTextField *)placeholderField;
- (BOOL)suppressCallback;
- (void)setSuppressCallback:(BOOL)flag;
@end

@implementation SendpointNoteEditorView
- (instancetype)initWithFrame:(NSRect)frameRect {
  self = [super initWithFrame:frameRect];
  if (self != nil) {
    _suppressCallback = NO;
    NSRect bounds = [self bounds];
    _scrollView = [[NSScrollView alloc] initWithFrame:bounds];
    [_scrollView setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
    [_scrollView setHasVerticalScroller:NO];
    [_scrollView setHasHorizontalScroller:NO];
    [_scrollView setBorderType:NSNoBorder];
    [_scrollView setDrawsBackground:NO];

    NSRect textRect = NSMakeRect(0.0, 0.0, bounds.size.width, bounds.size.height);
    _textView = [[SendpointTextView alloc] initWithFrame:textRect];
    [_textView setRichText:NO];
    [_textView setAllowsUndo:YES];
    [_textView setDrawsBackground:NO];
    [_textView setInsertionPointColor:[NSColor systemPinkColor]];
    [_textView setTextColor:[NSColor colorWithWhite:0.93 alpha:1.0]];
    [_textView setTextContainerInset:NSZeroSize];
    [[_textView textContainer] setLineFragmentPadding:0.0];
    [[_textView textContainer] setWidthTracksTextView:YES];
    [_textView setVerticallyResizable:YES];
    [_textView setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
    [_textView setDelegate:self];

    [_scrollView setDocumentView:_textView];
    [self addSubview:_scrollView];

    _placeholderField = [[NSTextField labelWithString:@"Add a note…"] retain];
    [_placeholderField setFrame:NSMakeRect(0.0, MAX(0.0, bounds.size.height - 22.0), bounds.size.width, 22.0)];
    [_placeholderField setTextColor:[NSColor colorWithWhite:1.0 alpha:0.32]];
    [_placeholderField setAutoresizingMask:NSViewWidthSizable | NSViewMinYMargin];
    [self addSubview:_placeholderField];
  }
  return self;
}

- (void)dealloc {
  [_textView setDelegate:nil];
  [_scrollView release];
  [_textView release];
  [_placeholderField release];
  [super dealloc];
}

- (void)layout {
  [super layout];
  NSRect b = [self bounds];
  [_scrollView setFrame:b];
  [_textView setFrameSize:NSMakeSize(b.size.width, MAX(b.size.height, [_textView frame].size.height))];
  [_placeholderField sizeToFit];
  CGFloat ph = [_placeholderField frame].size.height;
  [_placeholderField setFrame:NSMakeRect(0.0, MAX(0.0, b.size.height - ph), b.size.width, ph)];
}

- (SendpointTextView *)textView { return _textView; }
- (NSTextField *)placeholderField { return _placeholderField; }
- (BOOL)suppressCallback { return _suppressCallback; }
- (void)setSuppressCallback:(BOOL)flag { _suppressCallback = flag; }

- (void)textDidChange:(NSNotification *)notification {
  (void)notification;
  BOOL hasText = [[_textView string] length] > 0;
  [_placeholderField setHidden:hasText];
  if (!_suppressCallback && ![_textView hasMarkedText]) {
    const char *utf8 = [[_textView string] UTF8String];
    sp_evt_push(SP_EVT_EDITOR_INPUT, 0, 0, utf8 ? utf8 : "");
  }
}
@end

static int32_t s_editor_handle_counter = 0;
static NSMutableDictionary *s_editors_map = nil;

int32_t mbt_sp_attach_note_editor(void *container_obj) {
  NSView *container = (NSView *)objc2_unwrap(container_obj);
  if (container == nil) return 0;
  int32_t tok = objc2_gil_release();
  int32_t handle = 0;
  @autoreleasepool {
    if (s_editors_map == nil) {
      s_editors_map = [[NSMutableDictionary alloc] init];
    }
    SendpointNoteEditorView *editor = [[SendpointNoteEditorView alloc] initWithFrame:[container bounds]];
    [editor setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
    [container addSubview:editor];
    s_editor_handle_counter++;
    handle = s_editor_handle_counter;
    [s_editors_map setObject:editor forKey:[NSNumber numberWithInt:handle]];
    [editor release];
  }
  objc2_gil_restore(tok);
  return handle;
}

void mbt_sp_editor_set_value(int32_t handle, const char *text) {
  char *copy = strdup(text ? text : "");
  int32_t tok = objc2_gil_release();
  @autoreleasepool {
    SendpointNoteEditorView *editor =
        s_editors_map ? [s_editors_map objectForKey:[NSNumber numberWithInt:handle]] : nil;
    if (editor != nil) {
      SendpointTextView *tv = [editor textView];
      NSString *nsText = [NSString stringWithUTF8String:(copy ? copy : "")];
      if (nsText == nil) nsText = @"";
      [[editor placeholderField] setHidden:[nsText length] > 0];
      if (![tv hasMarkedText] && ![[tv string] isEqualToString:nsText]) {
        [editor setSuppressCallback:YES];
        NSDictionary *attrs = [tv typingAttributes];
        if (attrs != nil && [attrs count] > 0) {
          NSAttributedString *as = [[NSAttributedString alloc] initWithString:nsText attributes:attrs];
          [[tv textStorage] setAttributedString:as];
          [as release];
        } else {
          [tv setString:nsText];
        }
        [editor setSuppressCallback:NO];
      }
    }
  }
  objc2_gil_restore(tok);
  free(copy);
}

void mbt_sp_editor_set_placeholder(int32_t handle, const char *text) {
  char *copy = strdup(text ? text : "");
  int32_t tok = objc2_gil_release();
  @autoreleasepool {
    SendpointNoteEditorView *editor =
        s_editors_map ? [s_editors_map objectForKey:[NSNumber numberWithInt:handle]] : nil;
    if (editor != nil) {
      NSString *nsText = [NSString stringWithUTF8String:(copy ? copy : "")];
      [[editor placeholderField] setStringValue:(nsText ? nsText : @"")];
      [editor setNeedsLayout:YES];
    }
  }
  objc2_gil_restore(tok);
  free(copy);
}

void mbt_sp_editor_set_font_size(int32_t handle, double size) {
  int32_t tok = objc2_gil_release();
  @autoreleasepool {
    SendpointNoteEditorView *editor =
        s_editors_map ? [s_editors_map objectForKey:[NSNumber numberWithInt:handle]] : nil;
    if (editor != nil) {
      NSFont *font = sp_sans_font((CGFloat)size, 0.0);
      NSMutableParagraphStyle *para = [[NSMutableParagraphStyle alloc] init];
      [para setLineSpacing:3.0];
      NSDictionary *attrs = @{
        NSFontAttributeName : font,
        NSForegroundColorAttributeName : [NSColor colorWithWhite:0.93 alpha:1.0],
        NSParagraphStyleAttributeName : para,
      };
      [para release];
      SendpointTextView *tv = [editor textView];
      [tv setFont:font];
      [tv setTypingAttributes:attrs];
      [[tv textStorage] setAttributes:attrs range:NSMakeRange(0, [[tv string] length])];
      [[editor placeholderField] setFont:font];
      [editor setNeedsLayout:YES];
    }
  }
  objc2_gil_restore(tok);
}

void mbt_sp_editor_set_editable(int32_t handle, int32_t editable) {
  int32_t tok = objc2_gil_release();
  @autoreleasepool {
    SendpointNoteEditorView *editor =
        s_editors_map ? [s_editors_map objectForKey:[NSNumber numberWithInt:handle]] : nil;
    if (editor != nil) {
      [[editor textView] setEditable:(editable != 0)];
    }
  }
  objc2_gil_restore(tok);
}

void mbt_sp_editor_focus(int32_t handle) {
  int32_t tok = objc2_gil_release();
  @autoreleasepool {
    SendpointNoteEditorView *editor =
        s_editors_map ? [s_editors_map objectForKey:[NSNumber numberWithInt:handle]] : nil;
    if (editor != nil && [editor window] != nil) {
      [[editor window] makeKeyAndOrderFront:nil];
      [[editor window] makeFirstResponder:[editor textView]];
    }
  }
  objc2_gil_restore(tok);
}

void mbt_sp_editor_destroy(int32_t handle) {
  int32_t tok = objc2_gil_release();
  @autoreleasepool {
    NSNumber *key = [NSNumber numberWithInt:handle];
    SendpointNoteEditorView *editor = s_editors_map ? [s_editors_map objectForKey:key] : nil;
    if (editor != nil) {
      [editor removeFromSuperview];
      [s_editors_map removeObjectForKey:key];
    }
  }
  objc2_gil_restore(tok);
}

/* -------------------------------------------------------------------------- */
/* File System, Editor Open, and Process Helpers                              */
/* -------------------------------------------------------------------------- */

void *mbt_sp_default_data_dir(void) {
  @autoreleasepool {
    NSString *path =
        [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/Sendpoint"];
    return objc2_cstr_to_bytes([path UTF8String]);
  }
}

void *mbt_sp_default_config_path(void) {
  @autoreleasepool {
    const char *xdg = getenv("XDG_CONFIG_HOME");
    NSString *base = (xdg != NULL && xdg[0] != '\0')
        ? [NSString stringWithUTF8String:xdg]
        : [NSHomeDirectory() stringByAppendingPathComponent:@".config"];
    NSString *path = [base stringByAppendingPathComponent:@"sendpoint/config.toml"];
    return objc2_cstr_to_bytes([path UTF8String]);
  }
}

void *mbt_sp_read_text_file_tagged(const char *path) {
  if (path == NULL || path[0] == '\0') return objc2_cstr_to_bytes("0");
  @autoreleasepool {
    NSString *nsPath = [NSString stringWithUTF8String:path];
    if (nsPath == nil || ![[NSFileManager defaultManager] fileExistsAtPath:nsPath]) {
      return objc2_cstr_to_bytes("0");
    }
    NSData *data = [NSData dataWithContentsOfFile:nsPath];
    if (data == nil) {
      return objc2_cstr_to_bytes("0");
    }
    NSUInteger len = [data length];
    char *buf = (char *)malloc(len + 2);
    if (buf == NULL) return objc2_cstr_to_bytes("0");
    buf[0] = '1';
    if (len > 0) memcpy(buf + 1, [data bytes], len);
    buf[len + 1] = '\0';
    void *res = objc2_cstr_to_bytes(buf);
    free(buf);
    return res;
  }
}

int32_t mbt_sp_write_text_atomic(const char *path, const char *content) {
  if (path == NULL || content == NULL) return 0;
  @autoreleasepool {
    NSString *nsPath = [NSString stringWithUTF8String:path];
    size_t content_len = strlen(content);
    NSData *newData = [NSData dataWithBytes:content length:content_len];
    NSData *existingData = [NSData dataWithContentsOfFile:nsPath];
    if (existingData != nil && [existingData isEqualToData:newData]) {
      return 1;
    }
    NSString *parent = [nsPath stringByDeletingLastPathComponent];
    if ([parent length] > 0) {
      [[NSFileManager defaultManager] createDirectoryAtPath:parent
                                withIntermediateDirectories:YES
                                                 attributes:nil
                                                      error:nil];
    }
    BOOL ok = [newData writeToFile:nsPath atomically:YES];
    return ok ? 1 : 0;
  }
}

int64_t mbt_sp_file_mtime_ms(const char *path) {
  if (path == NULL) return -1;
  struct stat st;
  if (stat(path, &st) != 0) return -1;
  return (int64_t)st.st_mtimespec.tv_sec * 1000LL +
         (int64_t)st.st_mtimespec.tv_nsec / 1000000LL;
}

int32_t mbt_sp_mkdir_p(const char *path) {
  if (path == NULL) return 0;
  @autoreleasepool {
    NSString *nsPath = [NSString stringWithUTF8String:path];
    BOOL ok = [[NSFileManager defaultManager] createDirectoryAtPath:nsPath
                                        withIntermediateDirectories:YES
                                                         attributes:nil
                                                              error:nil];
    return ok ? 1 : 0;
  }
}

void *mbt_sp_mkdtemp(const char *prefix) {
  @autoreleasepool {
    NSString *pref = prefix ? [NSString stringWithUTF8String:prefix] : @"sendpoint";
    NSString *tmpl = [NSTemporaryDirectory()
        stringByAppendingPathComponent:[NSString stringWithFormat:@"%@-XXXXXX", pref]];
    char *c = strdup([tmpl UTF8String]);
    if (c == NULL) return objc2_cstr_to_bytes("");
    if (mkdtemp(c) != NULL) {
      void *res = objc2_cstr_to_bytes(c);
      free(c);
      return res;
    }
    free(c);
    return objc2_cstr_to_bytes("");
  }
}

int32_t mbt_sp_rm_rf(const char *path) {
  if (path == NULL) return 0;
  @autoreleasepool {
    NSString *nsPath = [NSString stringWithUTF8String:path];
    BOOL ok = [[NSFileManager defaultManager] removeItemAtPath:nsPath error:nil];
    return ok ? 1 : 0;
  }
}

void mbt_sp_open_in_editor(const char *path) {
  if (path == NULL) return;
  char *copy = strdup(path);
  int32_t tok = objc2_gil_release();
  @autoreleasepool {
    NSString *nsPath = [NSString stringWithUTF8String:(copy ? copy : "")];
    NSURL *fileURL = [NSURL fileURLWithPath:nsPath];
    NSURL *appURL = [[NSWorkspace sharedWorkspace] URLForApplicationToOpenURL:fileURL];
    if (appURL == nil) {
      appURL = [NSURL fileURLWithPath:@"/System/Applications/TextEdit.app"];
    }
    NSWorkspaceOpenConfiguration *cfg = [NSWorkspaceOpenConfiguration configuration];
    [[NSWorkspace sharedWorkspace] openURLs:@[ fileURL ]
                       withApplicationAtURL:appURL
                              configuration:cfg
                          completionHandler:nil];
  }
  objc2_gil_restore(tok);
  free(copy);
}

void mbt_sp_exit(int32_t code) {
  exit(code);
}

void mbt_sp_eprintln(const char *msg) {
  fprintf(stderr, "%s\n", msg ? msg : "");
}
