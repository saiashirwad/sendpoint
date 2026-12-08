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


/* ---- Aurora glow + selection margin rail for the staged demo -------------
 * The real app draws the capsule glow (Panels) and the margin rail
 * (SelectionRail) with Core Animation in their own windows, which an
 * offscreen cacheDisplayInRect capture never sees. This view redraws both
 * with Core Graphics from a deterministic film clock: same aurora palette,
 * same "gradient masked by a pill whose soft shadow is the glow" look. */

@interface SPDemoAuroraView : NSView {
@public
  CGRect _glowPill;
  CGFloat _glowRadius, _glowAlpha, _glowBlur;
  NSInteger _railStart, _railLen;
  CGFloat _railAlpha, _railHalo;
  CGFloat _phase;
}
@end

static SPDemoAuroraView *s_demo_aurora = nil;

static CGGradientRef sp_demo_aurora_gradient(void) {
  static CGGradientRef g = NULL;
  if (g == NULL) {
    CGColorSpaceRef cs = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    const CGFloat comps[] = {
        1.0,   0.416, 0.239, 1.0, /* ember #FF6A3D */
        1.0,   0.710, 0.278, 1.0, /* amber #FFB547 */
        0.239, 0.863, 0.592, 1.0, /* mint  #3DDC97 */
        0.169, 0.765, 0.788, 1.0, /* teal  #2BC3C9 */
        1.0,   0.416, 0.239, 1.0, /* ember again: seamless loop */
    };
    const CGFloat locs[] = {0.0, 0.25, 0.5, 0.75, 1.0};
    g = CGGradientCreateWithColorComponents(cs, comps, locs, 5);
    CGColorSpaceRelease(cs);
  }
  return g;
}

/* Flowing gradient along a..b (the visible span), like aurora.mbt's
 * locations loop from [-1..1] to [0..2]: phase 0..1 over 3.5s. */
static void sp_demo_flow_fill(CGContextRef ctx, CGPoint a, CGPoint b,
                              CGFloat phase) {
  CGFloat dx = b.x - a.x, dy = b.y - a.y;
  CGPoint s = CGPointMake(a.x + dx * (-1.0 + phase), a.y + dy * (-1.0 + phase));
  CGPoint e = CGPointMake(a.x + dx * (1.0 + phase), a.y + dy * (1.0 + phase));
  CGContextDrawLinearGradient(
      ctx, sp_demo_aurora_gradient(), s, e,
      kCGGradientDrawsBeforeStartLocation | kCGGradientDrawsAfterEndLocation);
}

static NSTextView *sp_demo_find_text_view(NSView *v) {
  if ([v isKindOfClass:[NSTextView class]]) return (NSTextView *)v;
  for (NSView *sub in v.subviews) {
    NSTextView *tv = sp_demo_find_text_view(sub);
    if (tv != nil) return tv;
  }
  return nil;
}

@implementation SPDemoAuroraView

