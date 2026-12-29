///|
test "wrap_units moves words whole and breaks what has no spaces" {
  assert_eq(@core.wrap_units("", 10), [""])
  assert_eq(@core.wrap_units("one two three", 8), ["one two", "three"])
  assert_eq(@core.wrap_units("a abcdefghijkl b", 5), [
    "a abc", "defgh", "ijkl", "b",
  ])
  // Two units each, so five to a line of ten.
  assert_eq(@core.wrap_units("漢字漢字漢字漢", 10), [
    "漢字漢字漢", "字漢",
  ])
  assert_eq(@core.wrap_units("a🚀🚀🚀", 5), ["a🚀🚀", "🚀"])
}
