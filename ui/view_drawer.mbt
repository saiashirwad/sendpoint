///|
/// Inline collapsible Queue section rendered above the live composer.

///|
fn note_body_height(body : String) -> Double {
  let mut lines : Int32 = 1
  for ch in body {
    if ch == '\n' {
      lines += 1
    }
  }
  let extra_wrap = body.length() / 56
  let total_lines = (lines + extra_wrap).max(1).min(4)
  total_lines.to_double() * 20.0
}

///|
/// Height of the queue's scrolling notes list; shared with panel sizing.
pub fn drawer_notes_height(notes : Array[@core.Note]) -> Double {
  guard !notes.is_empty() else { return 40.0 }
  let mut h = 0.0
  for n in notes {
    h += 24.0 + note_body_height(n.body)
    if !n.quote.is_empty() {
      h += 19.0
    }
    let nf = n.frames.length()
    if nf == 1 {
      h += 128.0
    } else if nf > 1 {
      h += 108.0
    }
  }
  h.min(340.0)
}

///|
/// Total height of the inline Queue header + notes list when expanded above
/// the composer; shared with panel sizing.
pub fn queue_section_height(world : @core.World) -> Double {
  let stack = world.active_stack()
  let mut h = 24.0 + 10.0 + drawer_notes_height(stack.notes) + 12.0
  if has_multiple_active_stacks(world) {
    h += 22.0 + 8.0
  }
  h
}

