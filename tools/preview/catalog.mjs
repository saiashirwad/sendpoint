// A view owns its captures and navigation. Events describe illustrative
// paths through fixtures, including branches and loops. They never send keys.
const views = []
function view(group, source, entries) {
  for (const [id, title, actions = {}] of entries) {
    const scene = id.startsWith('state-')
    views.push({
      id,
      title,
      group,
      kind: scene ? 'Scene' : 'Component',
      source,
      fixture: scene ? 'macos/smoke/states_stage.mbt' : 'macos/smoke/main.mbt',
      actions,
    })
  }
}

view('Note', 'ui/view_note.mbt', [
  [
    'state-01-note-beside-passage',
    'Note beside selection',
    { Type: 'card-drafting' },
  ],
  [
    'state-08-pointer-note',
    'Note at pointer',
    { 'Inspect excerpt': 'card-note-pointer' },
  ],
  ['card-empty', 'Empty note', { Type: 'card-drafting' }],
  [
    'card-drafting',
    'Drafting',
    { Wrap: 'card-note-two-lines', Save: 'card-tally' },
  ],
  ['card-note-two-lines', 'Two lines', { Save: 'card-tally' }],
  ['card-note-pointer', 'Quoted excerpt'],
])
view('Voice tab', 'macos/host/underline.mbt', [
  [
    'state-02-voice-recording',
    'Recording',
    { Release: 'state-03-voice-transcribing' },
  ],
  [
    'state-03-voice-transcribing',
    'Transcribing',
    {
      'Speech detected': 'state-04-voice-transcript',
      Silence: 'card-line-nothing-heard',
    },
  ],
  [
    'state-10-voice-download',
    'Model download',
    { 'Ready · speak': 'state-02-voice-recording' },
  ],
  [
    'card-line-recording',
    'Recording on a line',
    { Release: 'card-line-transcribing' },
  ],
  [
    'card-line-transcribing',
    'Decoding on a line',
    {
      'Speech detected': 'card-voice-preview-note',
      Silence: 'card-line-nothing-heard',
    },
  ],
  [
    'card-line-nothing-heard',
    'Nothing heard',
    { Retry: 'card-line-recording' },
  ],
  ['card-line-voice-setup', 'Download on a line'],
])
view('Transcript', 'ui/view_note.mbt', [
  [
    'state-04-voice-transcript',
    'Transcript beside selection',
    { Keep: 'state-05-edge-tally' },
  ],
  ['card-voice-preview-note', 'Transcript note', { Keep: 'card-tally' }],
  ['card-voice-setup-note', 'Setup beside selection'],
])
view('Dictation', 'macos/host/underline.mbt', [
  [
    'card-dictate-recording',
    'Speaking',
    { Pause: 'card-dictate-paused', Release: 'card-dictate-transcribing' },
  ],
  [
    'card-dictate-paused',
    'Between words',
    { Resume: 'card-dictate-recording', Release: 'card-dictate-transcribing' },
  ],
  ['card-dictate-transcribing', 'Waiting for text'],
])
view('Queue', 'macos/host/tally.mbt', [
  [
    'state-05-edge-tally',
    'Edge tally',
    { Hover: 'state-06-slips', Paste: 'state-07-tally-undo' },
  ],
  ['state-07-tally-undo', 'Undo paste', { Undo: 'state-05-edge-tally' }],
  [
    'card-tally',
    'Kept notes',
    { Hover: 'card-tally-slips', Clear: 'card-tally-undo' },
  ],
  ['card-tally-undo', 'Undo chip', { Undo: 'card-tally' }],
])
view('Slips', 'ui/view_slips.mbt', [
  [
    'state-06-slips',
    'Review queue',
    { Leave: 'state-05-edge-tally', Clear: 'state-07-tally-undo' },
  ],
  ['card-tally-slips', 'Hover', { Edit: 'card-tally-slips-editing' }],
  ['card-tally-slips-editing', 'Editing', { Done: 'card-tally-slips' }],
])
view('Voice capsule', 'ui/view_capture.mbt', [
  [
    'state-09-fallback-voice-pill',
    'No selection bounds',
    { Release: 'card-transcribing' },
  ],
  ['state-11-mic-denied', 'Microphone denied'],
  ['card-recording', 'Recording capsule', { Release: 'card-transcribing' }],
  ['card-transcribing', 'Decoding capsule', { Complete: 'card-voice-preview' }],
  ['card-voice-preview', 'Transcript capsule'],
  ['card-voice-setup', 'Voice setup'],
])
view('Element', 'macos/host/ring.mbt', [
  ['card-element-ring', 'Target ring', { Speak: 'card-element-voice' }],
  ['card-element-voice', 'Voice on target'],
])
view('Notice', 'ui/view_toast.mbt', [['card-notice', 'Notice pill']])
view('Settings', 'ui/view_settings.mbt', [
  [
    'state-12-settings',
    'Settings panel',
    { 'Record shortcut': 'card-settings-recording' },
  ],
  [
    'card-settings',
    'Preferences',
    {
      'Record shortcut': 'card-settings-recording',
      Appearance: 'card-settings-appearance',
    },
  ],
  ['card-settings-recording', 'Shortcut recorder', { Cancel: 'card-settings' }],
  ['card-settings-appearance', 'Appearance'],
])
export default views
