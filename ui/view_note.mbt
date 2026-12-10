///|
/// The note: the typing state (`Drafting`, capture view) as one slim editor
/// row that hangs under the passage it answers.

///|
/// Corner radius of the note at every height.
pub let note_radius : Double = 15.0

///|
/// Horizontal text inset: clear of the ceramic lip and groove.
let note_pad_x : Double = 14.0

///|
let note_pad_y : Double = 9.0

///|
/// Narrowest note beside a short passage.
let note_min_width : Double = 260.0

///|
/// The pointer excerpt: one mono line above the editor.
let note_excerpt_h : Double = 14.0

///|
let note_excerpt_size : Double = 10.5

///|
let note_excerpt_gap : Double = 2.0

///|
/// Slot kept at the right for the `↩` key, so the editor's wrap width does
/// not change when it appears.
let note_return_w : Double = 26.0

///|
let note_return_gap : Double = 8.0

///|
/// The typing state, always shown as the slim note (whether or not the slips
/// are open beside the edge tally).
pub fn is_note(mode : @core.Mode) -> Bool {
  mode is Drafting(_, view=Capture, ..)
}

///|
/// The card is the slim note: while typing, and when voice uses the passage
/// underline (exact or usable approximate bounds) also for the spoken
/// transcript (read-only) and while the voice model downloads (to type
/// instead). A model that cannot load keeps its card with Retry.
pub fn shows_note(world : @core.World, voice_underline : Bool) -> Bool {
  match world.mode {
    VoicePreview(..) => voice_underline
    VoiceSetup(_, ..) => voice_underline && !(world.voice is Unavailable(_))
    mode => is_note(mode)
  }
}

///|
/// Key at the right of the read-only transcript.
let note_edit_hint : String = "␣ edit"

///|
/// Slot kept at the right for the edit key.
let note_edit_w : Double = 48.0

///|
/// Font size of the note text.
pub let note_font_size : Double = 13.5

///|
/// Line advance of the note text.
pub let note_line_h : Double = (note_font_size * 22.0 / 15.0).round()

///|
/// Widest the note grows.
pub let note_max_width : Double = 480.0

///|
/// Most lines the note grows to; the editor scrolls past that.
pub let note_max_lines : Int32 = 3

///|
/// Width of the note: beside a passage `passage_w` wide, the passage plus the
/// text inset on both sides, clamped to 260 … `note_max_width`; otherwise
/// `note_max_width`.
pub fn note_width(passage_w : Double?) -> Double {
  match passage_w {
    Some(w) => (w + 2.0 * note_pad_x).max(note_min_width).min(note_max_width)
    None => note_max_width
  }
}

///|
/// Height of the note whose editor text is `content_h` tall: one line at
/// least, `note_max_lines` at most (the editor scrolls past that), plus the
/// excerpt row when `excerpt`.
pub fn note_height(content_h~ : Double, excerpt~ : Bool) -> Double {
  let lines = (content_h / note_line_h - 0.01)
    .ceil()
    .max(1.0)
    .min(note_max_lines.to_double())
  let top = if excerpt { note_excerpt_h + note_excerpt_gap } else { 0.0 }
  2.0 * note_pad_y + top + lines * note_line_h
}

///|
/// The line above the note: its quoted passage, only when there is no passage
/// on screen to point at (the pointer fallback). A point note has none, as the
/// ring names its element. The view and the card height both ask this.
pub fn note_excerpt(world : @core.World, beside_passage~ : Bool) -> String? {
  let quote = match world.mode {
    Drafting(d, ..) | VoiceSetup(d, ..) => d.quote()
    VoicePreview(..) => world.preview_note().map(n => n.quote()).unwrap_or("")
    _ => ""
  }
  if quote.is_empty() || beside_passage {
    None
  } else {
    Some(quote)
  }
}

///|
/// The one line a slip shows about what it is for: its element's headline, or
/// its quoted passage.
fn excerpt_line(quote : String, element : @core.ElementAnchor?) -> String {
  match element {
    Some(el) => el.headline()
    None => quote
  }
}

///|
/// The slim note for the current mode (see `shows_note`).
fn note_view(m : CardModel) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  let k = m.theme.inks()
  match m.world.mode {
    Drafting(d, ..) => {
      let ret = if d.body.is_empty() {
        []
      } else {
        [
          keycap(
            "↩",
            theme=m.theme,
            ink=k.secondary,
            size=12.0,
            testid="note-return",
          ),
        ]
      }
      note_row(m, d.body, "Add a note…", true, ret, note_return_w)
    }
    // Typing into it is "type instead": the first keystroke leaves the
    // voice setup for the note (see `update_model`).
    VoiceSetup(d, ..) =>
      note_row(m, d.body, "Type instead…", true, [], note_return_w)
    VoicePreview(..) if m.world.preview_note() is Some(note) =>
      note_row(
        m,
        note.body,
        "",
        false,
        [
          keycap(
            note_edit_hint,
            theme=m.theme,
            ink=k.secondary,
            testid="voice-preview-hint",
          ),
        ],
        note_edit_w,
      )
    _ => note_row(m, "", "", false, [], note_return_w)
  }
}

///|
/// One note row: the editor holding `body`, a `trailing` key in a fixed
/// slot at the right (on the last line as the note grows), and the pointer
/// excerpt above when there is no passage on screen (`note_excerpt`).
fn note_row(
  m : CardModel,
  body : String,
  placeholder : String,
  editable : Bool,
  trailing : Array[@Ui.ViewNode[CardMsg, @Ui.NoEnv]],
  trailing_w : Double,
) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  let line_h = note_line_h
  let k = m.theme.inks()
  let kids : Array[@Ui.ViewNode[CardMsg, @Ui.NoEnv]] = []
  if note_excerpt(m.world, beside_passage=m.passage_tie.beside_passage())
    is Some(quote) {
    kids.push(
      @UiNative.hstack(
        height=note_excerpt_h,
        align=Center,
        testid="excerpt-chip",
        [
          @UiNative.label(
            single_line_excerpt(quote, 200),
            role=Mono,
            font_size=note_excerpt_size,
            flex_shrink=1.0,
            class="text-[\{k.tertiary}] font-mono",
            testid="excerpt-text",
          ),
        ],
      ),
    )
  }
  kids.push(
    @UiNative.hstack(grow=true, spacing=note_return_gap, align=End, [
      note_editor(m, body, placeholder, editable, line_h),
      @UiNative.vstack(
        width=trailing_w,
        height=line_h,
        align=End,
        justify=End,
        trailing,
      ),
    ]),
  )
  @UiNative.vstack(
    spacing=note_excerpt_gap,
    padding=@UiNative.Insets::make(
      top=note_pad_y,
      right=note_pad_x,
      bottom=note_pad_y,
      left=note_pad_x,
    ),
    grow=true,
    testid="card-root",
    kids,
  )
}
