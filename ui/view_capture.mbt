///|
/// Capture, Recording, and Transcribing unified card view.

///|
fn voice_setup_body(voice : @core.Voice) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  let content : Array[@Ui.ViewNode[CardMsg, @Ui.NoEnv]] = match voice {
    Downloading(pct) => {
      let clamped = pct.max(0).min(100)
      let fill_w = (424.0 * clamped.to_double() / 100.0).max(6.0)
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
fn preview_display_text(body : String) -> String {
  let markers = ["Contact sheet:", "![Annotation]("]
  for marker in markers {
    if body[:].find(marker) is Some(idx) {
      let before = body[:].clamped_view(start=0, end=idx).trim().to_owned()
      let suffix = if marker == "Contact sheet:" {
        "Recording"
      } else {
        "Screenshot"
      }
      if before.is_empty() {
        return "\{suffix} saved"
      } else {
        return "\{before} · \{suffix}"
      }
    }
  }
  body
}

///|
fn capture_view(m : CardModel) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  let (draft, editable) : (@core.Draft, Bool) = match m.world.mode {
    Drafting(d, ..) => (d, true)
    VoiceSetup(d, ..)
    | Recording(d, ..)
    | Transcribing(d, ..)
    | VoicePreview(d, ..) => (d, false)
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
    VoiceSetup(_, ..) =>
      hint("↩", "Type instead", Some(EditVoiceSetup), "voice-type-instead")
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
      @UiNative.hstack(spacing=7.0, align=Center, [
        dot("bg-[#30D158]"),
        ink_text(
          "Saved",
          12.0,
          ink_primary,
          weight=Medium,
          testid="voice-status",
        ),
      ])
    _ => hint("↩", "Save", Some(RequestCommit), "save-hint")
  }
  match m.world.mode {
    VoiceSetup(_, ..) => kids.push(voice_setup_body(m.world.voice))
    Recording(_, ..) => kids.push(waveform(m.world.meter, false))
    Transcribing(_, ..) | AnnotateTranscribing(..) =>
      kids.push(waveform(m.world.meter, true))
    VoicePreview(d, ..) => {
      let wrapped = wrap_excerpt_lines(preview_display_text(d.body), 52, 3)
      let line_nodes : Array[@Ui.ViewNode[CardMsg, @Ui.NoEnv]] = []
      for i in 0..<wrapped.length() {
        if i == 0 {
          line_nodes.push(
            ink_text(
              wrapped[i],
              14.5,
              ink_primary,
              testid="voice-preview-transcript",
            ),
          )
        } else {
          line_nodes.push(ink_text(wrapped[i], 14.5, ink_primary))
        }
      }
      kids.push(
        @UiNative.vstack(
          min_height=64.0,
          grow=true,
          spacing=2.0,
          justify=Start,
          testid="voice-preview-banner",
          line_nodes,
        ),
      )
    }
    _ => kids.push(note_editor(m, draft.body, "Add a note…", editable, 64.0))
  }
  let interactive_queue = match m.world.mode {
    Recording(_, ..)
    | Transcribing(_, ..)
    | AnnotateTranscribing(..)
    | VoicePreview(_, ..) => false
    _ => true
  }
  kids.push(card_footer(m.world, true, status, interactive_queue~))
  card_root(false, kids)
}
