/* Live click-through screen annotation, keyframe capture, and contact-sheet
 * export using ScreenCaptureKit + AppKit (non-ARC).
 *
 * One-key flow (matching Hex Annotate):
 * - Tap shortcut (⇧⌘S): starts a live click-through recording session.
 * - While recording, hold shortcut (>= 250ms): cursor draws red ink over the
 *   live screen without clicking; releasing stops drawing and captures a
 *   [marked] keyframe.
 * - While recording, tap shortcut (< 250ms) or click Done: finishes and saves.
 * - Floating HUD pill also provides Pen (click-drag draw), Freeze (freeze
 *   current frame for hover tooltips), Clear, Done, and Cancel.
 */

#include "sp_bridge.h"

#include <moonbit.h>
#import <AppKit/AppKit.h>
#import <CoreGraphics/CoreGraphics.h>
#import <ImageIO/ImageIO.h>
#import <ScreenCaptureKit/ScreenCaptureKit.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

#define SP_DRAW_HOLD_SEC 0.25
#define SP_INK_HOLD_SEC 0.65
#define SP_INK_FADE_SEC 0.65
#define SP_MAX_KEYFRAMES 16
#define SP_THUMB_W 64
#define SP_THUMB_H 36
#define SP_THUMB_PIXELS (SP_THUMB_W * SP_THUMB_H)
#define SP_SCENE_DIFF_THRESHOLD 0.055
#define SP_MIN_KEYFRAME_GAP_SEC 0.65

typedef enum {
  SP_STROKE_PEN = 0,
  SP_STROKE_ARROW = 1,
} sp_stroke_kind_t;

typedef struct {
  sp_stroke_kind_t kind;
  CGPoint *pts;
  size_t count;
  size_t cap;
  CFAbsoluteTime ended_at;
} sp_stroke_t;

typedef struct {
  CGPoint pt;
  CFAbsoluteTime at;
} sp_ripple_t;

typedef struct {
  CGImageRef image;      /* Composited Retina frame (retained). */
  double elapsed_sec;    /* Seconds since session start. */
  char label[32];        /* "start", "clicked", "marked", "scene change", "end" */
  bool has_click;
  CGPoint click_pt;
} sp_keyframe_t;

static void sp_stroke_free(sp_stroke_t *s) {
  free(s->pts);
  s->pts = NULL;
  s->count = 0;
  s->cap = 0;
}

static void sp_stroke_push(sp_stroke_t *s, CGPoint pt) {
  if (s->count == s->cap) {
    size_t next_cap = s->cap == 0 ? 32 : s->cap * 2;
    CGPoint *next = (CGPoint *)realloc(s->pts, next_cap * sizeof(CGPoint));
    if (next == NULL) return;
    s->pts = next;
    s->cap = next_cap;
  }
  s->pts[s->count++] = pt;
}

static CGFloat sp_stroke_alpha(double age_sec) {
  if (age_sec <= SP_INK_HOLD_SEC) return 1.0;
  double t = (age_sec - SP_INK_HOLD_SEC) / SP_INK_FADE_SEC;
  if (t >= 1.0) return 0.0;
  double inv = 1.0 - t;
  return (CGFloat)(inv * inv);
}

static void sp_draw_stroke(CGContextRef ctx, const sp_stroke_t *s, CGFloat alpha) {
  if (s->count == 0 || alpha <= 0.01) return;

  CGContextSaveGState(ctx);
  CGContextSetLineCap(ctx, kCGLineCapRound);
  CGContextSetLineJoin(ctx, kCGLineJoinRound);
  CGContextSetLineWidth(ctx, 4.0);
  CGColorRef shadow = CGColorCreateGenericRGB(0.0, 0.0, 0.0, 0.45 * alpha);
  CGContextSetShadowWithColor(ctx, CGSizeMake(0.0, -1.0), 3.0, shadow);
  CGColorRelease(shadow);
  CGContextSetRGBStrokeColor(ctx, 1.0, 0.27, 0.23, 0.96 * alpha);
  CGContextSetRGBFillColor(ctx, 1.0, 0.27, 0.23, 0.96 * alpha);

  if (s->kind == SP_STROKE_ARROW && s->count >= 2) {
    CGPoint a = s->pts[0];
    CGPoint b = s->pts[s->count - 1];
    CGFloat dx = b.x - a.x;
    CGFloat dy = b.y - a.y;
    CGFloat len = hypot(dx, dy);
    if (len > 2.0) {
      CGFloat ux = dx / len;
      CGFloat uy = dy / len;
      CGFloat head_len = fmin(20.0, fmax(12.0, len * 0.28));
      CGFloat head_w = head_len * 0.52;
      CGPoint shaft_end = CGPointMake(b.x - ux * (head_len * 0.65),
                                      b.y - uy * (head_len * 0.65));

      CGContextBeginPath(ctx);
      CGContextMoveToPoint(ctx, a.x, a.y);
      CGContextAddLineToPoint(ctx, shaft_end.x, shaft_end.y);
      CGContextStrokePath(ctx);

      CGPoint left = CGPointMake(b.x - ux * head_len - uy * head_w,
                                 b.y - uy * head_len + ux * head_w);
      CGPoint right = CGPointMake(b.x - ux * head_len + uy * head_w,
                                  b.y - uy * head_len - ux * head_w);
      CGContextBeginPath(ctx);
      CGContextMoveToPoint(ctx, b.x, b.y);
      CGContextAddLineToPoint(ctx, left.x, left.y);
      CGContextAddLineToPoint(ctx, right.x, right.y);
      CGContextClosePath(ctx);
      CGContextFillPath(ctx);
    }
  } else if (s->count == 1) {
    CGPoint p = s->pts[0];
    CGContextFillEllipseInRect(ctx, CGRectMake(p.x - 2.5, p.y - 2.5, 5.0, 5.0));
  } else {
    CGContextBeginPath(ctx);
    CGContextMoveToPoint(ctx, s->pts[0].x, s->pts[0].y);
    for (size_t i = 1; i + 1 < s->count; i++) {
      CGPoint mid = CGPointMake((s->pts[i].x + s->pts[i + 1].x) * 0.5,
                                (s->pts[i].y + s->pts[i + 1].y) * 0.5);
      CGContextAddQuadCurveToPoint(ctx, s->pts[i].x, s->pts[i].y, mid.x, mid.y);
    }
    CGPoint last = s->pts[s->count - 1];
    CGContextAddLineToPoint(ctx, last.x, last.y);
    CGContextStrokePath(ctx);
  }

  CGContextRestoreGState(ctx);
}

static void sp_draw_click_marker(CGContextRef ctx, CGPoint pt, CGFloat progress,
                                 CGFloat alpha) {
  CGContextSaveGState(ctx);
  CGFloat r = 8.0 + progress * 16.0;
  CGContextSetRGBStrokeColor(ctx, 1.0, 0.27, 0.23, alpha);
  CGContextSetLineWidth(ctx, 3.0);
  CGContextStrokeEllipseInRect(ctx, CGRectMake(pt.x - r, pt.y - r, r * 2.0, r * 2.0));
  CGContextSetRGBFillColor(ctx, 1.0, 0.27, 0.23, alpha * 0.35);
  CGContextFillEllipseInRect(ctx, CGRectMake(pt.x - 5.0, pt.y - 5.0, 10.0, 10.0));
  CGContextRestoreGState(ctx);
}

/* Fast 64x36 Rec. 709 luma thumbnail for scene-change detection. */
static bool sp_compute_luma_thumb(CGImageRef img, float out_thumb[SP_THUMB_PIXELS]) {
  if (img == NULL) return false;
  uint8_t rgba[SP_THUMB_W * SP_THUMB_H * 4];
  CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
  CGContextRef ctx = CGBitmapContextCreate(
      rgba, SP_THUMB_W, SP_THUMB_H, 8, SP_THUMB_W * 4, cs,
      kCGBitmapByteOrder32Big | kCGImageAlphaPremultipliedLast);
  CGColorSpaceRelease(cs);
  if (ctx == NULL) return false;
  CGContextSetInterpolationQuality(ctx, kCGInterpolationLow);
  CGContextDrawImage(ctx, CGRectMake(0, 0, SP_THUMB_W, SP_THUMB_H), img);
  CGContextRelease(ctx);

  for (int i = 0; i < SP_THUMB_PIXELS; i++) {
    float r = (float)rgba[i * 4 + 0];
    float g = (float)rgba[i * 4 + 1];
    float b = (float)rgba[i * 4 + 2];
    out_thumb[i] = (0.2126f * r + 0.7152f * g + 0.0722f * b) / 255.0f;
  }
  return true;
}

/* Combines global luma diff with localized 8x6 block diff (4th-highest block)
 * so a moving cursor never false-triggers while real UI transitions do. */
