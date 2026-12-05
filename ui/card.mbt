pub(all) struct CardModel {
  world : @core.World
  focus_seq : Int
  pulse_phase : Double
  loudness : @UiNative.AnimValue
  pulse : @UiNative.AnimValue
  recording_action : @core.Action?
  levels : Array[Double]
  rec_ticks : Int
}

#derive(Eq, Debug)
pub(all) enum CardMsg {
  SyncWorld(@core.World)
  SetLoudness(Double)
  PulseTick(Double)
  EditorInput(String)
  RequestCommit
  RequestCancel
  SelectStack(Int)
  DetachExcerpt
  ReattachExcerpt
  ToggleVoice
  ToggleDrawer
  ToggleSettings
  RenameStack(String)
  SetStackPrompt(String)
  EditNote(Int, String)
  DeleteNote(Int)
  EditVoicePreview
  UndoPaste
  ToggleRecordShortcut(@core.Action)
  ClearRecordShortcut
  SetVoiceModel(String)
}

fn single_line_excerpt(s : String, max_chars : Int) -> String {
  let buf = StringBuilder()
  let mut count = 0
  let mut prev_space = false
  for ch in s {
    let is_ws = ch == '\n' || ch == '\r' || ch == '\t' || ch == ' '
    if is_ws {
      if count > 0 && !prev_space {
        buf.write_char(' ')
        count += 1
        prev_space = true
      }
    } else {
      buf.write_char(ch)
      count += 1
      prev_space = false
    }
    if count >= max_chars {
      buf.write_char('…')
      break
    }
  }
  buf.to_string().trim().to_owned()
}

fn short_stack_name(name : String) -> String {
  for part in name.split(" ") {
    let t = part.trim().to_owned()
    if !t.is_empty() {
      return t
    }
  }
  name
}

fn shortcut_display(sc : @core.Shortcut?) -> String {
  match sc {
    Some(s) => @core.shortcut_label(s)
    None => "Off"
  }
}


// Graphite palette: greys only; red is reserved for the live microphone.
let ink_primary = "#F2F2F0"

let ink_tertiary = "#8E8E8A"

let ink_key = "#C7C7C3"

let hairline_class = "bg-[#FFFFFF14]"

let wave_bars = 44

let tick_ms = 33

