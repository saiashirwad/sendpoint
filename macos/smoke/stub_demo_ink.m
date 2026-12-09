/* Offscreen demo-only Retina ink overlay for docs/demo.webp (non-ARC). */

#include <moonbit.h>
#import <AppKit/AppKit.h>
#import <CoreGraphics/CoreGraphics.h>
#import <ImageIO/ImageIO.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

@interface SPDemoInkView : NSView {
@public
  BOOL _active;
  CGFloat _rippleX, _rippleY, _rippleT;
  CGFloat _circleProg, _circleAlpha;
  CGFloat _underlineProg, _underlineAlpha;
  CGFloat _arrowProg, _arrowAlpha;
}
@end

@implementation SPDemoInkView

- (BOOL)isFlipped { return YES; }
- (BOOL)isOpaque { return NO; }

static void sp_demo_setup_ink(CGContextRef ctx, CGFloat alpha) {
  CGContextSetLineCap(ctx, kCGLineCapRound);
  CGContextSetLineJoin(ctx, kCGLineJoinRound);
  CGContextSetLineWidth(ctx, 3.2);
  CGColorRef shadow = CGColorCreateGenericRGB(0.0, 0.0, 0.0, 0.45 * alpha);
  CGContextSetShadowWithColor(ctx, CGSizeMake(0.0, 1.0), 2.5, shadow);
  CGColorRelease(shadow);
  CGContextSetRGBStrokeColor(ctx, 1.0, 0.27, 0.23, 0.96 * alpha);
  CGContextSetRGBFillColor(ctx, 1.0, 0.27, 0.23, 0.96 * alpha);
}

static CGPoint sp_demo_circle_pt(CGFloat t) {
  /* Hand-drawn slightly imperfect oval around "up to 3 times" at (288, 162). */
  CGFloat angle = -M_PI * 0.85 + t * (2.0 * M_PI * 1.06);
  CGFloat rx = 58.0 + 3.0 * sin(angle * 2.0);
  CGFloat ry = 14.5 + 1.5 * cos(angle * 3.0);
  return CGPointMake(288.0 + rx * cos(angle), 162.0 + ry * sin(angle));
}

static CGPoint sp_demo_underline_pt(CGFloat t) {
  /* Organic freehand underline under "in-memory map" at y ≈ 194. */
  CGFloat x = 216.0 + 130.0 * t;
  CGFloat y = 195.0 - 2.5 * sin(t * M_PI) + 0.8 * sin(t * 3.0 * M_PI);
  return CGPointMake(x, y);
}

