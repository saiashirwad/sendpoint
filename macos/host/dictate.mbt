///|
/// Hold-to-dictate key watcher: a global `flagsChanged` / `keyDown` monitor
/// feeding `@core.DictateKeyState`. Global monitors see only other apps'
/// events, which is where dictation types; like the `⌘Z` undo monitor they
/// need the Accessibility access Sendpoint already holds. The key is read on
/// every event, so a config change applies without re-installing.

///|
pub fn watch_dictate_key(
  key~ : () -> @core.DictateKey?,
  on_signal~ : (@core.DictateSignal) -> Unit,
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
          on_signal(s)
        }
      },
    ),
  )
}
