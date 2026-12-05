///|
/// Recording waveform meter state driven by `step`.

///|
pub let meter_bars : Int32 = 44

///|
pub let meter_tick_ms : Int32 = 33

///|
#derive(Eq, Debug)
pub(all) struct Meter {
  levels : Array[Double]
  ticks : Int32
}

///|
pub fn Meter::empty() -> Meter {
  { levels: [], ticks: 0, }
}

///|
/// Record a new audio loudness sample, appending a waveform bar every other tick.
pub fn Meter::push(self : Meter, level : Double) -> Meter {
  let ticks = self.ticks + 1
  if ticks % 2 == 0 {
    let levels = self.levels.copy()
    levels.push(level)
    if levels.length() > meter_bars {
      ignore(levels.remove(0))
    }
    { levels, ticks, }
  } else {
    { ..self, ticks, }
  }
}

///|
/// Elapsed whole seconds represented by `ticks`.
pub fn Meter::elapsed_seconds(self : Meter) -> Int32 {
  self.ticks * meter_tick_ms / 1000
}
