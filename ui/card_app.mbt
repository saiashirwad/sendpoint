///|
/// Unified Sendpoint card component wired with a single `emit(Out)` callback.

///|
/// Pure view for `CardModel`, reusable in both the floating card panel and
/// staged demo recordings.
pub fn card_view(m : CardModel) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  match m.world.mode {
    Notice(text, ..) => notice_view(text)
    PasteToast(archive, ..) => paste_toast_view(m.world, archive)
    VoicePreview(draft, ..) => voice_preview_view(m.world, draft)
    Drafting(_, view=Settings) => settings_view(m)
    Drafting(_, view=StackDrawer) => drawer_view(m)
    _ => capture_view(m)
  }
}

///|
pub fn card_app(
  emit~ : (Out) -> Unit,
) -> @Ui.UiComp[Unit, CardModel, CardMsg, @Ui.NoEnv] {
  @UiNative.component(
    "CardApp",
    init=fn(ctx) {
      let model : CardModel = {
        world: @core.World::default(),
        focus_seq: 0,
        pulse_phase: 0.0,
        loudness: @UiNative.AnimValue::new(0.0),
        pulse: @UiNative.AnimValue::new(1.0),
        recording_action: None,
        drawer_options_open: false,
      }
      ctx.set(model)
    },
    update=fn(ctx, msg) {
      let m = ctx.model()
      match msg {
        SyncWorld(w) =>
          if !(w.mode is Recording(_, ..)) && !(w.mode is Transcribing(_, ..)) {
            m.loudness.set(0.0)
          }
        SetLoudness(v) => m.loudness.set(v)
        PulseTick(p) => m.pulse.set(p)
        _ => ()
      }
      let (next_m, outs) = update_model(m, msg)
      for out in outs {
        emit(out)
      }
      ctx.set(next_m)
    },
    view=fn(_ctx, m) { card_view(m) },
  )
}