static float sp_scene_diff(const float a[SP_THUMB_PIXELS],
                           const float b[SP_THUMB_PIXELS]) {
  float total = 0.0f;
  for (int i = 0; i < SP_THUMB_PIXELS; i++) {
    total += fabsf(a[i] - b[i]);
  }
  float global = total / (float)SP_THUMB_PIXELS;

  const int COLS = 8, ROWS = 6;
  const int BW = SP_THUMB_W / COLS;
  const int BH = SP_THUMB_H / ROWS;
  float top[4] = {0, 0, 0, 0};
  for (int by = 0; by < ROWS; by++) {
    for (int bx = 0; bx < COLS; bx++) {
      float sum = 0.0f;
      for (int y = by * BH; y < (by + 1) * BH; y++) {
        int row = y * SP_THUMB_W;
        for (int x = bx * BW; x < (bx + 1) * BW; x++) {
          sum += fabsf(a[row + x] - b[row + x]);
        }
      }
      float bd = sum / (float)(BW * BH);
      if (bd > top[3]) {
        top[3] = bd;
        for (int k = 3; k > 0 && top[k] > top[k - 1]; k--) {
          float tmp = top[k];
          top[k] = top[k - 1];
          top[k - 1] = tmp;
        }
      }
    }
  }
  float local = top[3] * 1.4f;
  if (local > 1.0f) local = 1.0f;
  return global > local ? global : local;
}

static bool sp_ensure_dir(const char *path) {
  struct stat st;
  if (stat(path, &st) == 0 && S_ISDIR(st.st_mode)) return true;
  return mkdir(path, 0755) == 0;
}

static bool sp_ensure_attachments_root(char *out, size_t out_len) {
  const char *home = getenv("HOME");
  if (home == NULL || home[0] == '\0') return false;
  char dir1[1024], dir2[1024];
  snprintf(dir1, sizeof(dir1), "%s/Library/Caches", home);
  snprintf(dir2, sizeof(dir2), "%s/Library/Caches/Sendpoint", home);
  snprintf(out, out_len, "%s/Library/Caches/Sendpoint/attachments", home);
  sp_ensure_dir(dir1);
  sp_ensure_dir(dir2);
  return sp_ensure_dir(out);
}

static bool sp_write_png(CGImageRef img, const char *path) {
  if (img == NULL || path == NULL) return false;
  CFURLRef url = CFURLCreateFromFileSystemRepresentation(
      kCFAllocatorDefault, (const UInt8 *)path, (CFIndex)strlen(path), false);
  if (url == NULL) return false;
  bool ok = false;
  CGImageDestinationRef dest =
      CGImageDestinationCreateWithURL(url, CFSTR("public.png"), 1, NULL);
  if (dest != NULL) {
    CGImageDestinationAddImage(dest, img, NULL);
    ok = CGImageDestinationFinalize(dest);
    CFRelease(dest);
  }
  CFRelease(url);
  return ok;
}

/* Scale image down to max_w pixels if larger, preserving aspect ratio. */
static CGImageRef sp_scale_image_max_width(CGImageRef img, size_t max_w) {
  if (img == NULL) return NULL;
  size_t w = CGImageGetWidth(img);
  size_t h = CGImageGetHeight(img);
  if (w == 0 || h == 0) return NULL;
  if (w <= max_w) return CGImageRetain(img);
  size_t nw = max_w;
  size_t nh = (size_t)lrint((double)h * (double)nw / (double)w);
  if (nh == 0) nh = 1;
  CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
  CGContextRef ctx = CGBitmapContextCreate(
      NULL, nw, nh, 8, nw * 4, cs,
      kCGBitmapByteOrder32Little | kCGImageAlphaPremultipliedFirst);
  CGColorSpaceRelease(cs);
  if (ctx == NULL) return CGImageRetain(img);
  CGContextSetInterpolationQuality(ctx, kCGInterpolationHigh);
  CGContextDrawImage(ctx, CGRectMake(0, 0, nw, nh), img);
  CGImageRef out = CGBitmapContextCreateImage(ctx);
  CGContextRelease(ctx);
  return out != NULL ? out : CGImageRetain(img);
}

/* Render numbered contact-sheet.png (2 cols for <=4 frames, 3 cols for 5+). */
static CGImageRef sp_render_contact_sheet(const sp_keyframe_t *frames,
                                          size_t count) {
  if (count == 0) return NULL;
  size_t cols = count <= 4 ? 2 : 3;
  if (count == 1) cols = 1;
  size_t rows = (count + cols - 1) / cols;

  size_t srcW = CGImageGetWidth(frames[0].image);
  size_t srcH = CGImageGetHeight(frames[0].image);
  double aspect = (srcW > 0 && srcH > 0) ? ((double)srcH / (double)srcW) : 0.625;

  size_t tileW = cols == 2 ? 720 : 520;
  size_t tileH = (size_t)lrint((double)tileW * aspect);
  if (tileH < 120) tileH = 120;
  size_t pad = 16;
  size_t totalW = cols * tileW + (cols + 1) * pad;
  size_t totalH = rows * tileH + (rows + 1) * pad;

  CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
  CGContextRef ctx = CGBitmapContextCreate(
      NULL, totalW, totalH, 8, totalW * 4, cs,
      kCGBitmapByteOrder32Little | kCGImageAlphaPremultipliedFirst);
  CGColorSpaceRelease(cs);
  if (ctx == NULL) return NULL;

  /* Dark backdrop */
  CGContextSetRGBFillColor(ctx, 0.08, 0.08, 0.09, 1.0);
  CGContextFillRect(ctx, CGRectMake(0, 0, totalW, totalH));
  CGContextSetInterpolationQuality(ctx, kCGInterpolationHigh);

  NSGraphicsContext *nsCtx =
      [NSGraphicsContext graphicsContextWithCGContext:ctx flipped:NO];
  [NSGraphicsContext saveGraphicsState];
  [NSGraphicsContext setCurrentContext:nsCtx];

  NSDictionary *chipAttrs = @{
    NSFontAttributeName : [NSFont monospacedSystemFontOfSize:18.0
                                                      weight:NSFontWeightBold],
    NSForegroundColorAttributeName : [NSColor whiteColor],
  };

  for (size_t i = 0; i < count; i++) {
    size_t col = i % cols;
    size_t row = i / cols;
    CGFloat x = (CGFloat)(pad + col * (tileW + pad));
    /* CoreGraphics origin is bottom-left; row 0 is at the top. */
    CGFloat y = (CGFloat)(totalH - pad - (row + 1) * tileH - row * pad);
    CGRect tileRect = CGRectMake(x, y, tileW, tileH);

    CGContextDrawImage(ctx, tileRect, frames[i].image);

    /* Subtle 1px tile border */
    CGContextSetRGBStrokeColor(ctx, 1.0, 1.0, 1.0, 0.14);
    CGContextSetLineWidth(ctx, 2.0);
    CGContextStrokeRect(ctx, tileRect);

    /* Numbered #N badge in top-left of tile */
    NSString *num = [NSString stringWithFormat:@"#%zu", i + 1];
    NSSize sz = [num sizeWithAttributes:chipAttrs];
    CGFloat bw = sz.width + 18.0;
    CGFloat bh = sz.height + 8.0;
    CGRect badge = CGRectMake(x + 12.0, y + tileH - bh - 12.0, bw, bh);
    NSBezierPath *bp =
        [NSBezierPath bezierPathWithRoundedRect:badge xRadius:8.0 yRadius:8.0];
    [[NSColor colorWithSRGBRed:1.0 green:0.27 blue:0.23 alpha:0.94] setFill];
    [bp fill];
    [num drawAtPoint:NSMakePoint(badge.origin.x + 9.0, badge.origin.y + 4.0)
        withAttributes:chipAttrs];
  }

  [NSGraphicsContext restoreGraphicsState];

  CGImageRef out = CGBitmapContextCreateImage(ctx);
  CGContextRelease(ctx);
  return out;
}

static void sp_format_time(double sec, char *buf, size_t len) {
  int total = (int)floor(sec < 0.0 ? 0.0 : sec);
  snprintf(buf, len, "%d:%02d", total / 60, total % 60);
}

/* Forward declaration of session controller. */
@class SPAnnotateSession;
static SPAnnotateSession *s_session = nil;
static uint64_t s_session_seq = 0;

@interface SPAnnotateOverlayPanel : NSPanel
@end
@implementation SPAnnotateOverlayPanel
- (BOOL)canBecomeKeyWindow { return !self.ignoresMouseEvents; }
- (BOOL)canBecomeMainWindow { return NO; }
@end

@interface SPAnnotateHudPanel : NSPanel
@end
@implementation SPAnnotateHudPanel
- (BOOL)canBecomeKeyWindow { return NO; }
- (BOOL)canBecomeMainWindow { return NO; }
@end

