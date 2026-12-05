///|
/// Capture, Recording, and Transcribing unified card view.

///|
fn capture_view(m : CardModel) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  let (draft, editable) : (@core.Draft, Bool) = match m.world.mode {
    Drafting(d, ..) => (d, true)
    Recording(d, ..) | Transcribing(d, ..) => (d, false)
    _ => (@core.Draft::new(quote="", body=""), false)
  }
  let kids : Array[@Ui.ViewNode[CardMsg, @Ui.NoEnv]] = []
  if !draft.quote.is_empty() {
    let row : Array[@Ui.ViewNode[CardMsg, @Ui.NoEnv]] = [
      mono_text(
        single_line_excerpt(draft.quote, 200),
        12.0,
        Secondary,
        flex_shrink=1.0,
        testid="excerpt-text",
      ),
      @UiNative.spacer(grow=true),
    ]
    if editable {
      row.push(
        @UiNative.pressable(
          on_press=DetachExcerpt,
          width=16.0,
          height=16.0,
          align=Center,
          justify=Center,
          testid="detach-excerpt",
          [ink_text("×", 13.0, ink_tertiary)],
        ),
      )
    }
    kids.push(
      @UiNative.hstack(spacing=12.0, align=Center, testid="excerpt-chip", row),
    )
  } else if !draft.detached_quote.is_empty() && editable {
    kids.push(
      @UiNative.hstack(align=Center, [
        @UiNative.pressable(
          on_press=ReattachExcerpt,
          testid="restore-excerpt",
          [ink_text("+ Quote selection", 12.0, ink_tertiary, weight=Medium)],
        ),
        @UiNative.spacer(grow=true),
      ]),
    )
  }
  let status = match m.world.mode {
    Recording(_, ..) => {
      let label = m.world.voice.label()
      let red = @UiNative.bind_scale(dot("bg-[#FF5A4E]"), fn() { m.pulse.get() })
      @UiNative.hstack(spacing=7.0, align=Center, [
        red,
        if label.is_empty() {
          mono_text(
            format_elapsed(m.world.meter),
            12.0,
            Primary,
            weight=Medium,
            testid="voice-status",
          )
        } else {
          ink_text(
            label,
            12.0,
            ink_primary,
            weight=Medium,
            testid="voice-status",
          )
        },
      ])
    }
    Transcribing(_, ..) =>
      @UiNative.hstack(spacing=7.0, align=Center, [
        dot("bg-[#8E8E8A]"),
        ink_text(
          "Transcribing",
          12.0,
          ink_tertiary,
          weight=Medium,
          testid="voice-status",
        ),
      ])
    _ => hint("↩", "Save", Some(RequestCommit), "save-hint")
  }
  match m.world.mode {
    Recording(_, ..) => kids.push(waveform(m.world.meter, false))
    Transcribing(_, ..) => kids.push(waveform(m.world.meter, true))
    _ => kids.push(note_editor(m, draft.body, "Add a note…", editable, 64.0))
  }
  kids.push(card_footer(m.world, true, status))
  card_root(false, kids)
}