///|
fn queue_section(m : CardModel) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  let stack = m.world.active_stack()
  let active_notes = stack.notes
  let note_nodes : Array[@Ui.ViewNode[CardMsg, @Ui.NoEnv]] = []
  for idx in 0..<active_notes.length() {
    let note = active_notes[idx]
    let text_col : Array[@Ui.ViewNode[CardMsg, @Ui.NoEnv]] = []
    if !note.quote.is_empty() {
      text_col.push(
        @UiNative.hstack(spacing=8.0, align=Center, [
          mono_text(
            single_line_excerpt(note.quote, 120),
            12.0,
            Secondary,
            flex_shrink=1.0,
            testid="stack-note-quote-\{idx}",
          ),
          @UiNative.spacer(grow=true),
          @UiNative.pressable(
            on_press=DetachNoteExcerpt(idx),
            width=14.0,
            height=14.0,
            align=Center,
            justify=Center,
            testid="stack-note-detach-quote-\{idx}",
            [ink_text("×", 11.5, ink_tertiary)],
          ),
        ]),
      )
    }
    let body_h = note_body_height(note.body)
    text_col.push(
      @UiNative.text_field(
        value=note.body,
        on_edit=fn(s) { EditNote(idx, s) },
        placeholder=if note.frames.is_empty() {
          "(empty note)"
        } else {
          "Add a caption…"
        },
        height=body_h,
        class="text-[14.5px] text-[#F2F2F0]",
        testid="stack-note-body-\{idx}",
      ),
    )
    let total = note.frames.length()
    if total > 0 {
      let tiles : Array[@Ui.ViewNode[CardMsg, @Ui.NoEnv]] = []
      let tile_w = if total == 1 { 156.0 } else { 110.0 }
      let tile_h = if total == 1 { 88.0 } else { 62.0 }
      for j in 0..<total {
        let frame = note.frames[j]
        tiles.push(
          @UiNative.vstack(spacing=3.0, align=Start, [
            @UiNative.pressable(
              on_press=OpenAttachment(frame.path),
              width=tile_w,
              height=tile_h,
              testid="stack-note-frame-open-\{idx}-\{j}",
              [
                @UiNative.custom_view(
                  "attachment-thumb",
                  width=tile_w,
                  height=tile_h,
                  testid="stack-note-thumb-\{idx}-\{j}",
                  props=[("path", @Ui.PropValue::Str(frame.path))],
                ),
              ],
            ),
            @UiNative.hstack(width=tile_w, align=Center, [
              ink_text(
                if !frame.elapsed.is_empty() {
                  "#\{j + 1} · \{frame.elapsed}"
                } else {
                  "#\{j + 1}"
                },
                10.5,
                ink_tertiary,
                testid="stack-note-frame-label-\{idx}-\{j}",
              ),
              @UiNative.spacer(grow=true),
              @UiNative.pressable(
                on_press=DeleteNoteFrame(idx, j),
                width=14.0,
                height=14.0,
                align=Center,
                justify=Center,
                testid="stack-note-frame-delete-\{idx}-\{j}",
                [ink_text("×", 11.5, ink_tertiary)],
              ),
            ]),
          ]),
        )
      }
      let strip_node = if total == 1 {
        @UiNative.hstack(spacing=8.0, align=Start, tiles)
      } else {
        @UiNative.scroll(
          horizontal=true,
          spacing=8.0,
          align=Start,
          height=82.0,
          testid="stack-note-strip-\{idx}",
          tiles,
        )
      }
      let frame_word = if total == 1 { "frame" } else { "frames" }
      text_col.push(
        @UiNative.vstack(
          spacing=4.0,
          align=Stretch,
          padding=@UiNative.Insets::make(top=6.0),
          testid="stack-note-attachment-\{idx}",
          [
            strip_node,
            ink_text(
              "\{total} \{frame_word}",
              11.0,
              ink_tertiary,
              weight=Medium,
            ),
          ],
        ),
      )
    }
    let row = @UiNative.vstack(key="note-\{idx}", [
      hairline(),
      @UiNative.hstack(
        spacing=12.0,
        align=Start,
        padding=@UiNative.Insets::make(top=10.0, bottom=10.0, right=12.0),
        testid="stack-note-\{idx}",
        [
          mono_text("\{idx + 1}", 12.0, Secondary, weight=Medium),
          @UiNative.vstack(
            spacing=3.0,
            grow=true,
            flex_shrink=1.0,
            min_width=0.0,
            text_col,
          ),
          @UiNative.pressable(
            on_press=DeleteNote(idx),
            width=16.0,
            height=20.0,
            align=Center,
            justify=Center,
            testid="stack-note-delete-\{idx}",
            [ink_text("×", 15.0, ink_tertiary)],
          ),
        ],
      ),
    ])
    // Rows fan up from the bottom: the bottom-most row moves first.
    let stagger_idx = (active_notes.length() - 1 - idx).min(
      max_row_stagger_steps,
    )
    note_nodes.push(
      bind_rise(
        row,
        m.deck,
        stagger_idx,
        step_ms=row_stagger_ms,
        dur_ms=row_rise_ms,
        rise_px=row_rise_px,
        reduce=m.reduce_motion,
      ),
    )
  }
  if active_notes.is_empty() {
    note_nodes.push(
      @UiNative.vstack(padding=@UiNative.Insets::make(top=10.0, bottom=10.0), [
        hairline(),
        ink_text(
          "No notes queued yet.",
          13.0,
          ink_tertiary,
          testid="stack-empty-label",
        ),
      ]),
    )
  }
  let n_notes = active_notes.length()
  let note_word = if n_notes == 1 { "note" } else { "notes" }
  let header_kids : Array[@Ui.ViewNode[CardMsg, @Ui.NoEnv]] = [
    ink_text(
      stack.name,
      15.5,
      ink_primary,
      weight=Semibold,
      testid="queue-header-title",
    ),
    ink_text(
      "\{n_notes} \{note_word}",
      12.0,
      ink_tertiary,
      testid="stack-count-label",
    ),
    @UiNative.spacer(grow=true),
  ]
  if n_notes > 0 {
    header_kids.push(
      action_pill("Clear", Some(RequestClear), "queue-clear-btn"),
    )
  }
  let section_kids : Array[@Ui.ViewNode[CardMsg, @Ui.NoEnv]] = [
    @UiNative.hstack(spacing=8.0, align=Center, header_kids),
  ]
  if has_multiple_active_stacks(m.world) {
    section_kids.push(stacks_nav(m.world))
  }
  section_kids.push(
    @UiNative.scroll(
      height=drawer_notes_height(active_notes),
      testid="stack-notes-scroll",
      note_nodes,
    ),
  )
  section_kids.push(hairline())
  @UiNative.vstack(
    key="queue-section",
    spacing=8.0,
    testid="stack-drawer",
    section_kids,
  )
}