@interface SPAnnotateCanvasView : NSView {
@public
  CGImageRef _frozen;
  sp_stroke_t *_strokes;
  size_t _strokeCount;
  size_t _strokeCap;
  sp_stroke_t _active;
  BOOL _drawing;
  BOOL _holdDrawing;
  BOOL _penMode;
  BOOL _arrowMode;
  sp_ripple_t _ripples[8];
  size_t _rippleCount;
  void (^_onStrokeEnd)(void);
  void (^_onExitInteractive)(void);
  void (^_onDone)(void);
}
- (void)clearStrokes;
- (void)undoStroke;
- (void)addRippleAt:(CGPoint)pt;
- (void)beginHoldDrawAt:(CGPoint)pt;
- (void)moveHoldDrawTo:(CGPoint)pt;
- (BOOL)endHoldDraw;
- (void)setFrozenImage:(CGImageRef)img;
@end

@implementation SPAnnotateCanvasView

- (instancetype)initWithFrame:(NSRect)frame {
  self = [super initWithFrame:frame];
  if (self != nil) {
    _frozen = NULL;
    _strokes = NULL;
    _strokeCount = 0;
    _strokeCap = 0;
    memset(&_active, 0, sizeof(_active));
    _drawing = NO;
    _holdDrawing = NO;
    _penMode = NO;
    _arrowMode = NO;
    _rippleCount = 0;
  }
  return self;
}

- (void)dealloc {
  if (_frozen != NULL) CGImageRelease(_frozen);
  for (size_t i = 0; i < _strokeCount; i++) sp_stroke_free(&_strokes[i]);
  free(_strokes);
  sp_stroke_free(&_active);
  [_onStrokeEnd release];
  [_onExitInteractive release];
  [_onDone release];
  [super dealloc];
}

- (BOOL)acceptsFirstResponder { return YES; }
- (BOOL)acceptsFirstMouse:(NSEvent *)event {
  (void)event;
  return YES;
}

- (void)setFrozenImage:(CGImageRef)img {
  if (_frozen != NULL) CGImageRelease(_frozen);
  _frozen = img != NULL ? CGImageRetain(img) : NULL;
  [self setNeedsDisplay:YES];
}

- (void)clearStrokes {
  for (size_t i = 0; i < _strokeCount; i++) sp_stroke_free(&_strokes[i]);
  _strokeCount = 0;
  sp_stroke_free(&_active);
  _drawing = NO;
  _holdDrawing = NO;
  [self setNeedsDisplay:YES];
}

- (void)undoStroke {
  if (_strokeCount > 0) {
    sp_stroke_free(&_strokes[_strokeCount - 1]);
    _strokeCount--;
    [self setNeedsDisplay:YES];
  }
}

- (void)addRippleAt:(CGPoint)pt {
  CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
  if (_rippleCount >= 8) {
    memmove(&_ripples[0], &_ripples[1], 7 * sizeof(sp_ripple_t));
    _rippleCount = 7;
  }
  _ripples[_rippleCount].pt = pt;
  _ripples[_rippleCount].at = now;
  _rippleCount++;
  [self setNeedsDisplay:YES];
}

- (void)pushActiveStroke {
  if (_active.count == 0) return;
  if (_strokeCount == _strokeCap) {
    size_t next_cap = _strokeCap == 0 ? 16 : _strokeCap * 2;
    sp_stroke_t *next =
        (sp_stroke_t *)realloc(_strokes, next_cap * sizeof(sp_stroke_t));
    if (next == NULL) {
      sp_stroke_free(&_active);
      return;
    }
    _strokes = next;
    _strokeCap = next_cap;
  }
  _active.ended_at = CFAbsoluteTimeGetCurrent();
  _strokes[_strokeCount++] = _active;
  memset(&_active, 0, sizeof(_active));
}

- (void)beginHoldDrawAt:(CGPoint)pt {
  sp_stroke_free(&_active);
  _active.kind = SP_STROKE_PEN;
  sp_stroke_push(&_active, pt);
  _holdDrawing = YES;
  [self setNeedsDisplay:YES];
}

- (void)moveHoldDrawTo:(CGPoint)pt {
  if (!_holdDrawing) return;
  if (_active.count > 0) {
    CGPoint prev = _active.pts[_active.count - 1];
    if (hypot(pt.x - prev.x, pt.y - prev.y) < 1.5) return;
  }
  sp_stroke_push(&_active, pt);
  [self setNeedsDisplay:YES];
}

- (BOOL)endHoldDraw {
  if (!_holdDrawing) return NO;
  _holdDrawing = NO;
  BOOL had = _active.count > 0;
  [self pushActiveStroke];
  [self setNeedsDisplay:YES];
  return had;
}

- (void)mouseDown:(NSEvent *)event {
  NSPoint pt = [self convertPoint:[event locationInWindow] fromView:nil];
  sp_stroke_free(&_active);
  BOOL shiftHeld = ([event modifierFlags] & NSEventModifierFlagShift) != 0;
  _active.kind = (_arrowMode || shiftHeld) ? SP_STROKE_ARROW : SP_STROKE_PEN;
  sp_stroke_push(&_active, pt);
  _drawing = YES;
  [self setNeedsDisplay:YES];
}

- (void)mouseDragged:(NSEvent *)event {
  if (!_drawing) return;
  NSPoint pt = [self convertPoint:[event locationInWindow] fromView:nil];
  if (_active.kind == SP_STROKE_ARROW) {
    if (_active.count <= 1) {
      sp_stroke_push(&_active, pt);
    } else {
      _active.pts[_active.count - 1] = pt;
    }
  } else {
    if (_active.count > 0) {
      CGPoint prev = _active.pts[_active.count - 1];
      if (hypot(pt.x - prev.x, pt.y - prev.y) < 1.5) return;
    }
    sp_stroke_push(&_active, pt);
  }
  [self setNeedsDisplay:YES];
}

- (void)mouseUp:(NSEvent *)event {
  (void)event;
  if (!_drawing) return;
  _drawing = NO;
  [self pushActiveStroke];
  [self setNeedsDisplay:YES];
  if (_onStrokeEnd != nil) _onStrokeEnd();
}

- (void)keyDown:(NSEvent *)event {
  unsigned short code = [event keyCode];
  NSEventModifierFlags flags =
      [event modifierFlags] & NSEventModifierFlagDeviceIndependentFlagsMask;
  if (code == 53) { /* Esc exits Pen/Freeze back to live click-through */
    if (_onExitInteractive != nil) _onExitInteractive();
    return;
  }
  if (code == 36 || code == 76) { /* Return finishes & saves */
    if (_onDone != nil) _onDone();
    return;
  }
  if (code == 6 && (flags & NSEventModifierFlagCommand)) {
    [self undoStroke];
    return;
  }
  if (code == 0 && flags == 0) {
    _arrowMode = !_arrowMode;
    [self setNeedsDisplay:YES];
    return;
  }
  if (code == 8 && flags == 0) {
    [self clearStrokes];
    return;
  }
}

- (void)drawRect:(NSRect)dirtyRect {
  (void)dirtyRect;
  CGContextRef ctx = [[NSGraphicsContext currentContext] CGContext];
  if (ctx == NULL) return;

  if (_frozen != NULL) {
    CGContextDrawImage(ctx, self.bounds, _frozen);
  } else {
    CGContextClearRect(ctx, self.bounds);
  }

  /* Subtle coral frame border indicating live recording (brighter when drawing). */
  CGContextSaveGState(ctx);
  CGFloat borderAlpha = (_holdDrawing || _penMode || _frozen != NULL) ? 0.78 : 0.42;
  CGContextSetRGBStrokeColor(ctx, 1.0, 0.27, 0.23, borderAlpha);
  CGContextSetLineWidth(ctx, (_holdDrawing || _penMode || _frozen != NULL) ? 4.0 : 3.0);
  CGContextStrokeRect(ctx, self.bounds);
  CGContextRestoreGState(ctx);

  /* Active click ripples (fade over 0.45s). */
  CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
  size_t writeIdx = 0;
  for (size_t i = 0; i < _rippleCount; i++) {
    double age = now - _ripples[i].at;
    if (age < 0.45) {
      CGFloat prog = (CGFloat)(age / 0.45);
      CGFloat alpha = (1.0 - prog) * 0.85;
      sp_draw_click_marker(ctx, _ripples[i].pt, prog, alpha);
      _ripples[writeIdx++] = _ripples[i];
    }
  }
  _rippleCount = writeIdx;

  if (_frozen != NULL) {
    /* While explicitly frozen, keep strokes persistent until unfreeze/Clear. */
    for (size_t i = 0; i < _strokeCount; i++) {
      sp_draw_stroke(ctx, &_strokes[i], 1.0);
    }
  } else {
    /* Live mode: hold lifted strokes for 650ms, then fade smoothly over 650ms. */
    size_t keep = 0;
    for (size_t i = 0; i < _strokeCount; i++) {
      CGFloat alpha = sp_stroke_alpha(now - _strokes[i].ended_at);
      if (alpha > 0.01) {
        sp_draw_stroke(ctx, &_strokes[i], alpha);
        _strokes[keep++] = _strokes[i];
      } else {
        sp_stroke_free(&_strokes[i]);
      }
    }
    _strokeCount = keep;
  }
  if (_drawing || _holdDrawing) {
    sp_draw_stroke(ctx, &_active, 1.0);
  }
}

