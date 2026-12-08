///|
/// Edge-tally slips: a vertical column of note cards unfurled to the left of
/// the tally tab, replacing the inline queue drawer. Reuses `CardModel`,
/// `CardMsg`, and `update_model`.

///|
let slip_surface_class : String = "bg-[#1C1C1E] rounded-[8px] border border-[#FFFFFF1A]"

///|
let slip_editing_class : String = "bg-[#1C1C1E] rounded-[8px] border border-[#FFFFFF59]"

///|
/// Annotation frame thumbnail row inside a slip, sized to fit `slip_text_width`.
fn slip_frames_row(
  idx : Int32,
  frames : Array[@core.Frame],
) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  let total = frames.length()
  let (shown, tile_w, tile_h, gap) = @core.slip_frame_tile_spec(total)
  let tiles : Array[@Ui.ViewNode[CardMsg, @Ui.NoEnv]] = []
  for j in 0..<shown {
    let frame = frames[j]
    let caption = if !frame.elapsed.is_empty() {
      "#\{j + 1} · \{frame.elapsed}"
    } else {
      "#\{j + 1}"
    }
    tiles.push(
      @UiNative.vstack(spacing=3.0, align=Start, width=tile_w, [
        @UiNative.pressable(
          on_press=OpenAttachment(frame.path),
          testid="slip-frame-open-\{idx}-\{j}",
          [
            @UiNative.custom_view(
              "attachment-thumb",
              width=tile_w,
              height=tile_h,
              testid="slip-thumb-\{idx}-\{j}",
              props=[("path", @Ui.PropValue::Str(frame.path))],
            ),
          ],
        ),
        @UiNative.hstack(width=tile_w, height=14.0, align=Center, [
          @UiNative.label(
            caption,
            font_size=9.5,
            flex_shrink=1.0,
            class="text-[9.5px] text-[\{ink_dim}]",
          ),
          @UiNative.spacer(grow=true),
          @UiNative.pressable(
            on_press=DeleteNoteFrame(idx, j),
            width=14.0,
            height=14.0,
            align=Center,
            justify=Center,
            testid="slip-frame-delete-\{idx}-\{j}",
            [ink_text("×", 11.0, ink_dim)],
          ),
        ]),
      ]),
    )
  }
  if total > shown {
    tiles.push(
      @UiNative.hstack(
        width=34.0,
        height=tile_h,
        align=Center,
        justify=Center,
        class=control_pill_class,
        [ink_text("+\{total - shown}", 11.0, ink_dim, weight=Medium)],
      ),
    )
  }
  let frame_word = if total == 1 { "frame" } else { "frames" }
  @UiNative.vstack(
    spacing=4.0,
    align=Start,
    width=@core.slip_text_width,
    padding=@UiNative.Insets::make(top=6.0),
    testid="slip-attachment-\{idx}",
    [
      @UiNative.hstack(spacing=gap, align=Start, tiles),
      ink_text("\{total} \{frame_word}", 10.5, ink_dim, weight=Medium),
    ],
  )
}

