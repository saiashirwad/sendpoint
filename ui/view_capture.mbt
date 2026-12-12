///|
/// Unified Capture, Recording, Transcribing, and actionable Saved Preview card
/// view.

///|
fn voice_setup_body(
  voice : @core.Voice,
  t : Theme,
) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  let k = t.inks()
  let content : Array[@Ui.ViewNode[CardMsg, @Ui.NoEnv]] = match voice {
    Downloading(pct) => {
      let clamped = pct.max(0).min(100)
      let fill_w = (444.0 * clamped.to_double() / 100.0).max(6.0)
      [
        @UiNative.hstack(align=Center, [
          ink_text(
            "Downloading voice model…",
            13.5,
            k.primary,
            weight=Medium,
            testid="voice-setup-title",
          ),
          @UiNative.spacer(grow=true),
          mono_ink("\{clamped}%", 12.0, k.secondary, testid="voice-setup-pct"),
        ]),
        // A graphite fill in a shallow groove.
        @UiNative.hstack(
          height=4.0,
          class="bg-[\{k.rule.set_alpha(0x1F).to_hex()}] rounded-[2px]",
          [
            @UiNative.vstack(
              width=fill_w,
              height=4.0,
              class="bg-[\{k.primary.to_hex()}] rounded-[2px]",
              [],
            ),
            @UiNative.spacer(grow=true),
          ],
        ),
        ink_text(
          "One-time setup · starts recording automatically",
          11.5,
          k.tertiary,
        ),
      ]
    }
    Unavailable(reason) => {
      let actions : Array[@Ui.ViewNode[CardMsg, @Ui.NoEnv]] = []
      if reason.contains("Microphone") {
        actions.push(
          @UiNative.pressable(
            on_press=OpenMicSettings,
            testid="voice-open-mic-settings",
            [keycap("Open Mic Settings", theme=t, size=12.0, height=24.0)],
          ),
        )
      }
      actions.push(
        @UiNative.pressable(on_press=RetryVoice, testid="voice-retry", [
          keycap("Retry", theme=t, size=12.0, height=24.0),
        ]),
      )
      [
        ink_text(
          reason,
          13.5,
          k.primary,
          weight=Medium,
          testid="voice-setup-title",
        ),
        @UiNative.hstack(spacing=8.0, align=Center, actions),
      ]
    }
    _ =>
      [
        ink_text(
          "Preparing voice…",
          13.5,
          k.primary,
          weight=Medium,
          testid="voice-setup-title",
        ),
        ink_text(
          "One-time on-device setup · starts recording automatically",
          11.5,
          k.tertiary,
        ),
      ]
  }
  @UiNative.vstack(
    min_height=64.0,
    grow=true,
    spacing=8.0,
    justify=Center,
    testid="voice-setup-body",
    content,
  )
}

///|
/// Wrapped transcript lines shown in the saved voice preview.
fn preview_lines(note : @core.Note) -> Array[String] {
  let display = if !note.body.is_empty() { note.body } else { "Saved" }
  wrap_excerpt_lines(display, preview_chars_per_line, preview_max_lines)
}

///|
/// The transcript, shown in the capsule it was spoken into: the capsule
/// widens to fit up to three lines of plain text, then leaves with the card.
/// Click to edit; no footer, count, status or text animation.
fn preview_capsule_view(
  note : @core.Note,
  t : Theme,
) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  let k = t.inks()
  let lines = preview_lines(note)
  let content : Array[@Ui.ViewNode[CardMsg, @Ui.NoEnv]] = []
  for i in 0..<lines.length() {
    content.push(
      ink_text(
        lines[i],
        preview_font_size,
        k.primary,
        testid?=if i == 0 { Some("voice-preview-transcript") } else { None },
      ),
    )
  }
  @UiNative.hstack(grow=true, testid="card-root", [
    @UiNative.pressable(
      on_press=EditVoicePreview,
      grow=true,
      testid="voice-preview-edit",
      [
        @UiNative.vstack(
          grow=true,
          spacing=2.0,
          justify=Center,
          padding=@UiNative.Insets::make(left=20.0, right=20.0),
          testid="voice-preview-banner",
          content,
        ),
      ],
    ),
  ])
}

