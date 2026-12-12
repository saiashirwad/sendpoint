///|
/// Reusable UI atoms for the ceramic card.

///|
/// SF Pro text in an exact ink colour.
fn ink_text(
  text : String,
  size : Double,
  ink : Color,
  weight~ : @UiNative.FontWeight = Regular,
  grow~ : Bool = false,
  flex_shrink? : Double,
  testid? : String,
) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  @UiNative.label(
    text,
    font_size=size,
    weight~,
    grow~,
    flex_shrink?,
    class="text-[\{ink.to_hex()}]",
    testid?,
  )
}

///|
/// SF Mono text in an exact ink colour (the timer, the download percentage).
fn mono_ink(
  text : String,
  size : Double,
  ink : Color,
  testid? : String,
) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  @UiNative.label(
    text,
    role=Mono,
    font_size=size,
    class="text-[\{ink.to_hex()}] font-mono font-medium",
    testid?,
  )
}

///|
fn hairline(theme~ : Theme) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  @UiNative.vstack(height=1.0, class=hairline_class(theme.inks()), [])
}

///|
/// `content` on `material`, drawn behind it by the host's `glass` custom view
/// with corner `radius`; `lit` marks it active (a slip being edited, a
/// shortcut being recorded) and `shadow` casts the floating shadow. A zstack
/// takes no size from its layers, so the surface is `width` x `height`.
fn on_glass(
  content : @Ui.ViewNode[CardMsg, @Ui.NoEnv],
  theme~ : Theme,
  width~ : Double,
  height~ : Double,
  radius~ : Double,
  material~ : Material = Ceramic,
  lit~ : Bool = false,
  shadow~ : Bool = false,
  shown~ : Bool = true,
  key? : String,
  testid? : String,
) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  // `shown` fades the surface out without removing it, so a selection that
  // moves between surfaces changes props only and never rebuilds nodes.
  let surface = @UiNative.with_opacity(
    @UiNative.custom_view("glass", grow=true, props=[
      ("material", @Ui.PropValue::Str(material.name())),
      ("theme", @Ui.PropValue::Str(theme.name())),
      ("radius", @Ui.PropValue::Num(radius)),
      ("lit", @Ui.PropValue::Bool(lit)),
      ("shadow", @Ui.PropValue::Bool(shadow)),
    ]),
    if shown {
      1.0
    } else {
      0.0
    },
  )
  @UiNative.zstack(width~, height~, align=Stretch, key?, testid?, [
    surface, content,
  ])
}

///|
/// One segment of a recessed track (the voice model, the appearance): its
/// `label` over a raised key shown while `selected`. The nodes are the same
/// whether or not it is selected; picking a segment only changes props. A
/// click that re-renders the card while it is still handling the click
/// (through core) would otherwise create nodes that are never laid out.
fn track_segment(
  label : @Ui.ViewNode[CardMsg, @Ui.NoEnv],
  selected~ : Bool,
  on_press~ : CardMsg,
  theme~ : Theme,
  width~ : Double,
  height~ : Double,
  testid~ : String,
) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  @UiNative.pressable(on_press~, testid~, [
    on_glass(
      label,
      theme~,
      width~,
      height~,
      radius=6.0,
      material=Key,
      shown=selected,
    ),
  ])
}

///|
/// Height of a raised key or recessed well.
let key_h : Double = 20.0

///|
/// `text` centred on a raised ceramic key (or a recessed well), at least
/// `key_h` wide.
fn keycap(
  text : String,
  theme~ : Theme,
  ink? : Color,
  size~ : Double = 11.5,
  material~ : Material = Key,
  lit~ : Bool = false,
  height~ : Double = key_h,
  testid? : String,
) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  let w = (text_px(text, size) + 12.0).max(height)
  on_glass(
    @UiNative.hstack(align=Center, justify=Center, grow=true, [
      ink_text(
        text,
        size,
        ink.unwrap_or(theme.inks().primary),
        weight=Medium,
        testid?,
      ),
    ]),
    theme~,
    width=w,
    height~,
    radius=if material is Well { 6.0 } else { 5.5 },
    material~,
    lit~,
  )
}

