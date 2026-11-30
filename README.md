# Eva

Hold **fn**, speak, let go. Eva types what you said wherever your cursor is, in any app on your Mac.

Eva lives in the menu bar. While you hold fn, a small readout hangs from the notch with a level meter
and, on engines that stream, your words as you say them. When you let go, the text is pasted where you
were typing.

## Install

1. Download the latest `eva-*.zip` from [Releases](https://github.com/uxfreak/eva/releases), unzip it, and
   move `eva.app` to `/Applications`. Releases are signed and notarized by Apple.
2. Open Eva. Setup takes about a minute:
   - **Microphone**: so Eva can hear you while fn is held.
   - **Accessibility**: so Eva can paste the text into the app you're using.
   - **Engine**: how Eva turns speech into text (below).
3. Hold fn and say something. The setup window has a box to try it in.

Requires macOS 26 on Apple silicon.

## Engines

Pick one during setup or later in **Settings → transcription**. Eva finds existing sign-ins by itself;
only Gemini needs something pasted.

| Engine | Setup | Notes |
|---|---|---|
| **Gemini, fast** (default) | Paste a free API key from [Google AI Studio](https://aistudio.google.com/apikey) into Eva. Eva checks it with Google and keeps it in your Keychain. | Streams while you speak; text in under a second after you let go. |
| **Gemini, after you let go** | Same key. | Uploads the recording on release. Steadier on weak networks. |
| **Codex** | Sign in to the Codex app or run `codex login`. Eva reads that sign-in; nothing to paste. | Shows your words live while you speak. Uses an unofficial ChatGPT endpoint, so it can stop working without notice. |
| **Claude** | Sign in to Claude Code (`claude`). | Uses your Claude Code sign-in. |
| **On this Mac** | Nothing. | Audio never leaves the Mac. Slower and less accurate. |

If a cloud engine fails, Eva falls back to on-device transcription, and a failed recording is kept so
you can retry it from the menu-bar panel.

Developers can also set `GEMINI_API_KEY` in the login environment; it takes precedence over the key
saved in Eva.

## Using it

- **fn**: hold to talk, let go to paste. Prefer a toggle? Turn off "Hold fn to talk" in Settings and
  use **opt space**.
- **ctrl opt v**: paste your last transcript again, anywhere.
- **Menu-bar panel**: status, your last three transcripts, retry, history, text style (as said /
  tidied) and language.
- **History**: the last 30 days, kept only on this Mac. Turn it off in Settings.

## Privacy

Audio is recorded only while fn is held. With a cloud engine, that audio goes to the engine you chose
and nowhere else. History stays on this Mac. Eva never stores your Codex or Claude tokens; it reads
the sign-ins those apps keep.

## Build from source

No Xcode needed, only the Command Line Tools:

```sh
scripts/build-without-xcode.sh 1      # builds ../eva-build/app/eva.app
open ../eva-build/app/eva.app
```

Without a Developer ID certificate the app is signed ad hoc, which is fine for running it on your own
Mac. Set `EVA_SIGN_IDENTITY` to sign with yours. The design system and every screen are specified in
[`docs/identity-v2-spec.md`](docs/identity-v2-spec.md); `eva --render-ui DIR` renders every screen to PNG.

Tests that need no network:

```sh
for t in scripts/run-*-contract-tests.sh; do zsh "$t"; done
```
