///|
/// Inline Stack Drawer view (rename stack, edit prompt, manage notes).

///|
/// Height of the drawer's scrolling notes list; shared with panel sizing.
pub fn drawer_notes_height(notes : Array[@core.Note]) -> Double {
  guard !notes.is_empty() else { return 40.0 }
  let mut h = 0.0
  for n in notes {
    h += if n.quote.is_empty() { 43.0 } else { 62.0 }
  }
  h.min(248.0)
}

///|
fn drawer_view(
  m : CardModel,
  draft : @core.Draft,
) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  let stack = m.world.active_stack()
  let active_name = stack.name
  let active_prompt = stack.prompt
  let active_notes = stack.notes
  let note_nodes : Array[@Ui.ViewNode[CardMsg, @Ui.NoEnv]] = []
  for idx in 0..<active_notes.length() {
    let note = active_notes[idx]
    let text_col : Array[@Ui.ViewNode[CardMsg, @Ui.NoEnv]] = []
    if !note.quote.is_empty() {
      text_col.push(
        mono_text(
          single_line_excerpt(note.quote, 120),
          12.0,
          Secondary,
          flex_shrink=1.0,
          testid="stack-note-quote-\{idx}",
        ),
      )
    }
    text_col.push(
      @UiNative.text_field(
        value=note.body,
        on_edit=fn(s) { EditNote(idx, s) },
        placeholder="(empty note)",
        height=20.0,
        class="text-[14.5px] text-[#F2F2F0]",
        testid="stack-note-body-\{idx}",
      ),
    )
    note_nodes.push(
      @UiNative.vstack(key="note-\{idx}", [
        hairline(),
        @UiNative.hstack(
          spacing=12.0,
          align=Start,
          padding=@UiNative.Insets::make(top=11.0, bottom=11.0),
          testid="stack-note-\{idx}",
          [
            mono_text("\{idx + 1}", 12.0, Secondary, weight=Medium),
            @UiNative.vstack(spacing=3.0, grow=true, flex_shrink=1.0, text_col),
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
      ]),
    )
  }
  if active_notes.is_empty() {
    note_nodes.push(
      @UiNative.vstack(padding=@UiNative.Insets::make(top=11.0, bottom=11.0), [
        hairline(),
        ink_text(
          "No notes in \{active_name} yet.",
          13.0,
          ink_tertiary,
          testid="stack-empty-label",
        ),
      ]),
    )
  }
  let n_notes = active_notes.length()
  let note_word = if n_notes == 1 { "note" } else { "notes" }
  card_root(false, [
    @UiNative.vstack(spacing=14.0, testid="stack-drawer", [
      @UiNative.hstack(spacing=12.0, align=Center, [
        @UiNative.text_field(
          value=active_name,
          on_edit=fn(s) { RenameStack(s) },
          placeholder="Stack name",
          grow=true,
          height=22.0,
          class="text-[17px] font-semibold text-[#F2F2F0]",
          testid="stack-title-input",
        ),
        ink_text(
          "\{n_notes} \{note_word}",
          12.0,
          ink_tertiary,
          testid="stack-count-label",
        ),
      ]),
      @UiNative.vstack(spacing=4.0, [
        ink_text("Paste prompt", 11.5, ink_tertiary, weight=Medium),
        @UiNative.hstack(
          align=Center,
          padding=@UiNative.Insets::make(
            top=7.0,
            right=10.0,
            bottom=7.0,
            left=10.0,
          ),
          class="bg-[#FFFFFF0D] rounded-[8px]",
          testid="stack-prompt-row",
          [
            @UiNative.text_field(
              value=active_prompt,
              on_edit=fn(s) { SetStackPrompt(s) },
              placeholder="Optional header when pasting \{active_name}",
              grow=true,
              height=18.0,
              class="text-[13px] text-[#B4B4B0]",
              testid="stack-prompt-input",
            ),
          ],
        ),
      ]),
      @UiNative.scroll(
        height=drawer_notes_height(active_notes),
        testid="stack-notes-scroll",
        note_nodes,
      ),
    ]),
    @UiNative.vstack(grow=true, spacing=10.0, [
      hairline(),
      note_editor(m, draft.body, "Add a note to \{active_name}…", true, 22.0),
    ]),
    card_footer(
      m.world,
      true,
      hint("Esc", "Close", Some(RequestCancel), "drawer-close"),
    ),
  ])
}
