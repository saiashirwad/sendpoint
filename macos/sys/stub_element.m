/* Element notes: which app owns the window under a point, and the
 * Accessibility chain (leaf to AXWindow) at that point, serialized for
 * `element_geometry.mbt` (non-ARC). Read-only: hit-tests and attribute reads,
 * never actions. */

#include "sp_bridge.h"

#include <moonbit.h>
#import <ApplicationServices/ApplicationServices.h>
#import <Foundation/Foundation.h>
#include <QuartzCore/QuartzCore.h>
#include <string.h>

/* Front-to-back owners of the on-screen windows under (x, y): pids in `out`,
   each one's window layer in `layers` (0 for normal app windows). Skipped:
   Sendpoint's own windows, invisible ones, anything at the cursor's layer
   (macOS draws the pointer as a Window Server window there while the screen
   is recorded, and recorders put click and cursor halos there), and every
   other Window Server window except the menu bar, where the walk stops. */
int32_t mbt_sp_window_pids_at(double x, double y, int32_t self_pid,
                              int32_t *out, int32_t *layers, int32_t cap) {
  int32_t tok = objc2_gil_release();
  int32_t n = 0;
  int32_t cursor_level = (int32_t)CGWindowLevelForKey(kCGCursorWindowLevelKey);
  int32_t menu_level = (int32_t)CGWindowLevelForKey(kCGMainMenuWindowLevelKey);
  @autoreleasepool {
    CFArrayRef list = CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly,
                                                 kCGNullWindowID);
    if (list != NULL) {
      CFIndex count = CFArrayGetCount(list);
      for (CFIndex i = 0; i < count && n < cap; i++) {
        NSDictionary *w = (NSDictionary *)CFArrayGetValueAtIndex(list, i);
        NSNumber *pidNum = w[(id)kCGWindowOwnerPID];
        NSNumber *alpha = w[(id)kCGWindowAlpha];
        NSDictionary *bounds = w[(id)kCGWindowBounds];
        if (pidNum == nil || bounds == nil) continue;
        CGRect r;
        if (!CGRectMakeWithDictionaryRepresentation((CFDictionaryRef)bounds, &r))
          continue;
        if (!CGRectContainsPoint(r, CGPointMake(x, y))) continue;
        int32_t pid = [pidNum intValue];
        if (pid == self_pid) continue;
        if (alpha != nil && [alpha doubleValue] <= 0.0) continue;
        NSNumber *layerNum = w[(id)kCGWindowLayer];
        int32_t layer = layerNum != nil ? [layerNum intValue] : 0;
        if (layer >= cursor_level) continue;
        NSString *owner = w[(id)kCGWindowOwnerName];
        if (owner != nil && [owner isEqualToString:@"Window Server"]) {
          if (layer == menu_level) break;
          continue;
        }
        int dup = 0;
        for (int32_t j = 0; j < n; j++) {
          if (out[j] == pid) dup = 1;
        }
        if (!dup) {
          layers[n] = layer;
          out[n++] = pid;
        }
      }
      CFRelease(list);
    }
  }
  objc2_gil_restore(tok);
  return n;
}

/* Field and record separators of the serialized chain. */
#define SP_US '\x1f'
#define SP_RS '\x1e'
#define SP_GS '\x1d'

static void sp_append_clean(NSMutableString *out, NSString *s) {
  if (s == nil) return;
  if ([s length] > 400) s = [s substringToIndex:400];
  NSCharacterSet *seps = [NSCharacterSet
      characterSetWithCharactersInString:@"\x1d\x1e\x1f"];
  if ([s rangeOfCharacterFromSet:seps].location == NSNotFound) {
    [out appendString:s];
    return;
  }
  [out appendString:[[s componentsSeparatedByCharactersInSet:seps]
                        componentsJoinedByString:@" "]];
}

