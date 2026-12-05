/* Accessibility selection reader and CGEvent command keystrokes (non-ARC). */

#include "sp_bridge.h"

#include <moonbit.h>
#import <ApplicationServices/ApplicationServices.h>
#import <Foundation/Foundation.h>
#include <stdlib.h>
#include <string.h>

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
