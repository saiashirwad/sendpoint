pub(all) struct CardModel {
  world : @core.World
  focus_seq : Int
  pulse_phase : Double
  loudness : @UiNative.AnimValue
  pulse : @UiNative.AnimValue
  recording_action : @core.Action?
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
            Idle | Drafting(_) | VoicePreview(_, ..) | PasteToast(_, ..) =>
              m.loudness.set(0.0)
            _ => ()
          }
          let next_rec = if w.panel_view != @core.Settings {
            if m.recording_action is Some(_) {
              on_recording_shortcut(None)
            }
            None
          } else {
            m.recording_action
          }
          ctx.set({ ..m, world: w, focus_seq: next_seq, recording_action: next_rec })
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
      let (body_text, placeholder, is_editable, quote_text, detached_text, status_text, orb_cls, halo_alpha) = match
        m.world.mode {
        Idle =>
          ("", "Add a note… (↩ saves, ⇧↩ newline)", false, "", "", "", "bg-zinc-400/50", 0.0)
        Drafting(d) =>
          (
            d.body,
            "Add a note… (↩ saves, ⇧↩ newline)",
            true,
            d.quote,
            d.detached_quote,
            "",
            "bg-zinc-400/50",
            0.0,
          )
        Recording(d, latched~, ..) => {
          let label = m.world.voice.label()
          let st = if !label.is_empty() {
            label
          } else if latched {
            "Tap to stop"
          } else {
            "Listening…"
          }
          (d.body, "Listening…", false, d.quote, d.detached_quote, st, "bg-pink-500", 0.28)
        }
        Transcribing(d, ..) =>
          (
            d.body,
            "Transcribing…",
            false,
            d.quote,
            d.detached_quote,
            "Transcribing…",
            "bg-amber-400",
            0.22,
          )
        VoicePreview(d, ..) =>
          (
            d.body,
            "",
            false,
            d.quote,
            d.detached_quote,
            "Saved · Space edits",
            "bg-emerald-500",
            0.0,
          )
        PasteToast(_, ..) =>
          ("", "", false, "", "", "⌘Z Undo", "bg-emerald-500", 0.0)
      }

      let active = m.world.active
      let active_name = if active >= 0 && active < m.world.config.names.length() {
        m.world.config.names[active]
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
      let root_children : Array[@Ui.ViewNode[CardMsg, @Ui.NoEnv]] = []

      // Mode A: Paste Toast Banner (⌘Z Undo)
      match m.world.mode {
        PasteToast(archive, ..) => {
          let stack_label = if archive.stack >= 0 && archive.stack < m.world.config.names.length() {
            m.world.config.names[archive.stack]
          } else {
            active_name
          }
          let n = archive.notes.length()
          let plural = if n == 1 { "" } else { "s" }
          root_children.push(
            @UiNative.hstack(
              spacing=8.0,
              align=Center,
              padding=@UiNative.Insets::make(top=7.0, right=10.0, bottom=7.0, left=10.0),
              corner_radius=9.0,
              surface=SubtleCard,
              testid="paste-toast-banner",
              [
                @UiNative.vstack(width=3.0, height=16.0, class="bg-emerald-500", []),
                @UiNative.label(
                  "Pasted " + n.to_string() + " note" + plural + " from " + stack_label + " · Clipboard restored",
                  font_size=12.0,
                  weight=Medium,
                  color=Primary,
                  grow=true,
                  testid="paste-toast-text",
                ),
                @UiNative.button(
                  "Undo ⌘Z",
                  on_press=UndoPaste,
                  height=24.0,
                  testid="undo-paste-btn",
                ),
              ],
            ),
          )
        }
        VoicePreview(d, ..) => {
          root_children.push(
            @UiNative.hstack(
              spacing=8.0,
              align=Center,
              padding=@UiNative.Insets::make(top=6.0, right=10.0, bottom=6.0, left=10.0),
              corner_radius=9.0,
              surface=SubtleCard,
              testid="voice-preview-banner",
              [
                @UiNative.vstack(width=3.0, height=16.0, class="bg-emerald-500", []),
                @UiNative.label(
                  "Saved to " + active_name,
                  font_size=12.0,
                  weight=Medium,
                  color=Primary,
                  grow=true,
                  testid="voice-preview-status",
                ),
                @UiNative.button(
                  "Space · Edit",
                  on_press=EditVoicePreview,
                  height=24.0,
                  testid="edit-voice-preview-btn",
                ),
              ],
            ),
          )
          root_children.push(
            @UiNative.paragraph(
              d.body,
              font_size=13.5,
              color=Primary,
              grow=true,
              testid="voice-preview-transcript",
            ),
          )
        }
        _ =>
          if settings_open {
            // Mode B: 4-Control Native Settings View
            let key_row = fn(
              action : @core.Action,
              title : String,
              subtitle : String,
              testid : String,
            ) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
              let is_rec = m.recording_action == Some(action)
              let label_text = if is_rec {
                "Press keys…"
              } else {
                shortcut_display(m.world.config.keys[action.index()])
              }
              @UiNative.hstack(
                spacing=10.0,
                align=Center,
                [
                  @UiNative.vstack(
                    spacing=1.0,
                    grow=true,
                    [
                      @UiNative.label(title, font_size=12.5, weight=Medium, color=Primary),
                      @UiNative.label(subtitle, font_size=11.0, color=Tertiary),
                    ],
                  ),
                  @UiNative.pressable(
                    on_press=ToggleRecordShortcut(action),
                    selected=is_rec,
                    padding=@UiNative.Insets::make(top=4.0, right=10.0, bottom=4.0, left=10.0),
                    corner_radius=6.0,
                    surface=SubtleCard,
                    testid~,
                    [
                      @UiNative.label(
                        label_text,
                        role=Mono,
                        font_size=11.5,
                        color=if is_rec { Pink } else { Primary },
                        testid=testid + "-label",
                      ),
                    ],
                  ),
                ],
              )
            }

            root_children.push(
              @UiNative.vstack(
                spacing=10.0,
                padding=@UiNative.Insets::make(top=2.0, bottom=4.0),
                testid="settings-panel",
                [
                  key_row(@core.Note, "Capture Note", "Open panel with current selection", "shortcut-rec-note"),
                  key_row(@core.Speak, "Speak Note", "Hybrid: tap latches · hold stops on release", "shortcut-rec-speak"),
                  key_row(@core.Paste, "Paste Stack", "Restores clipboard · 1-step ⌘Z undo", "shortcut-rec-paste"),
                  @UiNative.divider(),
                  @UiNative.hstack(
                    spacing=10.0,
                    align=Center,
                    [
                      @UiNative.vstack(
                        spacing=1.0,
                        grow=true,
                        [
                          @UiNative.label("Voice Model", font_size=12.5, weight=Medium, color=Primary),
                          @UiNative.label("On-device Metal Qwen3-ASR", font_size=11.0, color=Tertiary),
                        ],
                      ),
                      @UiNative.segmented(
                        [
                          ("Qwen/Qwen3-ASR-1.7B", "Accurate 1.7B"),
                          ("Qwen/Qwen3-ASR-0.6B", "Fast 0.6B"),
                        ],
                        selected=m.world.config.voice_model,
                        on_change=fn(v) { SetVoiceModel(v) },
                        testid="voice-model-seg",
                      ),
                    ],
                  ),
                ],
              ),
            )
          } else {
            // Mode C: Capture + Optional Inline Stack Drawer
            if drawer_open {
              let note_nodes : Array[@Ui.ViewNode[CardMsg, @Ui.NoEnv]] = []
              if active_notes.is_empty() {
                note_nodes.push(
                  @UiNative.label(
                    "No notes in " + active_name + " yet.",
                    font_size=12.0,
                    color=Tertiary,
                    testid="stack-empty-label",
                  ),
                )
              } else {
                for idx = 0; idx < active_notes.length(); idx = idx + 1 {
                  let note = active_notes[idx]
                  let row_children : Array[@Ui.ViewNode[CardMsg, @Ui.NoEnv]] = []
                  if !note.quote.is_empty() {
                    row_children.push(
                      @UiNative.hstack(
                        spacing=6.0,
                        align=Center,
                        [
                          @UiNative.vstack(width=2.0, height=13.0, class="bg-pink-500", []),
                          @UiNative.label(
                            single_line_excerpt(note.quote, 52),
                            font_size=11.0,
                            color=Secondary,
                            grow=true,
                            testid="stack-note-quote-" + idx.to_string(),
                          ),
                        ],
                      ),
                    )
                  }
                  let note_idx = idx
                  row_children.push(
                    @UiNative.hstack(
                      spacing=6.0,
                      align=Center,
                      [
                        @UiNative.text_field(
                          value=note.body,
                          on_edit=fn(s) { EditNote(note_idx, s) },
                          placeholder="(empty note)",
                          grow=true,
                          height=22.0,
                          testid="stack-note-body-" + idx.to_string(),
                        ),
                        @UiNative.pressable(
                          on_press=DeleteNote(note_idx),
                          padding=@UiNative.Insets::make(top=2.0, right=6.0, bottom=2.0, left=6.0),
                          corner_radius=5.0,
                          testid="stack-note-delete-" + idx.to_string(),
                          [
                            @UiNative.label("⌫", role=Mono, font_size=11.0, color=Tertiary),
                          ],
                        ),
                      ],
                    ),
                  )
                  note_nodes.push(
                    @UiNative.vstack(
                      spacing=4.0,
                      padding=@UiNative.Insets::make(top=6.0, right=8.0, bottom=6.0, left=8.0),
                      corner_radius=8.0,
                      surface=SubtleCard,
                      key="note-" + idx.to_string(),
                      testid="stack-note-" + idx.to_string(),
                      row_children,
                    ),
                  )
                }
              }

              let drawer_head = @UiNative.hstack(
                spacing=8.0,
                align=Center,
                [
                  @UiNative.text_field(
                    value=active_name,
                    on_edit=fn(s) { RenameStack(s) },
                    placeholder="Stack name",
                    grow=true,
                    height=24.0,
                    testid="stack-title-input",
                  ),
                  @UiNative.pressable(
                    on_press=ToggleDrawer,
                    padding=@UiNative.Insets::make(top=2.0, right=6.0, bottom=2.0, left=6.0),
                    corner_radius=5.0,
                    testid="collapse-drawer",
                    [
                      @UiNative.label("↓ Collapse", role=Mono, font_size=11.0, color=Tertiary),
                    ],
                  ),
                ],
              )

              let prompt_row = @UiNative.hstack(
                spacing=6.0,
                align=Center,
                padding=@UiNative.Insets::make(top=4.0, right=8.0, bottom=4.0, left=8.0),
                corner_radius=7.0,
                surface=SubtleCard,
                testid="stack-prompt-row",
                [
                  @UiNative.label("Prompt", role=Mono, font_size=10.5, color=Tertiary),
                  @UiNative.text_field(
                    value=active_prompt,
                    on_edit=fn(s) { SetStackPrompt(s) },
                    placeholder="Optional export header for " + active_name + "…",
                    grow=true,
                    height=22.0,
                    testid="stack-prompt-input",
                  ),
                ],
              )

              let mut notes_h = 0.0
              if active_notes.is_empty() {
                notes_h = 28.0
              } else {
                for n in active_notes {
                  notes_h += if n.quote.is_empty() { 40.0 } else { 62.0 }
                }
                if notes_h > 176.0 {
                  notes_h = 176.0
                }
              }

              let notes_scroll = @UiNative.scroll(
                spacing=6.0,
                height=notes_h,
                testid="stack-notes-scroll",
                note_nodes,
              )

              root_children.push(
                @UiNative.vstack(
                  spacing=8.0,
                  padding=@UiNative.Insets::make(bottom=6.0),
                  testid="stack-drawer",
                  [drawer_head, prompt_row, notes_scroll, @UiNative.divider(testid="drawer-divider")],
                ),
              )
            }

            if !drawer_open {
              if !quote_text.is_empty() {
                let chip_children : Array[@Ui.ViewNode[CardMsg, @Ui.NoEnv]] = [
                  @UiNative.vstack(width=2.0, height=14.0, class="bg-pink-500", []),
                  @UiNative.label(
                    "> " + single_line_excerpt(quote_text, 52),
                    role=Mono,
                    font_size=11.0,
                    color=Secondary,
                    grow=true,
                    testid="excerpt-text",
                  ),
                ]
                if is_editable {
                  chip_children.push(
                    @UiNative.pressable(
                      on_press=DetachExcerpt,
                      padding=@UiNative.Insets::make(top=1.0, right=5.0, bottom=1.0, left=5.0),
                      corner_radius=5.0,
                      testid="detach-excerpt",
                      [@UiNative.label("×", role=Mono, font_size=11.5, color=Tertiary)],
                    ),
                  )
                }
                root_children.push(
                  @UiNative.hstack(
                    spacing=8.0,
                    align=Center,
                    padding=@UiNative.Insets::make(top=5.0, right=8.0, bottom=5.0, left=8.0),
                    corner_radius=7.0,
                    surface=SubtleCard,
                    testid="excerpt-chip",
                    chip_children,
                  ),
                )
              } else if !detached_text.is_empty() && is_editable {
                root_children.push(
                  @UiNative.hstack(
                    spacing=0.0,
                    align=Center,
                    [
                      @UiNative.pressable(
                        on_press=ReattachExcerpt,
                        padding=@UiNative.Insets::make(top=3.0, right=8.0, bottom=3.0, left=8.0),
                        corner_radius=6.0,
                        testid="restore-excerpt",
                        [
                          @UiNative.label(
                            "+ Re-attach selection excerpt",
                            role=Mono,
                            font_size=11.0,
                            color=Tertiary,
                          ),
                        ],
                      ),
                      @UiNative.spacer(grow=true),
                    ],
                  ),
                )
              }
            }

            let editor_view = @UiNative.custom_view(
              "note-editor",
              grow=true,
              min_height=if drawer_open { 42.0 } else { 64.0 },
              testid="note-editor",
              props=[
                ("value", @Ui.PropValue::Str(body_text)),
                ("placeholder", @Ui.PropValue::Str(placeholder)),
                ("editable", @Ui.PropValue::Bool(is_editable)),
                ("font_size", @Ui.PropValue::Num(m.world.config.font_size)),
                ("focus_seq", @Ui.PropValue::Num(m.focus_seq.to_double())),
              ],
            )
            root_children.push(editor_view)
          }
      }

      // Unified Footer Bar
      let pill_nodes : Array[@Ui.ViewNode[CardMsg, @Ui.NoEnv]] = []
      let n_stacks = m.world.stacks.length().min(m.world.config.names.length())
      for i = 0; i < n_stacks; i = i + 1 {
        let is_active = i == active
        let cnt = m.world.stacks[i].length()
        let label_color : @UiNative.ColorToken = if is_active {
          Primary
        } else if cnt > 0 {
          Secondary
        } else {
          Tertiary
        }
        let s_name = short_stack_name(m.world.config.names[i])
        let idx = i
        let pill_num = (i + 1).to_string()
        pill_nodes.push(
          @UiNative.pressable(
            on_press=SelectStack(idx),
            selected=is_active,
            corner_radius=6.0,
            padding=@UiNative.Insets::make(top=3.0, right=6.0, bottom=3.0, left=6.0),
            testid="stack-pill-" + pill_num,
            [
              @UiNative.hstack(
                spacing=4.0,
                align=Center,
                [
                  @UiNative.label(
                    pill_num + " " + s_name,
                    font_size=11.0,
                    weight=if is_active { Medium } else { Regular },
                    color=label_color,
                    testid="stack-pill-name-" + pill_num,
                  ),
                  @UiNative.label(
                    cnt.to_string(),
                    role=Mono,
                    font_size=10.5,
                    color=if is_active { Secondary } else { Tertiary },
                    testid="stack-pill-count-" + pill_num,
                  ),
                ],
              ),
            ],
          ),
        )
      }

      let footer_children : Array[@Ui.ViewNode[CardMsg, @Ui.NoEnv]] = [
        @UiNative.hstack(spacing=3.0, align=Center, testid="stack-pills", pill_nodes),
        @UiNative.spacer(grow=true),
      ]

      if settings_open {
        footer_children.push(
          @UiNative.pressable(
            on_press=ToggleSettings,
            padding=@UiNative.Insets::make(top=2.0, right=6.0, bottom=2.0, left=6.0),
            corner_radius=5.0,
            testid="settings-done",
            [@UiNative.label("⌘, Done", role=Mono, font_size=10.5, color=Secondary)],
          ),
        )
      } else if !status_text.is_empty() {
        footer_children.push(
          @UiNative.label(
            status_text,
            font_size=11.0,
            weight=Medium,
            color=Orange,
            testid="voice-status",
          ),
        )
      } else {
        footer_children.push(
          @UiNative.pressable(
            on_press=ToggleDrawer,
            padding=@UiNative.Insets::make(top=2.0, right=5.0, bottom=2.0, left=5.0),
            corner_radius=5.0,
            testid="drawer-toggle",
            [
              @UiNative.label(
                if drawer_open { "↓ Stack" } else { "↩ Save · ↑" },
                role=Mono,
                font_size=10.5,
                color=Tertiary,
              ),
            ],
          ),
        )
      }

      let halo = @UiNative.zstack(
        width=22.0,
        height=22.0,
        corner_radius=11.0,
        class=orb_cls,
        [],
      )
      let halo_bound = @UiNative.bind_scale(halo, fn() { 1.0 + m.loudness.get() * 0.6 })
      let halo_opacity = @UiNative.bind_opacity(halo_bound, fn() { halo_alpha })

      let dot = @UiNative.zstack(
        width=8.0,
        height=8.0,
        corner_radius=4.0,
        class=orb_cls,
        [],
      )
      let dot_bound = @UiNative.bind_scale(dot, fn() { m.pulse.get() })

      let orb = @UiNative.pressable(
        on_press=ToggleVoice,
        width=24.0,
        height=24.0,
        align=Center,
        justify=Center,
        corner_radius=12.0,
        testid="voice-orb",
        [
          @UiNative.zstack(
            width=22.0,
            height=22.0,
            align=Center,
            justify=Center,
            [halo_opacity, dot_bound],
          ),
        ],
      )
      footer_children.push(orb)

      let footer_view = @UiNative.hstack(
        height=26.0,
        spacing=6.0,
        align=Center,
        testid="card-footer",
        footer_children,
      )
      root_children.push(footer_view)

      @UiNative.vstack(
        spacing=8.0,
        padding=@UiNative.Insets::make(top=12.0, right=14.0, bottom=8.0, left=14.0),
        grow=true,
        testid="card-root",
        root_children,
      )
    },
  )
}
