///|
/// The offscreen stage behind the state shots (`states_stage.mbt`): its window,
/// text and note views, selection, card and film camera.

///|
#borrow(out)
extern "C" fn cc_sp_demo_selection_rects(
  start : Int32,
  len : Int32,
  out : FixedArray[Double],
) -> Int32 = "mbt_sp_demo_selection_rects"

///|
/// Query `(bounds, last_line)` of characters `start ..+ len` in the staged
/// passage `NSTextView`, in AppKit bottom-left coordinates of the stage window.
fn query_selection_rects(
  start : Int32,
  len : Int32,
) -> (@core.PanelFrame, @core.PanelFrame)? {
  guard len > 0 else { return None }
  let buf : FixedArray[Double] = FixedArray::make(8, 0.0)
  if cc_sp_demo_selection_rects(start, len, buf) == 0 {
    return None
  }
  Some(
    (
      { x: buf[0], y: buf[1], w: buf[2], h: buf[3], },
      { x: buf[4], y: buf[5], w: buf[6], h: buf[7], },
    ),
  )
}

///|
/// Offscreen borderless dark stage window parked out of sight at -30000,-30000.
fn make_stage_window(
  app : @AppKit.NSApplication,
  width~ : Double,
  height~ : Double,
) -> @AppKit.NSWindow {
  ignore(
    app.set_activation_policy(
      @AppKit.NSApplicationActivationPolicy::prohibited(),
    ),
  )
  @UiAppKit.set_app_appearance(app, Some(true))
  let rect = @CoreFoundation.CGRect::new(-30000.0, -30000.0, width, height)
  let win = @AppKit.NSWindow::alloc().init_with_content_rect(
    rect,
    style_mask=@AppKit.NSWindowStyleMask::borderless(),
    backing=@AppKit.NSBackingStoreType::buffered(),
    defer_=false,
  )
  win.set_opaque(true)
  win.set_background_color(@AppKit.NSColor::black_color())
  win.set_released_when_closed(false)
  win
  .as_nsappearancecustomization()
  .set_appearance(
    @AppKit.NSAppearance::appearance_named("NSAppearanceNameDarkAqua"),
  )
  win.set_frame(rect, display=true)
  win.set_alpha_value(1.0)
  win.order_front_regardless()
  win
}

///|
/// Attach and hide the real overlay views (voice tab, edge tally) inside `win`.
fn attach_stage_overlays(
  win : @AppKit.NSWindow,
) -> (@host.UnderlineView, @host.TallyView) {
  let underline_view = @host.UnderlineView::new()
  let tally_view = @host.TallyView::new()
  underline_view.set_theme(stage_theme.val)
  tally_view.set_theme(stage_theme.val)
  if win.content_view() is Some(cv) {
    let b = cv.bounds()
    underline_view.view().set_frame(b)
    tally_view.view().set_frame(b)
    cv.add_subview(underline_view.view())
    cv.add_subview(tally_view.view())
    // Keep the overlays above the staged UiNative tree as it re-renders.
    for v in [underline_view.view(), tally_view.view()] {
      if v.layer() is Some(l) {
        l.set_z_position(10.0)
      }
    }
  }
  underline_view.hide()
  tally_view.hide()
  (underline_view, tally_view)
}

