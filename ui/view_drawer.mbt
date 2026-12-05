///|
/// Inline Stack Drawer view (rename stack, edit prompt, manage notes).

///|
/// Extract `(spoken_text, attachment_suffix, open_path, thumb_paths)` from a note body.
fn parse_note_attachment(
  body : String,
) -> (String, String, String, Array[String]) {
  let cs_marker = "Contact sheet:"
  if body[:].find(cs_marker) is Some(idx) {
    let spoken = body[:].clamped_view(start=0, end=idx).trim().to_owned()
    let suffix = body[:].clamped_view(start=idx).trim().to_owned()
    let lines : Array[StringView] = suffix[:].split("\n").collect()
    let cs_path = if lines.length() > 0 {
      lines[0].clamped_view(start=cs_marker.length()).trim().to_owned()
    } else {
      ""
    }
    let thumbs : Array[String] = []
    let dash_sep = " — "
    for i in 1..<lines.length() {
      let ln = lines[i].trim()
      if ln.has_prefix("- #") {
        if ln.find(dash_sep) is Some(d_idx) {
          let fpath = ln
            .clamped_view(start=d_idx + dash_sep.length())
            .trim()
            .to_owned()
          if !fpath.is_empty() {
            thumbs.push(fpath)
          }
        }
      }
    }
    if thumbs.is_empty() && !cs_path.is_empty() {
      thumbs.push(cs_path)
    }
    return (spoken, suffix, cs_path, thumbs)
  }
  let img_marker = "![Annotation]("
  if body[:].find(img_marker) is Some(idx) {
    let spoken = body[:].clamped_view(start=0, end=idx).trim().to_owned()
    let suffix = body[:].clamped_view(start=idx).trim().to_owned()
    let after = suffix[:].clamped_view(start=img_marker.length())
    let path = match after.find(")") {
      Some(end_idx) =>
        after.clamped_view(start=0, end=end_idx).trim().to_owned()
      None => ""
    }
    let thumbs = if path.is_empty() { [] } else { [path] }
    return (spoken, suffix, path, thumbs)
  }
  (body, "", "", [])
}

///|
/// Height of the drawer's scrolling notes list; shared with panel sizing.
pub fn drawer_notes_height(notes : Array[@core.Note]) -> Double {
  guard !notes.is_empty() else { return 40.0 }
  let mut h = 0.0
  for n in notes {
    let (_, _, _, thumbs) = parse_note_attachment(n.body)
    h += if n.quote.is_empty() { 43.0 } else { 62.0 }
    if thumbs.length() == 1 {
      h += 116.0
    } else if thumbs.length() > 1 {
      h += 96.0
    }
  }
  h.min(420.0)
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
    let (spoken, suffix, open_path, thumbs) = parse_note_attachment(note.body)
    text_col.push(
      @UiNative.text_field(
        value=spoken,
        on_edit=fn(s) {
          let next_body = if suffix.is_empty() {
            s
          } else if s.trim().is_empty() {
            suffix
          } else {
            "\{s}\n\n\{suffix}"
          }
          EditNote(idx, next_body)
        },
        placeholder=if thumbs.is_empty() {
          "(empty note)"
        } else {
          "Add a caption…"
        },
        height=20.0,
        class="text-[14.5px] text-[#F2F2F0]",
        testid="stack-note-body-\{idx}",
      ),
    )
    if !thumbs.is_empty() {
      let total = thumbs.length()
      let tiles : Array[@Ui.ViewNode[CardMsg, @Ui.NoEnv]] = []
      if total == 1 {
        tiles.push(
          @UiNative.custom_view(
            "attachment-thumb",
            width=144.0,
            height=88.0,
            testid="stack-note-thumb-\{idx}-0",
            props=[("path", @Ui.PropValue::Str(thumbs[0]))],
          ),
        )
      } else {
        let shown = if total > 4 { 4 } else { total }
        for j in 0..<shown {
          tiles.push(
            @UiNative.custom_view(
              "attachment-thumb",
              width=106.0,
              height=66.0,
              testid="stack-note-thumb-\{idx}-\{j}",
              props=[("path", @Ui.PropValue::Str(thumbs[j]))],
            ),
          )
        }
        if total > 4 {
          tiles.push(
            @UiNative.hstack(
              width=38.0,
              height=66.0,
              align=Center,
              justify=Center,
              class=control_pill_class,
              [ink_text("+\{total - 4}", 12.0, ink_tertiary, weight=Medium)],
            ),
          )
        }
      }
      let badge_label = if total > 1 {
        "\{total} frames ↗"
      } else {
        "Screenshot ↗"
      }
      text_col.push(
        @UiNative.pressable(
          on_press=OpenAttachment(open_path),
          testid="stack-note-attachment-\{idx}",
          [
            @UiNative.vstack(
              spacing=5.0,
              align=Start,
              padding=@UiNative.Insets::make(top=6.0),
              [
                @UiNative.hstack(spacing=6.0, align=Center, tiles),
                ink_text(badge_label, 11.5, ink_tertiary, weight=Medium),
              ],
            ),
          ],
        ),
      )
    }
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
              control_pill_active_class
            } else {
              control_pill_class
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