static NSString *sp_string_of(CFTypeRef v) {
  if (v == NULL) return nil;
  CFTypeID t = CFGetTypeID(v);
  if (t == CFStringGetTypeID()) return (NSString *)v;
  if (t == CFAttributedStringGetTypeID())
    return [(NSAttributedString *)v string];
  return nil;
}

/* A URL as text; Finder's file-reference URLs (`file:///.file/id=…`)
 * resolved to the real path. */
static NSString *sp_url_of(CFTypeRef v) {
  if (v == NULL) return nil;
  CFTypeID t = CFGetTypeID(v);
  if (t == CFURLGetTypeID()) {
    NSURL *u = (NSURL *)v;
    if ([u isFileReferenceURL]) {
      NSURL *p = [u filePathURL];
      if (p != nil) u = p;
    }
    return [u absoluteString];
  }
  if (t == CFStringGetTypeID()) {
    NSString *s = (NSString *)v;
    if ([s hasPrefix:@"file:///.file/id="]) {
      NSURL *p = [[NSURL URLWithString:s] filePathURL];
      if (p != nil) return [p absoluteString];
    }
    return s;
  }
  return nil;
}

static int sp_rect_of(CFTypeRef v, CGRect *r) {
  if (v == NULL || CFGetTypeID(v) != AXValueGetTypeID()) return 0;
  return AXValueGetType((AXValueRef)v) == kAXValueTypeCGRect &&
         AXValueGetValue((AXValueRef)v, kAXValueTypeCGRect, r);
}

static int sp_point_of(CFTypeRef v, CGPoint *p) {
  if (v == NULL || CFGetTypeID(v) != AXValueGetTypeID()) return 0;
  return AXValueGetType((AXValueRef)v) == kAXValueTypeCGPoint &&
         AXValueGetValue((AXValueRef)v, kAXValueTypeCGPoint, p);
}

static int sp_size_of(CFTypeRef v, CGSize *s) {
  if (v == NULL || CFGetTypeID(v) != AXValueGetTypeID()) return 0;
  return AXValueGetType((AXValueRef)v) == kAXValueTypeCGSize &&
         AXValueGetValue((AXValueRef)v, kAXValueTypeCGSize, s);
}

/* Attribute order shared by both lists: the cheap list is a prefix-free
 * subset, so each read names its own indices. */
enum {
  A_ROLE, A_SUBROLE, A_ROLEDESC, A_DESC, A_TITLE, A_VALUE, A_PLACEHOLDER,
  A_HELP, A_IDENT, A_DOMID, A_CLASSES, A_URL, A_DOCUMENT, A_FILENAME,
  A_FRAME, A_POSITION, A_SIZE, A_PARENT, A_COUNT
};

static NSString *const sp_attr_names[A_COUNT] = {
  @"AXRole", @"AXSubrole", @"AXRoleDescription", @"AXDescription",
  @"AXTitle", @"AXValue", @"AXPlaceholderValue", @"AXHelp", @"AXIdentifier",
  @"AXDOMIdentifier", @"AXDOMClassList", @"AXURL", @"AXDocument",
  @"AXFilename", @"AXFrame", @"AXPosition", @"AXSize", @"AXParent",
};

/* AXValue is read on its own, only where it can be the label: a text area's
 * value is its whole document. */
static const int sp_full_attrs[] = {
  A_ROLE, A_SUBROLE, A_ROLEDESC, A_DESC, A_TITLE, A_PLACEHOLDER, A_HELP,
  A_IDENT, A_DOMID, A_CLASSES, A_URL, A_DOCUMENT, A_FILENAME, A_FRAME,
  A_POSITION, A_SIZE, A_PARENT,
};

static const int sp_cheap_attrs[] = {
  A_ROLE, A_TITLE, A_DOMID, A_CLASSES, A_URL, A_DOCUMENT, A_FRAME,
  A_POSITION, A_SIZE, A_PARENT,
};