///|
/// Diameter of the crimson sphere in the recording capsule.
let capsule_sphere_d : Double = 11.0

///|
/// Recording / Transcribing capsule: the crimson sphere while the microphone
/// is open (smoked glass, bone type), then a quiet label on clear glass while
/// it transcribes. No inner bar, no footer.
fn capsule_view(m : CardModel) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  let k = m.theme.inks()
  let (quote, frozen) = match m.world.mode {
    Recording(d, ..) => (d.quote(), false)
    Transcribing(d, ..) => (d.quote(), true)
    _ => ("", true)
  }
  let kids : Array[@Ui.ViewNode[CardMsg, @Ui.NoEnv]] = []
  if frozen {
    kids.push(
      ink_text(
        "Transcribing",
        12.5,
        k.secondary,
        weight=Medium,
        flex_shrink=1.0,
        testid="voice-status",
      ),
    )
    kids.push(@UiNative.spacer(grow=true))
  } else {
    kids.push(
      @UiNative.with_opacity(
        sphere(capsule_sphere_d, theme=m.theme),
        @core.voice_dot_opacity(m.world.meter.levels),
      ),
    )
    kids.push(
      ink_text(
        capsule_label(quote),
        12.5,
        k.act.set_alpha(0xCC),
        weight=Medium,
        flex_shrink=1.0,
        testid="capsule-label",
      ),
    )
    kids.push(@UiNative.spacer(grow=true))
    let label = m.world.voice.label()
    kids.push(
      if label.is_empty() {
        mono_ink(
          @core.elapsed_label(m.world.meter.elapsed_seconds()),
          12.5,
          k.act,
          testid="voice-status",
        )
      } else {
        ink_text(
          label,
          12.5,
          k.act,
          weight=Medium,
          flex_shrink=1.0,
          testid="voice-status",
        )
      },
    )
  }
  // The capsule carries `voice-wave` for smoke checks.
  @UiNative.hstack(grow=true, testid="voice-wave", [
    @UiNative.hstack(
      spacing=10.0,
      align=Center,
      padding=@UiNative.Insets::make(
        left=if frozen { 18.0 } else { 15.0 },
        right=18.0,
      ),
      grow=true,
      testid="card-root",
      kids,
    ),
  ])
}

///|
/// Fallback voice-setup card when there is no passage bounds or the voice
/// model is unavailable (carries progress bar, Retry, and Open Mic Settings).
fn voice_setup_card_view(
  m : CardModel,
  draft : @core.Draft,
) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  let k = m.theme.inks()
  let kids : Array[@Ui.ViewNode[CardMsg, @Ui.NoEnv]] = []
  if note_shows_excerpt(
      excerpt_line(draft.quote(), draft.element()),
      m.passage_tie.beside_passage(),
    ) {
    kids.push(
      @UiNative.hstack(spacing=12.0, align=Center, testid="excerpt-chip", [
        @UiNative.label(
          single_line_excerpt(excerpt_line(draft.quote(), draft.element()), 200),
          role=Mono,
          font_size=10.5,
          flex_shrink=1.0,
          class="text-[\{k.tertiary.to_hex()}] font-mono",
          testid="excerpt-text",
        ),
        @UiNative.spacer(grow=true),
      ]),
    )
  }
  kids.push(voice_setup_body(m.world.voice, m.theme))
  kids.push(
    card_footer(
      hint(
        "↩",
        "Type instead",
        Some(EditVoiceSetup),
        "voice-type-instead",
        theme=m.theme,
        fade=m.hints,
      ),
    ),
  )
  card_root(kids)
}

///|
fn capture_view(m : CardModel) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  if m.world.mode is (Recording(_, ..) | Transcribing(_, ..)) {
    return capsule_view(m)
  }
  if shows_note(m.world, m.passage_tie.uses_underline()) {
    return note_view(m)
  }
  match m.world.mode {
    VoicePreview(..) if m.world.preview_note() is Some(note) =>
      preview_capsule_view(note, m.theme)
    VoiceSetup(d, ..) => voice_setup_card_view(m, d)
    _ => card_root([])
  }
}
