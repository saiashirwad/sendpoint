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
  wrap_excerpt_lines(display, 54, 3)
}

///|
/// Number of words that rise in for `note`'s preview.
fn preview_word_count(note : @core.Note) -> Int32 {
  let mut n : Int32 = 0
  for line in preview_lines(note) {
    for part in line.split(" ") {
      if !part.is_empty() {
        n += 1
      }
    }
  }
  n
}

///|
fn voice_preview_body(
  m : CardModel,
  note : @core.Note,
) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  let content : Array[@Ui.ViewNode[CardMsg, @Ui.NoEnv]] = []
  // Words rise into place one at a time in reading order. Each word after the
  // first on a line carries its leading space, so a line reads as its text.
  let mut word_idx : Int32 = 0
  let lines = preview_lines(note)
  for i in 0..<lines.length() {
    let words : Array[@Ui.ViewNode[CardMsg, @Ui.NoEnv]] = []
    let mut first = true
    for part in lines[i].split(" ") {
      let w = part.to_owned()
      if w.is_empty() {
        continue
      }
      let shown = if first { w } else { " \{w}" }
      first = false
      words.push(
        bind_rise(
          ink_text(shown, 14.5, ink_primary),
          m.reveal,
          word_idx,
          step_ms=word_stagger_ms,
          dur_ms=word_rise_ms,
          rise_px=word_rise_px,
          reduce=m.reduce_motion,
        ),
      )
      word_idx += 1
    }
    content.push(
      @UiNative.hstack(
        align=Center,
        key="preview-line-\{i}",
        testid?=if i == 0 { Some("voice-preview-transcript") } else { None },
        words,
      ),
    )
  }
  if !note.frames.is_empty() {
    let shown = if note.frames.length() > 4 { 4 } else { note.frames.length() }
    let thumbs : Array[@Ui.ViewNode[CardMsg, @Ui.NoEnv]] = []
    for j in 0..<shown {
      thumbs.push(
        @UiNative.custom_view(
          "attachment-thumb",
          width=72.0,
          height=44.0,
          testid="voice-preview-thumb-\{j}",
          props=[("path", @Ui.PropValue::Str(note.frames[j].path))],
        ),
      )
    }
    content.push(
      @UiNative.hstack(
        spacing=6.0,
        align=Center,
        padding=@UiNative.Insets::make(top=6.0),
        thumbs,
      ),
    )
  }
  @UiNative.pressable(on_press=EditVoicePreview, testid="voice-preview-edit", [
    @UiNative.vstack(
      min_height=64.0,
      grow=true,
      spacing=2.0,
      justify=Start,
      testid="voice-preview-banner",
      content,
    ),
  ])
}

///|
fn capture_view(m : CardModel) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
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
    Recording(_, ..) => kids.push(voice_ribbon(m.world.meter, false))
    Transcribing(_, ..) | AnnotateTranscribing(..) =>
      kids.push(voice_ribbon(m.world.meter, true))
    VoicePreview(note, ..) => kids.push(voice_preview_body(m, note))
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