@end

@interface SPAnnotateHudView : NSView {
@public
  double _elapsed;
  size_t _frameCount;
  BOOL _penOn;
  BOOL _freezeOn;
  BOOL _holdDrawing;
  BOOL _hasStrokes;
  void (^_onTogglePen)(void);
  void (^_onToggleFreeze)(void);
  void (^_onClear)(void);
  void (^_onDone)(void);
  void (^_onCancel)(void);
  CGRect _btnPen;
  CGRect _btnFreeze;
  CGRect _btnClear;
  CGRect _btnDone;
  CGRect _btnCancel;
}
@end

@implementation SPAnnotateHudView

- (void)dealloc {
  [_onTogglePen release];
  [_onToggleFreeze release];
  [_onClear release];
  [_onDone release];
  [_onCancel release];
  [super dealloc];
}

- (BOOL)acceptsFirstMouse:(NSEvent *)event {
  (void)event;
  return YES;
}

- (void)drawPillButton:(CGRect)rect
                 title:(NSString *)title
                active:(BOOL)active
           accentColor:(NSColor *)accent {
  NSBezierPath *p =
      [NSBezierPath bezierPathWithRoundedRect:rect xRadius:6.0 yRadius:6.0];
  if (active) {
    [[NSColor colorWithSRGBRed:58.0 / 255.0 green:58.0 / 255.0 blue:60.0 / 255.0 alpha:1.0] setFill];
    [p fill];
    [[NSColor colorWithSRGBRed:1.0 green:1.0 blue:1.0 alpha:0.14] setStroke];
  } else {
    [[NSColor colorWithSRGBRed:44.0 / 255.0 green:44.0 / 255.0 blue:46.0 / 255.0 alpha:1.0] setFill];
    [p fill];
    [[NSColor colorWithSRGBRed:1.0 green:1.0 blue:1.0 alpha:0.08] setStroke];
  }
  [p setLineWidth:1.0];
  [p stroke];

  NSDictionary *attrs = @{
    NSFontAttributeName : [NSFont systemFontOfSize:12.0 weight:NSFontWeightMedium],
    NSForegroundColorAttributeName :
        active ? [NSColor colorWithSRGBRed:242.0 / 255.0 green:242.0 / 255.0 blue:240.0 / 255.0 alpha:1.0]
               : [NSColor colorWithSRGBRed:209.0 / 255.0 green:209.0 / 255.0 blue:214.0 / 255.0 alpha:0.92],
  };
  NSSize sz = [title sizeWithAttributes:attrs];
  if (active && accent != nil) {
    CGFloat dotR = 3.0;
    CGFloat contentW = dotR * 2.0 + 5.0 + sz.width;
    CGFloat startX = rect.origin.x + (rect.size.width - contentW) * 0.5;
    CGRect dot = CGRectMake(startX, rect.origin.y + (rect.size.height - dotR * 2.0) * 0.5,
                            dotR * 2.0, dotR * 2.0);
    [accent setFill];
    [[NSBezierPath bezierPathWithOvalInRect:dot] fill];
    [title drawAtPoint:NSMakePoint(startX + dotR * 2.0 + 5.0,
                                   rect.origin.y + (rect.size.height - sz.height) * 0.5)
        withAttributes:attrs];
  } else {
    [title drawAtPoint:NSMakePoint(rect.origin.x + (rect.size.width - sz.width) * 0.5,
                                   rect.origin.y + (rect.size.height - sz.height) * 0.5)
        withAttributes:attrs];
  }
}

- (void)drawRect:(NSRect)dirtyRect {
  (void)dirtyRect;
  CGRect b = self.bounds;
  /* Unified Graphite card surface (#1C1C1E, 12px radius, 1px hairline border). */
  NSBezierPath *bg =
      [NSBezierPath bezierPathWithRoundedRect:CGRectInset(b, 0.5, 0.5)
                                      xRadius:12.0
                                      yRadius:12.0];
  [[NSColor colorWithSRGBRed:28.0 / 255.0 green:28.0 / 255.0 blue:30.0 / 255.0 alpha:0.96] setFill];
  [bg fill];
  [[NSColor colorWithSRGBRed:1.0 green:1.0 blue:1.0 alpha:0.10] setStroke];
  [bg setLineWidth:1.0];
  [bg stroke];

  /* Live recording dot (#FF5A4E, matching card Recording status dot). */
  CGRect dot = CGRectMake(14.0, (b.size.height - 7.0) * 0.5, 7.0, 7.0);
  [[NSColor colorWithSRGBRed:1.0 green:90.0 / 255.0 blue:78.0 / 255.0 alpha:1.0] setFill];
  [[NSBezierPath bezierPathWithOvalInRect:dot] fill];

  /* Monospaced timer + frame count */
  char tbuf[16];
  sp_format_time(_elapsed, tbuf, sizeof(tbuf));
  NSString *status =
      _holdDrawing
          ? [NSString stringWithFormat:@"%s  Drawing", tbuf]
          : [NSString stringWithFormat:@"%s · %zu", tbuf, _frameCount];
  NSDictionary *statusAttrs = @{
    NSFontAttributeName : [NSFont monospacedDigitSystemFontOfSize:12.0
                                                           weight:NSFontWeightMedium],
    NSForegroundColorAttributeName :
        [NSColor colorWithSRGBRed:242.0 / 255.0 green:242.0 / 255.0 blue:240.0 / 255.0 alpha:0.95],
  };
  NSSize ssz = [status sizeWithAttributes:statusAttrs];
  [status drawAtPoint:NSMakePoint(27.0, (b.size.height - ssz.height) * 0.5)
       withAttributes:statusAttrs];

  /* Right-aligned unified Graphite controls */
  CGFloat bh = 22.0;
  CGFloat by = (b.size.height - bh) * 0.5;
  CGFloat x = b.size.width - 12.0;

  /* Quiet × close glyph matching drafting/drawer cards */
  x -= 18.0;
  _btnCancel = CGRectMake(x, by, 18.0, bh);
  NSDictionary *xAttrs = @{
    NSFontAttributeName : [NSFont systemFontOfSize:14.0 weight:NSFontWeightRegular],
    NSForegroundColorAttributeName :
        [NSColor colorWithSRGBRed:142.0 / 255.0 green:142.0 / 255.0 blue:147.0 / 255.0 alpha:1.0],
  };
  NSSize xsz = [@"×" sizeWithAttributes:xAttrs];
  [@"×" drawAtPoint:NSMakePoint(_btnCancel.origin.x + (_btnCancel.size.width - xsz.width) * 0.5,
                                _btnCancel.origin.y + (_btnCancel.size.height - xsz.height) * 0.5)
      withAttributes:xAttrs];

  /* Keycap + label Done hint ([⇧⌘S] Done), matching card footers */
  x -= 8.0 + 74.0;
  _btnDone = CGRectMake(x, by, 74.0, bh);
  CGRect cap = CGRectMake(x, by + 1.0, 36.0, 20.0);
  NSBezierPath *cp = [NSBezierPath bezierPathWithRoundedRect:cap xRadius:5.0 yRadius:5.0];
  [[NSColor colorWithSRGBRed:44.0 / 255.0 green:44.0 / 255.0 blue:46.0 / 255.0 alpha:1.0] setFill];
  [cp fill];
  [[NSColor colorWithSRGBRed:1.0 green:1.0 blue:1.0 alpha:0.08] setStroke];
  [cp setLineWidth:1.0];
  [cp stroke];
  NSDictionary *capAttrs = @{
    NSFontAttributeName : [NSFont systemFontOfSize:11.0 weight:NSFontWeightMedium],
    NSForegroundColorAttributeName :
        [NSColor colorWithSRGBRed:209.0 / 255.0 green:209.0 / 255.0 blue:214.0 / 255.0 alpha:0.92],
  };
  NSSize csz = [@"⇧⌘S" sizeWithAttributes:capAttrs];
  [@"⇧⌘S" drawAtPoint:NSMakePoint(cap.origin.x + (cap.size.width - csz.width) * 0.5,
                                  cap.origin.y + (cap.size.height - csz.height) * 0.5)
       withAttributes:capAttrs];
  NSDictionary *doneAttrs = @{
    NSFontAttributeName : [NSFont systemFontOfSize:12.0 weight:NSFontWeightMedium],
    NSForegroundColorAttributeName :
        [NSColor colorWithSRGBRed:242.0 / 255.0 green:242.0 / 255.0 blue:240.0 / 255.0 alpha:0.95],
  };
  NSSize dsz = [@"Done" sizeWithAttributes:doneAttrs];
  [@"Done" drawAtPoint:NSMakePoint(cap.origin.x + cap.size.width + 6.0,
                                   by + (bh - dsz.height) * 0.5)
        withAttributes:doneAttrs];

  /* Freeze & Pen pills in unified Graphite token */
  NSColor *coral = [NSColor colorWithSRGBRed:1.0 green:90.0 / 255.0 blue:78.0 / 255.0 alpha:1.0];
  NSColor *amber = [NSColor colorWithSRGBRed:1.0 green:159.0 / 255.0 blue:10.0 / 255.0 alpha:1.0];
  x -= 10.0 + 58.0;
  _btnFreeze = CGRectMake(x, by, 58.0, bh);
  [self drawPillButton:_btnFreeze title:@"Freeze" active:_freezeOn accentColor:amber];

  x -= 6.0 + 48.0;
  _btnPen = CGRectMake(x, by, 48.0, bh);
  [self drawPillButton:_btnPen title:@"Pen" active:_penOn accentColor:coral];

  if (_hasStrokes) {
    x -= 6.0 + 46.0;
    _btnClear = CGRectMake(x, by, 46.0, bh);
    [self drawPillButton:_btnClear title:@"Clear" active:NO accentColor:nil];
  } else {
    _btnClear = CGRectZero;
  }
}

