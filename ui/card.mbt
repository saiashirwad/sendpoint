pub(all) struct CardModel {
  world : @core.World
  focus_seq : Int
  pulse_phase : Double
  loudness : @UiNative.AnimValue
  pulse : @UiNative.AnimValue
}

#derive(Eq, Debug)
pub(all) enum CardMsg {
  SyncWorld(@core.World)
  SetLoudness(Double)
  PulseTick(Double)
  EditorInput(String)
  RequestCommit
  RequestCancel
}

pub fn card_app(
  on_edit~ : (String) -> Unit,
  on_commit~ : () -> Unit,
  on_cancel~ : () -> Unit,
) -> @Ui.UiComp[Unit, CardModel, CardMsg, @Ui.NoEnv] {
  @UiNative.component(
    "CardApp",
    init=fn(_ctx) {
      let w = @core.World::new()
      let loudness = @UiNative.AnimValue::new(0.0)
      let pulse = @UiNative.AnimValue::new(1.0)
      let model : CardModel = {
        world: w,
        focus_seq: 0,
        pulse_phase: 0.0,
        loudness,
        pulse,
      }
      _ctx.set(model)
    },
    update=fn(ctx, msg) {
      let m = ctx.model()
      match msg {
        SyncWorld(w) => {
          let next_seq = if w.mode != m.world.mode {
            match w.mode {
              Drafting(_) => m.focus_seq + 1
              _ => m.focus_seq
            }
          } else {
            m.focus_seq
          }
          match w.mode {
            Idle | Drafting(_) => m.loudness.set(0.0)
            _ => ()
          }
          ctx.set({ ..m, world: w, focus_seq: next_seq })
        }
        SetLoudness(v) => {
          m.loudness.set(v)
          ctx.set(m)
        }
        PulseTick(p) => {
          m.pulse.set(p)
          ctx.set({ ..m, pulse_phase: p })
        }
        EditorInput(s) => {
          on_edit(s)
          ctx.set(m)
        }
        RequestCommit => {
          on_commit()
          ctx.set(m)
        }
        RequestCancel => {
          on_cancel()
          ctx.set(m)
        }
      }
    },
    view=fn(_ctx, m) {
      let count_words = fn(s : String) -> Int {
        let mut wc = 0
        for part in s.split(" ") {
          if !part.trim().to_owned().is_empty() {
            wc += 1
          }
        }
        wc
      }
      let (body_text, placeholder, is_editable, quote_words, status_text, orb_tint, halo_alpha) = match m.world.mode {
        Idle =>
          ("", "Add a note…", false, 0, "", @UiNative.ColorToken::Tertiary, 0.0)
        Drafting(d) =>
          (d.body, "Add a note…", true, count_words(d.quote), "", @UiNative.ColorToken::Tertiary, 0.0)
        Recording(d, save~) => {
          let _ = save
          let label = m.world.voice.label()
          let st = if label.is_empty() { "Listening…" } else { label }
          (d.body, "Listening…", false, count_words(d.quote), st, @UiNative.ColorToken::Pink, 0.28)
        }
        Transcribing(d, save~) => {
          let _ = save
          (d.body, "Transcribing…", false, count_words(d.quote), "Transcribing…", @UiNative.ColorToken::Orange, 0.18)
        }
      }

      let stack_name = if m.world.active >= 0 && m.world.active < m.world.stacks.length() {
        m.world.config.names[m.world.active]
      } else {
        "Inbox"
      }

      let note_count = if m.world.active >= 0 && m.world.active < m.world.stacks.length() {
        m.world.stacks[m.world.active].length()
      } else {
        0
      }

      let tether_label = if quote_words == 1 {
        "1 word selected"
      } else {
        "\{quote_words} words selected"
      }

      let footer_children : Array[@Ui.ViewNode[CardMsg, @Ui.NoEnv]] = [
        @UiNative.label(
          stack_name,
          font_size=11.5,
          weight=Medium,
          color=Primary,
          testid="stack-name",
        ),
        @UiNative.label(
          note_count.to_string(),
          role=Mono,
          font_size=11.0,
          color=Secondary,
          testid="stack-count",
        ),
      ]

      if quote_words > 0 {
        footer_children.push(@UiNative.divider(vertical=true, testid="tether-divider"))
        footer_children.push(
          @UiNative.label(
            tether_label,
            role=Mono,
            font_size=11.0,
            color=Secondary,
            testid="quote-tether",
          ),
        )
      }

      footer_children.push(@UiNative.spacer(grow=true))

      if !status_text.is_empty() {
        footer_children.push(
          @UiNative.label(
            status_text,
            font_size=11.5,
            weight=Medium,
            color=Orange,
            testid="voice-status",
          ),
        )
      }

      let halo = @UiNative.image(
        Symbol("circle.fill"),
        fit=Contain,
        tint=orb_tint,
        width=22.0,
        height=22.0,
      )
      let halo_bound = @UiNative.bind_scale(halo, fn() { 1.0 + m.loudness.get() * 0.6 })
      let halo_opacity = @UiNative.bind_opacity(halo_bound, fn() { halo_alpha })

      let dot = @UiNative.image(
        Symbol("circle.fill"),
        fit=Contain,
        tint=orb_tint,
        width=9.0,
        height=9.0,
      )
      let dot_bound = @UiNative.bind_scale(dot, fn() { m.pulse.get() })

      let orb = @UiNative.zstack(
        width=22.0,
        height=22.0,
        align=Center,
        justify=Center,
        testid="voice-orb",
        [halo_opacity, dot_bound],
      )

      footer_children.push(orb)

      let editor_view = @UiNative.custom_view(
        "note-editor",
        grow=true,
        testid="note-editor",
        props=[
          ("value", @Ui.PropValue::Str(body_text)),
          ("placeholder", @Ui.PropValue::Str(placeholder)),
          ("editable", @Ui.PropValue::Bool(is_editable)),
          ("font_size", @Ui.PropValue::Num(m.world.config.font_size)),
          ("focus_seq", @Ui.PropValue::Num(m.focus_seq.to_double())),
        ],
      )

      let footer_view = @UiNative.hstack(
        height=24.0,
        spacing=8.0,
        align=Center,
        testid="card-footer",
        footer_children,
      )

      @UiNative.vstack(
        spacing=8.0,
        padding=@UiNative.Insets::make(top=14.0, right=16.0, bottom=8.0, left=16.0),
        grow=true,
        testid="card-root",
        [editor_view, footer_view],
      )
    },
  )
}