/* Read the Accessibility chain at (x, y) of app `pid`:
 * header `status US calls US elapsed_ms`, then one record per node (leaf
 * first), each `role US subrole US role_description US description US title
 * US value US placeholder US help US identifier US dom_id US classes(GS) US
 * url US document US filename US x,y,w,h`. Status: 0 ok, 1 no element
 * there, 2 timed out (records so far kept), 3 Accessibility failed. Full
 * attributes for the first `full_depth` nodes, the cheap set above them, at
 * most `max_depth` nodes, stopping after the AXWindow. */
void *mbt_sp_element_chain(int32_t pid, double x, double y, double deadline_s,
                           int32_t full_depth, int32_t max_depth) {
  int32_t tok = objc2_gil_release();
  CFTimeInterval t0 = CACurrentMediaTime();
  CFTimeInterval deadline = t0 + deadline_s;
  int status = 0;
  int calls = 0;
  NSMutableString *body = [[NSMutableString alloc] init];
  @autoreleasepool {
    AXUIElementRef app = AXUIElementCreateApplication(pid);
    AXUIElementRef cur = NULL;
    if (app == NULL) {
      status = 3;
    } else {
      double left = deadline - CACurrentMediaTime();
      /* The hit-test call's own IPC timeout: the time left, at most 0.25 s
         (the first call into a cold app can take ~20 ms; a hung app must not
         freeze Sendpoint), at least 0.01 s. */
      double call_s = left < 0.25 ? left : 0.25;
      AXUIElementSetMessagingTimeout(app, (float)(call_s > 0.01 ? call_s : 0.01));
      calls++;
      AXError err = AXUIElementCopyElementAtPosition(app, (float)x, (float)y, &cur);
      if (err != kAXErrorSuccess || cur == NULL) {
        status = (err == kAXErrorCannotComplete) ? 2 : 1;
        cur = NULL;
      }
      CFRelease(app);
    }
    int nfull = (int)(sizeof(sp_full_attrs) / sizeof(sp_full_attrs[0]));
    NSMutableArray *full = [NSMutableArray arrayWithCapacity:nfull];
    for (int i = 0; i < nfull; i++)
      [full addObject:sp_attr_names[sp_full_attrs[i]]];
    int ncheap = (int)(sizeof(sp_cheap_attrs) / sizeof(sp_cheap_attrs[0]));
    NSMutableArray *cheap = [NSMutableArray arrayWithCapacity:ncheap];
    for (int i = 0; i < ncheap; i++)
      [cheap addObject:sp_attr_names[sp_cheap_attrs[i]]];
    int depth = 0;
    while (cur != NULL && depth < max_depth) {
      double left = deadline - CACurrentMediaTime();
      if (left <= 0.0) {
        status = 2;
        break;
      }
      AXUIElementSetMessagingTimeout(cur, (float)(left < 0.05 ? left : 0.05));
      int is_full = depth < full_depth;
      NSArray *names = is_full ? full : cheap;
      CFArrayRef values = NULL;
      calls++;
      AXError err = AXUIElementCopyMultipleAttributeValues(
          cur, (CFArrayRef)names, 0, &values);
      if (err != kAXErrorSuccess || values == NULL) {
        status = (err == kAXErrorCannotComplete) ? 2 : (depth == 0 ? 3 : 0);
        break;
      }
      CFTypeRef v[A_COUNT];
      for (int i = 0; i < A_COUNT; i++) v[i] = NULL;
      CFIndex nv = CFArrayGetCount(values);
      for (CFIndex i = 0; i < nv; i++) {
        int slot = is_full ? sp_full_attrs[i] : sp_cheap_attrs[i];
        CFTypeRef val = CFArrayGetValueAtIndex(values, i);
        if (val == NULL || val == kCFNull) continue;
        if (CFGetTypeID(val) == AXValueGetTypeID() &&
            AXValueGetType((AXValueRef)val) == kAXValueTypeAXError)
          continue;
        v[slot] = val;
      }
      NSString *role = sp_string_of(v[A_ROLE]);
      CFTypeRef value = NULL;
      if (is_full && [sp_string_of(v[A_DESC]) length] == 0 &&
          [sp_string_of(v[A_TITLE]) length] == 0 &&
          [sp_string_of(v[A_PLACEHOLDER]) length] == 0 && role != nil &&
          ![role isEqualToString:@"AXTextArea"] &&
          ![role isEqualToString:@"AXWebArea"] &&
          CACurrentMediaTime() < deadline) {
        calls++;
        if (AXUIElementCopyAttributeValue(cur, kAXValueAttribute, &value) !=
            kAXErrorSuccess)
          value = NULL;
        v[A_VALUE] = value;
      }
      if (depth > 0) [body appendFormat:@"%c", SP_RS];
      sp_append_clean(body, role);
      int text_fields[] = {A_SUBROLE, A_ROLEDESC, A_DESC, A_TITLE, A_VALUE,
                           A_PLACEHOLDER, A_HELP, A_IDENT, A_DOMID};
      for (int k = 0; k < 9; k++) {
        [body appendFormat:@"%c", SP_US];
        sp_append_clean(body, sp_string_of(v[text_fields[k]]));
      }
      [body appendFormat:@"%c", SP_US];
      if (v[A_CLASSES] != NULL && CFGetTypeID(v[A_CLASSES]) == CFArrayGetTypeID()) {
        CFArrayRef cls = (CFArrayRef)v[A_CLASSES];
        CFIndex nc = CFArrayGetCount(cls);
        for (CFIndex c = 0; c < nc && c < 24; c++) {
          if (c > 0) [body appendFormat:@"%c", SP_GS];
          sp_append_clean(body, sp_string_of(CFArrayGetValueAtIndex(cls, c)));
        }
      }
      [body appendFormat:@"%c", SP_US];
      sp_append_clean(body, sp_url_of(v[A_URL]));
      [body appendFormat:@"%c", SP_US];
      sp_append_clean(body, sp_url_of(v[A_DOCUMENT]));
      [body appendFormat:@"%c", SP_US];
      sp_append_clean(body, sp_string_of(v[A_FILENAME]));
      [body appendFormat:@"%c", SP_US];
      CGRect fr;
      CGPoint pos;
      CGSize size;
      if (sp_rect_of(v[A_FRAME], &fr)) {
        [body appendFormat:@"%.2f,%.2f,%.2f,%.2f", fr.origin.x, fr.origin.y,
                           fr.size.width, fr.size.height];
      } else if (sp_point_of(v[A_POSITION], &pos) && sp_size_of(v[A_SIZE], &size)) {
        [body appendFormat:@"%.2f,%.2f,%.2f,%.2f", pos.x, pos.y, size.width,
                           size.height];
      }
      AXUIElementRef parent = NULL;
      if (v[A_PARENT] != NULL && CFGetTypeID(v[A_PARENT]) == AXUIElementGetTypeID()) {
        parent = (AXUIElementRef)CFRetain(v[A_PARENT]);
      }
      int stop = role != nil && ([role isEqualToString:@"AXWindow"] ||
                                 [role isEqualToString:@"AXApplication"]);
      if (value != NULL) CFRelease(value);
      CFRelease(values);
      CFRelease(cur);
      cur = stop ? NULL : parent;
      if (stop && parent != NULL) CFRelease(parent);
      depth++;
    }
    if (cur != NULL) CFRelease(cur);
  }
  double ms = (CACurrentMediaTime() - t0) * 1000.0;
  objc2_gil_restore(tok);
  void *result = NULL;
  @autoreleasepool {
    NSString *out = [NSString stringWithFormat:@"%d%c%d%c%.2f%c%@", status,
                                               SP_US, calls, SP_US, ms, SP_RS,
                                               body];
    const char *utf8 = [out UTF8String];
    result = objc2_cstr_to_bytes(utf8 != NULL ? utf8 : "3");
  }
  [body release];
  return result;
}
