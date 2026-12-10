///|
/// Unified Sendpoint card component wired with a single `emit(Out)` callback.

///|
/// Which kind of surface the card shows; a change restarts the content entrance.
#derive(Eq)
priv enum ViewFamily {
  Hidden
  CaptureFamily
  SettingsFamily
  NoticeFamily
}

///|
fn view_family(mode : @core.Mode) -> ViewFamily {
  match mode {
    Idle | PasteToast(_, ..) => Hidden
    Notice(_, ..) => NoticeFamily
    Drafting(_, view=Settings, ..) => SettingsFamily
    _ => CaptureFamily
  }
}

///|
/// Pure view for `CardModel`, reusable in both the floating card panel and
/// staged demo recordings.
pub fn card_view(m : CardModel) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  let body = match m.world.mode {
    Notice(text, ..) => notice_view(text, m.theme)
    Drafting(_, view=Settings, ..) => settings_view(m)
    _ => capture_view(m)
  }
  @UiNative.vstack(spacing=0.0, grow=true, testid="card-shell", [
    bind_enter(m, body),
  ])
}

///|
/// Start the motion beats a world change implies (content entrance). Only
/// touches `AnimValue`s.
fn start_transitions(m : CardModel, w : @core.World) -> Unit {
  let reduce = m.reduce_motion
  let prev_family = view_family(m.world.mode)
  let next_family = view_family(w.mode)
  if prev_family != next_family &&
    prev_family != Hidden &&
    next_family != Hidden {
    m.enter.set(0.0)
    m.enter.timing(
      1.0,
      duration_ms=if reduce { @core.reduced_fade_ms } else { enter_ms },
      easing=EaseOut,
    )
  }
}

///|
pub fn card_app(
  emit~ : (Out) -> Unit,
) -> @Ui.UiComp[Unit, CardModel, CardMsg, @Ui.NoEnv] {
  @UiNative.component(
    "CardApp",
    init=fn(ctx) { ctx.set(CardModel::new(@core.World::default())) },
    update=fn(ctx, msg) {
      let m = ctx.model()
      match msg {
        SyncWorld(w) => start_transitions(m, w)
        SetHintsVisible(on) => {
          let to = if on { 1.0 } else { 0.0 }
          if m.hints.target() != to {
            m.hints.timing(to, duration_ms=hint_fade_ms, easing=EaseOut)
          }
        }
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
