/* Bundled process-scoped font registration (non-ARC). */

#import <CoreText/CoreText.h>
#import <Foundation/Foundation.h>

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
      CTFontManagerRegisterFontsForURL((CFURLRef)fileURL,
                                       kCTFontManagerScopeProcess, NULL);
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
