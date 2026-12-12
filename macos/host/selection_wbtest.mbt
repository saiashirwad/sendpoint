///|
test "T3 can publish its editor after key down without bypassing field checks" {
  let requested = []
  let prepare = pid => requested.push(pid)
  let window : @input.Focus = {
    target: { pid: 42, field: None, },
    kind: NotEditable,
    text: None,
  }
  assert_false(dictation_target(window, false, prepare))
  assert_false(
    dictation_target(
      { ..window, target: { pid: 0, field: None, }, },
      true,
      prepare,
    ),
  )
  assert_true(dictation_target(window, true, prepare))
  for kind in [@input.Editable, Secure, NoAccess] {
    assert_true(dictation_target({ ..window, kind, }, true, prepare))
  }
  assert_eq(requested, [42])
}

///|
test "only an unverified current dictation is recoverable and only until expiry" {
  let slot : DictationRecovery = { id: 0, text: None, }
  let uncertain : @input.Outcome = Unverified(Paste, Restored(lost=[]))
  slot.begin(1)
  assert_false(slot.offer(1, Inserted(Direct, Untouched), "verified"))
  assert_false(slot.offer(1, NotSent(SecureField, Untouched), "refused"))
  assert_eq(slot.text, None)
  assert_true(slot.offer(1, uncertain, "first"))
  slot.begin(2)
  assert_eq(slot.text, None)
  assert_false(slot.offer(1, uncertain, "late"))
  assert_true(slot.offer(2, uncertain, "second"))
  slot.expire(1)
  assert_eq(slot.text, Some("second"))
  slot.expire(2)
  assert_eq(slot.text, None)
}