- (void)mouseDown:(NSEvent *)event {
  NSPoint pt = [self convertPoint:[event locationInWindow] fromView:nil];
  if (CGRectContainsPoint(_btnDone, pt)) {
    if (_onDone != nil) _onDone();
  } else if (CGRectContainsPoint(_btnCancel, pt)) {
    if (_onCancel != nil) _onCancel();
  } else if (CGRectContainsPoint(_btnPen, pt)) {
    if (_onTogglePen != nil) _onTogglePen();
  } else if (CGRectContainsPoint(_btnFreeze, pt)) {
    if (_onToggleFreeze != nil) _onToggleFreeze();
  } else if (!CGRectIsEmpty(_btnClear) && CGRectContainsPoint(_btnClear, pt)) {
    if (_onClear != nil) _onClear();
  }
}

@end

@interface SPAnnotateSession : NSObject {
@public
  uint64_t _seq;
  NSScreen *_screen;
  CGDirectDisplayID _displayID;
  NSRect _screenFrame;
  CGFloat _scale;
  CFAbsoluteTime _startTime;
  CFAbsoluteTime _lastKeyframeTime;

  SPAnnotateOverlayPanel *_overlayPanel;
  SPAnnotateCanvasView *_canvas;
  SPAnnotateHudPanel *_hudPanel;
  SPAnnotateHudView *_hud;

  id _globalMouseMon;
  id _globalMoveMon;
  id _globalFlagsMon;
  id _localFlagsMon;
  id _globalKeyMon;
  id _localKeyMon;
  NSTimer *_tickTimer;
  NSTimer *_sceneTimer;
  NSTimer *_holdTimer;

  BOOL _shiftDown;
  BOOL _shiftTapInvalid;
  CFAbsoluteTime _shiftDownTime;
  CFAbsoluteTime _lastShiftTapTime;

  BOOL _keyDown;
  BOOL _holdDrawing;
  CFAbsoluteTime _keyDownTime;
  BOOL _capturingFrame;
  BOOL _finishing;
  BOOL _dirtySinceLastFrame;

  bool _hasLastThumb;
  float _lastThumb[SP_THUMB_PIXELS];

  sp_keyframe_t _frames[SP_MAX_KEYFRAMES];
  size_t _frameCount;
}
@end

@implementation SPAnnotateSession

- (void)dealloc {
  [self teardown];
  for (size_t i = 0; i < _frameCount; i++) {
    if (_frames[i].image != NULL) CGImageRelease(_frames[i].image);
  }
  [_screen release];
  [super dealloc];
}

- (void)teardown {
  if (_tickTimer != nil) {
    [_tickTimer invalidate];
    [_tickTimer release];
    _tickTimer = nil;
  }
  if (_sceneTimer != nil) {
    [_sceneTimer invalidate];
    [_sceneTimer release];
    _sceneTimer = nil;
  }
  if (_holdTimer != nil) {
    [_holdTimer invalidate];
    [_holdTimer release];
    _holdTimer = nil;
  }
  if (_globalMouseMon != nil) {
    [NSEvent removeMonitor:_globalMouseMon];
    _globalMouseMon = nil;
  }
  if (_globalMoveMon != nil) {
    [NSEvent removeMonitor:_globalMoveMon];
    _globalMoveMon = nil;
  }
  if (_globalFlagsMon != nil) {
    [NSEvent removeMonitor:_globalFlagsMon];
    _globalFlagsMon = nil;
  }
  if (_localFlagsMon != nil) {
    [NSEvent removeMonitor:_localFlagsMon];
    _localFlagsMon = nil;
  }
  if (_globalKeyMon != nil) {
    [NSEvent removeMonitor:_globalKeyMon];
    _globalKeyMon = nil;
  }
  if (_localKeyMon != nil) {
    [NSEvent removeMonitor:_localKeyMon];
    _localKeyMon = nil;
  }
  if (_hudPanel != nil) {
    [_hudPanel orderOut:nil];
    [_hudPanel release];
    _hudPanel = nil;
  }
  if (_overlayPanel != nil) {
    [_overlayPanel orderOut:nil];
    [_overlayPanel release];
    _overlayPanel = nil;
  }
  _canvas = nil;
  _hud = nil;
}

- (void)syncInteractiveState {
  BOOL interactive = _canvas->_penMode || (_canvas->_frozen != NULL);
  [_overlayPanel setIgnoresMouseEvents:!interactive];
  if (interactive) {
    [NSApp activateIgnoringOtherApps:YES];
    [_overlayPanel makeKeyAndOrderFront:nil];
    [_overlayPanel makeFirstResponder:_canvas];
  }
  _hud->_penOn = _canvas->_penMode;
  _hud->_freezeOn = (_canvas->_frozen != NULL);
  _hud->_holdDrawing = _holdDrawing;
  _hud->_hasStrokes = _canvas->_strokeCount > 0;
  [_hud setNeedsDisplay:YES];
  [_canvas setNeedsDisplay:YES];
}

/* Capture one Retina display frame via ScreenCaptureKit, excluding Sendpoint. */
- (void)grabDisplayFrame:(void (^)(CGImageRef image))completion {
  CGDirectDisplayID targetID = _displayID;
  NSRect frame = _screenFrame;
  CGFloat scale = _scale;
  uint64_t seq = _seq;

  [SCShareableContent
      getShareableContentExcludingDesktopWindows:NO
                             onScreenWindowsOnly:YES
                               completionHandler:^(SCShareableContent *content,
                                                   NSError *err) {
    if (err != nil || content == nil || seq != s_session_seq) {
      dispatch_async(dispatch_get_main_queue(), ^{ completion(NULL); });
      return;
    }
    SCDisplay *disp = nil;
    for (SCDisplay *d in content.displays) {
      if (d.displayID == targetID) {
        disp = d;
        break;
      }
    }
    if (disp == nil) disp = [content.displays firstObject];
    if (disp == nil) {
      dispatch_async(dispatch_get_main_queue(), ^{ completion(NULL); });
      return;
    }

    NSMutableArray<SCRunningApplication *> *excluded = [NSMutableArray array];
    pid_t selfPid = getpid();
    for (SCRunningApplication *app in content.applications) {
      if (app.processID == selfPid) [excluded addObject:app];
    }

    SCContentFilter *filter = [[SCContentFilter alloc]
          initWithDisplay:disp
    excludingApplications:excluded
         exceptingWindows:@[]];
    SCStreamConfiguration *cfg = [[SCStreamConfiguration alloc] init];
    cfg.width = (size_t)lrint(frame.size.width * scale);
    cfg.height = (size_t)lrint(frame.size.height * scale);
    cfg.showsCursor = YES;
    cfg.captureResolution = SCCaptureResolutionBest;

    [SCScreenshotManager
        captureImageWithFilter:filter
                 configuration:cfg
             completionHandler:^(CGImageRef image, NSError *capErr) {
      [filter release];
      [cfg release];
      if (capErr != nil || image == NULL || seq != s_session_seq) {
        dispatch_async(dispatch_get_main_queue(), ^{ completion(NULL); });
        return;
      }
      CGImageRetain(image);
      dispatch_async(dispatch_get_main_queue(), ^{
        completion(image);
        CGImageRelease(image);
      });
    }];
  }];
}

