# WAV writer lifetime regression

Five physical attempts in the 16:52 log window followed the same trace: Siri press, streaming capture, Siri release, 200 ms release tail, recorder stop, then `Foundation._GenericObjCError error 0` in `analyzeRecordedSpeech`. There were no Back events or typed cancellation outcomes.

`startStreaming()` installs a tap whose closure strongly captures the local `audioFile` constant. `stopStreaming()` clears `self.audioFile`, but that does not release the closure's writer, so the WAV header remains unfinalized when the new analyzer immediately reads it.

An isolated AVFoundation probe reproduced the exact boundary. Opening and reading while the writer remained alive failed with `Foundation._GenericObjCError code=0`; after assigning the writer to `nil`, the same file read 1024 frames and reported its full 4096-frame length.

The repair should make the tap write through weak `self.audioFile` or otherwise explicitly end writer ownership before returning the sealed URL, then add a regression contract that proves a stopped recording is immediately readable.
