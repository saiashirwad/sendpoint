# Clean-slate model — approved reshapes

> **Implemented.** This shipped on branch `clean-slate-model`, with these differences from the text below:
> - Old `stack-*.md` files are not imported; they are ignored. Stacks are `stack-N.json`.
> - `active` is session state on `World`, not part of `Record`.
> - Undo keeps the cleared notes (the only copy lives in `World.undo`).
> - `World` stays flat: one `record` field plus the session fields, no separate `Session` type.
> - Queues stay 4 fixed slots with names derived from the slot ("Queue N"); there is no `QueueId`.
> - config.toml is read once at startup, with a clobber guard on save (no live poll, no replacements editor yet).
> - Later: config.toml and `stack-N.json` were replaced by one SQLite database, which imports them once (issue #33; see `AGENTS.md`).

## 1. Note/Draft anchor: bag of nullables → sum type

Today `Note{quote, body, element?}` and `Draft{quote, detached_quote, body, aim}` allow illegal states (quote + element both set, or neither; all three draft quote states at once), enforced only by comments and per-site guards.

Clean slate:

```mbt
enum Anchor { Passage(String), Element(ElementAnchor), Free }
Note  { anchor: Anchor, body: String }  // invariant: not (Free && body == "")
Draft { anchor: Anchor, body: String, shadow_quote: String? }
```

Detach becomes session-only (`shadow_quote`). Parser already maps legacy files unambiguously, so this is a direct replace with no file-format change.

## 2. Root store: persisted record tangled with session → split `Record`/`Session`

Today one `World` holds both, and two facts are stored twice: `PasteArchive` (in `World.paste_archive` and inside `Mode::PasteToast`) and the voice-preview note (in `Mode::VoicePreview(Note)` and in the stack — edits during preview make Discard pop the wrong note). `Select` also emits `Save` for `active`, which is never persisted.

Clean slate:

```mbt
struct Record { stacks : FixedArray[Stack], active : StackId, config : Config }  // persisted
struct Undo { stack : StackId, notes : Array[Note] }                              // session, sole copy; no `cleared`
struct Session { mode : Mode, meter : Meter, take : Int32, voice : Voice,
                 undo : Undo?, toast_seq : Int32, slices : Array[Slice] }        // never serialized
// Mode::VoicePreview(preview_id~) and Mode::PasteToast(toast_id~) carry no payload copies
```

Direct replace, no file-format change.

## 3. Config: phantom fields + free-string voice model → enum, demote fields

Today `Config` carries `lines`, `font_size`, `opacity`, `width` that `format_config` never writes and `parse_config` never reads (always defaults — valid structs with junk values round-trip lossily, and hand-edits to them get "unknown key" warnings). `voice_model : String` accepts anything; anything without "qwen3" silently means Parakeet. `DictateKey` is a one-variant enum.

Clean slate:

```mbt
enum VoiceModel { ParakeetEn, Qwen3 }   // name/dir derived; "which model?" answered once
struct Config {
  keys : FixedArray[Shortcut?]
  dictate : Bool                        // until a 2nd modifier key exists
  voice_model : VoiceModel
  browser_enhanced_accessibility : Bool
  keep_mic_warm : Bool
  remove_fillers : Bool
  replacements : FixedArray[(String, String)]
  appearance : Appearance
}
// lines/font_size/opacity/width → constants in ui/
```

Fence: the C stub keys download URLs/cache dirs off the raw model string — derived names must stay byte-identical. Gravity: backfill (two known ids), otherwise direct replace.

## 4. Queue identity is position; name is write-only → stable `QueueId`, parsed name

Today `StackId(Int32)` is a position in a fixed 4 `FixedArray`; the filename is `stack-{index+1}.md`; the `# {name}` header is written on save and discarded on load (re-derived as "Queue N"). Renaming a queue in the file is silently reverted. Queues can't be renamed, reordered, added, or removed.

Clean slate:

```mbt
pub struct QueueId(String)              // stable, opaque; minted once, never derived
struct Queue { id : QueueId, name : String, notes : Array[Note] }
// Record: queues : Array[Queue], active : QueueId
// Disk: stack-{id}.md; name parsed back; "Queue N" is a creation-time default only
// ⌘1–4 slot derives from position at the UI boundary — position is not identity
```

Fence/gravity: live stack files are empty placeholders, so direct replace locally. Open question: is "exactly 4" a product invariant (⌘1–4) or scaffolding? If invariant, keep the cap as boundary validation but still drop position-as-identity.

## 5. Stack file: Markdown record + export in one → machine-owned storage, Markdown as export only

Decided: machine-owned. Markdown remains the paste/export derivation
(`compose(notes)`, `ElementAnchor::paste_lines()`) — that's where it earns
its keep. Storage no longer needs to look like paste output, so the
delimited-text format (notes split on `---`, quotes on `>`, `_No notes
yet._` sentinel, blockquote `key: value` element encoding, context-sensitive
body escaping) is deleted. It only existed so users could hand-edit stacks
in an external editor — a workflow the app no longer offers — while its
ambiguities (a quote starting `Element:` re-parses as an element anchor;
hand-edits while running are clobbered, since `Event::Edited` is defined
but never sent) remain.

Clean slate:

- Per-queue structured document (e.g. JSON with a `version` field);
  `ElementAnchor` stored as fields, `frame` as numbers
- Existing `stack-*.md` imported once via the current parser, then replaced
- `compose_for_storage`, escape/unescape, sentinel, storage encoding, and
  the dead `Edited` event all deleted
- Controller unchanged in shape: string-diff + atomic write swaps format only
- `config.toml` stays hand-editable TOML (separate question, finding #6)

## 6. Config loaded once, rewritten whole-file — no live poll, no replacements UI (verified)

- `load_config_once` (`macos/host/controller.mbt:59-90`) is the sole prod reader of `config_path`; the only `Configure` senders are inside it (`controller.mbt:68,85`). The 1s timer in `macos/app/main.mbt:102-108` re-renders menu/theme only — AGENTS.md "Live-polled TOML" is false in prod
- Every Settings change emits `SaveConfig` → `format_config` regenerates the file from scratch (`core/config.mbt:312-354`), dropping comments, unknown keys, and any hand edits made while running; stale in-memory `Config` wins
- Nuance: replacements loaded at startup are re-emitted (`config.mbt:344-351`), but edits made while running are lost until restart
- No `[replacements]` UI exists (zero hits in `ui/`); `keep_mic_warm`/`remove_fillers`/`browser_enhanced_accessibility` also have no Settings row
- Counterexample: hand-add a replacement while running, toggle Appearance in Settings → edit silently gone
- Fix (undecided — pick one owner): (a) live-poll via the existing 1s timer → `Configure` (handler at `core/step.mbt:851` already diffs keys/model), or (b) declare the file frozen at startup and fix the docs; either way add merge-on-save (never regenerate from stale memory) and a replacements editor
- Fence: poll needs echo-suppression (compare parsed `Config`/hash before `Configure`) or save→reload loops; file watching belongs in `macos/host/`, parse/format stays pure in `core/`

## 7. Bindings positional: 8 hand-synced places, two opposite duplicate policies (verified)

- `Config.keys : FixedArray[Shortcut?]` (`core/config.mbt:86`); meaning lives in parallel hand-maintained mappings: `Action::all()`, `Action::index()` (`:26-36`), `Action::name()` (`:38-49`), `Config::default()` literal (`:140-151`), the parse match plus a second string→int match with `_ => 5` fallback (`:474-486`), and `Config::with_key(Int32, …)` (`:201-211`)
- Position becomes identity across the FFI: `sp_keys_bind` captures `action_idx=i` (`macos/sys/ffi.mbt:251-256`); `on_key(action_idx)` (`macos/host/controller.mbt:179-190`) indexes back. A 7th action touches 8 places, none compiler-linked; a shifted array silently rebinds every hotkey
- Duplicate policies contradict: parser keeps the *earlier* holder, clears the later, warns at line 0 (`config.mbt:549-561`); `SetShortcut` silently *steals* from the earlier holder (`core/step.mbt:864-878`, locked in by test `core/step_test.mbt:400-405`)
- Fix: one `Action → (toml_key, default)` table iterated everywhere (or named fields); dispatch by `Action`, not `Int32`; one duplicate policy in a single `Config::set` used by both parser and Settings
- Gravity: serialized form unchanged — direct replace, but the coupling spans core → sys FFI → host → ui

## 8. Split take: parallel `slices` + open draft; count mismatch silently merges (verified)

- Closed parts live in `World.slices` (`core/model.mbt:210-213`), the open part is the `Draft` inside `Mode::Recording/Transcribing` — one take, two homes (`core/step.mbt:688-718`)
- `handle_final` pairs parts by count only when `parts.length() == slices.length() + 1` (`core/step.mbt:157-161`); any mismatch falls through and joins all parts into ONE note under the open draft's quote (`:186-195,209-225`)
- Counterexample is codified in a test: `core/step_test.mbt:965-977` — slice `quote="first"`, `Final(["one", "", "three"])` → one note `quote="second"`; "first" silently lost
- Constructible at the `Event` boundary: `Final(take, heard, Array[String])` has no length invariant; only `take == w.take` is guarded. Production is accidentally safe — the stub guarantees `cuts+1` parts (`macos/sys/stub_speech.m:1387,1394`) — but core depends on that unwritten contract
- Fix: one `parts` list owned by the take (open part last), carried in the mode; count mismatch on `Final` fails loudly (notice, no note), never merges; keep the join only for single-part takes
- Gravity: low — `slices` is core-internal session state, never persisted; direct replace, native `MicStop(cuts)` contract unchanged

## 9. Legacy duals & unverified fences (verified)

Delete-or-wire:

- `[stacks]` section silently ignored (`core/config.mbt:539-542`), no warning or write-back
- Legacy `<!-- sendpoint-prompt: … -->` comment skipped on parse (`core/markdown.mbt:8,11,125-138`) — moot once finding #5 lands
- `Event::Edited` defined (`core/model.mbt:325`) with a handler (`core/step.mbt:824-827`) but zero senders repo-wide; handler also emits no `Save`. Finding #5's decision (machine-owned storage) makes this deletable, not wireable
- Stale doc: `core/stacks.mbt:2` promises a per-stack "prompt" that no longer exists; `TODO.md:8` marks `RenameStack`/`SetStackPrompt` done (partial caveat: sibling `EditNote`/`DeleteNote` on that line do exist)

Fences (verified mechanism, still unverified as contracts):

- `~/Library/Application Support/Sendpoint/notes.json` (728 B) and `diagnostics.jsonl` (50,780 B) exist on disk, zero references in this repo — dead Swift-era data or an unbuilt migration source?
- Model-string fence: `sp_resolve_model_spec` (`macos/sys/stub_speech.m:573-588`) does `strstr(model_id, "qwen3")`, else silently Parakeet; the spec id drives cache dirs, ready-checks, recognizer config, and chunk rules. Finding #3's enum is safe only if derived names stay byte-identical across the String FFI and TOML — a second substring fence is `is_english_model` (`core/transcript.mbt:417-418`)