///|
/// The crimson sphere, `d` across.
fn sphere(d : Double, theme~ : Theme) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  on_glass(
    @UiNative.spacer(),
    theme~,
    width=d,
    height=d,
    radius=d * 0.5,
    material=Sphere,
  )
}

///|
/// A smoked-glass action pill reading `text` in the act ink.
fn smoke_pill(
  text : String,
  on_press : CardMsg,
  theme~ : Theme,
  testid~ : String,
  height~ : Double = 22.0,
) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  let size = 11.5
  @UiNative.pressable(on_press~, testid~, [
    on_glass(
      @UiNative.hstack(align=Center, justify=Center, grow=true, [
        ink_text(text, size, theme.inks().act, weight=Medium),
      ]),
      theme~,
      width=text_px(text, size) + 22.0,
      height~,
      radius=height * 0.5,
      material=Smoke,
    ),
  ])
}

///|
/// "keycap + word" hint; pressable when it has an action. With `fade`, the
/// hint's opacity follows that value (shortcut hints show only while ⌘ is
/// held or the pointer is over the card); it stays clickable when hidden.
fn hint(
  key : String,
  word : String,
  on_press : CardMsg?,
  testid : String,
  theme~ : Theme,
  fade? : @UiNative.AnimValue,
) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  let k = theme.inks()
  let content = @UiNative.hstack(spacing=6.0, align=Center, [
    keycap(key, theme~, ink=k.secondary),
    ink_text(word, 12.0, k.tertiary, weight=Medium),
  ])
  let node = match on_press {
    Some(msg) => @UiNative.pressable(on_press=msg, testid~, [content])
    None => @UiNative.hstack(testid~, [content])
  }
  match fade {
    Some(v) => @UiNative.bind_opacity(node, fn() { v.get() })
    None => node
  }
}

///|
/// Bind the view-family entrance (fade + 6px rise) onto a card body.
fn bind_enter(
  m : CardModel,
  node : @Ui.ViewNode[CardMsg, @Ui.NoEnv],
) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  let enter = m.enter
  if m.reduce_motion {
    @UiNative.bind_opacity(node, fn() { enter.get() })
  } else {
    @UiNative.bind_anim_style(node, opacity=fn() { enter.get() }, translate_y=fn() {
      enter_rise_px * (1.0 - enter.get())
    })
  }
}

///|
fn card_root(
  kids : Array[@Ui.ViewNode[CardMsg, @Ui.NoEnv]],
) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  @UiNative.vstack(
    spacing=12.0,
    padding=@UiNative.Insets::make(top=16.0, right=18.0, bottom=13.0, left=18.0),
    justify=Start,
    grow=true,
    testid="card-root",
    kids,
  )
}

///|
fn card_footer(
  status : @Ui.ViewNode[CardMsg, @Ui.NoEnv],
) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  @UiNative.hstack(
    height=24.0,
    spacing=12.0,
    align=Center,
    padding=@UiNative.Insets::make(top=4.0),
    testid="card-footer",
    [@UiNative.spacer(grow=true), status],
  )
}

///|
fn note_editor(
  m : CardModel,
  body : String,
  placeholder : String,
  editable : Bool,
  min_h : Double,
) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  @UiNative.custom_view(
    "note-editor",
    grow=true,
    min_height=min_h,
    testid="note-editor",
    props=[
      ("value", @Ui.PropValue::Str(body)),
      ("placeholder", @Ui.PropValue::Str(placeholder)),
      ("editable", @Ui.PropValue::Bool(editable)),
      ("font_size", @Ui.PropValue::Num(note_font_size)),
      ("focus_seq", @Ui.PropValue::Num(m.focus_seq.to_double())),
      ("theme", @Ui.PropValue::Str(m.theme.name())),
    ],
  )
}

///|
fn settings_row(
  title : String,
  subtitle : String,
  control : @Ui.ViewNode[CardMsg, @Ui.NoEnv],
  theme~ : Theme,
) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  let k = theme.inks()
  @UiNative.hstack(
    spacing=16.0,
    align=Center,
    padding=@UiNative.Insets::make(top=10.0, bottom=10.0),
    [
      @UiNative.vstack(grow=true, flex_shrink=1.0, [
        ink_text(title, 14.0, k.primary, weight=Medium),
        ink_text(subtitle, 12.0, k.tertiary),
      ]),
      control,
    ],
  )
}
