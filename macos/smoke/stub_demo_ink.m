/* Offscreen helpers for the state shots and the shot sheets (non-ARC). */

#include <moonbit.h>
#import <AppKit/AppKit.h>
#import <CoreGraphics/CoreGraphics.h>
#import <ImageIO/ImageIO.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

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

static CGContextRef sp_bitmap_ctx(void *data, size_t w, size_t h) {
  CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
  CGContextRef ctx = CGBitmapContextCreate(
      data, w, h, 8, w * 4, cs,
      kCGBitmapByteOrder32Little | kCGImageAlphaPremultipliedFirst);
  CGColorSpaceRelease(cs);
  return ctx;
}

static NSDictionary *sp_mono_attrs(CGFloat size, NSFontWeight weight,
                                   NSColor *color) {
  return @{
    NSFontAttributeName : [NSFont monospacedSystemFontOfSize:size weight:weight],
    NSForegroundColorAttributeName : color,
  };
}

static CGImageRef sp_load_cgimage(const char *path) {
  if (path == NULL || path[0] == '\0') return NULL;
  CFURLRef url = CFURLCreateFromFileSystemRepresentation(
      kCFAllocatorDefault, (const UInt8 *)path, (CFIndex)strlen(path), false);
  if (url == NULL) return NULL;
  CGImageSourceRef src = CGImageSourceCreateWithURL(url, NULL);
  CFRelease(url);
  if (src == NULL) return NULL;
  CGImageRef img = CGImageSourceCreateImageAtIndex(src, 0, NULL);
  CFRelease(src);
  return img;
}

static bool sp_compose_sheet(const char *dir_utf8, const char *const *names,
                             size_t n_names, const char *strip_prefix,
                             const char *out_name, size_t cols,
                             CGFloat min_col_w) {
  if (dir_utf8 == NULL || dir_utf8[0] == '\0' || n_names == 0 || cols == 0) {
    return false;
  }
  bool written = false;
  @autoreleasepool {
    CGImageRef *imgs = (CGImageRef *)calloc(n_names, sizeof(CGImageRef));
    const char **labels = (const char **)calloc(n_names, sizeof(const char *));
    CGRect *rects = (CGRect *)calloc(n_names, sizeof(CGRect));
    CGPoint *lpts = (CGPoint *)calloc(n_names, sizeof(CGPoint));
    CGFloat *colY = (CGFloat *)calloc(cols, sizeof(CGFloat));
    if (!imgs || !labels || !rects || !lpts || !colY) {
      free(imgs);
      free(labels);
      free(rects);
      free(lpts);
      free(colY);
      return false;
    }

    size_t count = 0;
    CGFloat colW = min_col_w;
    for (size_t i = 0; i < n_names; i++) {
      char path[1024];
      snprintf(path, sizeof(path), "%s/%s", dir_utf8, names[i]);
      CGImageRef img = sp_load_cgimage(path);
      if (img != NULL) {
        if (CGImageGetWidth(img) > 2000 || CGImageGetHeight(img) > 2000) {
          fprintf(stderr, "Oversized capture: %s\n", path);
          CGImageRelease(img);
          continue;
        }
        CGFloat w = MIN(620, CGImageGetWidth(img) * 0.5);
        if (w > colW) colW = w;
        imgs[count] = img;
        labels[count] = names[i];
        count++;
      }
    }

    if (count > 0) {
      const CGFloat pad = 20.0;
      const CGFloat labelH = 28.0;
      for (size_t c = 0; c < cols; c++) colY[c] = pad;
      for (size_t i = 0; i < count; i++) {
        size_t c = 0;
        for (size_t j = 1; j < cols; ++j)
          if (colY[j] < colY[c]) c = j;
        CGFloat w = (CGFloat)CGImageGetWidth(imgs[i]);
        CGFloat h = (CGFloat)CGImageGetHeight(imgs[i]);
        CGFloat scale = MIN(0.5, colW / w);
        w *= scale;
        h *= scale;
        CGFloat x = pad + (CGFloat)c * (colW + pad);
        CGFloat y = colY[c];
        rects[i] = CGRectMake(x, y + labelH, w, h);
        lpts[i] = CGPointMake(x, y);
        colY[c] = y + labelH + h + pad;
      }

      CGFloat maxY = 0.0;
      for (size_t c = 0; c < cols; c++) {
        if (colY[c] > maxY) maxY = colY[c];
      }
      size_t totalW = (size_t)(cols * colW + (cols + 1) * pad);
      size_t totalH = (size_t)maxY;
      CGContextRef ctx = sp_bitmap_ctx(NULL, totalW, totalH);
      if (ctx != NULL) {
        CGContextSetRGBFillColor(ctx, 0.24, 0.25, 0.27, 1.0);
        CGContextFillRect(ctx, CGRectMake(0, 0, totalW, totalH));
        NSGraphicsContext *nsCtx =
            [NSGraphicsContext graphicsContextWithCGContext:ctx flipped:NO];
        [NSGraphicsContext saveGraphicsState];
        [NSGraphicsContext setCurrentContext:nsCtx];
        NSDictionary *attrs = sp_mono_attrs(
            16.0, NSFontWeightSemibold, [NSColor colorWithWhite:0.88 alpha:1.0]);
        NSString *prefix =
            strip_prefix ? [NSString stringWithUTF8String:strip_prefix] : nil;
        for (size_t i = 0; i < count; i++) {
          CGRect r = rects[i];
          CGRect cgRect = CGRectMake(r.origin.x, (CGFloat)totalH - r.origin.y - r.size.height,
                                     r.size.width, r.size.height);
          CGContextDrawImage(ctx, cgRect, imgs[i]);
          NSString *lbl = [NSString stringWithUTF8String:labels[i]];
          if (prefix != nil && [lbl hasPrefix:prefix]) {
            lbl = [lbl substringFromIndex:prefix.length];
          }
          if ([lbl hasSuffix:@".png"]) {
            lbl = [lbl substringToIndex:lbl.length - 4];
          }
          [lbl drawAtPoint:NSMakePoint(lpts[i].x + 4.0, (CGFloat)totalH - lpts[i].y - 28.0)
              withAttributes:attrs];
        }
        [NSGraphicsContext restoreGraphicsState];
        CGImageRef sheet = CGBitmapContextCreateImage(ctx);
        CGContextRelease(ctx);
        if (sheet != NULL) {
          char outPath[1024];
          snprintf(outPath, sizeof(outPath), "%s/%s", dir_utf8, out_name);
          written = sp_sheet_write_png(sheet, outPath);
          CGImageRelease(sheet);
        }
      }
      for (size_t i = 0; i < count; i++) CGImageRelease(imgs[i]);
    }

    free(imgs);
    free(labels);
    free(rects);
    free(lpts);
    free(colY);
  }
  return written;
}

