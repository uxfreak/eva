# Eva identity v2: the instrument

Status: built in build 10 (30 Nov 2026), notarized. See §10 for what was verified and what is open. Design source:
`/Volumes/dabba/design/eva-identity/Eva-Identity.facet`, page **Instrument** (generator `make6.py`,
parts in `ui.py`, icon in `keycap.py`). Where this spec and the Facet page disagree, this spec wins
and the page is updated to match.

## 1. The idea

Eva lives on a key you hold. The identity is that key, and the whole UI is built as a small instrument:

- Every control is a **key with an LED**. On/off is one key; LED on means on. A choice is a row of keys;
  the chosen key sits pressed with its LED lit.
- State lives in a dark **readout**, in mono.
- Labels are printed **legends**: lowercase mono, numbered where they head a group.
- Surfaces are **aluminium faceplates**. The **mic grille** (dot pattern) is the only texture.
- **Signal orange is light, never paint.** It appears only as LED light and on the one primary key of a screen.

No waveforms, chat bubbles, quote marks, gradients-as-decoration, or SF Symbols-heavy settings rows.

## 2. Tokens

| Token | Value | Use |
|---|---|---|
| signal | `#FF5F24` | LED listening, primary key |
| amber | `#FFB547` | LED writing, needs attention, failed |
| green | `#43D17A` | LED ready / done / allowed (readout only) |
| ink | `#1D1D1F` | text |
| mute | `#77736B` | secondary text, legends |
| faint | `#A39E95` | numbers, hints |
| alu | `#EFEDE8` → `#DDDAD3` (top → bottom) | faceplate, windows |
| key face / skirt | `#FFFFFF`→`#EFEDE8` / `#D8D5CE`→`#B7B2A9` | plain key |
| key face pressed | `#E4E1DA`→`#ECE9E3` | sunken key |
| primary face / skirt | `#FF8D58`→`#FF6229` / `#EE561D`→`#B2390B` | primary key |
| readout | `#1B1B1D`→`#111112`, 1 px `#000000` 60% stroke, 1 px white highlight below | readout |
| readout text | `#EDEAE3`, secondary `#8F8A80` | |

Type: **Geist** (UI text) and **Geist Mono** (legends, readout, key labels). Both are OFL; bundle the
TTFs in `eva/Fonts/` and register with `ATSApplicationFontsPath`. Sizes: title 26–30/600 −2%; body 14/21;
row title 14/19 500; row note 12/17; legend 10–11 mono 500 lowercase; readout 11–12 mono.
Modifier keys are spelled out in legends (`opt space`, `ctrl opt v`): Geist Mono has no ⌘⌥ glyphs.

## 3. Components (SwiftUI, one file each under `eva/UI/`)

- **EvaKey**(label, size, kind: plain|primary|dark, pressed, led: nil|off|on). Skirt + face (face inset 2 px,
  bottom depth 5 px, 3 px when pressed and shifted down 2 px), legend top-left 9/7, LED 5 px top-right.
  Shadows: up `0 2 2 #0000004D, 0 6 10 #0000001F`; pressed `0 1 1 #00000033`.
  Press animation: down 110 ms ease-out, up 180 ms spring (slight overshoot); LED fades 140 ms.
  Hit target ≥ 34 px tall. Keyboard focus ring: 2 px signal at 50% around the skirt.
- **EvaKeyGroup**(options, selection): keys 6 px apart; the selected one pressed + LED on.
- **EvaLED**(state): off `#B9B4AA`; on = colour with glow (blur 1.6× size).
- **EvaReadout**(lines): dark glass, padding 10/12, radius 9.
- **EvaLegend**(text, tone), **EvaGrille**(size): dots 7 px pitch, 2.6 px, black 19%.
- **EvaFaceplate**: alu gradient, radius 16, white 1 px top highlight, shadow `0 20 50 #0000002E`.
- **EvaMeter**(level): 8–10 LED segments 3×10, signal lit / `#3A3A3D` unlit.

## 4. Icon and glyph

- App icon: the **keycap** (`keycap.py`, Signal colourway, idle state): aluminium tile on the macOS 1024
  grid (824 body, radius 185), signal cap with skirt, dish highlight, legend `eva` (≥ 96 px only), LED.
  Sizes 48 and below use the simplified drawing (bigger key, no legend/dish, bigger LED).
  Export every size from Facet into `Assets.xcassets/AppIcon.appiconset` and rebuild `AppIcon.icns`.
