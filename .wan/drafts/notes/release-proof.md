# Installed release proof

The deterministic contract suites passed after the final source changes. They cover provider failure while capture is held, silent accidental presses, Back cancellation, preemption, stale completions, duplicate release/transcript events, conservative speech classification, the Live circuit breaker, A2854 Back edge decoding, and transactional pasteboard restoration/collision safety.

A signed Release build was produced locally and verified with `codesign --verify --deep --strict`. The prior `/Applications/eva.app` was moved to a recoverable application-support backup, the Release app was copied into `/Applications`, and the installed executable SHA-256 exactly matched the Release executable.

The final installed app launched as one process. Runtime logs confirm the credential loaded without interaction, the read-only Siri Remote monitor started, the paired A2854 remote connected, permissions remained granted, and initialization completed successfully.
