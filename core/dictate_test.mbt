///|
/// Hold-to-dictate key watcher tests.

///|
/// Raw modifier bits: device-independent option, right/left option device
/// bits, and command.
let opt_flag : Int64 = 1L << 19

///|
let right_opt : Int64 = opt_flag | 0x40L

///|
let left_opt : Int64 = opt_flag | 0x20L

///|
let cmd_flag : Int64 = (1L << 20) | 0x08L

///|
fn feed(inputs : Array[@core.DictateInput]) -> Array[@core.DictateSignal] {
  let mut state = @core.DictateKeyState::idle()
  let signals : Array[@core.DictateSignal] = []
  for input in inputs {
    let (next, signal) = state.step(@core.RightOption, input)
    state = next
    if signal is Some(s) {
      signals.push(s)
    }
  }
  signals
}

///|
test "right option alone presses and releases" {
  assert_eq(
    feed([
      FlagsChanged(key_code=61, flags=right_opt),
      FlagsChanged(key_code=61, flags=0L),
    ]),
    [Press, Release],
  )
}

///|
test "left option never dictates" {
  assert_eq(
    feed([
      FlagsChanged(key_code=58, flags=left_opt),
      FlagsChanged(key_code=58, flags=0L),
    ]),
    [],
  )
}

///|
test "a key typed while right option is held aborts, and its release is silent" {
  assert_eq(
    feed([
      FlagsChanged(key_code=61, flags=right_opt),
      KeyDown,
      KeyDown,
      FlagsChanged(key_code=61, flags=0L),
    ]),
    [Press, Abort],
  )
}

///|
test "a modifier joining the press aborts it" {
  assert_eq(
    feed([
      FlagsChanged(key_code=61, flags=right_opt),
      FlagsChanged(key_code=55, flags=right_opt | cmd_flag),
      FlagsChanged(key_code=55, flags=right_opt),
      FlagsChanged(key_code=61, flags=0L),
    ]),
    [Press, Abort],
  )
}

///|
test "right option pressed under another modifier is a shortcut" {
  assert_eq(
    feed([
      FlagsChanged(key_code=55, flags=cmd_flag),
      FlagsChanged(key_code=61, flags=right_opt | cmd_flag),
      FlagsChanged(key_code=61, flags=cmd_flag),
      FlagsChanged(key_code=55, flags=0L),
    ]),
    [],
  )
}

///|
test "releasing right option while left option stays down still releases" {
  assert_eq(
    feed([
      FlagsChanged(key_code=61, flags=right_opt),
      FlagsChanged(key_code=58, flags=right_opt | left_opt),
      FlagsChanged(key_code=61, flags=left_opt),
    ]),
    [Press, Abort],
  )
}

///|
test "typing without the key held does nothing" {
  assert_eq(feed([KeyDown, KeyDown]), [])
}
