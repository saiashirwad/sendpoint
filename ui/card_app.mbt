///|
/// Unified Sendpoint card component wired with a single `emit(Out)` callback.

///|
/// Which kind of surface the card shows; a change restarts the content entrance.
#derive(Eq)
priv enum ViewFamily {
  Hidden
  CaptureFamily
  SettingsFamily
  ToastFamily
  NoticeFamily
}

///|
fn view_family(mode : @core.Mode) -> ViewFamily {
  match mode {
    Idle => Hidden
    Notice(_, ..) => NoticeFamily
    PasteToast(_, ..) => ToastFamily
    Drafting(_, view=Settings, ..) => SettingsFamily
    _ => CaptureFamily
  }
}

///|
/// Pure view for `CardModel`, reusable in both the floating card panel and
/// staged demo recordings.
pub fn card_view(m : CardModel) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  let body = match m.world.mode {
    Notice(text, ..) => notice_view(text)
    PasteToast(archive, ..) => paste_toast_view(archive)
    Drafting(_, view=Settings, ..) => settings_view(m)
    _ => capture_view(m)
  }
  @UiNative.vstack(spacing=0.0, grow=true, testid="card-shell", [
    bind_enter(m, body),
  ])
}

///|
/// Restart a millisecond reveal clock from 0 so staggered items settle by
/// `total_ms`; reduce motion uses one short shared fade instead.
fn restart_clock(
  clock : @UiNative.AnimValue,
  total_ms : Double,
  reduce : Bool,
) -> Unit {
  let to = if reduce { reduced_fade_ms } else { total_ms }
  clock.set(0.0)
  clock.timing(to, duration_ms=to, easing=Linear)
}

///|
/// Start the motion beats a world change implies (content entrance, word
/// reveal, queue fan-up). Only touches `AnimValue`s.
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
      duration_ms=if reduce { reduced_fade_ms } else { enter_ms },
      easing=EaseOut,
    )
  }
  match (m.world.mode, w.mode) {
    (VoicePreview(_, preview_id=a), VoicePreview(_, preview_id=b)) if a == b =>
      ()
    (_, VoicePreview(note, ..)) => {
      let words = preview_word_count(note).max(1)
      restart_clock(
        m.reveal,
        (words - 1).to_double() * word_stagger_ms + word_rise_ms,
        reduce,
      )
    }
    _ => ()
  }
  if !m.world.mode.is_queue_open() && w.mode.is_queue_open() {
    let rows = w.active_stack().notes.length().max(1)
    restart_clock(
      m.deck,
      (rows - 1).to_double() * row_stagger_ms + row_rise_ms,
      reduce,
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
        SyncWorld(w) => {
          if !(w.mode is Recording(_, ..)) &&
            !(w.mode is Transcribing(_, ..)) &&
            !(w.mode is AnnotateTranscribing(..)) {
            m.loudness.set(0.0)
          }
          start_transitions(m, w)
        }
        SetLoudness(v) => m.loudness.set(v)
        PulseTick(p) => m.pulse.set(p)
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