- Menu-bar glyph (18 pt): rounded-rect key outline + LED dot. Idle is a template image (adapts to
  light/dark menu bar). Listening and writing are non-template: same outline in the menu-bar text
  colour, LED in signal / amber.

## 5. Surfaces

### 5.1 Menu-bar panel (NSPopover, 344 wide)
1. Header: wordmark `eva` + signal point, grille strip right.
2. Readout: LED + state word + route (`gemini fast`); line 2 the hint (`hold fn to talk`).
3. Attention card (only when needed): one sentence + one primary `fix` key.
4. **recent**: last 3 transcripts (age, text one line, app); failed ones amber with "tap retry".
   Keys: `paste last`, `retry` (LED on when a failed one exists), `history`.
5. Quick choices: **text** (`as said` | `tidied`), **language** (`auto` | `english` | `hindi`).
6. Footer: `settings`, version, `quit`.

### 5.2 Settings window (660 wide)
Title + readout (Gemini key status). Three groups, each row = title + one-line note + control:
- **01 listening**: hold fn to talk (key on/off), toggle shortcut (recorder shown as a key),
  microphone (readout-style picker), Siri Remote (key on/off).
- **02 transcription**: one choice list (pressed key + LED):
  `Gemini, fast` (default; = gemini + live) · `Gemini, after you let go` (= gemini + recorded) ·
  `On this Mac` (= local) · `Claude` (= anthropic). Then text (as said | tidied) and language.
- **03 general**: open at login, sounds, follow cursor (beta).
A `paste last` shortcut row joins 01 when that feature ships (default `ctrl opt v`, recorder).

### 5.3 Onboarding (window 520 wide, stepper `01 / 03`)
1. **Welcome**: fn key over grille, "hold fn. speak. let go.", one sentence; primary `get started`.
2. **Permissions**: two rows, each a key `allow` → pressed `allowed` with LED; readout `mic on/off · access on/off`;
   `continue` becomes primary only when both are on; `skip for now`.
3. **Try it**: fn key (LED lights while held), readout that receives the first dictation
   (`waiting for fn` → `pasted · 1.1 s` + text); language group; keys (hold fn, toggle shortcut);
   primary `start using eva`.

### 5.4 Notch readout (replaces NotchIndicator visuals) and follow-cursor chip
Black, bottom-rounded 18, mono. Same states drive the follow-cursor chip (small, above the caret).

| State | LED | Line 1 | Line 2 |
|---|---|---|---|
| listening | signal | `rec` · meter · timer | live text (Gemini fast only) |
| writing | amber | `writing` | |
| pasted | green | `pasted` · seconds | folds away after 1.2 s |
| nothing heard | grey | `nothing heard` | |
| failed | amber | `didn't go through` · `retry` | audio kept |
| copied | amber | `copied` · `no text field` | |
| cancelled | grey | `cancelled` · `esc` | |

### 5.5 History window (640 wide)
Title, search readout, filter group (`all` | `failed`), rows grouped by day: time, text (2 lines),
`app · duration · mode`, keys `paste` `copy` (or `retry` for failed). Footer: `clear`, `export`.

### 5.6 Quit dialog
Faceplate: icon, "Quit eva?", "fn stops typing for you until you open Eva again.", `cancel` / primary `quit`.

## 6. Features

### 6.1 History
- Store: `~/Library/Application Support/eva/History/history.json` (array, newest first), written atomically
  off the main actor. Entry: `id, date, text, appName, appBundleID, durationMs, route, mode, language,
  status (pasted|copied|failed), audioFile?`.
- Keep 30 days or 500 entries, whichever is smaller; prune on launch and on write.
- Audio is kept **only for failed** entries (`History/Audio/<id>.wav`), deleted on successful retry or prune.
- Privacy: local only, never synced; `clear` deletes text and audio. Settings gains "Keep history" (on).

### 6.2 Paste last
Global shortcut (KeyboardShortcuts name `pasteLast`, default ⌃⌥V; not ⌘⇧V, which many apps use for
"paste and match style"). Pastes the newest successful entry into the focused app through the existing
identity-gated paste and clipboard-restore path. Also the `paste last` key in the panel.

