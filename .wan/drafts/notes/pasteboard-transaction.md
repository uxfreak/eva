# Pasteboard transaction evidence

Eva snapshots every readable representation from every pasteboard item before writing a transcript. Restore is conditional on the exact change count produced by Eva's write, so cancellation can clean up immediately while any newer clipboard owner wins without being overwritten.

The isolated-pasteboard contract test proves both branches: text plus a custom binary representation survive a normal Eva transaction, and a simulated newer user write causes restore to refuse mutation.
