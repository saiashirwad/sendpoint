# Margin: the locked design direction

Sendpoint's interface is moving from a panel at the bottom of the screen to
marks made beside the text you are reading. This file is the spec. The
interactive reference is [margin-reference.html](margin-reference.html): open
it and use the **A · Margin** tab to see motion, proportion and timing. Where
this file and the mock disagree, this file wins.

## The idea

You read a passage, react to it, and keep reading. So:

- **The note is written under the passage it answers.** Nothing is quoted
  back, because the passage is right there.
- **Your voice is the underline.** Speaking draws a live line under the
  passage; there is no separate recording widget.
- **Kept notes are ticks on the screen edge.** One tick per note. Hovering
  the ticks unfurls the notes. Pasting empties them and leaves hollow ticks
  for undo.

## Visual grammar

| Token | Value |
|---|---|
| Ink | `#F2F2F0` |
| Dim ink | `#9C9C98` |
| Surface | `#1C1C1E`, opaque, 1 pt hairline `#FFFFFF` at 10%, soft shadow |
| Live accent | `#FF6A3D` (ember). The only colour. No gradients, no glow. |
| Note radius | 9 pt |
| Mono | the existing mono face, 10–10.5 pt, for excerpts and timers only |

The app stays dark-only: it floats over other apps and must read on both
light and dark pages, which is why surfaces are opaque and the accent is a
mid-tone that shows on both.

## The pieces

### 1. The bracket (was: the rail)

A 2.5 pt ember bar 9 pt left of the passage's first column. Plain colour, no
halo. While a note is open *below* the passage, the bar runs from the top of
the passage to the bottom of the note, so passage and note read as one
bracketed unit. Above the passage, or at the pointer, it spans the passage
only (or is absent when there are no bounds).

### 2. The note (typing)

Applies to the typing state (`Drafting`, capture view, queue closed).

- One row: the editor. It starts one line tall and grows with the text up to
  `config.lines`, then scrolls. Padding 7 pt vertical, 10 pt horizontal.
- A dim `↩` at the right edge once the body is non-empty. Nothing else: no
  footer, no note count, no key chips, no close button. `Esc` still cancels.
- Width: beside a passage, the passage's width plus the text inset on both
  sides, clamped to 260 … `config.width`. With no passage, `config.width`.
- Position: the note's left edge is 2 pt left of the passage's first
  column, so the bracket stays clear of it. Otherwise as built in slice one (`@core.pin_for_passage`,
  `@core.card_by_passage`), following the passage. With no selection it sits
  at the bottom centre; with a selection but no bounds, under the pointer,
  where it keeps a one-line dim mono excerpt above the editor. When an app
  reports only rough (approximate) element bounds, the note sits beside that
  rectangle and keeps the one-line dim mono excerpt (at `config.width`) until
  exact bounds arrive.

### 3. Voice (recording, transcribing, preview)

Beside a passage, the recording capsule is gone:

- **Recording:** a waveform under the passage's last line, from that line's
  left edge to its right edge (at least 120 pt wide), 3 pt below the text.
  It is one stroked path (1.5 pt, round joins) built from the 44 meter
  levels, newest at the right, amplitude at most 7 pt. The elapsed time
  (`0:04`, mono 10.5 pt, ember) sits 10 pt past the right end. The bracket
  stays.
- **Transcribing:** the line goes flat at 35% opacity and a short bright
  dash travels along it. No text.
- **Preview:** the transcript appears in the note under the passage,
  read-only, for the existing preview duration, with a dim `␣ edit` at the
  right. Space edits it, as today. If anchored only to rough (approximate)
  bounds, the transcript note keeps the one-line dim mono excerpt above the
  text until exact bounds arrive.
- **Nothing heard:** the line shakes (the existing shake) and fades; a dim
  `nothing heard` label sits where the timer was. No pill.
- **Voice model download:** the line is the progress bar, filling left to
  right, with `voice model · 64%` where the timer goes. The note stays
  available to type instead.

Usable approximate bounds (`@core.approx_underline_usable`) also draw the
underline and move it to the exact line once exact bounds arrive. With no
usable passage bounds (no selection, pointer fallback, or unusable approximate
bounds such as off-screen, degenerate, or page-sized frames), the existing
capsule stays as the fallback, without the aurora glow.

### 4. The tally (kept notes)

A small surface-coloured tab on the right edge of the screen, vertically
centred, rounded on its left corners (7 pt). Inside: one tick per note in
the active stack, 2.5 pt tall, 6–15 pt wide in proportion to the note's
length, 4 pt apart, right-aligned. It is hidden when the stack is empty and
no undo is pending.

- **Keeping a note:** the new tick pops in (scale 2.6 → 1, 300 ms).
- **Reviewing:** pointer over the tab (or `↑` in the note, or the menu's
  review item) unfurls slips to the left: 262 pt wide, one per note, each
  with a one-line dim mono excerpt and the body. Click the body to edit in
  place; `×` appears on hover to delete. Annotation frames show as the
  thumbnail row they have today. Leaving closes the slips unless one is
  being edited. This replaces the queue drawer.
- **Pasting:** ticks become hollow outlines with a `⌘Z` chip to their left
  for the existing undo window. Clicking the chip or pressing `⌘Z` undoes.
  This replaces the paste toast.

The tally never takes keyboard focus unless the user clicks into a slip.

## What must stay gone

These are the things it will be tempting to bring back when implementation
gets awkward. Do not.

- A panel at the bottom centre for a note that has a passage.
- A copied quote beside the real passage.
- Footers, counters, key-hint chips and close buttons on the note.
- A recording capsule or "Transcribing" pill beside a passage.
- The paste toast and the "Nothing recorded" pill.
- The queue drawer inside the note.
- Any second colour, gradient or glow.

## Out of scope for now

- Settings stays the plain list it is.
- Screen annotation and its bar are unchanged.
- Ghostty reports a selection but not where it is, so it uses the pointer
  fallback until Ghostty exposes bounds through Accessibility.
- No streaming transcript: the engine only emits a final result.

## Slices

1. **Done.** The card ties itself to the passage, follows it, and drops the
   copied quote.
2. **Done.** The note and the bracket: pieces 1 and 2, plus removing the aurora
   gradient and glow everywhere.
3. **Done.** Voice is the underline: piece 3.
4. **Done.** The tally: piece 4 (ticks, pop, hollow-tick undo replacing the
   toast, and slips replacing the drawer).
5. **Done.** Sweep: deleted what the cascade left dead, reused the captured AX
   element for follow refreshes, and refreshed shots and docs.

## How to verify without disturbing the user

Nothing a developer or agent runs may activate an app, make a window key, or
move the pointer.

- Pure logic: `core/` and `ui/` tests.
- Looks: offscreen shots (`moon run dev.mbtx shots`, PNGs in `.build/shots/`).
  Every new state gets a shot.
- `moon run dev.mbtx check` and `moon run dev.mbtx smoke` must pass. The
  check's last gate compares generated `.mbti` files against git and fails
  while they are uncommitted; that one failure is expected.
