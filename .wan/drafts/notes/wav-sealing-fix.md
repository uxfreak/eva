# Deterministic WAV sealing fix

`SynchronizedAudioFileWriter` now owns the only direct `AVAudioFile` reference after recorder startup. The engine tap may retain the wrapper, but it cannot retain the underlying file independently. A lock serializes callback writes with `seal()`; sealing clears the file before returning, repeated sealing is inert, callbacks after sealing do nothing, and the first write failure is returned for main-thread logging.

Both streaming and file recorder modes use this wrapper and call the same seal helper after removing the tap and stopping the engine. The streaming engine-start failure path now also removes its tap, finishes the buffer stream, seals the file, and returns a typed recorder error.

The regression contract deliberately retains the simulated tap wrapper after sealing, calls seal twice, invokes one late callback, then immediately opens the WAV. It proves the full 4096-frame header and reads 1024 frames. All four contract suites, Debug compilation, signed Release compilation, signature verification, and installed-binary hash identity passed.
