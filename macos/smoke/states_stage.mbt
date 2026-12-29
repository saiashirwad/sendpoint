///|
/// Staged offscreen UI states showcase (`.build/states.webp`): hosts the real
/// Margin views (`@ui.card_view`, `@ui.slips_view`, `@host.NoteEditor`,
/// `@host.UnderlineView`, `@host.TallyView`) on a compact,
/// fixed-size stage canvas so every state is shown in context with zero dead
/// space or glow.

///|
let states_doc_text : String =
  #|// macos/host/selection.mbt — clipboard-backed paste helper
  #|
  #|/// Paste `text` into the focused field and restore clipboard.
  #|pub fn Selection::paste(self : Selection, text : String) -> Unit {
  #|  let prior = self.snapshot_pasteboard()
  #|  self.write_string(text)
  #|  self.send_cmd_v()
  #|  self.timers.after(0.18, fn() {
  #|    self.restore_pasteboard(prior)
  #|  })
  #|}
  #|
  #|/// Return whether the focused element accepts text input.
  #|pub fn Selection::is_editable_focused(self : Selection) -> Bool {
  #|  @sys.sp_ax_is_editable_focused()
  #|}

///|
let states_w : Double = 680.0

///|
let states_h : Double = 446.0

///|
let states_header_h : Double = 34.0

///|
struct StatesModel {
  title : String
  step_label : String
  sel_start : Int32
  sel_len : Int32
  dim_doc : Bool
  card : @core.World?
  card_beside : Bool
  canvas_height : Double
  card_frame : @core.PanelFrame
  slips : (@core.World, @core.SlipsLayout)?
  hovered_slip : Int32?
}

///|
enum StatesMsg {
  Set(StatesModel)
  Ui
}

///|
fn apply_states_doc_selection(
  tv : @AppKit.NSTextView,
  sel_start : Int32,
  sel_len : Int32,
) -> Unit {
  let font = @AppKit.NSFont::monospaced_system_font_of_size(12.0, weight=0.0)
  let code_fg = @AppKit.NSColor::color_with_srgb_red(
    194.0 / 255.0,
    green=194.0 / 255.0,
    blue=198.0 / 255.0,
    alpha=1.0,
  )
  let comment_fg = @AppKit.NSColor::color_with_srgb_red(
    118.0 / 255.0,
    green=118.0 / 255.0,
    blue=124.0 / 255.0,
    alpha=1.0,
  )
  let comment_attrs = make_stage_text_attrs(font~, line_h=21.0, fg=comment_fg)
  apply_stage_selection(
    tv,
    text=states_doc_text,
    font~,
    line_h=21.0,
    fg=code_fg,
    sel_start~,
    sel_len~,
    decorate=fn(mut_attr) {
      let mut offset = 0
      for raw in states_doc_text.split("\n") {
        let line = raw.to_owned()
        if line.has_prefix("//") {
          mut_attr.add_attributes(
            comment_attrs,
            range=@Foundation.NSRange::new(
              offset.to_uint64(),
              line.length().to_uint64(),
            ),
          )
        }
        offset += line.length() + 1
      }
    },
  )
}

