<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/media/hero-dark.png">
  <img alt="Eva: hold fn, speak, let go." src="docs/media/hero-light.png">
</picture>

<p align="center">
  <a href="https://github.com/uxfreak/eva/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/uxfreak/eva?style=flat-square&label=release&color=FF5F24"></a>
  <img alt="macOS 26" src="https://img.shields.io/badge/macOS-26-1D1D1F?style=flat-square">
  <img alt="Apple silicon" src="https://img.shields.io/badge/Apple%20silicon-only-1D1D1F?style=flat-square">
  <a href="LICENSE"><img alt="MIT license" src="https://img.shields.io/badge/license-MIT-1D1D1F?style=flat-square"></a>
</p>

<p align="center">
  <b>Hold fn, speak, let go.</b> Eva types what you said wherever your cursor is, in any app.<br>
  It lives in the menu bar, and while you talk a small readout hangs from the notch.
</p>

<p align="center">
  <img alt="Holding fn: the readout shows the words as they arrive; on release the text is written into the note." src="docs/media/how-it-works.gif" width="100%">
  <br>
  <sub><a href="docs/media/how-it-works.mp4">Watch in full quality (MP4)</a></sub>
</p>

## Install

1. Download **`eva-*.zip`** from the [latest release](https://github.com/uxfreak/eva/releases/latest), unzip
   it, and move `eva.app` to `/Applications`. Every release is signed and notarized by Apple.
2. Open Eva. Setup takes about a minute and asks for three things:
   - **Microphone**, so Eva can hear you while fn is held.
   - **Accessibility**, so Eva can paste into the app you're using.
   - **An engine**, the service that turns speech into text (below).
3. Hold **fn** and say something. The last setup step has a box to try it in.

Requires macOS 26 on Apple silicon.

## Engines

Choose one during setup, or later in **Settings → transcription**. Eva finds Codex and Claude sign-ins on
your Mac by itself. Gemini is the only one that needs something pasted.

| Engine | What to set up | Good to know |
|---|---|---|
| **Gemini, fast** · default | A free API key from [Google AI Studio](https://aistudio.google.com/apikey), pasted into Eva. Eva checks it with Google and keeps it in your Keychain. | Text in under a second after you let go. |
| **Gemini, after you let go** | The same key. | Uploads the recording on release. Steadier on weak networks. |
| **Codex** | Sign in to the Codex app, or run `codex login`. Nothing to paste. | Shows your words live while you speak. Uses an unofficial ChatGPT endpoint, so it can stop working without notice. |
| **Claude** | Sign in to Claude Code (`claude`). | Uses your Claude Code sign-in. |
| **On this Mac** | Nothing. | Audio never leaves the Mac. Slower and less accurate. |

When a cloud engine fails, Eva falls back to on-device transcription. A failed recording is kept, so
you can retry it from the menu bar.

<p align="center">
  <img alt="The menu-bar panel, the engine step of setup, settings, and the notch readout while listening, writing and pasted." src="docs/media/screens.png" width="100%">
</p>

## Using it

| | |
|---|---|
| **fn** | Hold to talk, let go to paste. Prefer a toggle? Turn off *Hold fn to talk* and use **opt space**. |
| **ctrl opt v** | Paste your last transcript again, anywhere. |
| **Menu-bar panel** | Status, your last three transcripts, retry, history, text style (*as said* or *tidied*) and language. |
| **History** | The last 30 days, kept only on this Mac. Turn it off in Settings. |
| **Quiet speakers** | If a call, music or a video is playing, Eva turns the speakers down while you hold fn so it doesn't leak into the mic. When nothing is playing, the volume isn't touched. Headphones are left alone. |

## Privacy

Eva records only while fn is held. With a cloud engine, that audio goes to the engine you chose and
nowhere else. History stays on your Mac. Eva doesn't store your Codex or Claude tokens; it reads the
sign-ins those apps already keep.

## Build from source

You don't need Xcode, only the Command Line Tools.

```sh
scripts/build-without-xcode.sh 1      # builds ../eva-build/app/eva.app
open ../eva-build/app/eva.app
```

Without a Developer ID certificate the app is signed ad hoc, which is fine on your own Mac. Set
`EVA_SIGN_IDENTITY` to sign with yours, and `GEMINI_API_KEY` in your login environment to override the key
saved in Eva.

Tests that need no network:

```sh
for t in scripts/run-*-contract-tests.sh; do zsh "$t"; done
```

## Design

Eva is built as a small instrument: every control is a key with an LED, state shows in a dark readout,
and orange is only ever light. The whole system is specified in
[`docs/identity-v2-spec.md`](docs/identity-v2-spec.md). `eva --render-ui DIR --demo` renders every screen
to PNG with sample data, which is how the images above were made.

## License

[MIT](LICENSE) © 2026 Saurabh Suman
