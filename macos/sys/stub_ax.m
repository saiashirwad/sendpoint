/* Accessibility selection reader and CGEvent command keystrokes (non-ARC). */

#include "sp_bridge.h"

#include <moonbit.h>
#import <AppKit/AppKit.h>
#import <ApplicationServices/ApplicationServices.h>
#import <Foundation/Foundation.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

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

int32_t mbt_sp_ax_is_editable_focused(void) {
  if (!AXIsProcessTrusted()) {
    return 1;
  }
  int32_t tok = objc2_gil_release();
  int32_t editable = 0;
  @autoreleasepool {
    NSRunningApplication *front = [[NSWorkspace sharedWorkspace] frontmostApplication];
    NSString *bid = front != nil ? front.bundleIdentifier : nil;
    if (bid != nil) {
      /* Terminal emulators and custom-rendered editors accept Cmd+V even when
       * AXValue is not marked settable on their main canvas view. */
      NSArray<NSString *> *alwaysEditable = @[
        @"com.apple.Terminal",
        @"com.googlecode.iterm2",
        @"com.mitchellh.ghostty",
        @"org.alacritty",
        @"net.kovidgoyal.kitty",
        @"com.github.wez.wezterm",
        @"dev.warp.Warp-Stable",
        @"com.microsoft.VSCode",
        @"com.todesktop.230313mzl4w4u92",
        @"dev.zed.Zed",
      ];
      for (NSString *prefix in alwaysEditable) {
        if ([bid isEqualToString:prefix] || [bid hasPrefix:prefix]) {
          editable = 1;
          break;
        }
      }
    }
    if (!editable) {
      AXUIElementRef sys = AXUIElementCreateSystemWide();
      AXUIElementSetMessagingTimeout(sys, 0.1f);
      CFTypeRef focusedRef = NULL;
      AXError err = AXUIElementCopyAttributeValue(sys, kAXFocusedUIElementAttribute, &focusedRef);
      CFRelease(sys);
      if (err == kAXErrorSuccess && focusedRef != NULL) {
        AXUIElementRef focused = (AXUIElementRef)focusedRef;
        AXUIElementSetMessagingTimeout(focused, 0.1f);
        CFTypeRef roleRef = NULL;
        if (AXUIElementCopyAttributeValue(focused, kAXRoleAttribute, &roleRef) == kAXErrorSuccess &&
            roleRef != NULL && CFGetTypeID(roleRef) == CFStringGetTypeID()) {
          NSString *role = (NSString *)roleRef;
          if ([role isEqualToString:@"AXTextField"] ||
              [role isEqualToString:@"AXTextArea"] ||
              [role isEqualToString:@"AXComboBox"] ||
              [role isEqualToString:@"AXSearchField"]) {
            editable = 1;
          }
        }
        if (roleRef != NULL) CFRelease(roleRef);
        if (!editable) {
          Boolean settable = false;
          if ((AXUIElementIsAttributeSettable(focused, kAXValueAttribute, &settable) == kAXErrorSuccess && settable) ||
              (AXUIElementIsAttributeSettable(focused, kAXSelectedTextAttribute, &settable) == kAXErrorSuccess && settable)) {
            editable = 1;
          }
        }
        CFRelease(focusedRef);
      }
    }
  }
  objc2_gil_restore(tok);
  return editable;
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

/* ---- Selection line rects (margin rail) ---- */

static pid_t sp_manual_ax_pid = 0;

static int32_t sp_put_rect(double *out, int32_t n, CGRect r) {
  out[n * 4 + 0] = r.origin.x;
  out[n * 4 + 1] = r.origin.y;
  out[n * 4 + 2] = r.size.width;
  out[n * 4 + 3] = r.size.height;
  return n + 1;
}

static bool sp_copy_index_param(AXUIElementRef el, CFStringRef attr, CFIndex index, CFTypeRef *out) {
  CFNumberRef num = CFNumberCreate(kCFAllocatorDefault, kCFNumberCFIndexType, &index);
  if (num == NULL) return false;
  AXError err = AXUIElementCopyParameterizedAttributeValue(el, attr, num, out);
  CFRelease(num);
  return err == kAXErrorSuccess && *out != NULL;
}

/* One bounds rect per selected line, via the standard text attributes. */
static int32_t sp_line_rects(AXUIElementRef el, double *out, int32_t max) {
  CFTypeRef rangeRef = NULL;
  CFRange sel = CFRangeMake(0, 0);
  if (AXUIElementCopyAttributeValue(el, kAXSelectedTextRangeAttribute, &rangeRef) != kAXErrorSuccess ||
      rangeRef == NULL) {
    return 0;
  }
  bool ok = CFGetTypeID(rangeRef) == AXValueGetTypeID() &&
            AXValueGetValue((AXValueRef)rangeRef, kAXValueTypeCFRange, &sel) && sel.length > 0;
  CFRelease(rangeRef);
  if (!ok) return 0;
  CFIndex end = sel.location + sel.length;
  CFTypeRef firstRef = NULL;
  CFTypeRef lastRef = NULL;
  int32_t n = 0;
  if (sp_copy_index_param(el, kAXLineForIndexParameterizedAttribute, sel.location, &firstRef) &&
      sp_copy_index_param(el, kAXLineForIndexParameterizedAttribute, end - 1, &lastRef) &&
      CFGetTypeID(firstRef) == CFNumberGetTypeID() && CFGetTypeID(lastRef) == CFNumberGetTypeID()) {
    CFIndex a = 0;
    CFIndex b = 0;
    CFNumberGetValue((CFNumberRef)firstRef, kCFNumberCFIndexType, &a);
    CFNumberGetValue((CFNumberRef)lastRef, kCFNumberCFIndexType, &b);
    if (b >= a && b - a < 400) {
      for (CFIndex line = a; line <= b && n < max; line++) {
        CFTypeRef lineRangeRef = NULL;
        CFRange lr = CFRangeMake(0, 0);
        if (!sp_copy_index_param(el, kAXRangeForLineParameterizedAttribute, line, &lineRangeRef)) {
          if (lineRangeRef != NULL) CFRelease(lineRangeRef);
          continue;
        }
        bool got = CFGetTypeID(lineRangeRef) == AXValueGetTypeID() &&
                   AXValueGetValue((AXValueRef)lineRangeRef, kAXValueTypeCFRange, &lr);
        CFRelease(lineRangeRef);
        if (!got) continue;
        CFIndex s = lr.location > sel.location ? lr.location : sel.location;
        CFIndex e = lr.location + lr.length < end ? lr.location + lr.length : end;
        if (e <= s) continue;
        CFRange sub = CFRangeMake(s, e - s);
        AXValueRef subVal = AXValueCreate(kAXValueTypeCFRange, &sub);
        if (subVal == NULL) continue;
        CFTypeRef boundsRef = NULL;
        CGRect rc = CGRectZero;
        if (AXUIElementCopyParameterizedAttributeValue(el, kAXBoundsForRangeParameterizedAttribute, subVal, &boundsRef) ==
                kAXErrorSuccess &&
            boundsRef != NULL && CFGetTypeID(boundsRef) == AXValueGetTypeID() &&
            AXValueGetValue((AXValueRef)boundsRef, kAXValueTypeCGRect, &rc) && rc.size.width > 1.0) {
          n = sp_put_rect(out, n, rc);
        }
        if (boundsRef != NULL) CFRelease(boundsRef);
        CFRelease(subVal);
      }
    }
  }
  if (firstRef != NULL) CFRelease(firstRef);
  if (lastRef != NULL) CFRelease(lastRef);
  return n;
}

/* Web/Electron fallback: one union rect from the text-marker range. */
static int32_t sp_marker_rect(AXUIElementRef el, double *out) {
  CFTypeRef markerRef = NULL;
  int32_t n = 0;
  if (AXUIElementCopyAttributeValue(el, CFSTR("AXSelectedTextMarkerRange"), &markerRef) == kAXErrorSuccess &&
      markerRef != NULL) {
    CFTypeRef boundsRef = NULL;
    CGRect rc = CGRectZero;
    if (AXUIElementCopyParameterizedAttributeValue(el, CFSTR("AXBoundsForTextMarkerRange"), markerRef, &boundsRef) ==
            kAXErrorSuccess &&
        boundsRef != NULL && CFGetTypeID(boundsRef) == AXValueGetTypeID() &&
        AXValueGetValue((AXValueRef)boundsRef, kAXValueTypeCGRect, &rc) && rc.size.width > 1.0) {
      n = sp_put_rect(out, 0, rc);
    }
    if (boundsRef != NULL) CFRelease(boundsRef);
  }
  if (markerRef != NULL) CFRelease(markerRef);
  return n;
}

/* Screen rects (top-left origin) of the frontmost app's selected text, one
 * per line when the element supports line queries; written as x,y,w,h
 * quadruples into `out` (room for `max` rects). Returns the count. */
int32_t mbt_sp_selection_line_rects(double *out, int32_t max) {
  if (out == NULL || max <= 0 || !AXIsProcessTrusted()) {
    return 0;
  }
  int32_t tok = objc2_gil_release();
  int32_t n = 0;
  @autoreleasepool {
    NSRunningApplication *front = [[NSWorkspace sharedWorkspace] frontmostApplication];
    pid_t pid = front != nil ? front.processIdentifier : 0;
    if (pid > 0 && pid != getpid()) {
      AXUIElementRef app = AXUIElementCreateApplication(pid);
      if (app != NULL) {
        AXUIElementSetMessagingTimeout(app, 0.1f);
        if (sp_manual_ax_pid != pid) {
          /* Chromium/Electron build their AX tree only when asked. */
          AXUIElementSetAttributeValue(app, CFSTR("AXManualAccessibility"), kCFBooleanTrue);
          sp_manual_ax_pid = pid;
        }
        CFTypeRef focusedRef = NULL;
        if (AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute, &focusedRef) == kAXErrorSuccess &&
            focusedRef != NULL && CFGetTypeID(focusedRef) == AXUIElementGetTypeID()) {
          AXUIElementRef el = (AXUIElementRef)focusedRef;
          AXUIElementSetMessagingTimeout(el, 0.1f);
          n = sp_line_rects(el, out, max);
          if (n == 0) {
            n = sp_marker_rect(el, out);
          }
        }
        if (focusedRef != NULL) CFRelease(focusedRef);
        CFRelease(app);
      }
    }
  }
  objc2_gil_restore(tok);
  return n;
}
