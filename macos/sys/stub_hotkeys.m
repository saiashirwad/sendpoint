/* Carbon global hotkey press/release registration (non-ARC). */

#include "sp_bridge.h"

#include <moonbit.h>
#import <Carbon/Carbon.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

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
    free(s_bind_names[i]);
    s_bind_names[i] = NULL;
  }
}

void mbt_sp_keys_bind_set(int32_t idx, int32_t code, int32_t mods, const char *name_utf8) {
  if (idx < 0 || idx >= 16) return;
  s_bind_codes[idx] = code;
  s_bind_mods[idx] = mods;
  free(s_bind_names[idx]);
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
