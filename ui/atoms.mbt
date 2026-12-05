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
fn dot(
  color_class : String,
  testid? : String,
) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  @UiNative.vstack(
    width=7.0,
    height=7.0,
    class="\{color_class} rounded-[3.5px]",
    testid?,
    [],
  )
}

///|
fn keycap(key : String) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  @UiNative.hstack(
    height=20.0,
    min_width=20.0,
    align=Center,
    justify=Center,
    padding=@UiNative.Insets::make(left=6.0, right=6.0),
    class="bg-[#2C2C2E] rounded-[5px] border border-[#FFFFFF14]",
    [ink_text(key, 11.5, ink_key, weight=Medium)],
  )
}

///|
/// "keycap + word" hint; pressable when it has an action.
fn hint(
  key : String,
  word : String,
  on_press : CardMsg?,
  testid : String,
) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  let content = @UiNative.hstack(spacing=6.0, align=Center, [
    keycap(key),
    ink_text(word, 12.0, ink_tertiary, weight=Medium),
  ])
  match on_press {
    Some(msg) => @UiNative.pressable(on_press=msg, testid~, [content])
    None => @UiNative.hstack(testid~, [content])
  }
}

///|
/// Thin rounded bars driven by loudness history (newest on the right).
fn waveform(
  meter : @core.Meter,
  frozen : Bool,
) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  let bars : Array[@Ui.ViewNode[CardMsg, @Ui.NoEnv]] = []
  let levels = meter.levels
  let n = levels.length()
  let total = @core.meter_bars
  for i in 0..<total {
    let src = n - total + i
    let lvl = if src >= 0 { levels[src] } else { 0.0 }
    let mut h = 6.0 + lvl.max(0.0).min(1.0) * 34.0
    if frozen {
      let tail = total - 1 - i
      if tail < 10 {
        h = 6.0 + (h - 6.0) * tail.to_double() / 10.0
      }
    }
    let bar_bg = if frozen { "bg-[#48484A]" } else { "bg-[#F2F2F0]" }
    bars.push(
      @UiNative.vstack(
        width=3.0,
        height=h.round(),
        class="\{bar_bg} rounded-[1.5px]",
        key="bar-\{i}",
        [],
      ),
    )
  }
  @UiNative.vstack(
    min_height=64.0,
    grow=true,
    justify=Center,
    padding=@UiNative.Insets::make(top=4.0),
    testid="voice-wave",
    [@UiNative.hstack(height=44.0, align=Center, justify=SpaceBetween, bars)],
  )
}

///|
fn card_root(
  compact : Bool,
  kids : Array[@Ui.ViewNode[CardMsg, @Ui.NoEnv]],
) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  @UiNative.vstack(
    spacing=12.0,
    padding=if compact {
      @UiNative.Insets::make(top=14.0, right=18.0, bottom=14.0, left=18.0)
    } else {
      @UiNative.Insets::make(top=16.0, right=18.0, bottom=13.0, left=18.0)
    },
    justify=if compact { Center } else { Start },
    grow=true,
    testid="card-root",
    kids,
  )
}

///|
fn stacks_nav(world : @core.World) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  let stack_nodes : Array[@Ui.ViewNode[CardMsg, @Ui.NoEnv]] = []
  for id in @core.StackId::all() {
    let stack = world.stack(id)
    let is_active = id == world.active
    let cnt = stack.notes.length()
    let num = id.index() + 1
    let parts : Array[@Ui.ViewNode[CardMsg, @Ui.NoEnv]] = [
      ink_text(
        short_stack_name(stack.name),
        12.0,
        if is_active {
          ink_primary
        } else {
          ink_tertiary
        },
        weight=if is_active { Semibold } else { Medium },
        testid="stack-pill-name-\{num}",
      ),
    ]
    if cnt > 0 {
      parts.push(
        ink_text(
          "\{cnt}",
          10.5,
          ink_tertiary,
          weight=Medium,
          testid="stack-pill-count-\{num}",
        ),
      )
    }
    stack_nodes.push(
      @UiNative.pressable(
        on_press=if is_active { ToggleDrawer } else { SelectStack(id) },
        testid="stack-pill-\{num}",
        [@UiNative.hstack(spacing=5.0, align=End, parts)],
      ),
    )
  }
  @UiNative.hstack(
    spacing=14.0,
    align=Center,
    testid="stack-pills",
    stack_nodes,
  )
}

///|
fn card_footer(
  world : @core.World,
  show_stacks : Bool,
  status : @Ui.ViewNode[CardMsg, @Ui.NoEnv],
) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  let kids : Array[@Ui.ViewNode[CardMsg, @Ui.NoEnv]] = []
  if show_stacks {
    kids.push(stacks_nav(world))
  }
  kids.push(@UiNative.spacer(grow=true))
  kids.push(status)
  @UiNative.hstack(
    height=24.0,
    spacing=12.0,
    align=Center,
    padding=@UiNative.Insets::make(top=4.0),
    testid="card-footer",
    kids,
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
