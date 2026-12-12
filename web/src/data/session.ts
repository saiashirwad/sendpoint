// The reading session the landing page plays: Claude proposes a plan, the
// reader leaves notes on its lines (some spoken, some typed), then pastes
// them all back. scripts/voices.ts records each spoken note with Gemini TTS
// in one voice; `said` is what the speaker says, `text` is the transcript
// Sendpoint shows (fillers like "um" removed, as the app does).

export const ask = "plan offline sync for the notes app";
export const intro = "Here's the plan for offline sync:";
export const plan = [
  "Write every edit to a local SQLite journal before the UI updates.",
  "Sync the journal to the server every 30 seconds in the background.",
  "On a conflict, keep whichever edit has the newest timestamp.",
  "Show a banner once the device has been offline for a minute.",
  "Delete journal entries older than seven days to save space.",
] as const;
export const outro = "Want me to start with the journal?";

/** A line of the reply: an index into `plan`, or "outro". */
export type Line = number | "outro";

export type SpokenNote = { kind: "voice"; line: Line; id: string; said: string; text: string };
export type TypedNote = { kind: "typed"; line: Line; text: string };
export type Note = SpokenNote | TypedNote;

// One tap starts each group. Clicking the tab keeps the first take, then
// the final tap pastes the active queue, including the typed notes.
export const session: readonly (TypedNote | {
  kind: "talk";
  parts: readonly SpokenNote[];
  end: "keep" | "paste";
})[] = [
  { kind: "talk", end: "keep", parts: [
    {
      kind: "voice",
      line: 1,
      id: "sync-interval",
      said: "Hmm. Thirty seconds feels arbitrary. Can we just sync the moment the connection comes back?",
      text: "Thirty seconds feels arbitrary. Can we just sync the moment the connection comes back?",
    },
  ] },
  { kind: "typed", line: 2, text: "Newest timestamp quietly loses edits. Merge per field." },
  { kind: "typed", line: 0, text: "Make the journal append-only." },
  { kind: "talk", end: "paste", parts: [
    {
      kind: "voice",
      line: 3,
      id: "banner",
      said: "Do we really need a banner? A small dot next to the title would be much less annoying.",
      text: "Do we really need a banner? A small dot next to the title would be much less annoying.",
    },
    {
      kind: "voice",
      line: 4,
      id: "retention",
      said: "Um, wait. Don't delete anything that hasn't synced yet, right?",
      text: "Wait. Don't delete anything that hasn't synced yet, right?",
    },
    {
      kind: "voice",
      line: "outro",
      id: "start",
      said: "Yes, but do the conflict merge first. That's the risky bit.",
      text: "Yes, but do the conflict merge first. That's the risky bit.",
    },
  ] },
];

export const notes = session.flatMap<Note>((step) => step.kind === "talk" ? step.parts : [step]);

/** Claude's answer once the notes are pasted back. */
export const reply = {
  lead: "Good notes. Revised plan:",
  plan: [
    "Append every edit to a local journal before the UI updates.",
    "Sync as soon as the connection returns, not on a timer.",
    "Merge conflicts per field instead of keeping the newest edit.",
    "A small offline dot by the title, no banner.",
    "Only prune entries the server has confirmed.",
  ],
  next: "Starting with the field merge.",
} as const;
