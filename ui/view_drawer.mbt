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
fn drawer_view(m : CardModel) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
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
  let drawer_kids : Array[@Ui.ViewNode[CardMsg, @Ui.NoEnv]] = [
    @UiNative.hstack(spacing=10.0, align=Center, [
      @UiNative.text_field(
        value=active_name,
        on_edit=fn(s) { RenameStack(s) },
        placeholder="Queue name",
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
      @UiNative.pressable(
        on_press=ToggleDrawerOptions,
        testid="drawer-options-toggle",
        [
          @UiNative.hstack(
            height=22.0,
            min_width=24.0,
            align=Center,
            justify=Center,
            padding=@UiNative.Insets::make(left=6.0, right=6.0),
            class=if m.drawer_options_open {
              "bg-[#3A3A3C] rounded-[6px]"
            } else {
              "bg-[#FFFFFF0D] rounded-[6px]"
            },
            [
              ink_text(
                "⋯",
                13.0,
                if m.drawer_options_open {
                  ink_primary
                } else {
                  ink_tertiary
                },
                weight=Medium,
              ),
            ],
          ),
        ],
      ),
    ]),
  ]
  if m.drawer_options_open {
    drawer_kids.push(
      @UiNative.vstack(spacing=8.0, testid="drawer-options-section", [
        stacks_nav(m.world),
      ]),
    )
  }
  if m.drawer_options_open || !active_prompt.is_empty() {
    drawer_kids.push(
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
    )
  }
  drawer_kids.push(
    @UiNative.scroll(
      height=drawer_notes_height(active_notes),
      testid="stack-notes-scroll",
      note_nodes,
    ),
  )
  let paste_shortcut = shortcut_display(
    m.world.config.keys[@core.Action::Paste.index()],
  )
  let footer_kids : Array[@Ui.ViewNode[CardMsg, @Ui.NoEnv]] = []
  if n_notes > 0 {
    footer_kids.push(
      hint(paste_shortcut, "Paste", Some(RequestPaste), "drawer-paste-btn"),
    )
  }
  footer_kids.push(@UiNative.spacer(grow=true))
  footer_kids.push(hint("Esc", "Close", Some(RequestCancel), "drawer-close"))
  card_root(false, [
    @UiNative.vstack(
      spacing=12.0,
      grow=true,
      testid="stack-drawer",
      drawer_kids,
    ),
    @UiNative.hstack(
      height=24.0,
      spacing=12.0,
      align=Center,
      padding=@UiNative.Insets::make(top=4.0),
      testid="card-footer",
      footer_kids,
    ),
  ])
}
