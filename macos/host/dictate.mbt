///|
/// Talk key watcher: a global `flagsChanged` / `keyDown` monitor feeding
/// `@core.DictateKeyState`. Global monitors see only other apps' events,
/// which is where a held take pastes; like the `⌘Z` undo monitor they
/// need the Accessibility access Sendpoint already holds. The key is read on
/// every event, so a config change applies without re-installing.
///
/// `on_signal` gets the time the key itself moved (the same clock as
/// `now_ms`). A press is answered with Accessibility reads that can take
/// longer than a tap lasts, so the release is handled late: timed from then,
/// a quick tap would count as a hold.

///|
pub fn watch_dictate_key(
  key~ : () -> @core.DictateKey?,
  on_signal~ : (@core.DictateSignal, Int64) -> Unit,
) -> Unit {
  let state = Ref(@core.DictateKeyState::idle())
  ignore(
    @AppKit.NSEvent::add_global_monitor_for_events_matching_mask(
      @AppKit.NSEventMask::flags_changed() | @AppKit.NSEventMask::key_down(),
      handler=fn(ev) {
        guard key() is Some(k) else {
          state.val = @core.DictateKeyState::idle()
          return
        }
        let input : @core.DictateInput = if ev.type_() ==
          @AppKit.NSEventType::flags_changed() {
          FlagsChanged(
            key_code=ev.key_code().to_int(),
            flags=ev.modifier_flags().bits(),
          )
        } else {
          KeyDown
        }
        let (next, signal) = state.val.step(k, input)
        state.val = next
        if signal is Some(s) {
          // `NSEvent.timestamp` and `CACurrentMediaTime` share the uptime clock.
          let late_s = @QuartzCore.ca_current_media_time() - ev.timestamp()
          on_signal(s, now_ms() - (late_s.max(0.0) * 1000.0).to_int64())
        }
      },
    ),
  )
}
