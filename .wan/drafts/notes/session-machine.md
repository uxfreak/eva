# Dictation session machine evidence

The reducer owns the logical session independently of microphone, Live transport, recorded transcription, UI, and paste adapters. Every event and effect carries the session UUID; beginning a new session explicitly cancels and finishes the old one, while stale completions are inert.

The coordinator starts capture before treating Live startup as authoritative. If Gemini Live fails while the remote button remains held, it records the provider failure but keeps capture active. Only release seals the WAV, local audio evidence classifies silence versus speech, and only sealed speech can enter fallback.

Remote Back enters the same typed cancellation terminal used by Escape and preemption. It cancels Live, recorded work, retained audio, feedback, and UI without creating an error outcome.