/* Composite current strokes (and optional click marker) onto a raw frame. */
- (CGImageRef)compositeFrame:(CGImageRef)raw
                    hasClick:(BOOL)hasClick
                     clickPt:(CGPoint)clickPt {
  if (raw == NULL) return NULL;
  size_t pxW = (size_t)lrint(_screenFrame.size.width * _scale);
  size_t pxH = (size_t)lrint(_screenFrame.size.height * _scale);
  if (pxW == 0 || pxH == 0) return CGImageRetain(raw);

  CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
  CGContextRef ctx = CGBitmapContextCreate(
      NULL, pxW, pxH, 8, pxW * 4, cs,
      kCGBitmapByteOrder32Little | kCGImageAlphaPremultipliedFirst);
  CGColorSpaceRelease(cs);
  if (ctx == NULL) return CGImageRetain(raw);

  CGContextScaleCTM(ctx, _scale, _scale);
  CGContextSetInterpolationQuality(ctx, kCGInterpolationHigh);
  CGRect bounds = CGRectMake(0, 0, _screenFrame.size.width, _screenFrame.size.height);
  CGContextDrawImage(ctx, bounds, raw);

  if (hasClick) {
    sp_draw_click_marker(ctx, clickPt, 0.35, 0.90);
  }
  if (_canvas != nil) {
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    for (size_t i = 0; i < _canvas->_strokeCount; i++) {
      CGFloat alpha = _canvas->_frozen != NULL
                          ? 1.0
                          : sp_stroke_alpha(now - _canvas->_strokes[i].ended_at);
      if (alpha > 0.01) {
        sp_draw_stroke(ctx, &_canvas->_strokes[i], alpha);
      }
    }
  }

  CGImageRef out = CGBitmapContextCreateImage(ctx);
  CGContextRelease(ctx);
  return out != NULL ? out : CGImageRetain(raw);
}

- (void)captureKeyframeWithLabel:(const char *)label
                        hasClick:(BOOL)hasClick
                         clickPt:(CGPoint)clickPt
                  onlyIfSceneChg:(BOOL)onlyIfSceneChg
                           force:(BOOL)force
                      completion:(void (^)(void))doneBlock {
  if (_finishing && !force) {
    if (doneBlock != nil) doneBlock();
    return;
  }
  if (_frameCount >= SP_MAX_KEYFRAMES) {
    if (doneBlock != nil) doneBlock();
    return;
  }
  CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
  if (!force && (now - _lastKeyframeTime) < SP_MIN_KEYFRAME_GAP_SEC) {
    if (doneBlock != nil) doneBlock();
    return;
  }
  if (_capturingFrame && !force) {
    if (doneBlock != nil) doneBlock();
    return;
  }
  _capturingFrame = YES;

  NSString *labelCopy = [NSString stringWithUTF8String:label];
  void (^doneCopy)(void) = doneBlock != nil ? [doneBlock copy] : nil;

  /* If currently frozen, reuse the frozen frame immediately. */
  if (_canvas != nil && _canvas->_frozen != NULL) {
    CGImageRef comp = [self compositeFrame:_canvas->_frozen
                                  hasClick:hasClick
                                   clickPt:clickPt];
    if (comp != NULL && _frameCount < SP_MAX_KEYFRAMES) {
      _frames[_frameCount].image = comp;
      _frames[_frameCount].elapsed_sec = now - _startTime;
      strlcpy(_frames[_frameCount].label, [labelCopy UTF8String],
              sizeof(_frames[_frameCount].label));
      _frames[_frameCount].has_click = hasClick;
      _frames[_frameCount].click_pt = clickPt;
      _frameCount++;
      _lastKeyframeTime = now;
      _dirtySinceLastFrame = NO;
      _hud->_frameCount = _frameCount;
      [_hud setNeedsDisplay:YES];
    }
    _capturingFrame = NO;
    if (doneCopy != nil) {
      doneCopy();
      [doneCopy release];
    }
    return;
  }

  [self grabDisplayFrame:^(CGImageRef raw) {
    self->_capturingFrame = NO;
    if (raw != NULL && self->_frameCount < SP_MAX_KEYFRAMES) {
      float thumb[SP_THUMB_PIXELS];
      bool gotThumb = sp_compute_luma_thumb(raw, thumb);
      bool accept = true;
      if (onlyIfSceneChg && self->_hasLastThumb && gotThumb) {
        float diff = sp_scene_diff(self->_lastThumb, thumb);
        accept = (diff >= SP_SCENE_DIFF_THRESHOLD);
      }
      if (accept) {
        if (gotThumb) {
          memcpy(self->_lastThumb, thumb, sizeof(thumb));
          self->_hasLastThumb = true;
        }
        CGImageRef comp = [self compositeFrame:raw
                                      hasClick:hasClick
                                       clickPt:clickPt];
        if (comp != NULL) {
          self->_frames[self->_frameCount].image = comp;
          self->_frames[self->_frameCount].elapsed_sec =
              CFAbsoluteTimeGetCurrent() - self->_startTime;
          strlcpy(self->_frames[self->_frameCount].label,
                  [labelCopy UTF8String],
                  sizeof(self->_frames[self->_frameCount].label));
          self->_frames[self->_frameCount].has_click = hasClick;
          self->_frames[self->_frameCount].click_pt = clickPt;
          self->_frameCount++;
          self->_lastKeyframeTime = CFAbsoluteTimeGetCurrent();
          self->_dirtySinceLastFrame = NO;
          if (self->_hud != nil) {
            self->_hud->_frameCount = self->_frameCount;
            [self->_hud setNeedsDisplay:YES];
          }
        }
      }
    }
    if (doneCopy != nil) {
      doneCopy();
      [doneCopy release];
    }
  }];
}

- (void)finishAndExport {
  if (_finishing) return;
  _finishing = YES;
  if (_holdDrawing) {
    [_canvas endHoldDraw];
    _holdDrawing = NO;
    _dirtySinceLastFrame = YES;
  }

  BOOL needFinal = (_frameCount == 0) || _dirtySinceLastFrame;
  void (^doExport)(void) = ^{
    char root[1024];
    if (!sp_ensure_attachments_root(root, sizeof(root)) ||
        self->_frameCount == 0) {
      [self cancelSession];
      return;
    }

    time_t now = time(NULL);
    struct tm tm_now;
    localtime_r(&now, &tm_now);
    char stamp[64];
    strftime(stamp, sizeof(stamp), "%Y-%m-%d-%H%M%S", &tm_now);

    if (self->_frameCount == 1) {
      /* Single keyframe -> single crisp PNG path (compatible with ![Annotation](...)). */
      char pngPath[1024];
      snprintf(pngPath, sizeof(pngPath), "%s/%s.png", root, stamp);
      CGImageRef scaled = sp_scale_image_max_width(self->_frames[0].image, 1920);
      bool ok = sp_write_png(scaled, pngPath);
      if (scaled != NULL) CGImageRelease(scaled);
      [self teardown];
      if (s_session == self) {
        [s_session release];
        s_session = nil;
      }
      if (ok) {
        sp_evt_push(SP_EVT_ANNOTATE_DONE, 0, 0, pngPath);
      } else {
        sp_evt_push(SP_EVT_ANNOTATE_CANCEL, 0, 0, NULL);
      }
      return;
    }

    /* Multi-keyframe session -> folder with frame-NN.png + contact-sheet.png + Markdown timeline. */
    char dirPath[1024];
    snprintf(dirPath, sizeof(dirPath), "%s/%s", root, stamp);
    for (int suffix = 1; suffix < 100; suffix++) {
      struct stat st;
      if (stat(dirPath, &st) != 0) break;
      snprintf(dirPath, sizeof(dirPath), "%s/%s-%d", root, stamp, suffix);
    }
    if (!sp_ensure_dir(dirPath)) {
      [self cancelSession];
      return;
    }

    char sheetPath[1024];
    snprintf(sheetPath, sizeof(sheetPath), "%s/contact-sheet.png", dirPath);
    CGImageRef sheet = sp_render_contact_sheet(self->_frames, self->_frameCount);
    bool sheetOk = sp_write_png(sheet, sheetPath);
    if (sheet != NULL) CGImageRelease(sheet);

    NSMutableString *md = [NSMutableString string];
    if (sheetOk) {
      [md appendFormat:@"Contact sheet: %s\n", sheetPath];
    }
    for (size_t i = 0; i < self->_frameCount; i++) {
      char fpath[1024];
      snprintf(fpath, sizeof(fpath), "%s/frame-%02zu.png", dirPath, i + 1);
      CGImageRef scaled = sp_scale_image_max_width(self->_frames[i].image, 1440);
      bool ok = sp_write_png(scaled, fpath);
      if (scaled != NULL) CGImageRelease(scaled);
      if (ok) {
        char tbuf[16];
        sp_format_time(self->_frames[i].elapsed_sec, tbuf, sizeof(tbuf));
        [md appendFormat:@"- #%zu (%s) [%s] — %s\n",
                         i + 1, tbuf, self->_frames[i].label, fpath];
      }
    }

    NSString *trimmed =
        [md stringByTrimmingCharactersInSet:[NSCharacterSet newlineCharacterSet]];
    const char *payload = [trimmed UTF8String];
    [self teardown];
    if (s_session == self) {
      [s_session release];
      s_session = nil;
    }
    if (payload != NULL && payload[0] != '\0') {
      sp_evt_push(SP_EVT_ANNOTATE_DONE, 0, 0, payload);
    } else {
      sp_evt_push(SP_EVT_ANNOTATE_CANCEL, 0, 0, NULL);
    }
  };

  if (needFinal) {
    const char *lbl = _canvas != nil && _canvas->_strokeCount > 0 ? "marked" : "end";
    [self captureKeyframeWithLabel:lbl
                          hasClick:NO
                           clickPt:CGPointZero
                    onlyIfSceneChg:NO
                             force:YES
                        completion:doExport];
  } else {
    doExport();
  }
}