// Discover the captures produced by this run. The catalog checks completeness.
static bool sp_sheet_for_prefix(const char *dir, NSString *prefix, const char *out) {
  if (!dir || !*dir) return false;
  bool written = false;
  @autoreleasepool {
    NSArray *files = [[NSFileManager defaultManager]
        contentsOfDirectoryAtPath:[NSString stringWithUTF8String:dir] error:NULL];
    const char **names = calloc(files.count, sizeof(*names));
    if (!names) return false;
    size_t n = 0;
    for (NSString *file in [files sortedArrayUsingSelector:@selector(compare:)]) {
      if ([file hasPrefix:prefix] && [file hasSuffix:@".png"])
        names[n++] = file.UTF8String;
    }
    written = sp_compose_sheet(dir, names, n, prefix.UTF8String, out, 3, 0);
    free(names);
  }
  return written;
}

bool mbt_sp_compose_all_screens(const char *dir) {
  return sp_sheet_for_prefix(dir, @"card-", "all-screens.png");
}

bool mbt_sp_compose_all_states(const char *dir) {
  return sp_sheet_for_prefix(dir, @"state-", "all-states.png");
}

static uint8_t *sp_copy_rgba(CGImageRef img, size_t *out_w, size_t *out_h) {
  size_t w = CGImageGetWidth(img);
  size_t h = CGImageGetHeight(img);
  *out_w = w;
  *out_h = h;
  if (w == 0 || h == 0) return NULL;
  uint8_t *buf = (uint8_t *)calloc(w * h, 4);
  if (buf == NULL) return NULL;
  CGContextRef ctx = sp_bitmap_ctx(buf, w, h);
  if (ctx == NULL) {
    free(buf);
    return NULL;
  }
  CGContextDrawImage(ctx, CGRectMake(0, 0, (CGFloat)w, (CGFloat)h), img);
  CGContextRelease(ctx);
  return buf;
}

