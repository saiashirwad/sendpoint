# Sendpoint v2 — Clean-Slate Unified Panel TODO

Consolidating 5 split surfaces (CardApp, Readout HUD, External `.md` Editor, Raw `config.toml`, Menu Bar Linter) into 1 unified `@UiNative` panel. No backwards compatibility required—delete legacy paths cleanly.

## Phase 1 — Pure Core State Machine (`core/`)
- [x] Add panel surface state (`PanelView`: `Capture` | `StackDrawer` | `Settings`) and `VoicePreview` / `PasteToast` state to `World`
- [x] Add detachable excerpt support on `Draft` (`Target::Free` + `shadow_quote`, `DetachExcerpt` / `ReattachExcerpt`)
- [x] Add inline stack mutation events (`EditNote`, `DeleteNote`); `RenameStack` / `SetStackPrompt` and per-stack prompts were never built
- [x] Add 1-slot `paste_archive` + `UndoPaste` event and remove `readout` / `readouts` / `ExpireReadout` / `ReadoutElapsed`
- [x] Update default global shortcuts from 9 chords to 3 (`⌃⌘N` Capture, `⌘E` Speak, `⌃⌘V` Paste) and add `SetShortcut` / `SetVoiceModel` events
- [x] Update and expand `core/step_test.mbt` to cover all new transitions

## Phase 2 — Retire Readout HUD & Upgrade Capture Surface (`ui/`, `macos/`)
- [x] Remove `ui/readout.mbt` and retire `readout_win` / `readout_surface` / `readout_root` from `macos/panels.mbt` and `macos/main.mbt`
- [x] Replace blind `"N words selected"` tether in `ui/card.mbt` with visible excerpt chip + `×` detach / `+ Re-attach` controls
- [x] Add clickable footer stack pills (`1–4` with live note counts) and wrap `voice-orb` in `@UiNative.pressable`
- [x] Update `macos/editor.mbt` key handling: `↩` commits, `⇧↩` inserts newline, `⌘1–4` switches stacks, `↑` toggles stack drawer
- [x] Add bottom-anchored dynamic panel resizing in `macos/panels.mbt` so the panel grows upward cleanly

## Phase 3 — Inline Stack Drawer (`ui/card.mbt`, `macos/panels.mbt`)
- [x] Render inline stack drawer above `"note-editor"` using `@UiNative.scroll`, `text_field` (stack title, per-stack prompt, per-note body editing), and delete buttons
- [x] Wire drawer callbacks (`on_toggle_drawer`, `on_rename_stack`, `on_set_prompt`, `on_edit_note`, `on_delete_note`) through `ui/card.mbt`, `macos/panels.mbt`, and `macos/main.mbt`
- [x] Persist stacks as JSON in `stack-1..4.json` via `core/storage.mbt` (no per-stack prompt or name; Markdown is export only)
- [x] Update `ui/ui_test.mbt`, `macos/smoke.mbt`, and `./shots.sh` to verify capture + excerpt + inline stack drawer

## Phase 4 — Hybrid Voice + 1.2s Inline Preview (`macos/`, `ui/`)
- [x] Measure speak key-down → key-up duration (`<250ms` tap latches, `≥250ms` hold stops on release) and remove `Hold` vs `Tap` config split
- [x] Show 1.2s inline transcript preview banner in `ui/card.mbt` with `Space` to focus/edit inline instead of vanishing blind

## Phase 5 — Safe Paste + Clipboard Restore + `⌘Z` Undo (`macos/`, `ui/`)
- [x] Extract `NSPasteboardItem` snapshot/restore in `macos/selection.mbt` and reuse it in `sp_selection_paste`
- [x] Check focused editable target before clearing stack and show `Undo ⌘Z` toast banner wired to `UndoPaste`

## Phase 6 — 4-Control Native Settings, Slim Menu Bar & Full Verification (`ui/`, `macos/`)
- [x] Build inline Settings view in `ui/card.mbt` (3 shortcut recorder `pressable` rows + `@UiNative.segmented` for `Accurate 1.7B` / `Fast 0.6B`)
- [x] Add panel key-chord capture mode in `macos/panels.mbt` and persist config directly without 1 Hz TOML polling or menu-bar `⚠︎` warnings
- [x] Trim `macos/status_menu.mbt` to escape-hatch controls (no *Open `.md` in Finder* item was built)
- [x] Add automated `AppKitSurface` smoke tests & screenshots for all 5 unified panel states
