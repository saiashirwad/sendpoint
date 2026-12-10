///|
/// Inline Settings panel view (global shortcuts and voice model selection).

///|
fn settings_view(m : CardModel) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  let t = m.theme
  let k = t.inks()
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
      (is_rec, m.world.record.config.key(action)) {
      (true, _) =>
        keycap(
          theme=t,
          "Type shortcut…",
          size=12.0,
          material=Well,
          lit=true,
          height=22.0,
          testid="\{testid}-label",
        )
      (false, None) =>
        keycap(
          theme=t,
          "off",
          ink=k.tertiary,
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
            keycap(
              k,
              theme=t,
              size=12.0,
              height=22.0,
              testid="\{testid}-key-\{i}",
            )
          }),
        )
      }
    }
    settings_row(
      theme=t,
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
    value : @core.VoiceModel,
    text : String,
    idx : Int32,
  ) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
    let selected = m.world.record.config.voice_model == value
    // The sphere is always there, lit only on the chosen model, so the label
    // keeps its nodes when the choice moves.
    let label = @UiNative.hstack(
      spacing=6.0,
      align=Center,
      justify=Center,
      grow=true,
      [
        @UiNative.with_opacity(
          sphere(7.0, theme=t),
          if selected {
            1.0
          } else {
            0.0
          },
        ),
        ink_text(
          text,
          12.0,
          if selected {
            k.primary
          } else {
            k.tertiary
          },
          weight=Medium,
        ),
      ],
    )
    track_segment(
      label,
      selected~,
      on_press=SetVoiceModel(value),
      theme=t,
      width=seg_w,
      height=seg_h,
      testid="voice-model-seg-\{idx}",
    )
  }
  // A labelled track (Appearance, Second tap): the chosen segment is a
  // raised key in a recessed well.
  let look_seg_w = 72.0
  let text_segment = fn(
    text : String,
    selected : Bool,
    on_press : CardMsg,
    testid : String,
  ) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
    let label = @UiNative.hstack(align=Center, justify=Center, grow=true, [
      ink_text(
        text,
        12.0,
        if selected {
          k.primary
        } else {
          k.tertiary
        },
        weight=Medium,
        testid="\{testid}-label",
      ),
    ])
    track_segment(
      label,
      selected~,
      on_press~,
      theme=t,
      width=look_seg_w,
      height=seg_h,
      testid~,
    )
  }
  let text_track = fn(
    segments : Array[@Ui.ViewNode[CardMsg, @Ui.NoEnv]],
    testid : String,
  ) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
    on_glass(
      theme=t,
      @UiNative.hstack(
        padding=@UiNative.Insets::make(top=3.0, right=3.0, bottom=3.0, left=3.0),
        segments,
      ),
      width=segments.length().to_double() * look_seg_w + 6.0,
      height=seg_h + 6.0,
      radius=8.5,
      material=Well,
      testid~,
    )
  }
  let config = m.world.record.config
  card_root([
    @UiNative.vstack(grow=true, testid="settings-panel", [
      key_row(
        @core.Note,
        "New note",
        "Opens with the current selection",
        "shortcut-rec-note",
      ),
      hairline(theme=t),
      key_row(
        @core.Speak,
        "Speak note",
        "Tap to latch, hold to talk",
        "shortcut-rec-speak",
      ),
      hairline(theme=t),
      settings_row(
        theme=t,
        "Talk",
        "Hold to put it in the app now, tap to collect notes",
        @UiNative.pressable(on_press=ToggleDictate, testid="dictate-toggle", [
          match m.world.record.config.dictate {
            Some(key) =>
              keycap(
                theme=t,
                key.label(),
                size=12.0,
                height=22.0,
                testid="dictate-toggle-label",
              )
            None =>
              keycap(
                theme=t,
                "off",
                ink=k.tertiary,
                material=Well,
                height=22.0,
                testid="dictate-toggle-label",
              )
          },
        ]),
      ),
      hairline(theme=t),
      settings_row(
        theme=t,
        "Second tap",
        "What the tap that ends a note session does",
        text_track(
          [(@core.TapPastes, "Paste"), (@core.TapKeeps, "Keep")].mapi(fn(
            i,
            choice,
          ) {
            text_segment(
              choice.1,
              config.dictate_tap == choice.0,
              SetDictateTap(choice.0),
              "dictate-tap-seg-\{i}",
            )
          }),
          "dictate-tap-seg",
        ),
      ),
      hairline(theme=t),
      key_row(
        @core.Paste,
        "Paste notes",
        "Restores your clipboard after",
        "shortcut-rec-paste",
      ),
      hairline(theme=t),
      key_row(
        @core.Clear,
        "Clear notes",
        "Empties the current queue",
        "shortcut-rec-clear",
      ),
      hairline(theme=t),
      key_row(
        @core.PointNote,
        "Point note",
        "Type a note about what the pointer is on",
        "shortcut-rec-point-note",
      ),
      hairline(theme=t),
      key_row(
        @core.PointSpeak,
        "Point speak",
        "Speak a note about what the pointer is on",
        "shortcut-rec-point-speak",
      ),
      hairline(theme=t),
      settings_row(
        theme=t,
        "Voice language",
        match m.world.voice {
          Ready => "Ready · on-device"
          Downloading(pct) => "Downloading… \{pct}%"
          Preparing => "Preparing voice…"
          Unavailable(err) => err
          NotLoaded => "Downloads on first Speak"
        },
        on_glass(
          theme=t,
          @UiNative.hstack(
            padding=@UiNative.Insets::make(
              top=3.0,
              right=3.0,
              bottom=3.0,
              left=3.0,
            ),
            [
              segment(ParakeetEn, "English", 0),
              segment(Qwen3, "Multilingual", 1),
            ],
          ),
          width=2.0 * seg_w + 6.0,
          height=seg_h + 6.0,
          radius=8.5,
          material=Well,
          testid="voice-model-seg",
        ),
      ),
      hairline(theme=t),
      settings_row(
        theme=t,
        "Appearance",
        "Light or dark, or follow the system",
        text_track(
          [
            (@core.System, "System"),
            (@core.Light, "Light"),
            (@core.Dark, "Dark"),
          ].mapi(fn(i, choice) {
            text_segment(
              choice.1,
              config.appearance == choice.0,
              SetAppearance(choice.0),
              "appearance-seg-\{i}",
            )
          }),
          "appearance-seg",
        ),
      ),
    ]),
    card_footer(
      hint(
        "⌘,",
        "Done",
        Some(ToggleSettings),
        "settings-done",
        theme=t,
        fade=m.hints,
      ),
    ),
  ])
}
