# Sendpoint previews

The smoke executable renders real offscreen AppKit windows with deterministic fixtures. Node builds a static inspector and manifest from those PNGs. No package install, server, microphone or live keystrokes are needed.

| Command after `moon run dev.mbtx` | Output |
| --- | --- |
| `shots` | Both themes in `.build/shots/index.html` |
| `shots light` or `shots dark` | One theme in `.build/preview/index.html`, leaving the full comparison intact |
| `shots view` | Rebuild the inspector from the last full run after editing the catalog or HTML |
| `shots baseline` | Validate and save a fresh reference before editing the UI |
| `shots compare` | Render both themes and compare against the saved reference |

Open the HTML from disk. Use **/** to search for a view, event, or source file. Use **←** and **→** to move through the filtered list. Append a fragment such as `#state-03-voice-transcribing` to start at a particular capture. **Changes** filters the active theme. **Both** places the reference and current rendering together. **1:1** shows the original image pixels.

## Register a view

1. Render the fixture in `macos/smoke/main.mbt` for a component or `macos/smoke/states_stage.mbt` for a scene. Capture the same stable filename in each theme. Use a synthetic screen for offscreen anchors and keep each individual image within 2,000 pixels per side.
2. In [catalog.mjs](catalog.mjs), add an entry to its group, or call `view` once for a new group. Use the filename without the PNG extension. Here is an example from the voice tab.

```js
view('Voice tab', 'macos/host/underline.mbt', [
  ['card-line-transcribing', 'Decoding on a line', {
    'Speech detected': 'card-voice-preview-note',
    Silence: 'card-line-nothing-heard',
  }],
])
```

3. Run `moon run dev.mbtx shots light` for a first pass. Run `shots compare` for both themes before finishing. Missing files, unregistered PNGs, duplicate IDs and dangling actions fail the build. To retire a view, remove the fixture, entry and incoming links together. It will appear as missing against an older baseline.

The actions describe paths between examples. They allow branches and cycles, and the inspector derives incoming links. They do not run the app's reducer. Test actual event sequences in MoonBit. Offscreen glass also approximates live system blur.

## Agent workflow

Read `manifest.json` beside the inspector. Each entry in `views` includes a stable ID, source, fixture, actions and per-theme variants. Image paths are relative to that directory. Comparison variants include `before`, `current`, `status` and `changedPixels`. Only a comparison has statuses. Keep the sibling `shots-baseline` folder with a comparison when moving it.

To list changed, new and missing images after a comparison from the project root, run

```sh
node -e 'for (const view of require("./.build/shots/manifest.json").views)
  for (const [theme, v] of Object.entries(view.variants))
    if (v.status && v.status !== "unchanged")
      console.log(theme, view.id, v.status, (v.current ?? v.before).path, view.source ?? "")'
```

Read the individual PNGs at full resolution for details. The contact sheets are scaled overviews. Native comparison counts differing pixels before any scaling. Run `node --test tools/preview/build.test.mjs` to check registration and comparison logic without building Sendpoint.