///|
/// Register a read-only `NSTextView` custom view tagged `"sp-stage-text"` for
/// native selection highlighting and `NSLayoutManager` geometry queries.
fn register_stage_text_view(
  surface : @UiAppKit.AppKitSurface,
  name~ : String,
  init_w~ : Double,
  init_h~ : Double,
  tvs : Map[Int32, (@AppKit.NSView, @AppKit.NSTextView)],
  apply_sel : (@AppKit.NSTextView, Int32, Int32) -> Unit,
) -> Unit {
  let ops = surface.host_ops()
  let cur_sel_start : Ref[Int32] = { val: 0, }
  let cur_sel_len : Ref[Int32] = { val: 0, }
  surface.define_view(
    name,
    @UiNativeReconciler.CustomViewSpec::make(
      create=fn() {
        let id = (ops.create_node)(@UiNative.NativeKind::Custom(name))
        if surface.view_of(id) is Some(container) {
          let tv = @AppKit.NSTextView::new_with_frame(
            @CoreFoundation.CGRect::new(0.0, 0.0, init_w, init_h),
          )
          let sizable = @AppKit.NSAutoresizingMaskOptions::view_width_sizable() |
            @AppKit.NSAutoresizingMaskOptions::view_height_sizable()
          tv.as_nsview().set_autoresizing_mask(sizable)
          tv
          .as_nsview()
          .set_tool_tip(Some(@Foundation.NSString::of("sp-stage-text")))
          tv.set_editable(false)
          tv.set_selectable(false)
          tv.set_draws_background(false)
          tv.set_text_container_inset(@CoreFoundation.CGSize::new(0.0, 0.0))
          apply_sel(tv, 0, 0)
          container.add_subview(tv.as_nsview())
          tvs[id] = (container, tv)
        }
        id
      },
      set_prop=fn(id, prop) {
        guard tvs.get(id) is Some((container, tv)) else { return }
        let b = container.bounds()
        if b.size.width > 0.0 && b.size.height > 0.0 {
          tv.as_nsview().set_frame(b)
        }
        match prop {
          CustomProp("sel_start", Num(v)) => {
            cur_sel_start.val = v.to_int()
            apply_sel(tv, cur_sel_start.val, cur_sel_len.val)
          }
          CustomProp("sel_len", Num(v)) => {
            cur_sel_len.val = v.to_int()
            apply_sel(tv, cur_sel_start.val, cur_sel_len.val)
          }
          _ => ()
        }
      },
    ),
  )
}

///|
fn sync_stage_subviews(
  tvs : Map[Int32, (@AppKit.NSView, @AppKit.NSTextView)],
  editors : Map[Int32, @host.NoteEditor],
) -> Unit {
  for _, pair in tvs {
    let (c, tv) = pair
    let b = c.bounds()
    if b.size.width > 0.0 && b.size.height > 0.0 {
      tv.as_nsview().set_frame(b)
    }
  }
  for _, ed in editors {
    ed.layout_fill()
  }
}

///|
/// Register the real `@host.NoteEditor` custom view on an offscreen stage
/// surface so `@ui.card_view` renders authentic slim notes and transcripts.
fn register_stage_note_editor(
  surface : @UiAppKit.AppKitSurface,
  win : @AppKit.NSWindow,
  editors : Map[Int32, @host.NoteEditor],
  note_text_h : Ref[Double],
) -> Unit {
  let ops = surface.host_ops()
  surface.define_view(
    "note-editor",
    @UiNativeReconciler.CustomViewSpec::make(
      create=fn() {
        let id = (ops.create_node)(@UiNative.NativeKind::Custom("note-editor"))
        if surface.view_of(id) is Some(v) {
          editors[id] = @host.NoteEditor::attach(
            v,
            win,
            emit=fn(_out) { () },
            on_edit=fn(_s) { () },
            on_height=fn(h) { note_text_h.val = h },
          )
        }
        id
      },
      set_prop=fn(id, prop) {
        guard editors.get(id) is Some(ed) else { return }
        ed.layout_fill()
        match prop {
          Value(s) => ed.set_value(s)
          Placeholder(s) => ed.set_placeholder(s)
          CustomProp("editable", Bool(b)) => ed.set_editable(b)
          CustomProp("theme", Str(name)) =>
            ed.set_theme(@ui.Theme::from_name(name))
          _ => ()
        }
      },
      measure_leaf=fn(_id, aw, ah) { (aw.unwrap_or(428.0), ah.unwrap_or(22.0)) },
      destroy=fn(id) {
        if editors.get(id) is Some(ed) {
          editors.remove(id)
          ed.destroy()
        }
      },
    ),
  )
}

