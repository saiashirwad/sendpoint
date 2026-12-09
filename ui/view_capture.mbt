///|
/// Unified Capture, Recording, Transcribing, and actionable Saved Preview card
/// view.

///|
fn voice_setup_body(voice : @core.Voice) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  let content : Array[@Ui.ViewNode[CardMsg, @Ui.NoEnv]] = match voice {
    Downloading(pct) => {
      let clamped = pct.max(0).min(100)
      let fill_w = (444.0 * clamped.to_double() / 100.0).max(6.0)
      [
        @UiNative.hstack(align=Center, [
          ink_text(
            "Downloading voice model…",
            13.5,
            ink_primary,
            weight=Medium,
            testid="voice-setup-title",
          ),
          @UiNative.spacer(grow=true),
          mono_text("\{clamped}%", 12.0, Secondary, testid="voice-setup-pct"),
        ]),
        @UiNative.hstack(height=4.0, class="bg-[#FFFFFF1A] rounded-[2px]", [
          @UiNative.vstack(
            width=fill_w,
            height=4.0,
            class="bg-[#F2F2F0] rounded-[2px]",
            [],
          ),
          @UiNative.spacer(grow=true),
        ]),
        ink_text(
          "One-time setup · starts recording automatically", 11.5, ink_tertiary,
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
            [
              @UiNative.hstack(
                height=24.0,
                align=Center,
                padding=@UiNative.Insets::make(left=10.0, right=10.0),
                class="bg-[#3A3A3C] rounded-[6px]",
                [
                  ink_text(
                    "Open Mic Settings",
                    12.0,
                    ink_primary,
                    weight=Medium,
                  ),
                ],
              ),
            ],
          ),
        )
      }
      actions.push(
        @UiNative.pressable(on_press=RetryVoice, testid="voice-retry", [
          @UiNative.hstack(
            height=24.0,
            align=Center,
            padding=@UiNative.Insets::make(left=10.0, right=10.0),
            class="bg-[#2C2C2E] rounded-[6px] border border-[#FFFFFF1A]",
            [ink_text("Retry", 12.0, ink_primary, weight=Medium)],
          ),
        ]),
      )
      [
        ink_text(
          reason,
          13.5,
          ink_primary,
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
          ink_primary,
          weight=Medium,
          testid="voice-setup-title",
        ),
        ink_text(
          "One-time on-device setup · starts recording automatically", 11.5, ink_tertiary,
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
  let display = if !note.body.is_empty() {
    note.body
  } else if !note.frames.is_empty() {
    let n = note.frames.length()
    if n == 1 {
      "1 frame saved"
    } else {
      "\{n} frames saved"
    }
  } else {
    "Saved"
  }
  wrap_excerpt_lines(display, preview_chars_per_line, preview_max_lines)
}

///|
/// The transcript, shown in the capsule it was spoken into: the capsule
/// widens to fit up to three lines of plain text, then leaves with the card.
/// Click to edit; no footer, count, status or text animation.
fn preview_capsule_view(note : @core.Note) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  let lines = preview_lines(note)
  let content : Array[@Ui.ViewNode[CardMsg, @Ui.NoEnv]] = []
  for i in 0..<lines.length() {
    content.push(
      ink_text(
        lines[i],
        preview_font_size,
        ink_primary,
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
/// Recording / Transcribing capsule: a quiet label naming the quote and the
/// timer while live. No inner bar, no footer.
fn capsule_view(m : CardModel) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  let (quote, frozen) = match m.world.mode {
    Recording(d, ..) => (d.quote, false)
    Transcribing(d, ..) => (d.quote, true)
    _ => ("", true)
  }
  let kids : Array[@Ui.ViewNode[CardMsg, @Ui.NoEnv]] = []
  if frozen {
    kids.push(
      ink_text(
        "Transcribing",
        12.5,
        ink_capsule,
        weight=Medium,
        flex_shrink=1.0,
        testid="voice-status",
      ),
    )
    kids.push(@UiNative.spacer(grow=true))
  } else {
    kids.push(
      ink_text(
        capsule_label(quote),
        12.5,
        ink_capsule,
        weight=Medium,
        flex_shrink=1.0,
        testid="capsule-label",
      ),
    )
    kids.push(@UiNative.spacer(grow=true))
    let label = m.world.voice.label()
    kids.push(
      if label.is_empty() {
        mono_text(
          @core.elapsed_label(m.world.meter.elapsed_seconds()),
          12.5,
          Primary,
          weight=Medium,
          testid="voice-status",
        )
      } else {
        ink_text(
          label,
          12.5,
          ink_primary,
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
      padding=@UiNative.Insets::make(left=18.0, right=18.0),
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
  let kids : Array[@Ui.ViewNode[CardMsg, @Ui.NoEnv]] = []
  if note_shows_excerpt(draft.quote, m.passage_tie.beside_passage()) {
    kids.push(
      @UiNative.hstack(spacing=12.0, align=Center, testid="excerpt-chip", [
        @UiNative.label(
          single_line_excerpt(draft.quote, 200),
          role=Mono,
          font_size=10.5,
          flex_shrink=1.0,
          class="text-[\{ink_dim}] font-mono",
          testid="excerpt-text",
        ),
        @UiNative.spacer(grow=true),
      ]),
    )
  }
  kids.push(voice_setup_body(m.world.voice))
  kids.push(
    card_footer(
      hint(
        "↩",
        "Type instead",
        Some(EditVoiceSetup),
        "voice-type-instead",
        fade=m.hints,
      ),
    ),
  )
  card_root(kids)
}

///|
fn capture_view(m : CardModel) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  if m.world.mode
    is (Recording(_, ..) | Transcribing(_, ..) | AnnotateTranscribing(..)) {
    return capsule_view(m)
  }
  if shows_note(m.world, m.passage_tie.uses_underline()) {
    return note_view(m)
  }
  match m.world.mode {
    VoicePreview(note, ..) => preview_capsule_view(note)
    VoiceSetup(d, ..) => voice_setup_card_view(m, d)
    _ => card_root([])
  }
}
