# Eva - Voice-to-Text macOS App

## Overview
Eva is a macOS menu bar app for speech-to-text transcription. Press a hotkey to record, release to transcribe, and paste. Settings offers local Apple SpeechAnalyzer, Anthropic streaming STT, and Gemini 3.5 Transcribe with both low-latency Live and prerecorded delivery.

## Transcription Providers

- **Local**: Apple SpeechAnalyzer runs on-device and remains the final automatic fallback when a selected cloud credential is unavailable or both Gemini paths fail.
- **Anthropic**: the existing streaming cloud path. Its legacy `useAnthropicSTT` preference is migrated into the typed provider setting.
- **Gemini**: **Fast** (the default) streams 16 kHz mono PCM to `gemini-3.5-transcribe-live` while the user speaks; **Recorded** uploads only after release to `gemini-3.5-transcribe`. **Regular** preserves the spoken wording and **Smart** applies cleanup and formatting. Provider, delivery, and mode are frozen at recording start.

Gemini credentials are resolved from `GEMINI_API_KEY` inherited from the macOS login environment. Eva deliberately does not query Keychain, so recording and credential refresh cannot display a password dialog. On this Mac, `local.kasa.gemini-api-key-env.plist` publishes the key at login; Settings has an explicit refresh action after that environment value changes.

Fast delivery provisions a one-use ephemeral token over HTTPS, opens the constrained Gemini Live WebSocket, disables automatic activity detection, and brackets streamed audio with explicit `activityStart`/`activityEnd`. The long-lived API key appears only in the token request's `x-goog-api-key` header; only the short-lived token authenticates the WebSocket, and neither value is logged. Every Fast recording is also written to a temporary WAV. A Live startup failure never stops microphone capture: Eva keeps recording until the user releases, then routes the sealed WAV through Recorded delivery and finally local SpeechAnalyzer. Two consecutive Live startup failures open an in-memory 60-second circuit breaker; Recorded delivery remains available during that cooldown.

## Dictation Session Semantics

`reduceDictationSession` is the pure authority for input, capture, Live transport, resolution, and delivery transitions. Every asynchronous provider completion carries a logical session UUID. A new press preempts the old session, and completions whose UUID no longer owns the machine cannot copy, paste, hide a newer indicator, or delete a newer file.

- Siri/Fn press starts capture; release is the only normal event that seals it. Provider failure cannot synthesize a release.
- The A2854 Back/‹ report requests cancellation while Eva is starting, recording, or transcribing. Eva's HID monitor is non-seizing, so Back remains available to macOS; while Eva is idle, the cancellation request is ignored.
- Escape and Back cancel capture, Live/fallback work, temporary audio, and UI through the same terminal path.
- A press during transcription preempts the slow session and immediately starts a new one.
- A sealed WAV is measured locally before provider work. Captures under 350 ms or without at least 80 ms of sustained energy above -45 dB are treated as accidental/silent and discarded without an error flash or API call.
- Both recorder modes write through `SynchronizedAudioFileWriter`. Stop synchronously seals the writer before returning its URL, so a tap closure may remain retained without keeping the WAV header open; callbacks after sealing are inert and the first write failure is reported once.
- The AVAudioEngine tap publishes `CapturedAudioChunk` snapshots rather than Speech-specific values. Gemini and Anthropic consume those owned PCM buffers directly; local transcription alone uses `SpeechAnalyzerInputAdapter` to convert them into `SpeechAnalyzer.bestAvailableAudioFormat`. On macOS 27 the adapter delegates to Apple's `AnalyzerInputConverter` and flushes its retained tail after capture closes; macOS 26 keeps the proven `AVAudioConverter` fallback. This prevents Speech.framework from inspecting the borrowed Siri Remote HAL buffer on the real-time callback and avoids trimming converter-buffered final audio.
- Sealed-WAV analysis is frame-length bounded. `AVAudioFile` throws an opaque `nilError` when asked to read after exact EOF, so `analyzeRecordedSpeech` never requests more than `file.length - file.framePosition`.
- Paste delivery snapshots every readable clipboard representation and restores it after Cmd-V only if Eva still owns the pasteboard change count. Cancellation restores immediately; a newer user/app clipboard change is never overwritten.
- One reducer transition can authorize delivery, and delivery is checked again against current session identity immediately before Cmd+V and clipboard restoration.
- Build 4 performs a one-time launch-at-startup registration repair only when Eva is already enabled for login launch and is running from `/Applications/eva.app`; it unregisters the stale bundle-ID record and re-registers the installed app. It never enables login launch for a user who left it disabled.

Recorded delivery uses Files API resumable upload, Interactions API transcription, then immediate Files API deletion. Eva also attempts deletion after an interaction failure. Its API key is sent in the `x-goog-api-key` header and is never placed in a URL or log message.

