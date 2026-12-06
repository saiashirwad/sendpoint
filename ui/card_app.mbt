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
let max_row_stagger_steps : Int32 = 6

///|
fn deck_duration_ms(rows : Int32) -> Double {
  (rows - 1).max(0).min(max_row_stagger_steps).to_double() * row_stagger_ms +
  row_rise_ms
}

///|
/// Restart a millisecond reveal clock from 0 so staggered items settle by
/// `total_ms` and then rest at `anim_done_ms` (so rows appended while the
/// drawer stays open are never left behind a short clock target).
fn restart_clock(
  clock : @UiNative.AnimValue,
  total_ms : Double,
  reduce : Bool,
) -> Unit {
  let to = if reduce { reduced_fade_ms } else { total_ms }
  clock.set(0.0)
  clock.timing(to, duration_ms=to, easing=Linear, on_complete=fn() {
    clock.set(anim_done_ms)
  })
}

///|
/// Start the motion beats a world change implies (content entrance, queue
/// fan-up). Only touches `AnimValue`s.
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
  if w.mode.is_queue_open() {
    let rows = w.active_stack().notes.length().max(1)
    let total = deck_duration_ms(rows)
    if !m.world.mode.is_queue_open() || m.world.active != w.active {
      restart_clock(m.deck, total, reduce)
    } else if !reduce && m.deck.get() < total {
      if m.deck.is_running() {
        let rem = (total - m.deck.get()).max(1.0)
        m.deck.timing(total, duration_ms=rem, easing=Linear, on_complete=fn() {
          m.deck.set(anim_done_ms)
        })
      } else {
        m.deck.set(anim_done_ms)
      }
    }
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
