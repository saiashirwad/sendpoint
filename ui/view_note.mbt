///|
/// The note: the typing state (`Drafting`, capture view) as one slim editor
/// row that hangs under the passage it answers.

///|
/// Dim ink for the `↩` and the pointer excerpt.
let ink_dim : String = "#9C9C98"

///|
/// Corner radius of the note at every height.
pub let note_radius : Double = 9.0

///|
/// Horizontal text inset.
let note_pad_x : Double = 10.0

///|
let note_pad_y : Double = 7.0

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
/// Slot kept at the right for the `↩`, so the editor's wrap width does not
/// change when it appears.
let note_return_w : Double = 12.0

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
    VoicePreview(note, ..) => voice_underline && note.frames.is_empty()
    VoiceSetup(_, ..) => voice_underline && !(world.voice is Unavailable(_))
    mode => is_note(mode)
  }
}

///|
/// Dim hint at the right of the read-only transcript.
let note_edit_hint : String = "␣ edit"

///|
/// Slot kept at the right for the edit hint.
let note_edit_w : Double = 40.0

///|
/// Line advance of the note text at the configured font size.
fn note_line_h(config : @core.Config) -> Double {
  (config.font_size * 22.0 / 15.0).round()
}

///|
/// Width of the note: beside a passage `passage_w` wide, the passage plus the
/// text inset on both sides, clamped to 260 … `config.width`; otherwise
/// `config.width`.
pub fn note_width(config : @core.Config, passage_w : Double?) -> Double {
  match passage_w {
    Some(w) => (w + 2.0 * note_pad_x).max(note_min_width).min(config.width)
    None => config.width
  }
}

///|
/// Height of the note whose editor text is `content_h` tall: one line at
/// least, `config.lines` at most (the editor scrolls past that), plus the
/// excerpt row when `excerpt`.
pub fn note_height(
  config : @core.Config,
  content_h~ : Double,
  excerpt~ : Bool,
) -> Double {
  let line_h = note_line_h(config)
  let lines = (content_h / line_h - 0.01)
    .ceil()
    .max(1.0)
    .min(config.lines.to_double().max(1.0))
  let top = if excerpt { note_excerpt_h + note_excerpt_gap } else { 0.0 }
  2.0 * note_pad_y + top + lines * line_h
}

///|
/// The note shows the quote only when there is no passage on screen to point
/// at (the pointer fallback).
pub fn note_shows_excerpt(quote : String, beside_passage : Bool) -> Bool {
  !quote.is_empty() && !beside_passage
}

///|
/// The slim note for the current mode (see `shows_note`).
fn note_view(m : CardModel) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  match m.world.mode {
    Drafting(d, ..) => {
      let ret = if d.body.is_empty() {
        []
      } else {
        [ink_text("↩", 12.0, ink_dim, testid="note-return")]
      }
      note_row(m, d.quote, d.body, "Add a note…", true, ret, note_return_w)
    }
    // Typing into it is "type instead": the first keystroke leaves the
    // voice setup for the note (see `update_model`).
    VoiceSetup(d, ..) =>
      note_row(m, d.quote, d.body, "Type instead…", true, [], note_return_w)
    VoicePreview(note, ..) =>
      note_row(
        m,
        note.quote,
        note.body,
        "",
        false,
        [ink_text(note_edit_hint, 12.0, ink_dim, testid="voice-preview-hint")],
        note_edit_w,
      )
    _ => note_row(m, "", "", "", false, [], note_return_w)
  }
}

///|
/// One note row: the editor holding `body`, a `trailing` mark in a fixed
/// slot at the right, and the pointer excerpt of `quote` above when there is
/// no passage on screen.
fn note_row(
  m : CardModel,
  quote : String,
  body : String,
  placeholder : String,
  editable : Bool,
  trailing : Array[@Ui.ViewNode[CardMsg, @Ui.NoEnv]],
  trailing_w : Double,
) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  let line_h = note_line_h(m.world.config)
  let kids : Array[@Ui.ViewNode[CardMsg, @Ui.NoEnv]] = []
  if note_shows_excerpt(quote, m.passage_tie.beside_passage()) {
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
            class="text-[\{ink_dim}] font-mono",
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
        justify=Center,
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