Automatic fallback gives prerecorded Gemini a five-second latency budget. The provider receives an independent temporary copy so Eva can immediately continue with local SpeechAnalyzer at the deadline without deleting a file still owned by an HTTPS upload. Any late Gemini result is ignored and its copy is deleted when that attempt exits.

## Brand Colors
| Name | Hex | Usage |
|------|-----|-------|
| Midnight Violet | `#160c28` | Dark backgrounds, logo background |
| Royal Gold | `#efcb68` | Primary accent, logo "e", buttons |
| Honeydew | `#e1efe6` | Light backgrounds |
| Ash Grey | `#aeb7b3` | Secondary text, muted elements |
| Ink Black | `#000411` | Deepest backgrounds |

## Build & Distribution

### Build without Xcode (current path)
Xcode is not installed on this Mac. `scripts/build-without-xcode.sh <build>` builds,
bundles and signs `eva.app` with the Command Line Tools into
`/Volumes/dabba/Projects/eva-build/app/` (see the script header for how it mirrors
the Xcode target). Views use `@EvaState` instead of `@State` so this works; keep it.
Then notarize, staple and install:
```bash
cd /Volumes/dabba/Projects/eva-build
ditto -c -k --keepParent app/eva.app eva-N.zip
xcrun notarytool submit eva-N.zip --keychain-profile neat-canvas-notary --wait
xcrun stapler staple app/eva.app
osascript -e 'quit app "eva"'; rm -rf /Applications/eva.app; ditto app/eva.app /Applications/eva.app
```
Builds 8, 9 and 10 (30 Nov 2026) shipped this way: notarized, stapled, `spctl` accepted.
Release: `scripts/release.sh <build>` builds, notarizes, staples, installs, tags, pushes and publishes a GitHub release on uxfreak/eva (public) via ~/.local/bin/gh-account. Credentials for users: Gemini key pasted in Settings is kept in Eva's own Keychain item (GeminiKeyStore); GEMINI_API_KEY in the login environment wins. Codex/Claude sign-ins are read from their apps.
UI: instrument identity, docs/identity-v2-spec.md (design: /Volumes/dabba/design/eva-identity/Eva-Identity.facet, page Instrument). `eva --render-ui DIR` renders every surface to PNG.
Live start latency: `GeminiLiveTokenStore` keeps one token fetched ahead (20-minute open
window; the default window closes within a minute), and after each Live dictation the
coordinator keeps a set-up, silent standby session for `geminiLiveStandbyWindow` (30 s;
the server drops idle sessions between 40 and 70 s). Measure with
`scripts/gemini-live-standby-smoke` (app's own transcriber; `STANDBY_IDLE` seconds).
The Gemini key reaches Eva through `~/Library/LaunchAgents/local.kasa.gemini-api-key-env.plist`
(copies Keychain item `gemini-api-key` into the launchd environment at login).
Live smoke tests: `GEMINI_API_KEY="$(security find-generic-password -s gemini-api-key -w)" zsh scripts/run-gemini-live-smoke.sh regular`.

### Development Build (Xcode)
```bash
# Xcode and all build output live on the external drive (/Volumes/dabba).
export DEVELOPER_DIR=/Volumes/dabba/Applications/Xcode-27.app/Contents/Developer
xcodebuild -scheme eva -configuration Debug \
  -derivedDataPath /Volumes/dabba/Projects/eva-build/DerivedData build
```

### Checks without Xcode
`/Volumes/dabba/Projects/eva-build/typecheck.sh` type-checks both targets with the
Command Line Tools against a stand-in KeyboardShortcuts module. Files that use
SwiftUI macros (`@State`, `#Preview`) cannot be checked this way and are reported
as "macro-blocked"; every other error is real. Offline contract suites:
```bash
for t in dictation-session gemini-transcription pasteboard-transaction audio-file-sealing hotkey; do
  zsh scripts/run-$t-contract-tests.sh
done
```

### Release Build (Complete Process)

#### Step 1: Archive
```bash
rm -rf dist && mkdir -p dist
xcodebuild -scheme eva -configuration Release -derivedDataPath dist/build archive -archivePath dist/eva.xcarchive
```

#### Step 2: Copy app to dist
```bash
cp -R dist/eva.xcarchive/Products/Applications/eva.app dist/
```

#### Step 3: Generate icns from PNG icons
The archive doesn't include the icns file, so generate it:
```bash
mkdir -p /tmp/AppIcon.iconset
cp eva/Assets.xcassets/AppIcon.appiconset/icon_16x16.png /tmp/AppIcon.iconset/
cp eva/Assets.xcassets/AppIcon.appiconset/icon_16x16@2x.png /tmp/AppIcon.iconset/
cp eva/Assets.xcassets/AppIcon.appiconset/icon_32x32.png /tmp/AppIcon.iconset/
cp eva/Assets.xcassets/AppIcon.appiconset/icon_32x32@2x.png /tmp/AppIcon.iconset/
cp eva/Assets.xcassets/AppIcon.appiconset/icon_128x128.png /tmp/AppIcon.iconset/
cp eva/Assets.xcassets/AppIcon.appiconset/icon_128x128@2x.png /tmp/AppIcon.iconset/
cp eva/Assets.xcassets/AppIcon.appiconset/icon_256x256.png /tmp/AppIcon.iconset/
cp eva/Assets.xcassets/AppIcon.appiconset/icon_256x256@2x.png /tmp/AppIcon.iconset/
cp eva/Assets.xcassets/AppIcon.appiconset/icon_512x512.png /tmp/AppIcon.iconset/
cp eva/Assets.xcassets/AppIcon.appiconset/icon_512x512@2x.png /tmp/AppIcon.iconset/
iconutil -c icns /tmp/AppIcon.iconset -o dist/eva.app/Contents/Resources/AppIcon.icns
```

#### Step 4: Sign XPC service (innermost first)
**Critical**: Sign from innermost to outermost. The XPC service must be signed before the main app.
```bash
codesign --force --options runtime --timestamp \
  --entitlements eva/eva.entitlements \
  --sign "Developer ID Application: Saurabh Suman (D82V4DU6T5)" \
  "dist/eva.app/Contents/XPCServices/EvaHelper.xpc"
```

#### Step 5: Sign main app (outermost)
```bash
codesign --force --options runtime --timestamp \
  --entitlements eva/eva.entitlements \
  --sign "Developer ID Application: Saurabh Suman (D82V4DU6T5)" \
  dist/eva.app
```

#### Step 6: Create DMG with custom background
```bash
create-dmg \
  --volname "eva" \
  --volicon "dist/eva.app/Contents/Resources/AppIcon.icns" \
  --background assets/dmg-background.png \
  --window-pos 200 120 \
  --window-size 600 400 \
  --icon-size 100 \
  --icon "eva.app" 150 185 \
  --hide-extension "eva.app" \
  --app-drop-link 450 185 \
  dist/eva.dmg dist/eva.app
```

#### Step 7: Sign the DMG
**Important**: The DMG itself must be signed for proper Gatekeeper acceptance.
```bash
codesign --force --timestamp \
  --sign "Developer ID Application: Saurabh Suman (D82V4DU6T5)" \
  dist/eva.dmg
```

#### Step 8: Notarize
```bash
xcrun notarytool submit dist/eva.dmg --keychain-profile "notary-tool" --wait
```

#### Step 9: Staple the ticket
```bash
xcrun stapler staple dist/eva.dmg
```

### Verification Commands
```bash
# Verify app signature and notarization
spctl -a -vv dist/eva.app
# Expected: source=Notarized Developer ID

# Verify DMG signature and notarization
spctl -a -t open --context context:primary-signature -vv dist/eva.dmg
# Expected: source=Notarized Developer ID

# Verify stapling
xcrun stapler validate dist/eva.dmg
```

### One-time Setup: Store Notarization Credentials
```bash
xcrun notarytool store-credentials "notary-tool" --apple-id YOUR_APPLE_ID --team-id D82V4DU6T5
```

## App Icon

The app icon uses the new brand colors:
- **Background**: Midnight Violet (`#160c28`) with 22% corner radius
- **Logo**: Royal Gold (`#efcb68`) stylized "e" using `EvaLogoShape`

To regenerate icons after modifying `EvaLogoShape`:
```bash
swift generate_icons.swift
```

This generates all required sizes (16x16 through 1024x1024) in `eva/Assets.xcassets/AppIcon.appiconset/`.

## DMG Background

The DMG installer background (`assets/dmg-background.png`) features:
- **Size**: 1200x800 pixels (2x Retina for 600x400 window)
- **Background**: Gradient from Ink Black (`#000411`) to Midnight Violet (`#160c28`)
- **Arrow**: Royal Gold (`#efcb68`) with gradient fade
- **Labels**: SF Pro Rounded in Ash Grey (`#aeb7b3`) at 35% opacity
- **"Drag to install"**: Ash Grey at 50% opacity

Source HTML is preserved at `assets/dmg-background.html`.

## Critical Gotchas

### Codesign Order and Flags
- **Sign innermost first**: XPC services before main app
- **Always use `--timestamp`**: Required for notarization
- **Never use `--deep`**: It strips entitlements from nested bundles
- **Always use `--options runtime`**: Required for hardened runtime

### Microphone Permission
- Just calling `AVCaptureDevice.requestAccess(for: .audio)` may not show the permission dialog
- Actually attempting to create an `AVAudioRecorder` forces TCC registration
- If app doesn't appear in System Settings > Microphone, the entitlements may be stripped
- Reset with `tccutil reset Microphone` if needed for testing

### DMG Must Be Signed
An unsigned DMG will show `source=no usable signature` even if the app inside is notarized. Users may see extra warnings. Always sign the DMG after creation.

## Key Files
- `eva/TranscriptionBackend.swift` - Typed Local/Anthropic/Gemini provider selection
- `eva/GeminiTranscriptionMode.swift` - Regular/verbatim and Smart mode contract
- `eva/GeminiTranscriptionTransport.swift` - Fast/Recorded delivery selection and default
- `eva/GeminiTranscriber.swift` - Cached credential state and prerecorded transcription facade
- `eva/GeminiLiveTranscriber.swift` - One manual-VAD Live transcription session
- `eva/GeminiLiveWebSocket.swift` - Dependency-free RFC 6455 transport over native TLS
- `eva/DictationSessionContracts.swift` - Provider-independent input/capture/resolution/delivery state vocabulary
- `eva/ReduceDictationSession.swift` - Pure session reducer and stale-event/preemption authority
- `eva/AnalyzeRecordedSpeech.swift` - Off-main sealed-WAV evidence measurement
- `eva/SynchronizedAudioFileWriter.swift` - Locked tap-writer ownership and deterministic WAV sealing boundary
- `eva/IndependentAudioInputCapture.swift` - Explicit microphone capture isolated from output-device clocks (including 44.1 kHz AirPlay)
- `eva/SiriRemoteReportDecoder.swift` - Pure A2854 report decoder and post-release microphone-bounce filter
- `scripts/coreaudio-device-rates.swift` - Read-only probe for current and available Core Audio sample rates
- `eva/ReduceGeminiLiveCircuitBreaker.swift` - Pure bounded Live startup-health reducer
- `eva/TranscribeGeminiBeforeDeadline.swift` - Five-second prerecorded Gemini hedge with independent audio ownership
- `eva/UploadGeminiAudioFile.swift` - Files API resumable upload
- `eva/CreateGeminiTranscription.swift` - Interactions API call
- `eva/DeleteGeminiUploadedFile.swift` - Immediate remote-file cleanup
- `scripts/run-gemini-transcription-contract-tests.sh` - Deterministic request, parsing, persistence, and fallback tests
- `scripts/run-gemini-transcription-smoke.sh` - Real prerecorded Gemini API smoke test with cleanup verification
- `scripts/run-gemini-live-smoke.sh` - Real ephemeral-token Live smoke test for Regular and Smart
- `scripts/run-dictation-session-contract-tests.sh` - Deterministic failure-trace, silence, Back, preemption, idempotency, and circuit-breaker tests
- `scripts/run-pasteboard-transaction-contract-tests.sh` - Isolated-pasteboard proof for full restoration and newer-owner collision safety
- `scripts/run-audio-file-sealing-contract-tests.sh` - Deterministic sealing and production-analyzer proof through exact WAV EOF while the simulated tap retains its wrapper
- `eva/eva.entitlements` - Hardened-runtime entitlements (the app is not sandboxed). Verify a signed build with `codesign -d --entitlements - eva.app`; it currently holds no keys, which should block the microphone under hardened runtime. Check this before shipping.
- `eva/ReduceFnPushToTalk.swift` - Pure Fn push-to-talk decisions (Fn+key cancels, resync after tap timeout)
- `eva/TranscodeForGeminiUpload.swift` - 16 kHz mono Int16 upload copy for Recorded delivery
- `scripts/run-hotkey-contract-tests.sh` - Fn push-to-talk decision tests
- `eva/Info.plist` - App configuration including icon references
- `eva/Theme.swift` - Brand colors (EvaColors)
- `eva/EvaLogo.swift` - Logo shape definition (EvaLogoShape)
- `eva/FloatingOrb.swift` - Floating orb UI
- `eva/NotchIndicator.swift` - Notch-style recording indicator
- `generate_icons.swift` - App icon generator script
- `assets/dmg-background.png` - DMG installer background

## Monitoring & Diagnostics

### Log Locations
- `~/Library/Application Support/eva/Logs/eva.log` (the app is not sandboxed; rotated at launch)
- Legacy sandbox container data is migrated once by `LegacySandboxMigration`.
- **Console.app / log show**: `log show --predicate 'subsystem == "ai.kolam.eva"' --last 10m`

```bash
tail -f ~/Library/Application\ Support/eva/Logs/eva.log
log stream --predicate 'subsystem == "ai.kolam.eva"' --level default
```

### Health Check
Every 30 s: memory, thermal state, low power mode. Thermal transitions are also
logged. Signal handlers are disabled in `Logger.swift`.

## Requirements
- macOS 26.0+ (the app target; EvaHelper targets 26.1)
- Developer ID Application certificate for distribution
- Apple Developer account for notarization
- `create-dmg` tool (`brew install create-dmg`)