- (instancetype)initWithFrame:(NSRect)frame {
  self = [super initWithFrame:frame];
  if (self) {
    [self setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
    s_demo_aurora = self;
  }
  return self;
}

- (BOOL)isFlipped { return YES; }
- (BOOL)isOpaque { return NO; }
- (NSView *)hitTest:(NSPoint)p { (void)p; return nil; }

/* Union of the selected lines (top, bottom, left) in this view's space. */
- (BOOL)railSpan:(CGFloat *)top bottom:(CGFloat *)bottom left:(CGFloat *)left {
  if (_railLen <= 0 || self.window == nil) return NO;
  NSTextView *tv = sp_demo_find_text_view(self.window.contentView);
  if (tv == nil) return NO;
  NSLayoutManager *lm = tv.layoutManager;
  NSTextContainer *tc = tv.textContainer;
  if (lm == nil || tc == nil) return NO;
  NSUInteger total = tv.textStorage.length;
  if ((NSUInteger)_railStart >= total) return NO;
  NSUInteger len = MIN((NSUInteger)_railLen, total - (NSUInteger)_railStart);
  NSRange gr = [lm glyphRangeForCharacterRange:NSMakeRange((NSUInteger)_railStart, len)
                          actualCharacterRange:NULL];
  [lm ensureLayoutForGlyphRange:gr];
  __block CGFloat t = INFINITY, b = -INFINITY, l = INFINITY;
  NSPoint origin = tv.textContainerOrigin;
  NSTextView *tvb = tv;
  SPDemoAuroraView *me = self;
  [lm enumerateEnclosingRectsForGlyphRange:gr
                  withinSelectedGlyphRange:gr
                           inTextContainer:tc
                                usingBlock:^(NSRect r, BOOL *stop) {
                                  (void)stop;
                                  NSRect rr = NSOffsetRect(r, origin.x, origin.y);
                                  NSRect v = [tvb convertRect:rr toView:me];
                                  t = MIN(t, NSMinY(v));
                                  b = MAX(b, NSMaxY(v));
                                  l = MIN(l, NSMinX(v));
                                }];
  if (!isfinite(t) || !isfinite(l)) return NO;
  *top = t;
  *bottom = b;
  *left = l;
  return YES;
}

- (void)drawRect:(NSRect)dirtyRect {
  (void)dirtyRect;
  CGContextRef ctx = [[NSGraphicsContext currentContext] CGContext];
  if (ctx == NULL) return;

  /* 1. Capsule glow: flowing gradient masked by the pill and its soft
   *    shadow (CA shadowRadius r ~ CG blur 2r). */
  if (_glowAlpha > 0.003 && _glowPill.size.width > 1.0) {
    CGRect pill = _glowPill;
    CGFloat pad = 64.0;
    CGRect gb = CGRectInset(pill, -pad, -pad);
    CGFloat r = MIN(_glowRadius, pill.size.height * 0.5);
    CGPathRef path = CGPathCreateWithRoundedRect(pill, r, r, NULL);
    CGContextSaveGState(ctx);
    CGContextSetAlpha(ctx, _glowAlpha);
    CGContextBeginTransparencyLayerWithRect(ctx, gb, NULL);
    CGColorRef white = CGColorCreateGenericRGB(1.0, 1.0, 1.0, 1.0);
    CGContextSetShadowWithColor(ctx, CGSizeZero, _glowBlur * 2.0, white);
    CGColorRelease(white);
    CGContextAddPath(ctx, path);
    CGContextSetRGBFillColor(ctx, 1.0, 1.0, 1.0, 1.0);
    CGContextFillPath(ctx);
    CGContextSetShadowWithColor(ctx, CGSizeZero, 0.0, NULL);
    CGContextSetBlendMode(ctx, kCGBlendModeSourceIn);
    sp_demo_flow_fill(ctx, CGPointMake(CGRectGetMinX(gb), CGRectGetMidY(gb)),
                      CGPointMake(CGRectGetMaxX(gb), CGRectGetMidY(gb)), _phase);
    CGContextEndTransparencyLayer(ctx);
    CGContextRestoreGState(ctx);
    CGPathRelease(path);
  }

  /* 2. Margin rail: 2.5px aurora bar 9px left of the selected lines, over a
   *    7px soft halo; vertical flow with ember at the bottom. */
  CGFloat top, bottom, left;
  if (_railAlpha > 0.003 && [self railSpan:&top bottom:&bottom left:&left]) {
    CGFloat span = MAX(bottom - top, 4.0);
    CGFloat cx = left - 9.0;
    CGFloat pad = 14.0;
    CGPoint up0 = CGPointMake(cx, top + span + pad); /* bottom of the strip */
    CGPoint up1 = CGPointMake(cx, top - pad);        /* top of the strip */
    CGContextSaveGState(ctx);
    CGContextSetAlpha(ctx, _railAlpha);
    CGContextBeginTransparencyLayer(ctx, NULL);
    /* halo */
    CGContextSaveGState(ctx);
    CGContextSetAlpha(ctx, _railHalo);
    CGRect halo = CGRectMake(cx - 3.5, top - 2.0, 7.0, span + 4.0);
    CGPathRef hp = CGPathCreateWithRoundedRect(halo, 3.5, 3.5, NULL);
    CGContextAddPath(ctx, hp);
    CGContextClip(ctx);
    sp_demo_flow_fill(ctx, up0, up1, _phase);
    CGPathRelease(hp);
    CGContextRestoreGState(ctx);
    /* bar */
    CGContextSaveGState(ctx);
    CGRect bar = CGRectMake(cx - 1.25, top, 2.5, span);
    CGPathRef bp = CGPathCreateWithRoundedRect(bar, 1.25, 1.25, NULL);
    CGContextAddPath(ctx, bp);
    CGContextClip(ctx);
    sp_demo_flow_fill(ctx, up0, up1, _phase);
    CGPathRelease(bp);
    CGContextRestoreGState(ctx);
    CGContextEndTransparencyLayer(ctx);
    CGContextRestoreGState(ctx);
  }
}

@end

static NSView *sp_demo_find_tooltip(NSView *v, NSString *tip) {
  if ([v.toolTip isEqualToString:tip]) return v;
  for (NSView *sub in v.subviews) {
    NSView *hit = sp_demo_find_tooltip(sub, tip);
    if (hit != nil) return hit;
  }
  return nil;
}

/* Put the aurora view inside the stage's "demo-aurora" custom view (tagged
 * by tooltip), which sits above the chat backdrop and below the card. */
void mbt_sp_demo_aurora_attach(void) {
  NSWindow *win = [[NSApp windows] lastObject];
  if (win == nil || win.contentView == nil) return;
  NSView *host = sp_demo_find_tooltip(win.contentView, @"sp-demo-aurora");
  if (host == nil) return;
  [host setToolTip:nil];
  if (s_demo_aurora != nil) {
    [s_demo_aurora removeFromSuperview];
    [s_demo_aurora release];
    s_demo_aurora = nil;
  }
  SPDemoAuroraView *v = [[SPDemoAuroraView alloc] initWithFrame:host.bounds];
  [host addSubview:v];
}

void mbt_sp_demo_aurora_update(double gx, double gy, double gw, double gh,
                               double radius, double glow_alpha,
                               double glow_blur, int32_t rail_start,
                               int32_t rail_len, double rail_alpha,
                               double rail_halo, double phase) {
  SPDemoAuroraView *v = s_demo_aurora;
  if (v == nil) return;
  v->_glowPill = CGRectMake(gx, gy, gw, gh);
  v->_glowRadius = (CGFloat)radius;
  v->_glowAlpha = (CGFloat)glow_alpha;
  v->_glowBlur = (CGFloat)glow_blur;
  v->_railStart = rail_start;
  v->_railLen = rail_len;
  v->_railAlpha = (CGFloat)rail_alpha;
  v->_railHalo = (CGFloat)rail_halo;
  v->_phase = (CGFloat)phase;
  if (v.superview != nil) [v setFrame:v.superview.bounds];
  [v setNeedsDisplay:YES];
}

static SPDemoInkView *s_demo_ink = nil;

void mbt_sp_demo_ink_attach(void) {
  NSWindow *win = [[NSApp windows] lastObject];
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

void mbt_sp_demo_aurora_detach(void) {
  if (s_demo_aurora != nil) {
    [s_demo_aurora removeFromSuperview];
    [s_demo_aurora release];
    s_demo_aurora = nil;
  }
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