- (void)drawRect:(NSRect)dirtyRect {
  (void)dirtyRect;
  if (!_active) return;
  CGContextRef ctx = [[NSGraphicsContext currentContext] CGContext];
  if (ctx == NULL) return;

  /* 1. Click ripple */
  if (_rippleT > 0.0 && _rippleT < 1.0) {
    CGContextSaveGState(ctx);
    CGFloat alpha = (1.0 - _rippleT) * 0.85;
    CGFloat r = 7.0 + _rippleT * 16.0;
    CGContextSetRGBStrokeColor(ctx, 1.0, 0.27, 0.23, alpha);
    CGContextSetLineWidth(ctx, 2.5);
    CGContextStrokeEllipseInRect(
        ctx, CGRectMake(_rippleX - r, _rippleY - r, r * 2.0, r * 2.0));
    CGContextSetRGBFillColor(ctx, 1.0, 0.27, 0.23, alpha * 0.35);
    CGContextFillEllipseInRect(
        ctx, CGRectMake(_rippleX - 4.0, _rippleY - 4.0, 8.0, 8.0));
    CGContextRestoreGState(ctx);
  }

  /* 2. Freehand circle around "up to 3 times" */
  if (_circleProg > 0.01 && _circleAlpha > 0.01) {
    CGContextSaveGState(ctx);
    sp_demo_setup_ink(ctx, _circleAlpha);
    int steps = (int)ceil(_circleProg * 48.0);
    if (steps < 2) steps = 2;
    CGPoint p0 = sp_demo_circle_pt(0.0);
    CGContextBeginPath(ctx);
    CGContextMoveToPoint(ctx, p0.x, p0.y);
    for (int i = 1; i <= steps; i++) {
      CGFloat t = (_circleProg * (CGFloat)i) / (CGFloat)steps;
      CGPoint p = sp_demo_circle_pt(t);
      CGContextAddLineToPoint(ctx, p.x, p.y);
    }
    CGContextStrokePath(ctx);
    CGContextRestoreGState(ctx);
  }

  /* 3. Freehand underline under "in-memory map" */
  if (_underlineProg > 0.01 && _underlineAlpha > 0.01) {
    CGContextSaveGState(ctx);
    sp_demo_setup_ink(ctx, _underlineAlpha);
    int steps = (int)ceil(_underlineProg * 28.0);
    if (steps < 2) steps = 2;
    CGPoint p0 = sp_demo_underline_pt(0.0);
    CGContextBeginPath(ctx);
    CGContextMoveToPoint(ctx, p0.x, p0.y);
    for (int i = 1; i <= steps; i++) {
      CGFloat t = (_underlineProg * (CGFloat)i) / (CGFloat)steps;
      CGPoint p = sp_demo_underline_pt(t);
      CGContextAddLineToPoint(ctx, p.x, p.y);
    }
    CGContextStrokePath(ctx);
    CGContextRestoreGState(ctx);
  }

  /* 4. Crisp coral arrow pointing up-left to "in-memory map" */
  if (_arrowProg > 0.02 && _arrowAlpha > 0.01) {
    CGContextSaveGState(ctx);
    sp_demo_setup_ink(ctx, _arrowAlpha);
    CGPoint a = CGPointMake(418.0, 228.0);
    CGPoint target = CGPointMake(352.0, 194.0);
    CGPoint b = CGPointMake(a.x + (target.x - a.x) * _arrowProg,
                            a.y + (target.y - a.y) * _arrowProg);
    CGFloat dx = b.x - a.x;
    CGFloat dy = b.y - a.y;
    CGFloat len = hypot(dx, dy);
    if (len > 4.0) {
      CGFloat ux = dx / len;
      CGFloat uy = dy / len;
      CGFloat headLen = fmin(16.0, fmax(9.0, len * 0.28));
      CGFloat headW = headLen * 0.52;
      CGPoint shaftEnd = CGPointMake(b.x - ux * (headLen * 0.65),
                                     b.y - uy * (headLen * 0.65));
      CGContextBeginPath(ctx);
      CGContextMoveToPoint(ctx, a.x, a.y);
      CGContextAddLineToPoint(ctx, shaftEnd.x, shaftEnd.y);
      CGContextStrokePath(ctx);

      CGPoint left = CGPointMake(b.x - ux * headLen - uy * headW,
                                 b.y - uy * headLen + ux * headW);
      CGPoint right = CGPointMake(b.x - ux * headLen + uy * headW,
                                  b.y - uy * headLen - ux * headW);
      CGContextBeginPath(ctx);
      CGContextMoveToPoint(ctx, b.x, b.y);
      CGContextAddLineToPoint(ctx, left.x, left.y);
      CGContextAddLineToPoint(ctx, right.x, right.y);
      CGContextClosePath(ctx);
      CGContextFillPath(ctx);
    }
    CGContextRestoreGState(ctx);
  }
}

@end


/* ---- Selection geometry helper for the staged offscreen films ------------
 * Queries the staged NSTextView's NSLayoutManager for the exact glyph bounds
 * and last-line rect of character range [start, start + len), converted into
 * the stage window's contentView (AppKit bottom-left coordinates). */

static NSTextView *sp_demo_find_stage_text_view(NSView *v) {
  if ([v isKindOfClass:[NSTextView class]] &&
      [v.toolTip isEqualToString:@"sp-stage-text"]) {
    return (NSTextView *)v;
  }
  for (NSView *sub in v.subviews) {
    NSTextView *tv = sp_demo_find_stage_text_view(sub);
    if (tv != nil) return tv;
  }
  return nil;
}

static NSWindow *sp_demo_find_stage_window(NSTextView **out_tv) {
  NSArray<NSWindow *> *wins = [NSApp windows];
  for (NSInteger i = (NSInteger)wins.count - 1; i >= 0; i--) {
    NSWindow *w = wins[(NSUInteger)i];
    if (w.contentView == nil) continue;
    NSTextView *tv = sp_demo_find_stage_text_view(w.contentView);
    if (tv != nil) {
      if (out_tv != NULL) *out_tv = tv;
      return w;
    }
  }
  return nil;
}