### 6.3 Retry a failed recording
When every route fails, the coordinator moves the session WAV into `History/Audio/` instead of deleting
it and records a `failed` entry. Retry runs the recorded routes (Gemini recorded, then local) on that file,
then pastes into the focused app (or copies, if there is no text field) and marks the entry done.
Entry points: notch readout (`retry` while shown), panel `retry` key, history row.

### 6.4 Live text
Gemini Live already returns interim transcripts (`lastInterimTranscript`); publish them to the
readout while listening, line 2, showing the **end** of the text (head truncated). Final text still
comes only from the final transcript. Not shown for other routes.

### 6.5 Language
Setting `transcriptionLanguage`: `auto` (default), `en`, `hi`, plus a `more` list. Live: send as
`inputAudioTranscription.languageCodes` (empty for auto). Recorded Gemini: add the language to the
request hint. On this Mac: select the matching SpeechAnalyzer locale.

### 6.6 Copied when there is no text field
If the identity-gated paste cannot run (focus lost, no editable element), keep the transcript on the
clipboard (skip the restore) and show the `copied` state. Recorded in history as `copied`.

### 6.7 Proposed, needs owner approval: Codex as a route
Another session (kasa-a6) traced Codex desktop dictation: an undocumented ChatGPT endpoint
(`/backend-api/transcribe`, and a streaming WebSocket) using the local `~/.codex/auth.json` token.
It could be a fifth transcription choice. Caveats: undocumented, can break without notice, uses the
ChatGPT subscription, never refresh tokens outside Codex. Not built unless the owner says yes.

## 7. Settings keys (UserDefaults)
Existing, unchanged: `transcriptionBackend`, `geminiTranscriptionTransport`, `geminiTranscriptionMode`,
`usePushToTalk`, `soundsEnabled`, `useFloatingOrb`, `onboardingComplete`.
New: `transcriptionLanguage`, `keepHistory`. The settings "transcription" choice writes
`transcriptionBackend` + `geminiTranscriptionTransport` together.

## 8. Build phases
Each phase builds without Xcode (`scripts/build-without-xcode.sh`), passes the offline suites, and is
committed on its own; a phase that changes what users see is installed as a build for a real check.

1. **Design system**: fonts bundled, `eva/UI/` components, a debug gallery window. Icon + glyph exported and wired.
2. **Panel + settings window**: new popover content; settings window; jargon-free transcription choice.
3. **Notch readout + chip**: all states from 5.4 except live text; copied state (6.6).
4. **Onboarding**: three steps with the try-it readout.
5. **History, paste last, retry** (6.1–6.3) and the history window.
6. **Live text + language** (6.4–6.5).
7. Codex route, only if approved.

## 9. Open questions
- Dark mode: the instrument is aluminium in both modes for now; a graphite faceplate is a later option.
- Sounds: a soft mechanical click on press/release would suit the key; needs a recorded sample.

## 10. Build 10 status (30 Nov 2026)
Built: design system (Geist, keys, LEDs, readout, grille), keycap icon at every size, menu-bar glyph
with LED states, panel, settings, history window, notch readout and follow-cursor chip, onboarding,
history store, paste last (default ctrl opt v), retry of failed audio, copied state, language for
Gemini Live and Codex, Codex route (recorded upload via ~/.codex/auth.json).

Verified: offline suites pass; `eva --render-ui DIR` renders every surface for comparison with the
Facet page; a real dictation (simulated fn, spoken by `say`) pasted into TextEdit, final in 0.34 s,
readout went rec → writing, history recorded it. Gemini Live accepts `languageCodes: ["en"]`.

Found: Gemini Live with manual VAD sends interim text only after activityEnd, so live words while
speaking are not possible on that route.

Build 11: Codex is a streaming route (CodexLiveTranscriber, URLSessionWebSocketTask). Tested against
the real stream with scripts/codex-live-smoke: partial words every ~200 ms while speaking, final
0.8 s after the audio ends. Live words show in the notch readout. If the final is slow, the recorded
hedge uploads the WAV to Codex /transcribe; if both fail, on-device transcription takes over.

Open: language for recorded Gemini (request field unverified) and on-device
(SpeechAnalyzer locale is en_US); retry and copied states not yet exercised live; settings window
recorder fields keep the system look.