///|
/// One slip card for note `idx`: optional truncated mono excerpt, editable
/// wrapping body, optional annotation thumbnails, and hover-only top-right `×`.
fn slip_item(
  m : CardModel,
  idx : Int32,
  note : @core.Note,
) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  let content : Array[@Ui.ViewNode[CardMsg, @Ui.NoEnv]] = []
  if !note.quote.is_empty() {
    content.push(
      @UiNative.hstack(
        width=@core.slip_text_width,
        height=@core.slip_quote_h,
        align=Center,
        [
          @UiNative.label(
            single_line_excerpt(note.quote, 200),
            role=Mono,
            font_size=10.0,
            flex_shrink=1.0,
            max_width=@core.slip_text_width,
            class="text-[10px] text-[\{ink_dim}] font-mono",
            testid="slip-quote-\{idx}",
          ),
        ],
      ),
    )
  }
  let body_h = @core.slip_body_height(note.body)
  content.push(
    @UiNative.text_field(
      value=note.body,
      on_edit=fn(s) { EditNote(idx, s) },
      placeholder=if note.frames.is_empty() {
        "(empty note)"
      } else {
        "Add a caption…"
      },
      width=@core.slip_text_width,
      height=body_h,
      class="text-[12.5px] font-normal text-[\{ink_primary}]",
      testid="slip-body-\{idx}",
    ),
  )
  if !note.frames.is_empty() {
    content.push(slip_frames_row(idx, note.frames))
  }
  let is_hovered = m.hovered_slip == Some(idx)
  let is_editing = m.editing_slip == Some(idx)
  let close_slot : @Ui.ViewNode[CardMsg, @Ui.NoEnv] = if is_hovered {
    @UiNative.pressable(
      on_press=DeleteNote(idx),
      width=16.0,
      height=16.0,
      align=Center,
      justify=Center,
      corner_radius=4.0,
      hover_surface=SubtleCard,
      testid="slip-delete-\{idx}",
      [ink_text("×", 12.5, ink_dim)],
    )
  } else {
    @UiNative.spacer(width=16.0, height=16.0)
  }
  // Outer padding top=5, right=7, bottom=8, left=10; content adds top=2 so
  // text starts at top=7, left=10, right=26 (3 gap + 16 button + 7 right pad)
  // while `×` sits at top=5, right=7.
  let slip = @UiNative.hstack(
    key="slip-\{idx}",
    width=@core.slips_width,
    spacing=3.0,
    align=Start,
    padding=@UiNative.Insets::make(
      top=5.0,
      right=7.0,
      bottom=@core.slip_pad_bottom,
      left=@core.slip_pad_left,
    ),
    class=if is_editing { slip_editing_class } else { slip_surface_class },
    testid="slip-\{idx}",
    [
      @UiNative.vstack(
        width=@core.slip_text_width,
        spacing=@core.slip_quote_gap,
        align=Start,
        padding=@UiNative.Insets::make(top=2.0),
        content,
      ),
      close_slot,
    ],
  )
  @UiNative.on_hover(slip, fn(on) { HoverSlip(idx, on) })
}

///|
/// Pure view for the slips column anchored beside the edge tally.
pub fn slips_view(m : CardModel) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  let notes = m.world.active_stack().notes
  if notes.is_empty() {
    return @UiNative.vstack(width=@core.slips_width, testid="slips-root", [])
  }
  let slip_nodes : Array[@Ui.ViewNode[CardMsg, @Ui.NoEnv]] = []
  for idx in 0..<notes.length() {
    slip_nodes.push(slip_item(m, idx, notes[idx]))
  }
  let list_node = if m.slips_scrolls && m.slips_scroll_h > 0.0 {
    @UiNative.scroll(
      spacing=@core.slips_item_gap,
      width=@core.slips_width,
      height=m.slips_scroll_h,
      testid="slips-scroll",
      slip_nodes,
    )
  } else {
    @UiNative.vstack(
      spacing=@core.slips_item_gap,
      width=@core.slips_width,
      testid="slips-list",
      slip_nodes,
    )
  }
  let clear_row = @UiNative.hstack(
    width=@core.slips_width,
    height=@core.slip_clear_h,
    align=Center,
    padding=@UiNative.Insets::make(right=4.0),
    [
      @UiNative.spacer(grow=true),
      @UiNative.pressable(on_press=RequestClear, testid="slips-clear-btn", [
        ink_text("Clear", 11.0, ink_dim),
      ]),
    ],
  )
  @UiNative.vstack(
    spacing=@core.slip_clear_gap,
    width=@core.slips_width,
    testid="slips-root",
    [list_node, clear_row],
  )
}

///|
/// Edge-tally slips component reusing `CardModel`, `CardMsg`, and `update_model`.
pub fn slips_app(
  emit~ : (Out) -> Unit,
) -> @Ui.UiComp[Unit, CardModel, CardMsg, @Ui.NoEnv] {
  @UiNative.component(
    "SlipsApp",
    init=fn(ctx) { ctx.set(CardModel::new(@core.World::default())) },
    update=fn(ctx, msg) {
      let (next_m, outs) = update_model(ctx.model(), msg)
      for out in outs {
        emit(out)
      }
      ctx.set(next_m)
    },
    view=fn(_ctx, m) { slips_view(m) },
  )
}