- (void)cancelSession {
  s_session_seq++;
  [self teardown];
  if (s_session == self) {
    [s_session release];
    s_session = nil;
  }
  sp_evt_push(SP_EVT_ANNOTATE_CANCEL, 0, 0, NULL);
}

- (void)handleFlagsChanged:(NSEvent *)ev {
  if (_finishing || _canvas == nil) return;
  NSEventModifierFlags mods =
      [ev modifierFlags] & NSEventModifierFlagDeviceIndependentFlagsMask;
  BOOL shiftHeld = (mods & NSEventModifierFlagShift) != 0;
  BOOL otherHeld = (mods & (NSEventModifierFlagCommand |
                            NSEventModifierFlagOption |
                            NSEventModifierFlagControl)) != 0;
  CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();

  if (otherHeld) {
    _shiftTapInvalid = YES;
    _lastShiftTapTime = 0.0;
    if (!shiftHeld) _shiftDown = NO;
    return;
  }

  if (shiftHeld && !_shiftDown) {
    _shiftDown = YES;
    _shiftDownTime = now;
    _shiftTapInvalid = NO;
  } else if (!shiftHeld && _shiftDown) {
    _shiftDown = NO;
    if (!_shiftTapInvalid && (now - _shiftDownTime) < 0.28) {
      if (_lastShiftTapTime > 0.0 && (now - _lastShiftTapTime) < 0.38) {
        _lastShiftTapTime = 0.0;
        _canvas->_penMode = !_canvas->_penMode;
        [self syncInteractiveState];
      } else {
        _lastShiftTapTime = now;
      }
    } else {
      _lastShiftTapTime = 0.0;
    }
  }
}

- (void)invalidateShiftTap {
  _shiftTapInvalid = YES;
  _lastShiftTapTime = 0.0;
}

- (void)handleShortcutKeyDown:(BOOL)down {
  if (_finishing) return;
  if (down) {
    if (_keyDown) return; /* Ignore key repeat */
    _keyDown = YES;
    _keyDownTime = CFAbsoluteTimeGetCurrent();
    if (_holdTimer != nil) {
      [_holdTimer invalidate];
      [_holdTimer release];
      _holdTimer = nil;
    }
    __block SPAnnotateSession *sess = self;
    uint64_t seq = _seq;
    _holdTimer = [[NSTimer
        scheduledTimerWithTimeInterval:SP_DRAW_HOLD_SEC
                               repeats:NO
                                 block:^(NSTimer *t) {
      (void)t;
      if (seq != s_session_seq || !sess->_keyDown || sess->_finishing) return;
      sess->_holdDrawing = YES;
      NSPoint m = [NSEvent mouseLocation];
      CGPoint local = CGPointMake(m.x - sess->_screenFrame.origin.x,
                                  m.y - sess->_screenFrame.origin.y);
      [sess->_canvas beginHoldDrawAt:local];
      [sess syncInteractiveState];
    }] retain];
  } else {
    if (!_keyDown) return; /* Ignore release of opening shortcut press */
    _keyDown = NO;
    if (_holdTimer != nil) {
      [_holdTimer invalidate];
      [_holdTimer release];
      _holdTimer = nil;
    }
    double held = CFAbsoluteTimeGetCurrent() - _keyDownTime;
    if (_holdDrawing || held >= SP_DRAW_HOLD_SEC) {
      BOOL drew = [_canvas endHoldDraw];
      _holdDrawing = NO;
      [self syncInteractiveState];
      if (drew) {
        _dirtySinceLastFrame = YES;
        [self captureKeyframeWithLabel:"marked"
                              hasClick:NO
                               clickPt:CGPointZero
                        onlyIfSceneChg:NO
                                 force:YES
                            completion:nil];
      }
    } else {
      /* Short tap while recording -> finish & save! */
      [self finishAndExport];
    }
  }
}

@end

static NSScreen *sp_screen_for_mouse(void) {
  NSPoint mouse = [NSEvent mouseLocation];
  for (NSScreen *sc in [NSScreen screens]) {
    if (NSPointInRect(mouse, sc.frame)) return sc;
  }
  return [NSScreen mainScreen];
}

