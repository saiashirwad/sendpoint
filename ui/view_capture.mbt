///|
/// Unified Capture, Queue-above-Composer, Recording, Transcribing, and
/// actionable Saved Preview card view.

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
/// timer while live. The voice itself is the host's aurora tint, ring and
/// glow on the capsule; no inner bar, no footer.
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
          format_elapsed(m.world.meter),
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
  // The whole capsule is the voice (the host colours it), so it carries
  // the `voice-wave` testid the smoke checks look for.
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
fn capture_view(m : CardModel) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  if m.world.mode
    is (Recording(_, ..) | Transcribing(_, ..) | AnnotateTranscribing(..)) {
    return capsule_view(m)
  }
  if m.world.mode is VoicePreview(note, ..) {
    return preview_capsule_view(note)
  }
  let (draft, editable, queue_open) : (@core.Draft, Bool, Bool) = match
    m.world.mode {
    Drafting(d, queue_open~, ..) => (d, true, queue_open)
    VoiceSetup(d, ..) | Recording(d, ..) | Transcribing(d, ..) =>
      (d, false, false)
    VoicePreview(note, ..) =>
      (
        @core.Draft::new(
          quote=note.quote,
          body=note.body,
          frames=note.frames,
          contact_sheet=note.contact_sheet,
        ),
        false,
        false,
      )
    _ => (@core.Draft::new(quote="", body=""), false, false)
  }
  let kids : Array[@Ui.ViewNode[CardMsg, @Ui.NoEnv]] = []
  if queue_open {
    kids.push(queue_section(m))
  }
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
  match m.world.mode {
    VoiceSetup(_, ..) => kids.push(voice_setup_body(m.world.voice))
    _ =>
      kids.push(
        @UiNative.vstack(key="composer-body", grow=true, [
          note_editor(m, draft.body, "Add a note…", editable, 64.0),
        ]),
      )
  }
  let status = match m.world.mode {
    Recording(_, ..) => {
      let label = m.world.voice.label()
      let red = @UiNative.bind_scale(dot("bg-[\{accent_hex}]"), fn() {
        m.pulse.get()
      })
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
    VoiceSetup(_, ..) =>
      hint(
        "↩",
        "Type instead",
        Some(EditVoiceSetup),
        "voice-type-instead",
        fade=m.hints,
      )
    Transcribing(_, ..) | AnnotateTranscribing(..) =>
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
    VoicePreview(_, ..) =>
      @UiNative.hstack(spacing=10.0, align=Center, [
        @UiNative.pressable(
          on_press=EditVoicePreview,
          testid="voice-preview-edit-hint",
          [
            ink_text(
              "Saved · Click to edit",
              12.0,
              ink_tertiary,
              weight=Medium,
              testid="voice-status",
            ),
          ],
        ),
        @UiNative.pressable(
          on_press=DiscardVoicePreview,
          width=18.0,
          height=18.0,
          align=Center,
          justify=Center,
          testid="voice-preview-discard",
          [ink_text("×", 14.0, ink_tertiary)],
        ),
      ])
    _ => {
      let can_paste = !m.world.active_stack().notes.is_empty() ||
        draft.has_content()
      let paste_sc = shortcut_display(
        m.world.config.keys[@core.Action::Paste.index()],
      )
      let right_kids : Array[@Ui.ViewNode[CardMsg, @Ui.NoEnv]] = []
      if can_paste {
        right_kids.push(
          hint(
            paste_sc,
            "Paste",
            Some(RequestPaste),
            "drawer-paste-btn",
            fade=m.hints,
          ),
        )
      }
      right_kids.push(
        hint("↩", "Save", Some(RequestCommit), "save-hint", fade=m.hints),
      )
      @UiNative.hstack(spacing=10.0, align=Center, right_kids)
    }
  }
  let interactive_queue = match m.world.mode {
    Recording(_, ..) | Transcribing(_, ..) | AnnotateTranscribing(..) => false
    _ => true
  }
  kids.push(card_footer(m.world, true, status, interactive_queue~))
  card_root(false, kids)
}
