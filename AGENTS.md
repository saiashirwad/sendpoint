# Sendpoint: agent guide

Sendpoint is a native macOS scratchpad and voice notes app. Its core is MoonBit, its UI is UiNative, and its persistent store is SQLite. Keep this guide deliberately small: it contains working agreements and build commands, not a second product specification.

## Do not lose user data

- Never replace a database that failed to open, belongs to a newer app, or is not Sendpoint's. Leave unreadable rows in place. Report storage errors; retry unsaved notes and history on the next successful write.
- Database changes are new numbered entries in `macos/store/schema.mbt`. Never edit a migration that's shipped.
- History is opt-in, local, text-only; deleting it must not delete notes.
- Do not import or resurrect old `config.toml` or `stack-*.md`/`.json` files. The clean break was intentional. Do not add backward compatibility without asking.

## Protect the user's focus

- Do not run a demo, probe or test that activates an app, shows an on-screen window, steals keyboard focus or moves the pointer. Use offscreen `shots`, `smoke` and read-only selection probes only.
- Don't point tests at the real database or change Accessibility, microphone or privacy permissions.
- Before modifying pinned `vendor/` code, confirm the user wants a vendor change. The authoritative pins are in `dev.mbtx`; vendor checkouts can contain local work. `fetch-vendor` force-resets them and is destructive.
- Keep feature work scoped. Do not restore retired features from old branches merely because a branch or doc exists.

## Verify and install

Run commands from the repository root:

- Fresh checkout only: `moon run - fetch-vendor < dev.mbtx` (bootstraps missing pinned dependencies).
- `moon run dev.mbtx check`: formatter, native and JS checks/tests, preview-tool tests and generated-interface drift.
- `moon run dev.mbtx smoke`: built app bridge, database and offscreen UI smoke tests.
- UI change: `moon run dev.mbtx shots baseline` before editing; `moon run dev.mbtx shots compare` after. Inspect `.build/shots-compare/` and keep light/dark visuals intentional.
- `moon run dev.mbtx build [debug|release]`: build the app bundle.
- After an app change, run `moon run dev.mbtx install` before reporting it ready. It replaces and launches `/Applications/Sendpoint.app`.

## Ownership

- `core/`: pure domain model, transitions and geometry.
- `ui/`: declarative UI and view models.
- `macos/store/`: SQLite and migrations; `macos/sys/`: OS/FFI; `macos/host/`: AppKit integration; `macos/app/`: entry point; `macos/smoke/`: offscreen probes and screenshots.
- `web/`: separate website repository/worktree in this checkout; don't assume its Git changes are part of the app commit.
- `vendor/`: pinned repositories. Develop library changes in that library's own checkout, then deliberately update its pin here.
