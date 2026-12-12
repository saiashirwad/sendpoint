///|
/// Type stays readable on the materials it is set on.
test "primary type reaches WCAG AAA on every part of the ceramic plate" {
  for theme in [@ui.Theme::Light, Dark] {
    let ink = theme.inks().primary.to_rgba()
    for plate in finish_of(Ceramic, theme).fill {
      assert_true(@ColorsDesign.meets_wcag_aaa(ink, plate))
    }
  }
}

///|
/// The glass is translucent, so its extremes are a black and a white window
/// behind it. On screen the system blur also holds those back; the bare tint
/// alone must still carry the bold tab labels (large type, 3:1), and the
/// offscreen tint must reach AAA.
test "act type stays readable on acting glass over black and white windows" {
  for theme in [@ui.Theme::Light, Dark] {
    let ink = theme.inks().act.to_rgba()
    let f = finish_of(Smoke, theme)
    for tint in f.fill {
      for behind in [@Colors.rgba_black, @Colors.rgba_white] {
        let on_screen = @ColorsBlend.alpha_over(tint, behind)
        let offscreen = @ColorsBlend.alpha_over(
          tint.with_alpha(f.offscreen_alpha),
          behind,
        )
        assert_true(
          @ColorsDesign.meets_wcag_aa(ink, on_screen, large_text=true),
        )
        assert_true(@ColorsDesign.meets_wcag_aaa(ink, offscreen))
      }
    }
  }
}
