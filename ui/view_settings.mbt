///|
/// Inline Settings panel view (global shortcuts and voice model selection).

///|
fn settings_view(m : CardModel) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  let key_row = fn(
    action : @core.Action,
    title : String,
    subtitle : String,
    testid : String,
  ) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
    let is_rec = m.recording_action == Some(action)
    let label_text = if is_rec {
      "Type shortcut…"
    } else {
      shortcut_display(m.world.config.keys[action.index()])
    }
    settings_row(
      title,
      if is_rec {
        "Esc cancels · ⌫ clears"
      } else {
        subtitle
      },
      @UiNative.pressable(on_press=ToggleRecordShortcut(action), testid~, [
        @UiNative.hstack(
          height=24.0,
          min_width=44.0,
          align=Center,
          justify=Center,
          padding=@UiNative.Insets::make(
            left=if is_rec { 10.0 } else { 8.0 },
            right=if is_rec { 10.0 } else { 8.0 },
          ),
          class=if is_rec {
            "bg-[#FFFFFF1F] rounded-[6px] border border-[#F2F2F08C]"
          } else {
            control_pill_class
          },
          [
            ink_text(
              label_text,
              if is_rec {
                12.0
              } else {
                11.5
              },
              if is_rec {
                ink_primary
              } else {
                ink_key
              },
              weight=Medium,
              testid="\{testid}-label",
            ),
          ],
        ),
      ]),
    )
  }
  let segment = fn(
    value : String,
    text : String,
    idx : Int32,
  ) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
    let selected = m.world.config.voice_model == value
    @UiNative.pressable(
      on_press=SetVoiceModel(value),
      testid="voice-model-seg-\{idx}",
      [
        @UiNative.hstack(
          padding=@UiNative.Insets::make(
            top=4.0,
            right=10.0,
            bottom=4.0,
            left=10.0,
          ),
          class=if selected {
            "bg-[#3A3A3C] rounded-[6px]"
          } else {
            "rounded-[6px]"
          },
          [
            ink_text(
              text,
              12.0,
              if selected {
                ink_primary
              } else {
                ink_tertiary
              },
              weight=Medium,
            ),
          ],
        ),
      ],
    )
  }
  card_root(false, [
    @UiNative.vstack(grow=true, testid="settings-panel", [
      key_row(
        @core.Note,
        "New note",
        "Opens with the current selection",
        "shortcut-rec-note",
      ),
      hairline(),
      key_row(
        @core.Speak,
        "Speak note",
        "Tap to latch, hold to talk",
        "shortcut-rec-speak",
      ),
      hairline(),
      key_row(
        @core.Paste,
        "Paste notes",
        "Restores your clipboard after",
        "shortcut-rec-paste",
      ),
      hairline(),
      key_row(
        @core.Annotate,
        "Annotate screen",
        "Tap to start/stop, hold ⌥ + drag to draw",
        "shortcut-rec-annotate",
      ),
      hairline(),
      key_row(
        @core.Clear,
        "Clear notes",
        "Empties the current queue",
        "shortcut-rec-clear",
      ),
      hairline(),
      settings_row(
        "Voice language",
        match m.world.voice {
          Ready => "Ready · on-device"
          Downloading(pct) => "Downloading… \{pct}%"
          Preparing => "Preparing voice…"
          Unavailable(err) => err
          NotLoaded => "Downloads on first Speak"
        },
        @UiNative.hstack(
          padding=@UiNative.Insets::make(
            top=2.0,
            right=2.0,
            bottom=2.0,
            left=2.0,
          ),
          class="bg-[#FFFFFF0F] rounded-[8px]",
          testid="voice-model-seg",
          [
            segment("parakeet-unified-en-0.6b-int8", "English", 0),
            segment("qwen3-asr-0.6b-int8", "Multilingual", 1),
          ],
        ),
      ),
    ]),
    card_footer(
      m.world,
      false,
      hint("⌘,", "Done", Some(ToggleSettings), "settings-done", fade=m.hints),
    ),
  ])
}