///|
fn states_view(m : StatesModel) -> @Ui.ViewNode[StatesMsg, @Ui.NoEnv] {
  let doc_body = @UiNative.vstack(
    grow=true,
    padding=@UiNative.Insets::make(top=16.0, right=34.0, bottom=16.0, left=20.0),
    [
      @UiNative.vstack(
        grow=true,
        padding=@UiNative.Insets::make(
          top=14.0,
          right=14.0,
          bottom=14.0,
          left=16.0,
        ),
        class="bg-[#18181B] rounded-[10px] border border-[#FFFFFF10]",
        [
          @UiNative.custom_view("states-doc", grow=true, testid="states-doc", props=[
            ("sel_start", @Ui.PropValue::Num(m.sel_start.to_double())),
            ("sel_len", @Ui.PropValue::Num(m.sel_len.to_double())),
          ]),
        ],
      ),
    ],
  )
  let base_layer = @UiNative.vstack(grow=true, class="bg-[#111113]", [
    @UiNative.hstack(
      height=states_header_h,
      spacing=8.0,
      align=Center,
      padding=@UiNative.Insets::make(left=16.0, right=16.0),
      class="bg-[#18181B] border-b border-[#FFFFFF12]",
      [
        @UiNative.label(
          m.title,
          font_size=12.5,
          weight=Medium,
          class="text-[#F2F2F0]",
        ),
        @UiNative.spacer(grow=true),
        @UiNative.label(
          m.step_label,
          role=Mono,
          font_size=11.0,
          class="text-[#9C9C98] font-mono",
        ),
      ],
    ),
    if m.dim_doc {
      @UiNative.with_opacity(doc_body, 0.42)
    } else {
      doc_body
    },
  ])

  let layers : Array[@Ui.ViewNode[StatesMsg, @Ui.NoEnv]] = [base_layer]
  if m.card is Some(card_world) {
    layers.push(
      stage_card_layer(
        card_world,
        beside_passage=m.card_beside,
        frame=m.card_frame,
        canvas_h=m.canvas_height,
        fn(_msg) { StatesMsg::Ui },
      ),
    )
  }
  if m.slips is Some((sw, lay)) && lay.frame.w > 0.0 && lay.frame.h > 0.0 {
    let slips_m : @ui.CardModel = {
      ..@ui.CardModel::new(sw),
      theme: stage_theme.val,
      hovered_slip: m.hovered_slip,
      slips_scroll_h: lay.scroll_h,
      slips_scrolls: lay.scrolls,
    }
    let slips_node = @ui.slips_view(slips_m).map(fn(_msg) { StatesMsg::Ui })
    let top = (states_h - lay.frame.y - lay.frame.h).max(0.0)
    let left = lay.frame.x.max(0.0)
    layers.push(
      @UiNative.vstack(
        grow=true,
        align=Start,
        justify=Start,
        padding=@UiNative.Insets::make(top~, left~),
        [
          @UiNative.vstack(
            width=lay.frame.w,
            height=lay.frame.h,
            testid="states-slips",
            [slips_node],
          ),
        ],
      ),
    )
  }
  @UiNative.zstack(align=Stretch, grow=true, layers)
}

///|
#borrow(dir)
extern "C" fn cc_sp_compose_all_states(dir : Bytes) -> Bool = "mbt_sp_compose_all_states"

///|
enum StatesStageMode {
  Film(String)
  Shots(String)
}

