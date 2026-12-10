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
    // One raised key per key of the shortcut; an unset one is a recessed
    // well reading "off", and the recorder is a lit well.
    let control : @Ui.ViewNode[CardMsg, @Ui.NoEnv] = match
      (is_rec, m.world.config.keys[action.index()]) {
      (true, _) =>
        keycap(
          "Type shortcut…",
          size=12.0,
          material=Well,
          lit=true,
          height=22.0,
          testid="\{testid}-label",
        )
      (false, None) =>
        keycap(
          "off",
          ink=ink_tertiary,
          material=Well,
          height=22.0,
          testid="\{testid}-label",
        )
      (false, Some(sc)) => {
        let keys = shortcut_keys(sc)
        @UiNative.hstack(
          spacing=4.0,
          align=Center,
          keys.mapi(fn(i, k) {
            keycap(k, size=12.0, height=22.0, testid="\{testid}-key-\{i}")
          }),
        )
      }
    }
    settings_row(
      title,
      if is_rec {
        "Esc cancels · ⌫ clears"
      } else {
        subtitle
      },
      @UiNative.pressable(on_press=ToggleRecordShortcut(action), testid~, [
        control,
      ]),
    )
  }
  // The model track: a recessed well; the chosen model is a raised key
  // carrying the crimson sphere.
  let seg_w = 92.0
  let seg_h = 22.0
  let segment = fn(
    value : String,
    text : String,
    idx : Int32,
  ) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
    let selected = m.world.config.voice_model == value
    let label = @UiNative.hstack(
      spacing=6.0,
      align=Center,
      justify=Center,
      grow=true,
      if selected {
        [sphere(7.0), ink_text(text, 12.0, ink_primary, weight=Medium)]
      } else {
        [ink_text(text, 12.0, ink_tertiary, weight=Medium)]
      },
    )
    @UiNative.pressable(
      on_press=SetVoiceModel(value),
      testid="voice-model-seg-\{idx}",
      [
        if selected {
          on_glass(label, width=seg_w, height=seg_h, radius=6.0, material=Key)
        } else {
          @UiNative.hstack(width=seg_w, height=seg_h, [label])
        },
      ],
    )
  }
  card_root([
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
      settings_row(
        "Dictate",
        "Hold to type speech into any app",
        @UiNative.pressable(on_press=ToggleDictate, testid="dictate-toggle", [
          match m.world.config.dictate {
            Some(key) =>
              keycap(
                key.label(),
                size=12.0,
                height=22.0,
                testid="dictate-toggle-label",
              )
            None =>
              keycap(
                "off",
                ink=ink_tertiary,
                material=Well,
                height=22.0,
                testid="dictate-toggle-label",
              )
          },
        ]),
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
        on_glass(
          @UiNative.hstack(
            padding=@UiNative.Insets::make(
              top=3.0,
              right=3.0,
              bottom=3.0,
              left=3.0,
            ),
            [
              segment("parakeet-unified-en-0.6b-int8", "English", 0),
              segment("qwen3-asr-0.6b-int8", "Multilingual", 1),
            ],
          ),
          width=2.0 * seg_w + 6.0,
          height=seg_h + 6.0,
          radius=8.5,
          material=Well,
          testid="voice-model-seg",
        ),
      ),
    ]),
    card_footer(
      hint("⌘,", "Done", Some(ToggleSettings), "settings-done", fade=m.hints),
    ),
  ])
}
