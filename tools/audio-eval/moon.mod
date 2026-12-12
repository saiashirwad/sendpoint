// Standalone evaluation module. Kept out of the app's workspace so the app
// never depends on the candidates compared here.
name = "texoport/sendpoint_audio_eval"

version = "0.1.0"

preferred_target = "native"

supported_targets = "native"

import {
  "opraying/speech@0.1.0",
  "opraying/webaudio@0.5.12",
  "wangguanghua2099/moon-silero-vad@0.1.0",
  "Ag108/MoonSRC@0.3.0",
}
