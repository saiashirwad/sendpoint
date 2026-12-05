/* Offscreen demo-only Retina ink overlay for docs/demo.webp (non-ARC). */

#include <moonbit.h>
#import <AppKit/AppKit.h>
#import <CoreGraphics/CoreGraphics.h>
#include <math.h>
#include <stdlib.h>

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

void mbt_sp_demo_ink_detach(void) {
  if (s_demo_ink != nil) {
    [s_demo_ink removeFromSuperview];
    [s_demo_ink release];
    s_demo_ink = nil;
  }
}