int32_t mbt_sp_demo_selection_rects(int32_t start, int32_t len, double *out8) {
  if (len <= 0 || start < 0 || out8 == NULL) return 0;
  NSTextView *tv = nil;
  NSWindow *win = sp_demo_find_stage_window(&tv);
  if (win == nil || win.contentView == nil || tv == nil) return 0;
  NSView *cv = win.contentView;
  NSLayoutManager *lm = tv.layoutManager;
  NSTextContainer *tc = tv.textContainer;
  if (lm == nil || tc == nil) return 0;
  NSUInteger total = tv.textStorage.length;
  if ((NSUInteger)start >= total) return 0;
  NSUInteger clen = MIN((NSUInteger)len, total - (NSUInteger)start);
  NSRange gr = [lm glyphRangeForCharacterRange:NSMakeRange((NSUInteger)start, clen)
                          actualCharacterRange:NULL];
  [lm ensureLayoutForGlyphRange:gr];
  __block CGFloat minX = INFINITY, maxX = -INFINITY;
  __block CGFloat minY = INFINITY, maxY = -INFINITY;
  __block CGFloat lastMinX = INFINITY, lastMaxX = -INFINITY;
  __block CGFloat lastMinY = INFINITY, lastMaxY = -INFINITY;
  NSPoint origin = tv.textContainerOrigin;
  [lm enumerateEnclosingRectsForGlyphRange:gr
                  withinSelectedGlyphRange:gr
                           inTextContainer:tc
                                usingBlock:^(NSRect r, BOOL *stop) {
                                  (void)stop;
                                  NSRect rr = NSOffsetRect(r, origin.x, origin.y);
                                  NSRect v = [tv convertRect:rr toView:cv];
                                  if (v.size.width <= 0.0 || v.size.height <= 0.0) return;
                                  minX = MIN(minX, NSMinX(v));
                                  maxX = MAX(maxX, NSMaxX(v));
                                  minY = MIN(minY, NSMinY(v));
                                  maxY = MAX(maxY, NSMaxY(v));
                                  if (NSMinY(v) < lastMinY - 2.0) {
                                    lastMinX = NSMinX(v);
                                    lastMaxX = NSMaxX(v);
                                    lastMinY = NSMinY(v);
                                    lastMaxY = NSMaxY(v);
                                  } else if (fabs(NSMinY(v) - lastMinY) <= 2.0) {
                                    lastMinX = MIN(lastMinX, NSMinX(v));
                                    lastMaxX = MAX(lastMaxX, NSMaxX(v));
                                    lastMinY = MIN(lastMinY, NSMinY(v));
                                    lastMaxY = MAX(lastMaxY, NSMaxY(v));
                                  }
                                }];
  if (!isfinite(minX) || !isfinite(lastMinX)) return 0;
  out8[0] = (double)minX;
  out8[1] = (double)minY;
  out8[2] = (double)(maxX - minX);
  out8[3] = (double)(maxY - minY);
  out8[4] = (double)lastMinX;
  out8[5] = (double)lastMinY;
  out8[6] = (double)(lastMaxX - lastMinX);
  out8[7] = (double)(lastMaxY - lastMinY);
  return 1;
}

static SPDemoInkView *s_demo_ink = nil;

