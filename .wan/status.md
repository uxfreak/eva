# Status

_Updated: 2026-09-22T08:46:00Z_

## Opening-audio preservation and canonical build 7

Recent Siri Remote recordings started the 48 kHz independent capture within
roughly 60–70 ms, but Gemini Live setup took 1.8–4.9 seconds. The former
64-chunk `bufferingNewest` queue retained only about one second of audio, so
the beginning of speech was discarded before the Live transport could send it.

Eva 1.0 build 7 now uses a pure queue policy of 640 chunks (at least ten
seconds at the conservative observed 64 chunks/sec rate) and logs startup
queue diagnostics. The contract suite proves the observed 4.9-second setup
window requires 314 chunks and remains within the policy. All four contract
suites, Xcode 27 Debug build, and signed Release archive passed.

The signed build 7 is installed and running only from `/Applications/eva.app`.
Deep signature verification, identifier/team inspection, and an executable
SHA-256 match against the Release archive passed. The superseded build was
removed from the active Applications location and no longer appears in
Launch Services/Spotlight. A physical 6.11-second Siri Remote dictation
retained all 236 setup-phase chunks over a 2.52-second connection, sent 573
chunks, received an 80-character authoritative final in 0.55 seconds, pasted,
and restored the clipboard.

## Canonical installation and duplicate-build cleanup

macOS later launched the retained build-1 backup from
`~/Library/Application Support/Eva/Backups/eva.app.before-macos27-audio-fix-20260916-1027`.
That stale login item reproduced the already-fixed macOS 27 `AnalyzerInput.init(buffer:)` crash twice;
the installed build 6 had not regressed.

All 26 non-canonical Eva application bundles were permanently removed, including five old copies
from `/Applications`, nine retained backup bundles, repository build products, DerivedData, and
temporary archives/products. Launch Services was rebuilt and its final stale Trash registration was
explicitly removed. Spotlight, direct filesystem inspection, and Launch Services now each resolve
exactly one `ai.kolam.eva` bundle: signed build 6 at `/Applications/eva.app`. The launch-at-login item
was rebound and independently reports `URL: /Applications/eva.app`; the running process also resolves
to `/Applications/eva.app/Contents/MacOS/eva`.

## Siri-button bounce and orphan-notch repair

Recent traces exposed a second issue independent of audio capture: after some long Siri-button
holds, the A2854 emitted `release -> press` after 16 ms and a matching release about 30 ms later.
The replacement session was canceled before its first MainActor timeslice, but its stale startup task
could still show the notch after session identity had been cleared, leaving orphan listening UI.

Eva 1.0 build 6 adds a pure, timestamp-driven 150 ms post-release bounce filter and requires current
session identity plus non-cancellation before startup performs focus or UI effects. The regression
test reproduces the observed 16/30 ms trace while proving normal presses, later intentional presses,
and Back remain unaffected. All four contract suites, Debug build, signed Release archive, and code
signature verification pass. Build 6 is installed and running from `/Applications/eva.app`; build 5
is recoverable at
`~/Library/Application Support/eva/Backups/eva.app.before-remote-bounce-fix-build6-20260917-1612`.

A physical 30.57-second remote dictation then captured 17.34 voiced seconds at 48 kHz, finalized a
374-character Gemini transcript in 0.78 seconds, pasted successfully, restored the clipboard, and
hid the notch normally without spawning a replacement session. The repair is complete.

## AirPlay capture-clock repair

AirPlay to `Living Room` made Eva's AVAudioEngine graph report the explicitly selected Siri Remote
Mic at 44.1 kHz even though the virtual input and its bridge are fixed at 48 kHz. Every affected
recording therefore sealed with zero frames before Gemini was involved. A Core Audio capability
probe confirmed there is no common configurable rate: Living Room exposes only 44.1 kHz and Siri
Remote Mic only 48 kHz.

Eva now sends explicit microphone selections through an input-only AVCaptureSession, leaving the
system-default path on AVAudioEngine. This boundary does not change macOS input or output defaults
and prevents an AirPlay output clock from reconfiguring the selected microphone. All four contract
suites, the Xcode 27 Debug build, and the signed Release archive pass. Eva 1.0 build 5 is installed
and running from `/Applications/eva.app`; build 4 is recoverable at
`~/Library/Application Support/eva/Backups/eva.app.before-airplay-capture-build5-20260917-1537`.

The physical AirPlay test passed. With Living Room still selected as the 44.1 kHz default output,
the remote button started the independent Siri Remote Mic source at 48 kHz. Eva captured 2.73
seconds with 1.66 voiced seconds across 101 chunks, received a 16-character authoritative Gemini
final in 0.36 seconds, pasted it into the intended ChatGPT process, and restored the clipboard.
The AirPlay capture-clock repair is complete.