///|
/// Compute the resting card frame for `world` inside `screen`, beside
/// `passage` when present or horizontally centred at `fallback_y(h)`.
fn stage_card_frame(
  world : @core.World,
  passage~ : @core.PanelFrame?,
  screen~ : @core.PanelFrame,
  note_text_h~ : Double,
  fallback_y~ : (Double) -> Double,
) -> @core.PanelFrame {
  let tie : @core.PassageTie = if passage is Some(_) { Exact } else { Free }
  let w = @host.card_width_for_world(world, passage, tie)
  let h = @host.card_height_for_world(world, tie, note_text_h)
  match passage {
    Some(p) => {
      let pin = @core.pin_for_passage(
        p,
        reserve_h=@host.passage_reserve_h,
        screen~,
      )
      let inset = if @ui.shows_note(world, true) {
        @host.note_inset
      } else {
        @host.passage_inset
      }
      @core.card_by_passage(pin, p, w~, h~, inset~, screen~)
    }
    None => { x: (screen.w - w) * 0.5, y: fallback_y(h), w, h, }
  }
}

///|
/// Advance `world` by any due `MeterTick`s up to `elapsed_ms` using
/// `demo_speech_level`.
fn advance_speech_ticks(
  world : @core.World,
  ticks : Ref[Int32],
  elapsed_ms~ : Double,
  phrases~ : Array[(Double, Double)],
) -> @core.World {
  let mut w = world
  while (ticks.val * @core.meter_tick_ms).to_double() < elapsed_ms {
    let lvl = demo_speech_level(
      (ticks.val * @core.meter_tick_ms).to_double() / 1000.0,
      phrases,
    )
    w = @core.step(w, @core.MeterTick(lvl)).0
    ticks.val += 1
  }
  w
}

///|
/// Simulated mic level (0..1 meter units) `t_s` seconds into a take:
/// phrases of syllable-rate bursts over a quiet room, with real pauses so
/// the waveform breathes while speaking and flattens between phrases.
fn demo_speech_level(t_s : Double, phrases : Array[(Double, Double)]) -> Double {
  let room = 0.1 + 0.03 * @math.sin(t_s * 7.3)
  let mut env = 0.0
  for p in phrases {
    let (a, b) = p
    if t_s > a && t_s < b {
      let rise = @core.clamp01((t_s - a) / 0.08)
      let fall = @core.clamp01((b - t_s) / 0.14)
      env = rise.min(fall)
    }
  }
  if env <= 0.0 {
    return room
  }
  let two_pi = 2.0 * 3.141592653589793
  let syl = @math.sin(t_s * two_pi * 4.1).abs()
  let stress = 0.7 + 0.3 * @math.sin(t_s * two_pi * 1.3 + 0.8)
  @core.clamp01(room + env * (0.3 + 0.55 * syl * stress))
}

///|
fn make_stage_text_attrs(
  font~ : @AppKit.NSFont,
  line_h~ : Double,
  fg~ : @AppKit.NSColor,
  bg? : @AppKit.NSColor,
) -> @Foundation.NSDictionary {
  let para = @AppKit.NSMutableParagraphStyle::new()
  para.set_minimum_line_height(line_h)
  para.set_maximum_line_height(line_h)
  let dict = @Foundation.NSMutableDictionary::new()
  dict.set_object_for_key(
    font.as_nsobject(),
    @Foundation.NSString::of(
      @AppKit.ns_font_attribute_name().unwrap_or("NSFont"),
    ).as_nsobject(),
  )
  dict.set_object_for_key(
    fg.as_nsobject(),
    @Foundation.NSString::of(
      @AppKit.ns_foreground_color_attribute_name().unwrap_or("NSColor"),
    ).as_nsobject(),
  )
  dict.set_object_for_key(
    para.as_nsobject(),
    @Foundation.NSString::of(
      @AppKit.ns_paragraph_style_attribute_name().unwrap_or("NSParagraphStyle"),
    ).as_nsobject(),
  )
  if bg is Some(bg_col) {
    dict.set_object_for_key(
      bg_col.as_nsobject(),
      @Foundation.NSString::of(
        @AppKit.ns_background_color_attribute_name().unwrap_or(
          "NSBackgroundColor",
        ),
      ).as_nsobject(),
    )
  }
  dict.as_nsdictionary()
}

