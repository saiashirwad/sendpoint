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
let control_pill_class : String = "bg-[#2C2C2E] rounded-[6px] border border-[#FFFFFF14]"

///|
let control_pill_active_class : String = "bg-[#3A3A3C] rounded-[6px] border border-[#FFFFFF1F]"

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
fn clamp01(x : Double) -> Double {
  if x <= 0.0 {
    0.0
  } else if x >= 1.0 {
    1.0
  } else {
    x
  }
}

///|
/// Eased progress of staggered item `index` on a millisecond `clock`: the item
/// starts at `index * step_ms` and settles `dur_ms` later.
fn stagger_progress(
  clock_ms : Double,
  index : Int32,
  step_ms : Double,
  dur_ms : Double,
) -> Double {
  @UiNative.Easing::EaseOut.eval(
    clamp01((clock_ms - index.to_double() * step_ms) / dur_ms),
  )
}

///|
/// Bind a staggered fade + rise of item `index` to the millisecond `clock`.
/// Under reduce motion every item shares one plain fade and never moves.
fn bind_rise(
  node : @Ui.ViewNode[CardMsg, @Ui.NoEnv],
  clock : @UiNative.AnimValue,
  index : Int32,
  step_ms~ : Double,
  dur_ms~ : Double,
  rise_px~ : Double,
  reduce~ : Bool,
) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  if reduce {
    @UiNative.bind_opacity(node, fn() { clamp01(clock.get() / reduced_fade_ms) })
  } else {
    let t = fn() { stagger_progress(clock.get(), index, step_ms, dur_ms) }
    @UiNative.bind_anim_style(node, opacity=t, translate_y=fn() {
      rise_px * (1.0 - t())
    })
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
/// The last `@core.meter_bars` loudness values (oldest first, zero-padded on
/// the left) as a comma-separated list for the `voice-ribbon` custom view.
fn ribbon_levels_csv(meter : @core.Meter) -> String {
  let levels = meter.levels
  let n = levels.length()
  let total = @core.meter_bars
  let buf = StringBuilder()
  for i in 0..<total {
    let src = n - total + i
    let lvl = if src >= 0 { levels[src].max(0.0).min(1.0) } else { 0.0 }
    if i > 0 {
      buf.write_char(',')
    }
    buf.write_string(((lvl * 1000.0).round() / 1000.0).to_string())
  }
  buf.to_string()
}

///|
/// One continuous loudness line drawn by the host (`voice-ribbon`): live in
/// the accent while recording; frozen flattens to a dim baseline with a sweep.
fn voice_ribbon(
  meter : @core.Meter,
  frozen : Bool,
) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  @UiNative.custom_view(
    "voice-ribbon",
    grow=true,
    min_height=64.0,
    testid="voice-wave",
    props=[
      ("levels", @Ui.PropValue::Str(ribbon_levels_csv(meter))),
      ("phase", @Ui.PropValue::Str(if frozen { "frozen" } else { "live" })),
      (
        "color",
        @Ui.PropValue::Str(if frozen { ribbon_frozen_hex } else { accent_hex }),
      ),
    ],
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
/// Whether the user has engaged secondary stacks (either switched away from the
/// default stack or has notes waiting in another stack).
fn has_multiple_active_stacks(world : @core.World) -> Bool {
  if world.active != @core.StackId::first() {
    return true
  }
  for id in @core.StackId::all() {
    if id != @core.StackId::first() && !world.stack(id).notes.is_empty() {
      return true
    }
  }
  false
}

///|
/// Footer label naming the active stack's queue ("2 notes", or "Name · 2" once
/// several stacks are in use).
fn queue_label(world : @core.World) -> String {
  let stack = world.active_stack()
  let cnt = stack.notes.length()
  if has_multiple_active_stacks(world) {
    let name = short_stack_name(stack.name)
    if cnt > 0 {
      "\{name} · \{cnt}"
    } else {
      name
    }
  } else if cnt == 1 {
    "1 note"
  } else {
    "\{cnt} notes"
  }
}

///|
/// Quiet mono queue count in the footer; the single drawer toggle.
fn queue_count(
  world : @core.World,
  interactive : Bool,
) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  let text = mono_text(
    queue_label(world),
    11.5,
    Secondary,
    weight=Medium,
    testid="queue-pill-label",
  )
  if interactive {
    @UiNative.pressable(on_press=ToggleDrawer, testid="queue-pill", [text])
  } else {
    @UiNative.hstack(testid="queue-pill", [text])
  }
}

///|
/// Progressive-disclosure stack switcher shown inside the Drawer options.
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
        on_press=SelectStack(id),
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
  show_queue : Bool,
  status : @Ui.ViewNode[CardMsg, @Ui.NoEnv],
  interactive_queue~ : Bool = true,
) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  let kids : Array[@Ui.ViewNode[CardMsg, @Ui.NoEnv]] = []
  if show_queue {
    kids.push(queue_count(world, interactive_queue))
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
fn action_pill(
  label : String,
  on_press : CardMsg?,
  testid : String,
  primary~ : Bool = false,
) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  let bg = if primary { control_pill_active_class } else { control_pill_class }
  let text_ink = if primary { ink_primary } else { ink_key }
  let content = @UiNative.hstack(
    height=24.0,
    align=Center,
    justify=Center,
    padding=@UiNative.Insets::make(left=10.0, right=10.0),
    class=bg,
    [ink_text(label, 12.0, text_ink, weight=Medium)],
  )
  match on_press {
    Some(msg) => @UiNative.pressable(on_press=msg, testid~, [content])
    None => @UiNative.hstack(testid~, [content])
  }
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