Xcode 27.0 final is installed side by side at `/Applications/Xcode-27.0.0.app`, its license and
first-launch components are initialized, and Eva now builds against the macOS 27 SDK while retaining
a macOS 26 deployment target. A 48 kHz mono probe proved that `AnalyzerInputConverter` emits both
immediate and flush-only `AnalyzerInput` values; omitting `flush()` would lose converter-retained tail
audio.

Eva 1.0 build 3 is installed and running. On macOS 27 its local streaming Speech path now uses
Apple's `AnalyzerInputConverter`, yields every output, and flushes after the capture stream closes;
macOS 26 retains the previous `AVAudioConverter` fallback. All four contract suites, Debug build,
Release archive, nested code-sign verification, installed executable hash comparison, permission
refresh, and Siri Remote reconnection passed. Build 2 is recoverable at
`~/Library/Application Support/eva/Backups/eva.app.before-xcode27-speech-converter-20260916-1245`.

Eva is temporarily set to Local transcription for physical validation. Warm-up completed. The first
attempt was invalidated by a rapid second Siri press, which correctly preempted the first session and
then encountered a busy audio device. The remaining gate is one clean hold-speak-release test; after
that, restore the user's prior `gemini` backend preference.

## Previous macOS 27 opportunity review

macOS 27 opportunity review is complete against Apple's current release documentation and the
locally installed SDKs. The immediate unlock is Xcode 27: this Mac currently has Xcode 26.5 even
though Command Line Tools include the macOS 27 SDK. For Eva, the strongest follow-ons are replacing
the custom local Speech conversion boundary with `AnalyzerInputConverter`, evaluating
`AssetInputSequenceProvider` for prerecorded transcription, and prototyping ScreenCaptureKit's
15-second clip buffer for a privacy-explicit “transcribe what just played” feature. App Intents and
the expanded Foundation Models abstraction are valuable second-wave integrations.

No macOS 27 public API was found that replaces the private Siri Remote touch/HID path or provides
Mac-side Siri Remote Bluetooth pairing. Accessory Access is USB passthrough for virtual machines,
and AccessorySetupKit is not present in the local macOS 27 SDK. The physical remote/audio bridge
therefore remains a separately tested hardware boundary.

## macOS 27 crash-fix checkpoint

macOS 27.0 produced four deterministic Eva crashes at recording start. Every crash was an
`EXC_BREAKPOINT` in Speech.framework's `AnalyzerInput.init(buffer:)`, reached from
`AudioRecorder.startStreaming()` even though Gemini Live—not local SpeechAnalyzer—was selected.

T004 is complete. AVAudioEngine now publishes copied, owned PCM chunks; Gemini and Anthropic
consume raw PCM without entering Speech.framework; LocalTranscriber normalizes those chunks to
`SpeechAnalyzer.bestAvailableAudioFormat` before constructing `AnalyzerInput`. All four contract
suites and Debug/Release builds pass. Signed Eva 1.0 build 2 is installed with an exact executable
hash match; the prior app is recoverable at
`~/Library/Application Support/eva/Backups/eva.app.before-macos27-audio-fix-20260916-1027`.

The installed app passed an end-to-end Siri Remote Mic smoke test on macOS 27.0: the same Eva PID
opened the selected 48 kHz mono remote device, streamed 40 Gemini chunks over four seconds,
measured 3.42 voiced seconds, received an authoritative 59-character final in 0.32 seconds, pasted
successfully, and remained alive. Crash-report count stayed at four, so the former
`AnalyzerInput.init(buffer:)` trap did not recur.

## Previous checkpoint

Physical testing disproved the initial unfinalized-WAV diagnosis: the installed synchronized-writer build still produced the same generic Foundation inspection failure after normal speech. An isolated reproduction identified the actual boundary bug: `AVAudioFile` throws `nilError` when asked to read one chunk beyond a WAV's exact frame length, and `analyzeRecordedSpeech` treated that normal EOF behavior as a corrupt capture.

The analyzer now bounds every read by `file.length - file.framePosition`, and the audio contract test exercises the production analyzer through exact EOF while the simulated tap still retains its sealed wrapper. All four contract suites plus Debug and signed Release builds pass. The corrected signed Release is installed at `/Applications/eva.app` with an exact executable-hash match; the previous build is recoverable at `~/Library/Application Support/eva/Backups/eva.app.before-eof-fix-20260827-1716`.

Two consecutive physical Siri Remote dictations completed end to end. The second captured 4.00 seconds with 3.71 voiced seconds, received an authoritative 62-character Gemini Live final in 0.53 seconds, pasted successfully into Terminal, and restored the clipboard. Neither run emitted the former generic WAV inspection error or an unintended cancellation. T003 is complete.

The complete verified upgrade is committed on `main` as `Add resilient Gemini dictation pipeline`. The commit includes source, contracts, documentation, and WAN continuity; it excludes the disabled legacy process-monitor artifacts and contains no Gemini API key.
