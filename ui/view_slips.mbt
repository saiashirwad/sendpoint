///|
/// Edge-tally slips: a vertical column of note cards unfurled to the left of
/// the tally tab, replacing the inline queue drawer. Reuses `CardModel`,
/// `CardMsg`, and `update_model`.

///|
/// How strongly a slip's `×` shows while the slip is not hovered: there to
/// find and click, quieter than the note.
let slip_delete_rest_opacity : Double = 0.6

///|
/// Corner radius of a slip's ceramic card.
let slip_radius : Double = 15.0

///|
/// One slip card for note `idx`: optional truncated mono excerpt, editable
/// wrapping body, and a top-right `×` that is always there: soft at rest,
/// full while the slip is hovered.
fn slip_item(
  m : CardModel,
  idx : Int32,
  note : @core.Note,
) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  let k = m.theme.inks()
  let content : Array[@Ui.ViewNode[CardMsg, @Ui.NoEnv]] = []
  if !excerpt_line(note.quote(), note.element()).is_empty() {
    content.push(
      @UiNative.hstack(
        width=@core.slip_text_width,
        height=@core.slip_quote_h,
        align=Center,
        [
          @UiNative.label(
            single_line_excerpt(excerpt_line(note.quote(), note.element()), 200),
            role=Mono,
            font_size=10.0,
            flex_shrink=1.0,
            max_width=@core.slip_text_width,
            class="text-[10px] text-[\{k.tertiary.to_hex()}] font-mono",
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
      placeholder="(empty note)",
      width=@core.slip_text_width,
      height=body_h,
      class="text-[12.5px] font-normal text-[\{k.primary.to_hex()}]",
      testid="slip-body-\{idx}",
    ),
  )
  let is_hovered = m.hovered_slip == Some(idx)
  let is_editing = m.editing_slip == Some(idx)
  let close_slot = @UiNative.with_opacity(
    @UiNative.pressable(
      on_press=DeleteNote(idx),
      width=16.0,
      height=16.0,
      align=Center,
      justify=Center,
      corner_radius=4.0,
      hover_surface=SubtleCard,
      testid="slip-delete-\{idx}",
      [ink_text("×", 12.5, k.tertiary)],
    ),
    if is_hovered {
      1.0
    } else {
      slip_delete_rest_opacity
    },
  )
  // Outer padding top=8, right=7; content adds top=2 so text starts at
  // `slip_pad_top`, `slip_pad_left` in from the edge, right=26 (3 gap + 16
  // button + 7 right pad) while `×` sits at top=8, right=7, inside the lip.
  let slip = @UiNative.hstack(
    width=@core.slips_width,
    spacing=3.0,
    align=Start,
    padding=@UiNative.Insets::make(
      top=@core.slip_pad_top - 2.0,
      right=7.0,
      bottom=@core.slip_pad_bottom,
      left=@core.slip_pad_left,
    ),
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
  @UiNative.on_hover(
    on_glass(
      slip,
      theme=m.theme,
      radius=slip_radius,
      lit=is_editing,
      shadow=true,
      width=@core.slips_width,
      height=@core.slip_height(note),
      key="slip-\{idx}",
    ),
    fn(on) { HoverSlip(idx, on) },
  )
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
    [
      @UiNative.spacer(grow=true),
      smoke_pill(
        "Clear",
        RequestClear,
        theme=m.theme,
        testid="slips-clear-btn",
        height=@core.slip_clear_h,
      ),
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