void mbt_sp_demo_ink_attach(void) {
  NSWindow *win = sp_demo_find_stage_window(NULL);
  if (win == nil) win = [[NSApp windows] lastObject];
  if (win == nil || win.contentView == nil) return;
  if (s_demo_ink != nil) {
    [s_demo_ink removeFromSuperview];
    [s_demo_ink release];
    s_demo_ink = nil;
  }
  NSView *cv = win.contentView;
  s_demo_ink = [[SPDemoInkView alloc] initWithFrame:cv.bounds];
  [s_demo_ink setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
  [cv addSubview:s_demo_ink];
}

void mbt_sp_demo_ink_update(int32_t active, double ripple_x, double ripple_y,
                            double ripple_t, double circle_prog,
                            double circle_alpha, double underline_prog,
                            double underline_alpha, double arrow_prog,
                            double arrow_alpha) {
  if (s_demo_ink == nil) return;
  s_demo_ink->_active = (active != 0);
  s_demo_ink->_rippleX = (CGFloat)ripple_x;
  s_demo_ink->_rippleY = (CGFloat)ripple_y;
  s_demo_ink->_rippleT = (CGFloat)ripple_t;
  s_demo_ink->_circleProg = (CGFloat)circle_prog;
  s_demo_ink->_circleAlpha = (CGFloat)circle_alpha;
  s_demo_ink->_underlineProg = (CGFloat)underline_prog;
  s_demo_ink->_underlineAlpha = (CGFloat)underline_alpha;
  s_demo_ink->_arrowProg = (CGFloat)arrow_prog;
  s_demo_ink->_arrowAlpha = (CGFloat)arrow_alpha;
  if (s_demo_ink.superview != nil) {
    [s_demo_ink setFrame:s_demo_ink.superview.bounds];
  }
  [s_demo_ink setNeedsDisplay:YES];
  [s_demo_ink displayIfNeeded];
}

void mbt_sp_demo_ink_detach(void) {
  if (s_demo_ink != nil) {
    [s_demo_ink removeFromSuperview];
    [s_demo_ink release];
    s_demo_ink = nil;
  }
}

static bool sp_sheet_write_png(CGImageRef img, const char *path) {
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

static void sp_render_annotate_hud_shot(const char *out_path) {
  /* Render the unified Graphite Annotate HUD pill at 2x Retina (860x76 px). */
  size_t w = 860, h = 76;
  CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
  CGContextRef ctx = CGBitmapContextCreate(
      NULL, w, h, 8, w * 4, cs,
      kCGBitmapByteOrder32Little | kCGImageAlphaPremultipliedFirst);
  CGColorSpaceRelease(cs);
  if (ctx == NULL) return;
  CGContextScaleCTM(ctx, 2.0, 2.0);
  NSGraphicsContext *nsCtx =
      [NSGraphicsContext graphicsContextWithCGContext:ctx flipped:NO];
  [NSGraphicsContext saveGraphicsState];
  [NSGraphicsContext setCurrentContext:nsCtx];

  CGRect b = CGRectMake(0, 0, 430.0, 38.0);
  NSBezierPath *bg =
      [NSBezierPath bezierPathWithRoundedRect:CGRectInset(b, 0.5, 0.5)
                                      xRadius:12.0
                                      yRadius:12.0];
  [[NSColor colorWithSRGBRed:28.0 / 255.0 green:28.0 / 255.0 blue:30.0 / 255.0 alpha:0.96] setFill];
  [bg fill];
  [[NSColor colorWithSRGBRed:1.0 green:1.0 blue:1.0 alpha:0.10] setStroke];
  [bg setLineWidth:1.0];
  [bg stroke];

  CGRect dot = CGRectMake(14.0, (b.size.height - 7.0) * 0.5, 7.0, 7.0);
  [[NSColor colorWithSRGBRed:1.0 green:90.0 / 255.0 blue:78.0 / 255.0 alpha:1.0] setFill];
  [[NSBezierPath bezierPathWithOvalInRect:dot] fill];

  NSDictionary *statusAttrs = @{
    NSFontAttributeName : [NSFont monospacedDigitSystemFontOfSize:12.0 weight:NSFontWeightMedium],
    NSForegroundColorAttributeName :
        [NSColor colorWithSRGBRed:242.0 / 255.0 green:242.0 / 255.0 blue:240.0 / 255.0 alpha:0.95],
  };
  NSString *status = @"0:04 · 3";
  NSSize ssz = [status sizeWithAttributes:statusAttrs];
  [status drawAtPoint:NSMakePoint(27.0, (b.size.height - ssz.height) * 0.5)
       withAttributes:statusAttrs];

  CGFloat bh = 22.0, by = (b.size.height - bh) * 0.5, x = b.size.width - 12.0;
  x -= 18.0;
  NSDictionary *xAttrs = @{
    NSFontAttributeName : [NSFont systemFontOfSize:14.0 weight:NSFontWeightRegular],
    NSForegroundColorAttributeName :
        [NSColor colorWithSRGBRed:142.0 / 255.0 green:142.0 / 255.0 blue:147.0 / 255.0 alpha:1.0],
  };
  NSSize xsz = [@"×" sizeWithAttributes:xAttrs];
  [@"×" drawAtPoint:NSMakePoint(x + (18.0 - xsz.width) * 0.5, by + (bh - xsz.height) * 0.5)
      withAttributes:xAttrs];

  x -= 8.0 + 74.0;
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
  [@"Done" drawAtPoint:NSMakePoint(cap.origin.x + cap.size.width + 6.0, by + (bh - dsz.height) * 0.5)
        withAttributes:doneAttrs];

  /* Freeze (inactive) & Pen (active with coral dot) */
  x -= 10.0 + 58.0;
  NSBezierPath *fp = [NSBezierPath bezierPathWithRoundedRect:CGRectMake(x, by, 58.0, bh) xRadius:6.0 yRadius:6.0];
  [[NSColor colorWithSRGBRed:44.0 / 255.0 green:44.0 / 255.0 blue:46.0 / 255.0 alpha:1.0] setFill];
  [fp fill];
  [[NSColor colorWithSRGBRed:1.0 green:1.0 blue:1.0 alpha:0.08] setStroke];
  [fp stroke];
  NSDictionary *btnAttrs = @{
    NSFontAttributeName : [NSFont systemFontOfSize:12.0 weight:NSFontWeightMedium],
    NSForegroundColorAttributeName :
        [NSColor colorWithSRGBRed:209.0 / 255.0 green:209.0 / 255.0 blue:214.0 / 255.0 alpha:0.92],
  };
  NSSize fsz = [@"Freeze" sizeWithAttributes:btnAttrs];
  [@"Freeze" drawAtPoint:NSMakePoint(x + (58.0 - fsz.width) * 0.5, by + (bh - fsz.height) * 0.5)
          withAttributes:btnAttrs];

  x -= 6.0 + 48.0;
  NSBezierPath *pp = [NSBezierPath bezierPathWithRoundedRect:CGRectMake(x, by, 48.0, bh) xRadius:6.0 yRadius:6.0];
  [[NSColor colorWithSRGBRed:58.0 / 255.0 green:58.0 / 255.0 blue:60.0 / 255.0 alpha:1.0] setFill];
  [pp fill];
  [[NSColor colorWithSRGBRed:1.0 green:1.0 blue:1.0 alpha:0.14] setStroke];
  [pp stroke];
  NSSize psz = [@"Pen" sizeWithAttributes:doneAttrs];
  CGFloat pw = 6.0 + 5.0 + psz.width;
  CGFloat px = x + (48.0 - pw) * 0.5;
  [[NSColor colorWithSRGBRed:1.0 green:90.0 / 255.0 blue:78.0 / 255.0 alpha:1.0] setFill];
  [[NSBezierPath bezierPathWithOvalInRect:CGRectMake(px, by + (bh - 6.0) * 0.5, 6.0, 6.0)] fill];
  [@"Pen" drawAtPoint:NSMakePoint(px + 11.0, by + (bh - psz.height) * 0.5)
       withAttributes:doneAttrs];

  [NSGraphicsContext restoreGraphicsState];
  CGImageRef img = CGBitmapContextCreateImage(ctx);
  CGContextRelease(ctx);
  if (img != NULL) {
    sp_sheet_write_png(img, out_path);
    CGImageRelease(img);
  }
}

void mbt_sp_compose_all_screens(const char *dir_utf8) {
  if (dir_utf8 == NULL || dir_utf8[0] == '\0') return;
  @autoreleasepool {
    char hudPath[1024];
    snprintf(hudPath, sizeof(hudPath), "%s/card-annotate-hud.png", dir_utf8);
    sp_render_annotate_hud_shot(hudPath);

    static const char *const kNames[] = {
      "card-empty.png",
      "card-drafting.png",
      "card-note-two-lines.png",
      "card-note-pointer.png",
      "card-recording.png",
      "card-transcribing.png",
      "card-voice-preview.png",
      "card-voice-setup.png",
      "card-line-recording.png",
      "card-line-transcribing.png",
      "card-line-nothing-heard.png",
      "card-line-voice-setup.png",
      "card-voice-setup-note.png",
      "card-voice-preview-note.png",
      "card-annotate-hud.png",
      "card-tally.png",
      "card-tally-undo.png",
      "card-tally-slips.png",
      "card-tally-slips-editing.png",
      "card-notice.png",
      "card-settings.png",
      "card-settings-recording.png",
    };
    const size_t nNames = sizeof(kNames) / sizeof(kNames[0]);
    CGImageRef imgs[24];
    const char *labels[24];
    size_t count = 0;

    for (size_t i = 0; i < nNames && count < 24; i++) {
      char path[1024];
      snprintf(path, sizeof(path), "%s/%s", dir_utf8, kNames[i]);
      CFURLRef url = CFURLCreateFromFileSystemRepresentation(
          kCFAllocatorDefault, (const UInt8 *)path, (CFIndex)strlen(path), false);
      if (url == NULL) continue;
      CGImageSourceRef src = CGImageSourceCreateWithURL(url, NULL);
      CFRelease(url);
      if (src == NULL) continue;
      CGImageRef img = CGImageSourceCreateImageAtIndex(src, 0, NULL);
      CFRelease(src);
      if (img != NULL) {
        imgs[count] = img;
        labels[count] = kNames[i];
        count++;
      }
    }
    if (count == 0) return;

    const size_t cols = 2;
    const CGFloat pad = 48.0;
    const CGFloat labelH = 34.0;
    const CGFloat colW = 1140.0;
    CGFloat colY[2] = {pad, pad};
    CGRect rects[24];
    CGPoint lpts[24];

    for (size_t i = 0; i < count; i++) {
      size_t c = i % cols;
      CGFloat w = (CGFloat)CGImageGetWidth(imgs[i]);
      CGFloat h = (CGFloat)CGImageGetHeight(imgs[i]);
      CGFloat x = pad + (CGFloat)c * (colW + pad);
      CGFloat y = colY[c];
      rects[i] = CGRectMake(x, y + labelH, w, h);
      lpts[i] = CGPointMake(x, y);
      colY[c] = y + labelH + h + pad;
    }

    size_t totalW = (size_t)(cols * colW + (cols + 1) * pad);
    size_t totalH = (size_t)(colY[0] > colY[1] ? colY[0] : colY[1]);
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(
        NULL, totalW, totalH, 8, totalW * 4, cs,
        kCGBitmapByteOrder32Little | kCGImageAlphaPremultipliedFirst);
    CGColorSpaceRelease(cs);
    if (ctx != NULL) {
      CGContextSetRGBFillColor(ctx, 0.06, 0.06, 0.07, 1.0);
      CGContextFillRect(ctx, CGRectMake(0, 0, totalW, totalH));
      NSGraphicsContext *nsCtx =
          [NSGraphicsContext graphicsContextWithCGContext:ctx flipped:NO];
      [NSGraphicsContext saveGraphicsState];
      [NSGraphicsContext setCurrentContext:nsCtx];
      NSDictionary *attrs = @{
        NSFontAttributeName : [NSFont monospacedSystemFontOfSize:22.0 weight:NSFontWeightSemibold],
        NSForegroundColorAttributeName : [NSColor colorWithWhite:0.72 alpha:1.0],
      };
      for (size_t i = 0; i < count; i++) {
        CGRect r = rects[i];
        CGRect cgRect = CGRectMake(r.origin.x, (CGFloat)totalH - r.origin.y - r.size.height,
                                   r.size.width, r.size.height);
        CGContextDrawImage(ctx, cgRect, imgs[i]);
        NSString *raw = [NSString stringWithUTF8String:labels[i]];
        NSString *lbl = [[raw stringByReplacingOccurrencesOfString:@"card-" withString:@""]
            stringByReplacingOccurrencesOfString:@".png" withString:@""];
        [lbl drawAtPoint:NSMakePoint(lpts[i].x + 4.0, (CGFloat)totalH - lpts[i].y - 28.0)
            withAttributes:attrs];
      }
      [NSGraphicsContext restoreGraphicsState];
      CGImageRef sheet = CGBitmapContextCreateImage(ctx);
      CGContextRelease(ctx);
      if (sheet != NULL) {
        char outPath[1024];
        snprintf(outPath, sizeof(outPath), "%s/all-screens.png", dir_utf8);
        sp_sheet_write_png(sheet, outPath);
        CGImageRelease(sheet);
      }
    }
    for (size_t i = 0; i < count; i++) CGImageRelease(imgs[i]);
  }
}