void mbt_sp_annotate_begin(void) {
  int32_t tok = objc2_gil_release();
  dispatch_async(dispatch_get_main_queue(), ^{
    @autoreleasepool {
      if (s_session != nil) {
        [s_session teardown];
        [s_session release];
        s_session = nil;
      }
      uint64_t seq = ++s_session_seq;

      if (!CGPreflightScreenCaptureAccess()) {
        CGRequestScreenCaptureAccess();
        sp_evt_push(SP_EVT_ANNOTATE_ERROR, 0, 0,
                    "Enable Screen Recording in Settings");
        return;
      }

      NSScreen *screen = sp_screen_for_mouse();
      if (screen == nil) {
        sp_evt_push(SP_EVT_ANNOTATE_ERROR, 0, 0, "No active display");
        return;
      }

      SPAnnotateSession *sess = [[SPAnnotateSession alloc] init];
      sess->_seq = seq;
      sess->_screen = [screen retain];
      NSNumber *dispNum = screen.deviceDescription[@"NSScreenNumber"];
      sess->_displayID = (CGDirectDisplayID)[dispNum unsignedIntValue];
      sess->_screenFrame = screen.frame;
      sess->_scale = screen.backingScaleFactor > 0.0 ? screen.backingScaleFactor : 2.0;
      sess->_startTime = CFAbsoluteTimeGetCurrent();
      sess->_lastKeyframeTime = 0.0;

      /* 1. Fullscreen transparent click-through overlay */
      SPAnnotateOverlayPanel *overlay = [[SPAnnotateOverlayPanel alloc]
          initWithContentRect:sess->_screenFrame
                    styleMask:NSWindowStyleMaskBorderless |
                              NSWindowStyleMaskNonactivatingPanel
                      backing:NSBackingStoreBuffered
                        defer:NO];
      [overlay setLevel:NSScreenSaverWindowLevel];
      [overlay setCollectionBehavior:
                   NSWindowCollectionBehaviorCanJoinAllSpaces |
                   NSWindowCollectionBehaviorFullScreenAuxiliary];
      [overlay setOpaque:NO];
      [overlay setBackgroundColor:[NSColor clearColor]];
      [overlay setHasShadow:NO];
      [overlay setHidesOnDeactivate:NO];
      [overlay setReleasedWhenClosed:NO];
      [overlay setAnimationBehavior:NSWindowAnimationBehaviorNone];
      [overlay setIgnoresMouseEvents:YES];

      NSRect localBounds = NSMakeRect(0, 0, sess->_screenFrame.size.width,
                                      sess->_screenFrame.size.height);
      SPAnnotateCanvasView *canvas =
          [[SPAnnotateCanvasView alloc] initWithFrame:localBounds];
      __block SPAnnotateSession *bSess = sess;
      canvas->_onStrokeEnd = [^{
        bSess->_dirtySinceLastFrame = YES;
        [bSess syncInteractiveState];
        [bSess captureKeyframeWithLabel:"marked"
                               hasClick:NO
                                clickPt:CGPointZero
                         onlyIfSceneChg:NO
                                  force:YES
                             completion:nil];
      } copy];
      canvas->_onExitInteractive = [^{
        bSess->_canvas->_penMode = NO;
        [bSess->_canvas setFrozenImage:NULL];
        [bSess syncInteractiveState];
      } copy];
      canvas->_onDone = [^{ [bSess finishAndExport]; } copy];
      [overlay setContentView:canvas];
      [canvas release];

      sess->_overlayPanel = overlay;
      sess->_canvas = canvas;
      [overlay setFrame:sess->_screenFrame display:YES];
      [overlay orderFrontRegardless];

      /* 2. Floating non-activating HUD pill at bottom-center */
      CGFloat hudW = 430.0;
      CGFloat hudH = 38.0;
      NSRect vf = screen.visibleFrame;
      NSRect hudFrame = NSMakeRect(vf.origin.x + (vf.size.width - hudW) * 0.5,
                                   vf.origin.y + 32.0, hudW, hudH);
      SPAnnotateHudPanel *hudPanel = [[SPAnnotateHudPanel alloc]
          initWithContentRect:hudFrame
                    styleMask:NSWindowStyleMaskBorderless |
                              NSWindowStyleMaskNonactivatingPanel
                      backing:NSBackingStoreBuffered
                        defer:NO];
      [hudPanel setLevel:NSScreenSaverWindowLevel + 1];
      [hudPanel setCollectionBehavior:
                    NSWindowCollectionBehaviorCanJoinAllSpaces |
                    NSWindowCollectionBehaviorFullScreenAuxiliary];
      [hudPanel setOpaque:NO];
      [hudPanel setBackgroundColor:[NSColor clearColor]];
      [hudPanel setHasShadow:YES];
      [hudPanel setHidesOnDeactivate:NO];
      [hudPanel setReleasedWhenClosed:NO];
      [hudPanel setAnimationBehavior:NSWindowAnimationBehaviorNone];
      [hudPanel setMovableByWindowBackground:YES];

      SPAnnotateHudView *hud = [[SPAnnotateHudView alloc]
          initWithFrame:NSMakeRect(0, 0, hudW, hudH)];
      hud->_onTogglePen = [^{
        bSess->_canvas->_penMode = !bSess->_canvas->_penMode;
        [bSess syncInteractiveState];
      } copy];
      hud->_onToggleFreeze = [^{
        if (bSess->_canvas->_frozen != NULL) {
          [bSess->_canvas setFrozenImage:NULL];
          [bSess syncInteractiveState];
        } else {
          [bSess grabDisplayFrame:^(CGImageRef raw) {
            if (raw != NULL && bSess->_canvas != nil) {
              [bSess->_canvas setFrozenImage:raw];
              [bSess syncInteractiveState];
            }
          }];
        }
      } copy];
      hud->_onClear = [^{
        [bSess->_canvas clearStrokes];
        [bSess syncInteractiveState];
      } copy];
      hud->_onDone = [^{ [bSess finishAndExport]; } copy];
      hud->_onCancel = [^{ [bSess cancelSession]; } copy];
      [hudPanel setContentView:hud];
      [hud release];

      sess->_hudPanel = hudPanel;
      sess->_hud = hud;
      [hudPanel setFrame:hudFrame display:YES];
      [hudPanel orderFrontRegardless];

      /* 3. Global mouse monitors for live clicks + hold-to-draw cursor trail */
      sess->_globalMouseMon = [NSEvent
          addGlobalMonitorForEventsMatchingMask:NSEventMaskLeftMouseDown
                                        handler:^(NSEvent *ev) {
        (void)ev;
        if (seq != s_session_seq || bSess->_finishing) return;
        NSPoint m = [NSEvent mouseLocation];
        if (!NSPointInRect(m, bSess->_screenFrame)) return;
        if (bSess->_hudPanel != nil &&
            NSPointInRect(m, bSess->_hudPanel.frame)) {
          return;
        }
        CGPoint local = CGPointMake(m.x - bSess->_screenFrame.origin.x,
                                    m.y - bSess->_screenFrame.origin.y);
        [bSess->_canvas addRippleAt:local];
        bSess->_dirtySinceLastFrame = YES;
        /* Wait 120ms so the clicked UI reacts before grabbing the frame. */
        dispatch_after(
            dispatch_time(DISPATCH_TIME_NOW, (int64_t)(120 * NSEC_PER_MSEC)),
            dispatch_get_main_queue(), ^{
              if (seq != s_session_seq || bSess->_finishing) return;
              [bSess captureKeyframeWithLabel:"clicked"
                                     hasClick:YES
                                      clickPt:local
                               onlyIfSceneChg:NO
                                        force:NO
                                   completion:nil];
            });
      }];

      sess->_globalMoveMon = [NSEvent
          addGlobalMonitorForEventsMatchingMask:(NSEventMaskMouseMoved |
                                                 NSEventMaskLeftMouseDragged)
                                        handler:^(NSEvent *ev) {
        (void)ev;
        if (seq != s_session_seq || !bSess->_holdDrawing) return;
        NSPoint m = [NSEvent mouseLocation];
        CGPoint local = CGPointMake(m.x - bSess->_screenFrame.origin.x,
                                    m.y - bSess->_screenFrame.origin.y);
        [bSess->_canvas moveHoldDrawTo:local];
      }];

      /* Double-tap Shift toggles Pen on/off (works in both click-through and Pen modes). */
      sess->_globalFlagsMon = [NSEvent
          addGlobalMonitorForEventsMatchingMask:NSEventMaskFlagsChanged
                                        handler:^(NSEvent *ev) {
        if (seq != s_session_seq) return;
        [bSess handleFlagsChanged:ev];
      }];
      sess->_localFlagsMon = [NSEvent
          addLocalMonitorForEventsMatchingMask:NSEventMaskFlagsChanged
                                       handler:^NSEvent *(NSEvent *ev) {
        if (seq == s_session_seq) [bSess handleFlagsChanged:ev];
        return ev;
      }];
      sess->_globalKeyMon = [NSEvent
          addGlobalMonitorForEventsMatchingMask:NSEventMaskKeyDown
                                        handler:^(NSEvent *ev) {
        (void)ev;
        if (seq != s_session_seq) return;
        [bSess invalidateShiftTap];
      }];
      sess->_localKeyMon = [NSEvent
          addLocalMonitorForEventsMatchingMask:NSEventMaskKeyDown
                                       handler:^NSEvent *(NSEvent *ev) {
        if (seq == s_session_seq) [bSess invalidateShiftTap];
        return ev;
      }];

      /* 4. 40 Hz UI tick (ink fade + ripple fade + HUD timer) & 0.85s scene-change poll */
      sess->_tickTimer = [[NSTimer
          scheduledTimerWithTimeInterval:0.025
                                 repeats:YES
                                   block:^(NSTimer *t) {
        (void)t;
        if (seq != s_session_seq || bSess->_hud == nil) return;
        bSess->_hud->_elapsed = CFAbsoluteTimeGetCurrent() - bSess->_startTime;
        if (bSess->_canvas != nil) {
          BOOL fadingInk =
              (bSess->_canvas->_strokeCount > 0 && bSess->_canvas->_frozen == NULL);
          if (fadingInk || bSess->_canvas->_rippleCount > 0) {
            [bSess->_canvas setNeedsDisplay:YES];
          }
          bSess->_hud->_hasStrokes = bSess->_canvas->_strokeCount > 0;
        }
        [bSess->_hud setNeedsDisplay:YES];
      }] retain];

      sess->_sceneTimer = [[NSTimer
          scheduledTimerWithTimeInterval:0.85
                                 repeats:YES
                                   block:^(NSTimer *t) {
        (void)t;
        if (seq != s_session_seq || bSess->_finishing) return;
        [bSess captureKeyframeWithLabel:"scene change"
                               hasClick:NO
                                clickPt:CGPointZero
                         onlyIfSceneChg:YES
                                  force:NO
                             completion:nil];
      }] retain];

      s_session = sess;

      /* Capture initial [start] keyframe immediately. */
      [sess captureKeyframeWithLabel:"start"
                            hasClick:NO
                             clickPt:CGPointZero
                      onlyIfSceneChg:NO
                               force:YES
                          completion:nil];
    }
  });
  objc2_gil_restore(tok);
}

void mbt_sp_annotate_key(int32_t down) {
  int32_t tok = objc2_gil_release();
  dispatch_async(dispatch_get_main_queue(), ^{
    @autoreleasepool {
      if (s_session != nil) {
        [s_session handleShortcutKeyDown:(down != 0)];
      }
    }
  });
  objc2_gil_restore(tok);
}

void mbt_sp_annotate_end(void) {
  int32_t tok = objc2_gil_release();
  dispatch_async(dispatch_get_main_queue(), ^{
    @autoreleasepool {
      s_session_seq++;
      if (s_session != nil) {
        [s_session teardown];
        [s_session release];
        s_session = nil;
      }
    }
  });
  objc2_gil_restore(tok);
}