///|
fn apply_stage_selection(
  tv : @AppKit.NSTextView,
  text~ : String,
  font~ : @AppKit.NSFont,
  line_h~ : Double,
  fg~ : @AppKit.NSColor,
  sel_start~ : Int32,
  sel_len~ : Int32,
  decorate~ : (@Foundation.NSMutableAttributedString) -> Unit,
) -> Unit {
  guard tv.text_storage() is Some(storage) else { return }
  let sel_bg = @AppKit.NSColor::color_with_srgb_red(
    44.0 / 255.0,
    green=98.0 / 255.0,
    blue=168.0 / 255.0,
    alpha=1.0,
  )
  let base_attrs = make_stage_text_attrs(font~, line_h~, fg~)
  let sel_attrs = make_stage_text_attrs(
    font~,
    line_h~,
    fg=@AppKit.NSColor::white_color(),
    bg=sel_bg,
  )
  let ns_str = @Foundation.NSString::of(text)
  let full_len = text.length().to_uint64()
  let attr_str = @Foundation.NSMutableAttributedString::alloc()
    .as_nsattributedstring()
    .init_with_string_attributes(ns_str, attrs=base_attrs)
  let mut_attr = @Foundation.NSMutableAttributedString::from_object(
    attr_str.as_object(),
  )
  decorate(mut_attr)
  if sel_len > 0 && sel_start >= 0 {
    let start_u = sel_start.to_uint64()
    let max_len = if start_u < full_len { full_len - start_u } else { 0UL }
    let len_u = sel_len.to_uint64().min(max_len)
    if len_u > 0UL {
      mut_attr.add_attributes(
        sel_attrs,
        range=@Foundation.NSRange::new(start_u, len_u),
      )
    }
  }
  storage
  .as_nsmutableattributedstring()
  .set_attributed_string(mut_attr.as_nsattributedstring())
}

///|
/// Host the real `@ui.card_view` on the same material as the floating card, with its corner radius, positioned at `frame` (AppKit bottom-left
/// coordinates inside a canvas `canvas_h` tall).
fn[M] stage_card_layer(
  world : @core.World,
  beside_passage~ : Bool,
  frame~ : @core.PanelFrame,
  canvas_h~ : Double,
  map_msg : (@ui.CardMsg) -> M,
) -> @Ui.ViewNode[M, @Ui.NoEnv] {
  let tie : @core.PassageTie = if beside_passage { Exact } else { Free }
  let card_m : @ui.CardModel = {
    ..@ui.CardModel::new(world),
    theme: stage_theme.val,
    hints: @UiNative.AnimValue::new(1.0),
    passage_tie: tie,
  }
  let card_node = @ui.card_view(card_m).map(map_msg)
  let radius = if @ui.shows_note(world, tie.uses_underline()) {
    @ui.note_radius
  } else {
    @host.panel_corner_radius(frame.h)
  }
  let body = @UiNative.zstack(
    width=frame.w,
    height=frame.h,
    align=Stretch,
    testid="stage-card",
    [
      @UiNative.custom_view("glass", grow=true, props=[
        ("material", @Ui.PropValue::Str(@ui.card_material(world).name())),
        ("theme", @Ui.PropValue::Str(stage_theme.val.name())),
        ("radius", @Ui.PropValue::Num(radius)),
        ("shadow", @Ui.PropValue::Bool(true)),
      ]),
      card_node,
    ],
  )
  let top = (canvas_h - frame.y - frame.h).max(0.0)
  let left = frame.x.max(0.0)
  @UiNative.vstack(
    grow=true,
    align=Start,
    justify=Start,
    padding=@UiNative.Insets::make(top~, left~),
    [body],
  )
}

///|
fn film_fail(label : String, err : Error) -> Unit {
  @sys.sp_eprintln("Film \{label} failed: \{err}")
  @sys.sp_exit(1)
}