static size_t sp_diff_pixels(CGImageRef a, CGImageRef b, size_t *aw_out,
                             size_t *ah_out, size_t *bw_out, size_t *bh_out) {
  size_t aw = 0, ah = 0, bw = 0, bh = 0;
  uint8_t *pa = sp_copy_rgba(a, &aw, &ah);
  uint8_t *pb = sp_copy_rgba(b, &bw, &bh);
  *aw_out = aw;
  *ah_out = ah;
  *bw_out = bw;
  *bh_out = bh;
  if (pa == NULL || pb == NULL) {
    free(pa);
    free(pb);
    return 1;
  }
  size_t maxW = aw > bw ? aw : bw;
  size_t maxH = ah > bh ? ah : bh;
  size_t diff = 0;
  for (size_t y = 0; y < maxH; y++) {
    for (size_t x = 0; x < maxW; x++) {
      if (x >= aw || y >= ah || x >= bw || y >= bh) {
        diff++;
      } else {
        size_t ia = (y * aw + x) * 4;
        size_t ib = (y * bw + x) * 4;
        if (pa[ia] != pb[ib] || pa[ia + 1] != pb[ib + 1] ||
            pa[ia + 2] != pb[ib + 2] || pa[ia + 3] != pb[ib + 3]) {
          diff++;
        }
      }
    }
  }
  free(pa);
  free(pb);
  return diff;
}

static CGImageRef sp_render_compare_pair(NSString *name, CGImageRef baseImg,
                                         CGImageRef currImg, size_t bw,
                                         size_t bh, size_t cw, size_t ch,
                                         size_t diff_px) {
  const CGFloat pad = 28.0;
  const CGFloat gap = 28.0;
  const CGFloat titleH = 34.0;
  const CGFloat subH = 26.0;
  // A malformed historical baseline must never allocate another enormous sheet.
  CGFloat bs = MIN(1.0, 1360.0 / MAX(bw, bh));
  CGFloat cs = MIN(1.0, 1360.0 / MAX(cw, ch));
  CGFloat maxH = ceil(MAX(bh * bs, ch * cs));
  size_t totalW = (size_t)(pad + ceil(bw * bs) + gap + ceil(cw * cs) + pad);
  size_t totalH = (size_t)(pad + titleH + subH + maxH + pad);
  if (totalW < 420) totalW = 420;

  CGContextRef ctx = sp_bitmap_ctx(NULL, totalW, totalH);
  if (ctx == NULL) return NULL;

  CGContextSetRGBFillColor(ctx, 0.24, 0.25, 0.27, 1.0);
  CGContextFillRect(ctx, CGRectMake(0, 0, totalW, totalH));

  CGFloat imgTop = pad + titleH + subH;
  CGRect baseRect = CGRectMake(pad, (CGFloat)totalH - imgTop - ceil(bh * bs),
                               ceil(bw * bs), ceil(bh * bs));
  CGRect currRect = CGRectMake(pad + ceil(bw * bs) + gap,
                               (CGFloat)totalH - imgTop - ceil(ch * cs),
                               ceil(cw * cs), ceil(ch * cs));
  CGContextDrawImage(ctx, baseRect, baseImg);
  CGContextDrawImage(ctx, currRect, currImg);

  CGContextSetRGBStrokeColor(ctx, 1.0, 1.0, 1.0, 0.14);
  CGContextSetLineWidth(ctx, 1.0);
  CGContextStrokeRect(ctx, CGRectInset(baseRect, -0.5, -0.5));
  CGContextStrokeRect(ctx, CGRectInset(currRect, -0.5, -0.5));

  NSGraphicsContext *nsCtx =
      [NSGraphicsContext graphicsContextWithCGContext:ctx flipped:NO];
  [NSGraphicsContext saveGraphicsState];
  [NSGraphicsContext setCurrentContext:nsCtx];

  NSString *stem = [name hasSuffix:@".png"]
                       ? [name substringToIndex:name.length - 4]
                       : name;
  NSString *delta = (bw != cw || bh != ch)
                        ? [NSString stringWithFormat:@"%zux%zu -> %zux%zu (%zu px)",
                                                     bw, bh, cw, ch, diff_px]
                        : [NSString stringWithFormat:@"%zu px changed", diff_px];
  NSColor *dimInk = [NSColor colorWithSRGBRed:156.0 / 255.0
                                        green:156.0 / 255.0
                                         blue:152.0 / 255.0
                                        alpha:1.0];
  NSDictionary *titleAttrs = sp_mono_attrs(
      20.0, NSFontWeightSemibold,
      [NSColor colorWithSRGBRed:242.0 / 255.0
                          green:242.0 / 255.0
                           blue:240.0 / 255.0
                          alpha:1.0]);
  NSDictionary *metaAttrs = sp_mono_attrs(16.0, NSFontWeightRegular, dimInk);
  NSDictionary *baseLblAttrs = sp_mono_attrs(16.0, NSFontWeightMedium, dimInk);
  NSDictionary *currLblAttrs = sp_mono_attrs(
      16.0, NSFontWeightSemibold,
      [NSColor colorWithSRGBRed:1.0 green:106.0 / 255.0 blue:61.0 / 255.0 alpha:1.0]);

  CGFloat titleY = (CGFloat)totalH - pad - 24.0;
  [stem drawAtPoint:NSMakePoint(pad, titleY) withAttributes:titleAttrs];
  NSSize stemSz = [stem sizeWithAttributes:titleAttrs];
  [delta drawAtPoint:NSMakePoint(pad + stemSz.width + 14.0, titleY + 2.0)
      withAttributes:metaAttrs];

  CGFloat subY = (CGFloat)totalH - (pad + titleH) - 20.0;
  [@"baseline" drawAtPoint:NSMakePoint(pad, subY) withAttributes:baseLblAttrs];
  [@"current" drawAtPoint:NSMakePoint(pad + ceil(bw * bs) + gap, subY)
      withAttributes:currLblAttrs];

  [NSGraphicsContext restoreGraphicsState];
  CGImageRef out = CGBitmapContextCreateImage(ctx);
  CGContextRelease(ctx);
  return out;
}

