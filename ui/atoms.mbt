///|
/// Reusable UI atoms for the Graphite card.

///|
/// SF Pro text in an exact Graphite ink colour.
fn ink_text(
  text : String,
  size : Double,
  ink : String,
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
    class="text-[\{ink}]",
    testid?,
  )
}

///|
/// SF Mono text. Tailwind-styled labels are re-fonted to the system font, so
/// mono labels opt out of styling (system chrome) and keep a native colour token.
fn mono_text(
  text : String,
  size : Double,
  color : @UiNative.ColorToken,
  weight~ : @UiNative.FontWeight = Regular,
  grow~ : Bool = false,
  flex_shrink? : Double,
  testid? : String,
) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  keep_native_font(
    @UiNative.label(
      text,
      role=Mono,
      font_size=size,
      weight~,
      color~,
      grow~,
      flex_shrink?,
      testid?,
    ),
  )
}

///|
fn keep_native_font(
  node : @Ui.ViewNode[CardMsg, @Ui.NoEnv],
) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  match node.to_vnode() {
    Element(tag~, key~, attrs~, dyn_attrs~, props~, children~, ..) => {
      let mut b : @Ui.ViewBuilder[CardMsg, @Ui.NoEnv] = @Ui.ViewBuilder::make(
        tag,
      )
      if key is Some(k) {
        b = b.key(k)
      }
      for pair in attrs {
        b = b.attr(pair.0, pair.1)
      }
      for pair in dyn_attrs {
        b = b.dyn_attr(pair.0, pair.1)
      }
      for pair in props {
        match pair.1 {
          Str(s) => b = b.prop_str(pair.0, s)
          Bool(flag) => b = b.prop_bool(pair.0, flag)
          Num(n) => b = b.prop_num(pair.0, n)
        }
      }
      b = b.prop_str("chrome", "system:glass")
      b.children(children.map(fn(c) { @Ui.ViewNode::from_vnode(c) }))
    }
    _ => node
  }
}

///|
fn hairline() -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  @UiNative.vstack(height=1.0, class=hairline_class, [])
}

///|
/// `content` on the liquid-glass surface, drawn behind it by the host's
/// `glass` custom view with corner `radius`; `lit` brightens the rim. A
/// zstack takes no size from its layers, so the surface is `width` x `height`.
fn on_glass(
  content : @Ui.ViewNode[CardMsg, @Ui.NoEnv],
  width~ : Double,
  height~ : Double,
  radius~ : Double,
  lit~ : Bool = false,
  shadow~ : Bool = false,
  key? : String,
) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  @UiNative.zstack(width~, height~, align=Stretch, key?, [
    @UiNative.custom_view("glass", grow=true, props=[
      ("radius", @Ui.PropValue::Num(radius)),
      ("lit", @Ui.PropValue::Bool(lit)),
      ("shadow", @Ui.PropValue::Bool(shadow)),
    ]),
    content,
  ])
}

///|
fn keycap(key : String) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  @UiNative.hstack(
    height=20.0,
    min_width=20.0,
    align=Center,
    justify=Center,
    padding=@UiNative.Insets::make(left=6.0, right=6.0),
    class=glass_chip_class,
    [ink_text(key, 11.5, ink_key, weight=Medium)],
  )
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
  fade? : @UiNative.AnimValue,
) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  let content = @UiNative.hstack(spacing=6.0, align=Center, [
    keycap(key),
    ink_text(word, 12.0, ink_tertiary, weight=Medium),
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
      ("font_size", @Ui.PropValue::Num(m.world.config.font_size)),
      ("focus_seq", @Ui.PropValue::Num(m.focus_seq.to_double())),
    ],
  )
}

///|
fn settings_row(
  title : String,
  subtitle : String,
  control : @Ui.ViewNode[CardMsg, @Ui.NoEnv],
) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  @UiNative.hstack(
    spacing=16.0,
    align=Center,
    padding=@UiNative.Insets::make(top=10.0, bottom=10.0),
    [
      @UiNative.vstack(grow=true, flex_shrink=1.0, [
        ink_text(title, 14.0, ink_primary, weight=Medium),
        ink_text(subtitle, 12.0, ink_tertiary),
      ]),
      control,
    ],
  )
}