///|
/// SF Pro text in an exact Graphite ink colour.
fn ink_text(
  text : String,
  size : Double,
  ink : String,
  weight? : @UiNative.FontWeight = Regular,
  grow? : Bool = false,
  flex_shrink? : Double,
  testid? : String,
) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  @UiNative.label(
    text,
    font_size=size,
    weight~,
    grow~,
    flex_shrink?,
    class="text-[" + ink + "]",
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
  weight? : @UiNative.FontWeight = Regular,
  grow? : Bool = false,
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
fn keep_native_font(node : @Ui.ViewNode[CardMsg, @Ui.NoEnv]) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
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
fn dot(color_class : String, testid? : String) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  @UiNative.vstack(
    width=7.0,
    height=7.0,
    class=color_class + " rounded-[3.5px]",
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
fn hint(key : String, word : String, on_press : CardMsg?, testid : String) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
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
fn format_elapsed(ticks : Int) -> String {
  let secs = ticks * tick_ms / 1000
  let s = secs % 60
  (secs / 60).to_string() + ":" + (if s < 10 { "0" } else { "" }) + s.to_string()
}

///|
/// Thin rounded bars driven by loudness history (newest on the right).
fn waveform(levels : Array[Double], frozen : Bool) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  let bars : Array[@Ui.ViewNode[CardMsg, @Ui.NoEnv]] = []
  let n = levels.length()
  for i = 0; i < wave_bars; i = i + 1 {
    let src = n - wave_bars + i
    let lvl = if src >= 0 { levels[src] } else { 0.0 }
    let mut h = 6.0 + lvl.max(0.0).min(1.0) * 34.0
    if frozen {
      // Trailing bars settle flat while the model transcribes.
      let tail = wave_bars - 1 - i
      if tail < 10 {
        h = 6.0 + (h - 6.0) * tail.to_double() / 10.0
      }
    }
    bars.push(
      @UiNative.vstack(
        width=3.0,
        height=h.round(),
        class=(if frozen { "bg-[#48484A]" } else { "bg-[#F2F2F0]" }) +
          " rounded-[1.5px]",
        key="bar-" + i.to_string(),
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
    [
      @UiNative.hstack(
        height=44.0,
        align=Center,
        justify=SpaceBetween,
        bars,
      ),
    ],
  )
}

pub fn card_app(
  on_edit~ : (String) -> Unit,
  on_commit~ : () -> Unit,
  on_cancel~ : () -> Unit,
  on_select_stack~ : (Int) -> Unit = fn(_) { () },
  on_detach_excerpt~ : () -> Unit = fn() { () },
  on_reattach_excerpt~ : () -> Unit = fn() { () },
  on_toggle_voice~ : () -> Unit = fn() { () },
  on_toggle_drawer~ : () -> Unit = fn() { () },
  on_toggle_settings~ : () -> Unit = fn() { () },
  on_rename_stack~ : (String) -> Unit = fn(_) { () },
  on_set_prompt~ : (String) -> Unit = fn(_) { () },
  on_edit_note~ : (Int, String) -> Unit = fn(_, _) { () },
  on_delete_note~ : (Int) -> Unit = fn(_) { () },
  on_edit_voice_preview~ : () -> Unit = fn() { () },
  on_undo_paste~ : () -> Unit = fn() { () },
  on_recording_shortcut~ : (@core.Action?) -> Unit = fn(_) { () },
  on_set_voice_model~ : (String) -> Unit = fn(_) { () },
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
        recording_action: None,
        levels: [],
        rec_ticks: 0,
      }
      _ctx.set(model)
    },
    update=fn(ctx, msg) {
      let m = ctx.model()
      match msg {
        SyncWorld(w) => {
          let entered_drafting = match (m.world.mode, w.mode) {
            (Drafting(_), Drafting(_)) =>
              m.world.panel_view != w.panel_view && w.panel_view == Capture
            (_, Drafting(_)) => w.panel_view == Capture
            _ => false
          }
          let next_seq = if entered_drafting { m.focus_seq + 1 } else { m.focus_seq }
          match w.mode {
            Idle | Drafting(_) | VoicePreview(_, ..) | PasteToast(_, ..) | Notice(_, ..) =>
              m.loudness.set(0.0)
            _ => ()
          }
          let (levels, rec_ticks) = match (m.world.mode, w.mode) {
            (Recording(_, ..), Recording(_, ..)) | (_, Transcribing(_, ..)) =>
              (m.levels, m.rec_ticks)
            _ => ([], 0)
          }
          let next_rec = if w.panel_view != @core.Settings {
            if m.recording_action is Some(_) {
              on_recording_shortcut(None)
            }
            None
          } else {
            m.recording_action
          }
          ctx.set({
            ..m,
            world: w,
            focus_seq: next_seq,
            recording_action: next_rec,
            levels,
            rec_ticks,
          })
        }
        SetLoudness(v) => {
          m.loudness.set(v)
          if m.world.mode is Recording(_, ..) {
            let ticks = m.rec_ticks + 1
            // Sample every other tick so the bars cover ~3s of speech.
            let levels = if ticks % 2 == 0 {
              let next = m.levels.copy()
              next.push(v)
              if next.length() > wave_bars {
                next.remove(0) |> ignore
              }
              next
            } else {
              m.levels
            }
            ctx.set({ ..m, levels, rec_ticks: ticks })
          } else {
            ctx.set(m)
          }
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
        SelectStack(idx) => {
          on_select_stack(idx)
          ctx.set(m)
        }
        DetachExcerpt => {
          on_detach_excerpt()
          ctx.set(m)
        }
        ReattachExcerpt => {
          on_reattach_excerpt()
          ctx.set(m)
        }
        ToggleVoice => {
          on_toggle_voice()
          ctx.set(m)
        }
        ToggleDrawer => {
          on_toggle_drawer()
          ctx.set(m)
        }
        ToggleSettings => {
          on_toggle_settings()
          ctx.set(m)
        }
        RenameStack(name) => {
          on_rename_stack(name)
          ctx.set(m)
        }
        SetStackPrompt(prompt) => {
          on_set_prompt(prompt)
          ctx.set(m)
        }
        EditNote(idx, body) => {
          on_edit_note(idx, body)
          ctx.set(m)
        }
        DeleteNote(idx) => {
          on_delete_note(idx)
          ctx.set(m)
        }
        EditVoicePreview => {
          on_edit_voice_preview()
          ctx.set(m)
        }
        UndoPaste => {
          on_undo_paste()
          ctx.set(m)
        }
        ToggleRecordShortcut(action) => {
          let next = if m.recording_action == Some(action) {
            None
          } else {
            Some(action)
          }
          on_recording_shortcut(next)
          ctx.set({ ..m, recording_action: next })
        }
        ClearRecordShortcut => {
          if m.recording_action is Some(_) {
            on_recording_shortcut(None)
          }
          ctx.set({ ..m, recording_action: None })
        }
        SetVoiceModel(model_id) => {
          on_set_voice_model(model_id)
          ctx.set(m)
        }
      }
    },
    view=fn(_ctx, m) {
      let names = m.world.config.names
      let active = m.world.active
      let active_name = if active >= 0 && active < names.length() {
        names[active]
      } else {
        "Inbox"
      }
      let active_prompt = if active >= 0 && active < m.world.prompts.length() {
        m.world.prompts[active]
      } else {
        ""
      }
      let active_notes = if active >= 0 && active < m.world.stacks.length() {
        m.world.stacks[active]
      } else {
        []
      }
      let drawer_open = m.world.panel_view == @core.StackDrawer
      let settings_open = m.world.panel_view == @core.Settings

      // Footer: stacks as plain text buttons on the left.
      let stack_nodes : Array[@Ui.ViewNode[CardMsg, @Ui.NoEnv]] = []
      let n_stacks = m.world.stacks.length().min(names.length())
      for i = 0; i < n_stacks; i = i + 1 {
        let is_active = i == active
        let cnt = m.world.stacks[i].length()
        let num = (i + 1).to_string()
        let parts : Array[@Ui.ViewNode[CardMsg, @Ui.NoEnv]] = [
          ink_text(
            short_stack_name(names[i]),
            12.0,
            if is_active { ink_primary } else { ink_tertiary },
            weight=if is_active { Semibold } else { Medium },
            testid="stack-pill-name-" + num,
          ),
        ]
        if cnt > 0 {
          parts.push(
            ink_text(
              cnt.to_string(),
              10.5,
              ink_tertiary,
              weight=Medium,
              testid="stack-pill-count-" + num,
            ),
          )
        }
        stack_nodes.push(
          @UiNative.pressable(
            // Clicking the active stack opens (or closes) its drawer.
            on_press=if is_active { ToggleDrawer } else { SelectStack(i) },
            testid="stack-pill-" + num,
            [@UiNative.hstack(spacing=5.0, align=End, parts)],
          ),
        )
      }
      let stacks_nav = @UiNative.hstack(
        spacing=14.0,
        align=Center,
        testid="stack-pills",
        stack_nodes,
      )
      let footer = fn(show_stacks : Bool, status : @Ui.ViewNode[CardMsg, @Ui.NoEnv]) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
        let kids : Array[@Ui.ViewNode[CardMsg, @Ui.NoEnv]] = []
        if show_stacks {
          kids.push(stacks_nav)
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
      let root = fn(compact : Bool, kids : Array[@Ui.ViewNode[CardMsg, @Ui.NoEnv]]) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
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
      let editor = fn(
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
      match m.world.mode {
        Notice(text, ..) =>
          @UiNative.hstack(
            align=Center,
            justify=Center,
            padding=@UiNative.Insets::make(top=8.0, right=14.0, bottom=8.0, left=14.0),
            grow=true,
            testid="card-root",
            [ink_text(text, 13.0, ink_key, weight=Medium, testid="notice-text")],
          )
        PasteToast(archive, ..) => {
          let stack_label = if archive.stack >= 0 && archive.stack < names.length() {
            names[archive.stack]
          } else {
            active_name
          }
          let n = archive.notes.length()
          let plural = if n == 1 { "" } else { "s" }
          root(true, [
            @UiNative.hstack(
              spacing=16.0,
              align=Center,
              testid="paste-toast-banner",
              [
                ink_text(
                  "Pasted " + n.to_string() + " note" + plural + " from " + stack_label,
                  15.0,
                  ink_primary,
                  weight=Medium,
                  grow=true,
                  flex_shrink=1.0,
                  testid="paste-toast-text",
                ),
                hint("⌘Z", "Undo", Some(UndoPaste), "undo-paste-btn"),
              ],
            ),
          ])
        }
        VoicePreview(d, ..) =>
          root(true, [
            @UiNative.hstack(
              spacing=16.0,
              align=Center,
              testid="voice-preview-banner",
              [
                @UiNative.vstack(spacing=3.0, grow=true, flex_shrink=1.0, [
                  ink_text(
                    "Saved to " + active_name,
                    15.0,
                    ink_primary,
                    weight=Medium,
                    testid="voice-preview-status",
                  ),
                  ink_text(
                    single_line_excerpt(d.body, 240),
                    13.0,
                    ink_tertiary,
                    flex_shrink=1.0,
                    testid="voice-preview-transcript",
                  ),
                ]),
                hint("Space", "Edit", Some(EditVoicePreview), "edit-voice-preview-btn"),
              ],
            ),
          ])
        _ =>
          if settings_open {
            let key_row = fn(
              action : @core.Action,
              title : String,
              subtitle : String,
              testid : String,
            ) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
              let is_rec = m.recording_action == Some(action)
              let label_text = if is_rec {
                "Type shortcut…"
              } else {
                shortcut_display(m.world.config.keys[action.index()])
              }
              settings_row(
                title,
                if is_rec { "Esc cancels · ⌫ clears" } else { subtitle },
                @UiNative.pressable(
                  on_press=ToggleRecordShortcut(action),
                  testid~,
                  [
                    @UiNative.hstack(
                      height=24.0,
                      min_width=44.0,
                      align=Center,
                      justify=Center,
                      padding=@UiNative.Insets::make(
                        left=if is_rec { 10.0 } else { 8.0 },
                        right=if is_rec { 10.0 } else { 8.0 },
                      ),
                      class=if is_rec {
                        "bg-[#FFFFFF1F] rounded-[6px] border border-[#F2F2F08C]"
                      } else {
                        "bg-[#2C2C2E] rounded-[6px] border border-[#FFFFFF1A]"
                      },
                      [
                        ink_text(
                          label_text,
                          if is_rec { 12.0 } else { 11.5 },
                          if is_rec { ink_primary } else { ink_key },
                          weight=Medium,
                          testid=testid + "-label",
                        ),
                      ],
                    ),
                  ],
                ),
              )
            }
            let segment = fn(value : String, text : String, idx : Int) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
              let selected = m.world.config.voice_model == value
              @UiNative.pressable(
                on_press=SetVoiceModel(value),
                testid="voice-model-seg-" + idx.to_string(),
                [
                  @UiNative.hstack(
                    padding=@UiNative.Insets::make(
                      top=4.0,
                      right=10.0,
                      bottom=4.0,
                      left=10.0,
                    ),
                    class=if selected {
                      "bg-[#3A3A3C] rounded-[6px]"
                    } else {
                      "rounded-[6px]"
                    },
                    [
                      ink_text(
                        text,
                        12.0,
                        if selected { ink_primary } else { ink_tertiary },
                        weight=Medium,
                      ),
                    ],
                  ),
                ],
              )
            }
            root(false, [
              @UiNative.vstack(grow=true, testid="settings-panel", [
                key_row(
                  @core.Note,
                  "Capture note",
                  "Opens with the current selection",
                  "shortcut-rec-note",
                ),
                hairline(),
                key_row(
                  @core.Speak,
                  "Speak note",
                  "Tap to latch, hold to talk",
                  "shortcut-rec-speak",
                ),
                hairline(),
                key_row(
                  @core.Paste,
                  "Paste stack",
                  "Restores your clipboard after",
                  "shortcut-rec-paste",
                ),
                hairline(),
                settings_row(
                  "Voice model",
                  "On-device, Qwen3-ASR",
                  @UiNative.hstack(
                    padding=@UiNative.Insets::make(
                      top=2.0,
                      right=2.0,
                      bottom=2.0,
                      left=2.0,
                    ),
                    class="bg-[#FFFFFF0F] rounded-[8px]",
                    testid="voice-model-seg",
                    [
                      segment("Qwen/Qwen3-ASR-1.7B", "Accurate 1.7B", 0),
                      segment("Qwen/Qwen3-ASR-0.6B", "Fast 0.6B", 1),
                    ],
                  ),
                ),
              ]),
              footer(false, hint("⌘,", "Done", Some(ToggleSettings), "settings-done")),
            ])
          } else if drawer_open {
            let note_nodes : Array[@Ui.ViewNode[CardMsg, @Ui.NoEnv]] = []
            for idx = 0; idx < active_notes.length(); idx = idx + 1 {
              let note = active_notes[idx]
              let text_col : Array[@Ui.ViewNode[CardMsg, @Ui.NoEnv]] = []
              if !note.quote.is_empty() {
                text_col.push(
                  mono_text(
                    single_line_excerpt(note.quote, 120),
                    12.0,
                    Secondary,
                    flex_shrink=1.0,
                    testid="stack-note-quote-" + idx.to_string(),
                  ),
                )
              }
              let note_idx = idx
              text_col.push(
                @UiNative.text_field(
                  value=note.body,
                  on_edit=fn(s) { EditNote(note_idx, s) },
                  placeholder="(empty note)",
                  height=20.0,
                  class="text-[14.5px] text-[#F2F2F0]",
                  testid="stack-note-body-" + idx.to_string(),
                ),
              )
              note_nodes.push(
                @UiNative.vstack(key="note-" + idx.to_string(), [
                  hairline(),
                  @UiNative.hstack(
                    spacing=12.0,
                    align=Start,
                    padding=@UiNative.Insets::make(top=11.0, bottom=11.0),
                    testid="stack-note-" + idx.to_string(),
                    [
                      mono_text(
                        (idx + 1).to_string(),
                        12.0,
                        Secondary,
                        weight=Medium,
                      ),
                      @UiNative.vstack(
                        spacing=3.0,
                        grow=true,
                        flex_shrink=1.0,
                        text_col,
                      ),
                      @UiNative.pressable(
                        on_press=DeleteNote(note_idx),
                        width=16.0,
                        height=20.0,
                        align=Center,
                        justify=Center,
                        testid="stack-note-delete-" + idx.to_string(),
                        [ink_text("×", 15.0, ink_tertiary)],
                      ),
                    ],
                  ),
                ]),
              )
            }
            if active_notes.is_empty() {
              note_nodes.push(
                @UiNative.vstack(
                  padding=@UiNative.Insets::make(top=11.0, bottom=11.0),
                  [
                    hairline(),
                    ink_text(
                      "No notes in " + active_name + " yet.",
                      13.0,
                      ink_tertiary,
                      testid="stack-empty-label",
                    ),
                  ],
                ),
              )
            }
            let n_notes = active_notes.length()
            root(false, [
              @UiNative.vstack(spacing=14.0, testid="stack-drawer", [
                @UiNative.hstack(spacing=12.0, align=Center, [
                  @UiNative.text_field(
                    value=active_name,
                    on_edit=fn(s) { RenameStack(s) },
                    placeholder="Stack name",
                    grow=true,
                    height=22.0,
                    class="text-[17px] font-semibold text-[#F2F2F0]",
                    testid="stack-title-input",
                  ),
                  ink_text(
                    n_notes.to_string() + (if n_notes == 1 { " note" } else { " notes" }),
                    12.0,
                    ink_tertiary,
                    testid="stack-count-label",
                  ),
                ]),
                @UiNative.vstack(spacing=4.0, [
                  ink_text("Paste prompt", 11.5, ink_tertiary, weight=Medium),
                  @UiNative.hstack(
                    align=Center,
                    padding=@UiNative.Insets::make(
                      top=7.0,
                      right=10.0,
                      bottom=7.0,
                      left=10.0,
                    ),
                    class="bg-[#FFFFFF0D] rounded-[8px]",
                    testid="stack-prompt-row",
                    [
                      @UiNative.text_field(
                        value=active_prompt,
                        on_edit=fn(s) { SetStackPrompt(s) },
                        placeholder="Optional header when pasting " +
                          active_name,
                        grow=true,
                        height=18.0,
                        class="text-[13px] text-[#B4B4B0]",
                        testid="stack-prompt-input",
                      ),
                    ],
                  ),
                ]),
                @UiNative.scroll(
                  height=drawer_notes_height(active_notes),
                  testid="stack-notes-scroll",
                  note_nodes,
                ),
              ]),
              @UiNative.vstack(grow=true, spacing=10.0, [
                hairline(),
                editor(
                  match m.world.mode {
                    Drafting(d) => d.body
                    _ => ""
                  },
                  "Add a note to " + active_name + "…",
                  m.world.mode is Drafting(_),
                  22.0,
                ),
              ]),
              footer(true, hint("Esc", "Close", Some(RequestCancel), "drawer-close")),
            ])
          } else {
            // Capture, Recording and Transcribing share one layout.
            let (draft, editable) : (@core.Draft, Bool) = match m.world.mode {
              Drafting(d) => (d, true)
              Recording(d, ..) | Transcribing(d, ..) => (d, false)
              _ => (@core.Draft::new(quote="", body=""), false)
            }
            let kids : Array[@Ui.ViewNode[CardMsg, @Ui.NoEnv]] = []
            if !draft.quote.is_empty() {
              // Quoted selection: plain mono line; the detach control sits at
              // the far edge so it never reads as part of the quoted text.
              let row : Array[@Ui.ViewNode[CardMsg, @Ui.NoEnv]] = [
                mono_text(
                  single_line_excerpt(draft.quote, 200),
                  12.0,
                  Secondary,
                  flex_shrink=1.0,
                  testid="excerpt-text",
                ),
                @UiNative.spacer(grow=true),
              ]
              if editable {
                row.push(
                  @UiNative.pressable(
                    on_press=DetachExcerpt,
                    width=16.0,
                    height=16.0,
                    align=Center,
                    justify=Center,
                    testid="detach-excerpt",
                    [ink_text("×", 13.0, ink_tertiary)],
                  ),
                )
              }
              kids.push(
                @UiNative.hstack(
                  spacing=12.0,
                  align=Center,
                  testid="excerpt-chip",
                  row,
                ),
              )
            } else if !draft.detached_quote.is_empty() && editable {
              kids.push(
                @UiNative.hstack(align=Center, [
                  @UiNative.pressable(
                    on_press=ReattachExcerpt,
                    testid="restore-excerpt",
                    [
                      ink_text(
                        "+ Quote selection",
                        12.0,
                        ink_tertiary,
                        weight=Medium,
                      ),
                    ],
                  ),
                  @UiNative.spacer(grow=true),
                ]),
              )
            }
            let status = match m.world.mode {
              Recording(_, ..) => {
                let label = m.world.voice.label()
                let red = @UiNative.bind_scale(dot("bg-[#FF5A4E]"), fn() {
                  m.pulse.get()
                })
                @UiNative.hstack(spacing=7.0, align=Center, [
                  red,
                  if label.is_empty() {
                    mono_text(
                      format_elapsed(m.rec_ticks),
                      12.0,
                      Primary,
                      weight=Medium,
                      testid="voice-status",
                    )
                  } else {
                    ink_text(label, 12.0, ink_primary, weight=Medium, testid="voice-status")
                  },
                ])
              }
              Transcribing(_, ..) =>
                @UiNative.hstack(spacing=7.0, align=Center, [
                  dot("bg-[#8E8E8A]"),
                  ink_text(
                    "Transcribing",
                    12.0,
                    ink_tertiary,
                    weight=Medium,
                    testid="voice-status",
                  ),
                ])
              _ => hint("↩", "Save", Some(RequestCommit), "save-hint")
            }
            match m.world.mode {
              Recording(_, ..) => kids.push(waveform(m.levels, false))
              Transcribing(_, ..) => kids.push(waveform(m.levels, true))
              _ => kids.push(editor(draft.body, "Add a note…", editable, 64.0))
            }
            kids.push(footer(true, status))
            root(false, kids)
          }
      }
    },
  )
}

///|
fn settings_row(title : String, subtitle : String, control : @Ui.ViewNode[CardMsg, @Ui.NoEnv]) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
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

///|
/// Height of the drawer's scrolling notes list; shared with the panel sizing.
pub fn drawer_notes_height(notes : Array[@core.Note]) -> Double {
  if notes.is_empty() {
    return 40.0
  }
  let mut h = 0.0
  for n in notes {
    h += if n.quote.is_empty() { 43.0 } else { 62.0 }
  }
  h.min(248.0)
}
