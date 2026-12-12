///|
/// Offscreen captures: the overlays' views drawn to bitmaps and PNGs for the
/// smoke runner's shots.

///|
/// Captures skip running animations: drop them and show `layer` at rest.
fn settle_layer(layer : @QuartzCore.CALayer) -> Unit {
  layer.remove_all_animations()
  layer.set_opacity(1.0)
}

///|
/// Lay `view` out and draw it, with everything in it, as it stands.
fn view_bitmap(view : @AppKit.NSView) -> @AppKit.NSBitmapImageRep? {
  view.layout_subtree_if_needed()
  let bounds = view.bounds()
  guard view.bitmap_image_rep_for_caching_display_in_rect(bounds) is Some(rep) else {
    return None
  }
  view.cache_display_in_rect(bounds, to_bitmap_image_rep=rep)
  Some(rep)
}

///|
fn write_png(rep : @AppKit.NSBitmapImageRep, path : String) -> Bool {
  guard rep.representation_using_type(
      @AppKit.NSBitmapImageFileType::png(),
      properties=@Foundation.NSDictionary::new(),
    )
    is Some(png) else {
    return false
  }
  png.write_to_file(path, atomically=true)
}
