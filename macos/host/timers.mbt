///|
/// Retained `NSTimer` registry scheduled on the main run loop in common modes.

///|
pub struct Timers {
  priv items : Array[@Foundation.NSTimer]
}

///|
pub fn Timers::new() -> Timers {
  { items: [], }
}

///|
fn Timers::schedule(
  self : Timers,
  seconds : Double,
  repeats : Bool,
  f : (@Foundation.NSTimer) -> Unit,
) -> @Foundation.NSTimer {
  let timer = @Foundation.NSTimer::scheduled_timer_with_time_interval_repeats(
    seconds,
    repeats,
    block=f,
  )
  @Foundation.NSRunLoop::main_run_loop().add_timer(
    timer,
    for_mode="kCFRunLoopCommonModes",
  )
  // Drop timers that already fired or were invalidated, so frequently
  // restarted frame/hint timers don't accumulate.
  self.items.retain(fn(t) { t.is_valid() })
  self.items.push(timer)
  timer
}

///|
/// Schedule a one-shot callback after `seconds`.
pub fn Timers::after(self : Timers, seconds : Double, f : () -> Unit) -> Unit {
  ignore(self.schedule(seconds, false, fn(_t) { f() }))
}

///|
/// Schedule a repeating timer every `seconds`; the callback receives the timer
/// so it can invalidate itself when done.
pub fn Timers::every(
  self : Timers,
  seconds : Double,
  f : (@Foundation.NSTimer) -> Unit,
) -> @Foundation.NSTimer {
  self.schedule(seconds, true, f)
}

///|
pub fn Timers::invalidate_all(self : Timers) -> Unit {
  for t in self.items {
    t.invalidate()
  }
  self.items.clear()
}