static bool sp_is_comparable_shot(NSString *name) {
  if (![name hasSuffix:@".png"]) return false;
  if ([name isEqualToString:@"all-screens.png"]) return false;
  if ([name isEqualToString:@"all-states.png"]) return false;
  return true;
}

int32_t mbt_sp_compare_shots(const char *baseline_utf8,
                             const char *current_utf8,
                             const char *out_utf8) {
  if (!baseline_utf8 || !current_utf8 || !out_utf8) return 1;
  @autoreleasepool {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *baseDir = [NSString stringWithUTF8String:baseline_utf8];
    NSString *currDir = [NSString stringWithUTF8String:current_utf8];
    NSString *outDir = [NSString stringWithUTF8String:out_utf8];

    NSError *err = nil;
    NSArray<NSString *> *baseList =
        [fm contentsOfDirectoryAtPath:baseDir error:&err];
    if (baseList == nil) {
      fprintf(stderr, "Cannot read baseline directory %s: %s\n", baseline_utf8,
              err ? err.localizedDescription.UTF8String : "unknown error");
      return 1;
    }
    NSArray<NSString *> *currList =
        [fm contentsOfDirectoryAtPath:currDir error:&err];
    if (currList == nil) {
      fprintf(stderr, "Cannot read current directory %s: %s\n", current_utf8,
              err ? err.localizedDescription.UTF8String : "unknown error");
      return 1;
    }

    NSMutableSet<NSString *> *baseSet = [NSMutableSet set];
    NSMutableSet<NSString *> *currSet = [NSMutableSet set];
    NSMutableSet<NSString *> *allSet = [NSMutableSet set];
    for (NSString *f in baseList) {
      if (sp_is_comparable_shot(f)) {
        [baseSet addObject:f];
        [allSet addObject:f];
      }
    }
    for (NSString *f in currList) {
      if (sp_is_comparable_shot(f)) {
        [currSet addObject:f];
        [allSet addObject:f];
      }
    }

    NSArray<NSString *> *sorted =
        [[allSet allObjects] sortedArrayUsingSelector:@selector(compare:)];

    NSMutableArray<NSString *> *changedLines = [NSMutableArray array];
    NSMutableArray<NSString *> *newNames = [NSMutableArray array];
    NSMutableArray<NSString *> *missingNames = [NSMutableArray array];
    NSMutableDictionary *pixels = [NSMutableDictionary dictionary];
    size_t unchanged = 0;

    size_t cap = sorted.count > 0 ? sorted.count : 1;
    CGImageRef *pairImgs = (CGImageRef *)calloc(cap, sizeof(CGImageRef));
    size_t pairCount = 0;

    for (NSString *name in sorted) {
      BOOL inBase = [baseSet containsObject:name];
      BOOL inCurr = [currSet containsObject:name];
      if (!inBase) {
        [newNames addObject:name];
        continue;
      }
      if (!inCurr) {
        [missingNames addObject:name];
        continue;
      }
      NSString *bp = [baseDir stringByAppendingPathComponent:name];
      NSString *cp = [currDir stringByAppendingPathComponent:name];
      CGImageRef bi = sp_load_cgimage(bp.UTF8String);
      CGImageRef ci = sp_load_cgimage(cp.UTF8String);
      if (bi == NULL || ci == NULL) {
        if (bi) CGImageRelease(bi);
        if (ci) CGImageRelease(ci);
        [changedLines addObject:[NSString stringWithFormat:@"  %@ (unreadable)", name]];
        continue;
      }
      size_t bw = 0, bh = 0, cw = 0, ch = 0;
      size_t diff_px = sp_diff_pixels(bi, ci, &bw, &bh, &cw, &ch);
      pixels[name] = @(diff_px);
      if (bw == cw && bh == ch && diff_px == 0) {
        unchanged++;
      } else {
        CGImageRef pair =
            sp_render_compare_pair(name, bi, ci, bw, bh, cw, ch, diff_px);
        NSString *outPath = [outDir stringByAppendingPathComponent:name];
        if (pair != NULL) {
          sp_sheet_write_png(pair, outPath.UTF8String);
          if (pairImgs != NULL) pairImgs[pairCount++] = pair;
          else CGImageRelease(pair);
        }
        NSString *delta = (bw != cw || bh != ch)
                              ? [NSString stringWithFormat:@"%zux%zu -> %zux%zu, %zu px",
                                                           bw, bh, cw, ch, diff_px]
                              : [NSString stringWithFormat:@"%zu px", diff_px];
        [changedLines addObject:[NSString stringWithFormat:@"  %@ (%@) -> %@",
                                                           name, delta, outPath]];
      }
      CGImageRelease(bi);
      CGImageRelease(ci);
    }

    NSString *sheetPath = [outDir stringByAppendingPathComponent:@"all-changes.png"];
    if (pairCount > 0 && pairImgs != NULL) {
      const CGFloat gap = 16.0;
      size_t sheetW = 0;
      size_t sheetH = (size_t)gap;
      for (size_t i = 0; i < pairCount; i++) {
        size_t w = CGImageGetWidth(pairImgs[i]);
        size_t h = CGImageGetHeight(pairImgs[i]);
        if (w > sheetW) sheetW = w;
        sheetH += h + (size_t)gap;
      }
      CGContextRef ctx = sp_bitmap_ctx(NULL, sheetW, sheetH);
      if (ctx != NULL) {
        CGContextSetRGBFillColor(ctx, 0.04, 0.04, 0.05, 1.0);
        CGContextFillRect(ctx, CGRectMake(0, 0, sheetW, sheetH));
        CGFloat y = gap;
        for (size_t i = 0; i < pairCount; i++) {
          CGFloat w = (CGFloat)CGImageGetWidth(pairImgs[i]);
          CGFloat h = (CGFloat)CGImageGetHeight(pairImgs[i]);
          CGContextDrawImage(
              ctx, CGRectMake(0.0, (CGFloat)sheetH - y - h, w, h), pairImgs[i]);
          if (i + 1 < pairCount) {
            CGFloat lineY = (CGFloat)sheetH - (y + h + gap * 0.5);
            CGContextSetRGBFillColor(ctx, 1.0, 1.0, 1.0, 0.10);
            CGContextFillRect(ctx, CGRectMake(28.0, lineY, (CGFloat)sheetW - 56.0, 1.0));
          }
          y += h + gap;
        }
        CGImageRef sheet = CGBitmapContextCreateImage(ctx);
        CGContextRelease(ctx);
        if (sheet != NULL) {
          sp_sheet_write_png(sheet, sheetPath.UTF8String);
          CGImageRelease(sheet);
        }
      }
    }
    if (pairImgs != NULL) {
      for (size_t i = 0; i < pairCount; i++) CGImageRelease(pairImgs[i]);
      free(pairImgs);
    }

    NSData *report = [NSJSONSerialization dataWithJSONObject:pixels
        options:NSJSONWritingSortedKeys error:NULL];
    if (![report writeToFile:[outDir stringByAppendingPathComponent:@"pixels.json"]
                  atomically:YES]) return 1;
    printf("Shot comparison: %zu changed, %zu new, %zu missing (%zu unchanged)\n",
           (size_t)changedLines.count, (size_t)newNames.count,
           (size_t)missingNames.count, unchanged);
    if (changedLines.count > 0) {
      printf("Changed:\n");
      for (NSString *line in changedLines) printf("%s\n", line.UTF8String);
      if (pairCount > 0) {
        printf("Changed pairs sheet: %s\n", sheetPath.UTF8String);
      }
    }
    if (newNames.count > 0) {
      printf("New:\n");
      for (NSString *n in newNames) printf("  %s\n", n.UTF8String);
    }
    if (missingNames.count > 0) {
      printf("Missing:\n");
      for (NSString *m in missingNames) printf("  %s\n", m.UTF8String);
    }
    fflush(stdout);
    return 0;
  }
}