///|
fn run_states_stage(
  app : @AppKit.NSApplication,
  mode : StatesStageMode,
) -> Unit {
  if mode is Shots(dir) {
    @host.mkdir_p(dir) catch {
      _ => ()
    }
  }
  let win = make_stage_window(app, width=states_w, height=states_h)
  let surface = @UiAppKit.AppKitSurface::new(win)
  let doc_tvs : Map[Int32, (@AppKit.NSView, @AppKit.NSTextView)] = Map([])
  let editors : Map[Int32, @host.NoteEditor] = Map([])
  let note_text_h : Ref[Double] = { val: 0.0, }

  register_stage_text_view(
    surface,
    name="states-doc",
    init_w=576.0,
    init_h=350.0,
    doc_tvs,
    apply_states_doc_selection,
  )
  register_stage_note_editor(surface, win, editors, note_text_h)
  @host.register_glass_view(surface, live=false)

  let zero_frame : @core.PanelFrame = { x: 0.0, y: 0.0, w: 0.0, h: 0.0, }
  // Viewport below the top state-title bar (AppKit bottom-left coordinates).
  let viewport : @core.PanelFrame = {
    x: 0.0,
    y: 0.0,
    w: states_w,
    h: states_h - states_header_h,
  }
  let blank : StatesModel = {
    title: "",
    step_label: "",
    sel_start: 0,
    sel_len: 0,
    dim_doc: false,
    card: None,
    card_beside: false,
    canvas_height: states_h,
    card_frame: zero_frame,
    slips: None,
    hovered_slip: None,
  }
  let comp : @Ui.UiComp[Unit, StatesModel, StatesMsg, @Ui.NoEnv] = @UiNative.component(
    "StatesStage",
    init=fn(ctx) { ctx.set(blank) },
    update=fn(ctx, msg) {
      match msg {
        Set(m) => ctx.set(m)
        Ui => ctx.set(ctx.model())
      }
    },
    view=fn(_ctx, m) { states_view(m) },
  )
  let root = @UiNativeReconciler.mount_root(surface.host_ops(), comp, ())
  root.flush()
  root.relayout()

  let (underline_view, tally_view) = attach_stage_overlays(win)

  let timers = @host.Timers::new()
  timers.after(0.15, fn() {
    let film_ctx : (@FilmAppKit.Options, @FilmAppKit.Camera)? = match mode {
      Film(_) =>
        Some(
          open_stage_camera(
            surface,
            title="Sendpoint: Margin states",
            label="states",
          ),
        )
      Shots(_) => None
    }
    let fail = fn(err : Error) { film_fail("states", err) }

    let shot = fn(slug : String) {
      if mode is Shots(dir) {
        win.display_if_needed()
        let path = "\{dir}/\{slug}.png"
        if !surface.capture_window_png(path) {
          @sys.sp_eprintln("State shots failed: capture \{path}")
          @sys.sp_exit(1)
        }
      }
    }
    let snap = fn(slug : String, label : String, hold : Double) {
      match film_ctx {
        Some((_, cam)) =>
          cam.snap(label, hold~, fade=0.0) catch {
            err => fail(err)
          }
        None => shot(slug)
      }
    }
    let tick = fn(fps : Int32) {
      if film_ctx is Some((_, cam)) {
        win.display_if_needed()
        cam.tick(fps~) catch {
          err => fail(err)
        }
      }
    }
    let point_xy = fn(x : Double, y : Double) {
      if film_ctx is Some((_, cam)) {
        cam.point_xy(x, y)
      }
    }
    let hide_cursor = fn() {
      if film_ctx is Some((_, cam)) {
        cam.hide_cursor()
      }
    }

    let apply_model = fn(m : StatesModel) {
      root.send(Set(m))
      root.flush()
      if m.slips is Some(_) {
        @host.unbezel_slip_fields(surface)
      }
      root.relayout()
      sync_stage_subviews(doc_tvs, editors)
      if win.content_view() is Some(cv) {
        cv.layout_subtree_if_needed()
      }
      win.display_if_needed()
    }

    // Measure text layout once so selection geometry is exact.
    apply_model(blank)

    let passage_line = "pub fn Selection::paste(self : Selection, text : String) -> Unit {"
    let p_start = states_doc_text.find(passage_line).unwrap_or(0)
    let p_len = passage_line.length()
    apply_model({ ..blank, sel_start: p_start, sel_len: p_len, })
    guard query_selection_rects(p_start, p_len)
      is Some((passage_bounds, passage_last_line)) else {
      @sys.sp_eprintln("State shots failed: cannot measure the passage")
      @sys.sp_exit(1)
      return
    }

    let total_steps = 12
    let step_tag = fn(i : Int32) -> String { "\{i} / \{total_steps}" }

    // Helper: size and place a card, re-measuring real NoteEditor height if it
    // wraps past one line.
    let render_card_state = fn(
      m : StatesModel,
      w : @core.World,
      beside : Bool,
      custom_y : Double?,
    ) -> @core.PanelFrame {
      note_text_h.val = 0.0
      let compute = fn() -> @core.PanelFrame {
        stage_card_frame(
          w,
          passage=if beside { Some(passage_bounds) } else { None },
          screen={ ..viewport, h: m.canvas_height - states_header_h, },
          note_text_h=note_text_h.val,
          fallback_y=fn(ch) {
            custom_y.unwrap_or((m.canvas_height - states_header_h - ch) * 0.5)
          },
        )
      }
      let f0 = compute()
      apply_model({ ..m, card: Some(w), card_beside: beside, card_frame: f0, })
      if @ui.shows_note(w, beside) {
        let f1 = compute()
        if f1 != f0 {
          apply_model({
            ..m,
            card: Some(w),
            card_beside: beside,
            card_frame: f1,
          })
          return f1
        }
      }
      f0
    }

    let base : @core.World = { ..@core.World::default(), voice: @core.Ready, }
    let three_notes = [
      @core.Note::new(
        anchor=Passage(
          "Cache tokens in localStorage so sessions survive reloads.",
        ),
        body="Use an HttpOnly cookie instead of localStorage.",
      ),
      @core.Note::new(body="Cap retries at 2 and add jitter."),
      @core.Note::new(
        anchor=Passage("pub fn Selection::paste(self, text, restore)"),
        body="Restore the prior clipboard after Cmd+V completes.",
      ),
    ]
    let w_three = base.with_active_stack(fn(_) {
      @core.Stack::with_notes(three_notes)
    })

    // 1. Note under a passage
    let w_note : @core.World = {
      ..base,
      mode: @core.Drafting(
        @core.Draft::new(
          target=Passage(passage_line),
          body="Restore the prior clipboard even if Cmd+V fires early.",
        ),
        queue_open=false,
        view=Capture,
      ),
    }
    underline_view.hide()
    tally_view.hide()
    ignore(
      render_card_state(
        {
          ..blank,
          title: "Note beside passage",
          step_label: step_tag(1),
          sel_start: p_start,
          sel_len: p_len,
        },
        w_note,
        true,
        None,
      ),
    )
    snap("state-01-note-beside-passage", "Note beside passage", 1.5)

    // 2. Voice tab · recording (live dot, level bars, timer)
    apply_model({
      ..blank,
      title: "Voice tab · Recording",
      step_label: step_tag(2),
      sel_start: p_start,
      sel_len: p_len,
    })
    let mut w_rec : @core.World = {
      ..base,
      mode: @core.Recording(
        closed=[],
        @core.Draft::new(target=Passage(passage_line), body=""),
        dest=@core.IntoStack,
        latched=true,
        down_ms=0L,
      ),
    }
    let rec_phrases = [(0.1, 0.75), (0.95, 1.65)]
    let rec_fps = 30.0
    let rec_secs = 1.8
    let rec_frames = (rec_secs * rec_fps + 0.5).floor().to_int()
    let rec_shot_frame = 42
    let rec_ticks : Ref[Int32] = { val: 0, }
    for f in 0..<rec_frames {
      let el = (f + 1).to_double() * 1000.0 / rec_fps
      w_rec = advance_speech_ticks(
        w_rec,
        rec_ticks,
        elapsed_ms=el,
        phrases=rec_phrases,
      )
      if film_ctx is Some(_) || f == rec_shot_frame {
        if @core.underline_for(w_rec.mode, w_rec.voice, w_rec.meter) is Some(u) {
          underline_view.update(u, Under(passage_last_line))
        }
        if film_ctx is Some(_) {
          tick(rec_fps.to_int())
        } else {
          shot("state-02-voice-recording")
        }
      }
    }

    // 3. Voice tab · transcribing (shimmer across still bars)
    apply_model({
      ..blank,
      title: "Voice tab · Transcribing",
      step_label: step_tag(3),
      sel_start: p_start,
      sel_len: p_len,
    })
    let trans_frames = 27
    let trans_shot_frame = 9
    for f in 0..<trans_frames {
      if film_ctx is Some(_) || f == trans_shot_frame {
        let phase = f.to_double() / trans_frames.to_double()
        underline_view.update(@core.Flat, Under(passage_last_line), phase~)
        if film_ctx is Some(_) {
          tick(30)
        } else {
          shot("state-03-voice-transcribing")
        }
      }
    }

    // 4. Transcript beside passage (read-only slim note with `␣ edit`)
    underline_view.hide()
    let w_preview = with_preview(
      base,
      @core.Note::new(
        anchor=Passage(passage_line),
        body="Restore the prior clipboard after Cmd+V completes.",
      ),
      1,
    )
    ignore(
      render_card_state(
        {
          ..blank,
          title: "Voice transcript beside passage",
          step_label: step_tag(4),
          sel_start: p_start,
          sel_len: p_len,
        },
        w_preview,
        true,
        None,
      ),
    )
    snap("state-04-voice-transcript", "Voice transcript", 1.5)

    // 5. Edge tally (solid ticks on the right edge, newest tick pops in)
    underline_view.hide()
    apply_model({
      ..blank,
      title: "Edge tally · Kept notes",
      step_label: step_tag(5),
    })
    let tally_solid = @core.tally_for(w_three).unwrap()
    if film_ctx is Some(_) {
      for f in 0..<10 {
        let t = (f + 1).to_double() / 10.0
        ignore(tally_view.update(tally_solid, screen=viewport, pop_t=t))
        tick(30)
      }
    } else {
      ignore(tally_view.update(tally_solid, screen=viewport, pop_t=1.0))
    }
    snap("state-05-edge-tally", "Edge tally", 1.1)

    // 6. Edge tally · Slips unfurled (real `@ui.slips_view`, slip 0 hovered)
    let tab_frame = tally_view.update(tally_solid, screen=viewport)
    let slips_lay = @core.slips_layout(three_notes, viewport, tab_frame)
    apply_model({
      ..blank,
      title: "Edge tally · Slips",
      step_label: step_tag(6),
      slips: Some((w_three, slips_lay)),
      hovered_slip: Some(0),
    })
    point_xy(
      slips_lay.frame.x + slips_lay.frame.w - 34.0,
      states_h - (slips_lay.frame.y + slips_lay.frame.h) + 22.0,
    )
    snap("state-06-slips", "Slips unfurled", 1.6)
    hide_cursor()

    // 7. Hollow ticks with `⌘Z` undo chip after paste
    let (w_pasted, _) = @core.step(w_three, @core.Paste(target_editable=true))
    apply_model({
      ..blank,
      title: "Post-paste undo · Hollow ticks & ⌘Z",
      step_label: step_tag(7),
    })
    if @core.tally_for(w_pasted) is Some(t_undo) {
      ignore(tally_view.update(t_undo, screen=viewport))
    }
    win.display_if_needed()
    snap("state-07-tally-undo", "Hollow ticks with ⌘Z undo", 1.5)

    // 8. Pointer-fallback note (no selection bounds: excerpt above editor)
    tally_view.hide()
    let w_pointer : @core.World = {
      ..base,
      mode: @core.Drafting(
        @core.Draft::new(
          target=Passage("let final_w = if next_w.mode != Idle"),
          body="Check edge case in world.mbt",
        ),
        queue_open=false,
        view=Capture,
      ),
    }
    let f_ptr = render_card_state(
      {
        ..blank,
        title: "Pointer fallback · Note with excerpt",
        step_label: step_tag(8),
        dim_doc: true,
      },
      w_pointer,
      false,
      Some(170.0),
    )
    point_xy(f_ptr.x + 12.0, states_h - (f_ptr.y + f_ptr.h) - 10.0)
    snap("state-08-pointer-note", "Pointer fallback note", 1.5)
    hide_cursor()

    // 9. Fallback voice pill (no passage bounds: 232x44 capsule, no glow)
    let mut w_pill : @core.World = {
      ..base,
      mode: @core.Recording(
        closed=[],
        @core.Draft::new(target=Passage(passage_line), body=""),
        dest=@core.IntoStack,
        latched=true,
        down_ms=0L,
      ),
    }
    for i in 0..<124 {
      let lvl = ((i * 37 + i / 3 * 11) % 29).to_double() / 29.0
      w_pill = @core.step(w_pill, @core.MeterTick(lvl)).0
    }
    ignore(
      render_card_state(
        {
          ..blank,
          title: "Pointer fallback · Voice pill",
          step_label: step_tag(9),
          dim_doc: true,
        },
        w_pill,
        false,
        None,
      ),
    )
    snap("state-09-fallback-voice-pill", "Fallback voice pill", 1.4)

    // 10. Voice model download beside passage (progress underline + "Type instead…" note)
    let w_dl : @core.World = {
      ..base,
      voice: @core.Downloading(64),
      mode: @core.VoiceSetup(
        @core.Draft::new(target=Passage(passage_line), body=""),
        save=true,
      ),
    }
    ignore(
      render_card_state(
        {
          ..blank,
          title: "Voice model download",
          step_label: step_tag(10),
          sel_start: p_start,
          sel_len: p_len,
        },
        w_dl,
        true,
        None,
      ),
    )
    if film_ctx is Some(_) {
      for f in 0..<14 {
        let pct = 36 + (f + 1) * 2
        underline_view.update(
          @core.Progress(Some(pct)),
          Under(passage_last_line),
        )
        tick(30)
      }
    } else {
      underline_view.update(@core.Progress(Some(64)), Under(passage_last_line))
    }
    snap("state-10-voice-download", "Voice model download", 1.1)

    // 11. Microphone denied (fallback setup card with Open Mic Settings + Retry)
    underline_view.hide()
    let w_denied : @core.World = {
      ..base,
      voice: @core.Unavailable("Microphone access denied"),
      mode: @core.VoiceSetup(@core.Draft::new(body=""), save=true),
    }
    ignore(
      render_card_state(
        {
          ..blank,
          title: "Microphone denied",
          step_label: step_tag(11),
          dim_doc: true,
        },
        w_denied,
        false,
        None,
      ),
    )
    snap("state-11-mic-denied", "Microphone denied", 1.5)

    // Keep the film canvas fixed. Stills can grow to fit the full card.
    let settings_height = if mode is Shots(_) {
      win.set_frame(
        @CoreFoundation.CGRect::new(-30000.0, -30000.0, states_w, 620.0),
        display=true,
      )
      620.0
    } else {
      states_h
    }
    let w_settings : @core.World = {
      ..base,
      mode: @core.Drafting(
        @core.Draft::new(body=""),
        queue_open=false,
        view=Settings,
      ),
    }
    ignore(
      render_card_state(
        {
          ..blank,
          canvas_height: settings_height,
          title: "Settings",
          step_label: step_tag(12),
          dim_doc: true,
        },
        w_settings,
        false,
        None,
      ),
    )
    snap("state-12-settings", "Settings", 1.6)

    match (mode, film_ctx) {
      (Film(out_base), Some((options, cam))) =>
        finish_stage_film(
          cam,
          options~,
          out_base~,
          label="states",
          editors~,
          win~,
        )
      (Shots(dir), _) => {
        if !cc_sp_compose_all_states(@utf8.encode("\{dir}\u{00}")) {
          @sys.sp_eprintln("State shots failed: cannot write all-states.png")
          @sys.sp_exit(1)
        }
        for _, ed in editors {
          ed.destroy()
        }
        win.close()
        println("All states sheet: \{dir}/all-states.png")
        @sys.sp_exit(0)
      }
      _ => @sys.sp_exit(1)
    }
  })
  timers.after(180.0, fn() {
    @sys.sp_eprintln("Film states timed out")
    @sys.sp_exit(1)
  })
  app.run()
}
