# Sendpoint

Sendpoint lets you annotate anything you read on your Mac, such as an AI agent's reply. Select a passage, type or speak a note beside it, and paste all your notes back as one message.

![Sendpoint leaving notes on a Claude Code reply and pasting them back](docs/sendpoint-claude-code.svg)

To build it, install [MoonBit](https://www.moonbitlang.com/) on a Mac with Apple Silicon (macOS 27 or later), then run `moon run - fetch-vendor < dev.mbtx` and `moon run dev.mbtx install`.

Everything stays on your Mac, in one SQLite database. Sendpoint can also keep the text of everything you speak, so you or your agents can look back through it: turn on History → Keep Transcription History in the menu bar. It is off until you do, never includes audio, and Delete History… erases it. [AGENTS.md](AGENTS.md#database--transcription-history) has the tables and some queries.
