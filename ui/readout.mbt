#derive(Eq, Debug)
pub(all) struct ReadoutModel {
  world : @core.World
}

#derive(Eq, Debug)
pub(all) enum ReadoutMsg {
  SyncWorld(@core.World)
}

pub fn readout_app() -> @Ui.UiComp[Unit, ReadoutModel, ReadoutMsg, @Ui.NoEnv] {
  @UiNative.component(
    "ReadoutApp",
    init = fn(_ctx) {
      _ctx.set({ world: @core.World::new() })
    },
    update = fn(_ctx, msg) {
      match msg {
        SyncWorld(w) => _ctx.set({ world: w })
      }
    },
    view = fn(_ctx, model) {
      let w = model.world
      let notes_count = w.stacks[w.active].length()
      let count_str = if notes_count == 0 {
        "Empty"
      } else if notes_count == 1 {
        "1 note"
      } else {
        "\{notes_count} notes"
      }
      
      let strip_nodes : Array[@Ui.ViewNode[ReadoutMsg, @Ui.NoEnv]] = []
      for i = 0; i < 4; i = i + 1 {
        let testid = "readout-strip-" + (i + 1).to_string()
        let color = if i == w.active {
          @UiNative.ColorToken::Pink
        } else if w.stacks[i].is_empty() {
          @UiNative.ColorToken::Tertiary
        } else {
          @UiNative.ColorToken::Secondary
        }
        strip_nodes.push(
          @UiNative.label(
            (i + 1).to_string(),
            role=@UiNative.TextRole::Mono,
            font_size=12.0,
            color=color,
            testid=testid
          )
        )
      }

      let children : Array[@Ui.ViewNode[ReadoutMsg, @Ui.NoEnv]] = [
        @UiNative.label(
          (w.active + 1).to_string(),
          font_size=26.0,
          weight=@UiNative.FontWeight::Medium,
          color=@UiNative.ColorToken::Primary,
          testid="readout-number"
        ),
        @UiNative.label(
          w.config.names[w.active],
          font_size=13.0,
          weight=@UiNative.FontWeight::Medium,
          color=@UiNative.ColorToken::Primary,
          testid="readout-name"
        ),
        @UiNative.label(
          count_str,
          role=@UiNative.TextRole::Mono,
          font_size=11.0,
          color=@UiNative.ColorToken::Secondary,
          testid="readout-count"
        ),
        @UiNative.spacer(width=14.0),
      ]
      for node in strip_nodes {
        children.push(node)
      }

      @UiNative.hstack(
        height=52.0,
        padding=@UiNative.Insets::xy(20.0, 0.0),
        spacing=10.0,
        align=@UiNative.Align::Center,
        testid="readout-root",
        children
      )
    }
  )
}