///|
fn open_stage_camera(
  surface : @UiAppKit.AppKitSurface,
  title~ : String,
  label~ : String,
) -> (@FilmAppKit.Options, @FilmAppKit.Camera) {
  let options = @FilmAppKit.Options::from_env() catch {
    err => {
      @sys.sp_eprintln("Film \{label} failed: \{err}")
      @sys.sp_exit(2)
      @FilmAppKit.Options::default()
    }
  }
  let cam = @FilmAppKit.Camera::new(surface, title~, options={
    ..options,
    webp: false,
  })
  (options, cam)
}

///|
fn finish_stage_film(
  cam : @FilmAppKit.Camera,
  options~ : @FilmAppKit.Options,
  out_base~ : String,
  label~ : String,
  editors~ : Map[Int32, @host.NoteEditor],
  win~ : @AppKit.NSWindow,
) -> Unit {
  let written = cam.write(out_base) catch {
    err => {
      film_fail(label, err)
      []
    }
  }
  if options.webp {
    let path = "\{out_base}.webp"
    if write_lossless_webp(cam.reel(), options.fps, path) {
      written.push(path)
    } else {
      cam.to_webp(path) catch {
        err => film_fail(label, err)
      }
      written.push(path)
    }
  }
  for _, ed in editors {
    ed.destroy()
  }
  win.close()
  println(
    "Film \{label}: wrote \{written.join(", ")} (\{cam.reel().frames.length()} frames, \{options.fps} fps, \{options.scale}x)",
  )
  @sys.sp_exit(0)
}

///|
fn find_img2webp() -> String? {
  let fm = @Foundation.NSFileManager::default_manager()
  let env = @Foundation.NSProcessInfo::process_info().environment()
  let candidates : Array[String] = []
  if env.get_str("IMG2WEBP") is Some(p) && !p.is_empty() {
    candidates.push(p.to_string())
  }
  candidates.push("/opt/homebrew/bin/img2webp")
  candidates.push("/usr/local/bin/img2webp")
  if env.get_str("PATH") is Some(path) {
    for dir in path.to_string().split(":") {
      if !dir.is_empty() {
        candidates.push("\{dir}/img2webp")
      }
    }
  }
  candidates.iter().find_first(c => fm.is_executable_file_at_path(c))
}

///|
/// Encode the reel as lossless animated WebP with `img2webp` so crisp 1 pt
/// hairlines, glass edges, and small mono labels stay sharp without lossy
/// diff ghosts. Returns false when `img2webp` is unavailable or fails.
fn write_lossless_webp(reel : @Film.Reel, fps : Int32, path : String) -> Bool {
  guard find_img2webp() is Some(exe) else { return false }
  let dir = "\{path}.frames"
  let fm = @Foundation.NSFileManager::default_manager()
  if fm.file_exists_at_path(dir) {
    fm.remove_item_at_path(dir) catch {
      _ => return false
    }
  }
  fm.create_directory_at_path_with_intermediate_directories(dir, true) catch {
    _ => return false
  }
  let args : Array[String] = ["-loop", "0"]
  for entry in reel.video_frames(fps) {
    let (idx, repeat) = entry
    let src = "\{dir}/src\{idx}.png"
    if !@Foundation.NSData::from_bytes(reel.frames[idx].png).write_to_file(src) {
      return false
    }
    let ms = (repeat.to_double() * 1000.0 / fps.to_double() + 0.5)
      .floor()
      .to_int()
      .max(10)
    args.append(["-d", ms.to_string(), "-lossless", "-q", "75", src])
  }
  args.append(["-o", path])
  let task = @Foundation.NSTask::new()
  task.set_executable_url(Some(@Foundation.NSURL::file_path(exe)))
  task.set_arguments(
    Some(
      @Foundation.NSArrayOf::from_array(
        args.map(a => @Foundation.NSString::from_view(a)),
      ),
    ),
  )
  let launched = try {
    task.launch_and_return_error()
    true
  } catch {
    _ => false
  }
  if launched {
    task.wait_until_exit()
  }
  fm.remove_item_at_path(dir) catch {
    _ => ()
  }
  launched && task.termination_status() == 0
}
