import Foundation

private struct ContractFailure: Error, CustomStringConvertible {
    let description: String
}

private func require(_ condition: @autoclosure () -> Bool, _ message: String) throws {
    guard condition() else { throw ContractFailure(description: message) }
}

private func apply(
    _ event: FnPushToTalkEvent,
    to state: inout FnPushToTalkState
) -> FnPushToTalkAction {
    let transition = reduceFnPushToTalk(state, event)
    state = transition.state
    return transition.action
}

@main
struct HotKeyContractTests {
    static func main() throws {
        try plainHoldAndReleaseStartsAndStopsOnce()
        try fnWithAnotherKeyCancelsAndStaysConsumedUntilRelease()
        try fnWithOtherModifierDoesNotStart()
        try resyncAfterTapTimeoutStopsWhenFnWasReleased()
        try resyncWhileFnStillHeldKeepsRecording()
        print("HotKey contract tests passed")
    }

    private static func plainHoldAndReleaseStartsAndStopsOnce() throws {
        var state = FnPushToTalkState.idle
        try require(apply(.flagsChanged(fnPressed: true, hasOtherModifiers: false), to: &state) == .start, "Fn down starts")
        try require(apply(.flagsChanged(fnPressed: true, hasOtherModifiers: false), to: &state) == .none, "repeated Fn-down flags do not restart")
        try require(apply(.flagsChanged(fnPressed: false, hasOtherModifiers: false), to: &state) == .stop, "Fn up stops")
        try require(apply(.flagsChanged(fnPressed: false, hasOtherModifiers: false), to: &state) == .none, "duplicate release is inert")
        try require(state == .idle, "back to idle")
        try require(apply(.keyDown, to: &state) == .none, "typing without Fn does nothing")
    }

    private static func fnWithAnotherKeyCancelsAndStaysConsumedUntilRelease() throws {
        var state = FnPushToTalkState.idle
        _ = apply(.flagsChanged(fnPressed: true, hasOtherModifiers: false), to: &state)
        try require(apply(.keyDown, to: &state) == .cancel, "Fn+arrow cancels the session")
        try require(apply(.keyDown, to: &state) == .none, "autorepeat / second key does not cancel again")
        try require(apply(.flagsChanged(fnPressed: true, hasOtherModifiers: true), to: &state) == .none, "adding a modifier while consumed is inert")
        try require(apply(.flagsChanged(fnPressed: false, hasOtherModifiers: false), to: &state) == .none, "release after cancel does not stop/transcribe")
        try require(state == .idle, "release clears the consumed hold")
        try require(apply(.flagsChanged(fnPressed: true, hasOtherModifiers: false), to: &state) == .start, "next plain hold starts again")
    }

    private static func fnWithOtherModifierDoesNotStart() throws {
        var state = FnPushToTalkState.idle
        try require(apply(.flagsChanged(fnPressed: true, hasOtherModifiers: true), to: &state) == .none, "Fn+Shift does not start")
        try require(apply(.flagsChanged(fnPressed: false, hasOtherModifiers: false), to: &state) == .none, "and its release does not stop")
    }

    private static func resyncAfterTapTimeoutStopsWhenFnWasReleased() throws {
        var state = FnPushToTalkState.idle
        _ = apply(.flagsChanged(fnPressed: true, hasOtherModifiers: false), to: &state)
        // The Fn-up flagsChanged was dropped while the tap was disabled.
        try require(apply(.resync(fnPressed: false), to: &state) == .stop, "resync posts the missed stop")
        try require(state == .idle, "resync clears Fn state")
        try require(apply(.flagsChanged(fnPressed: false, hasOtherModifiers: false), to: &state) == .none, "a late release does not stop twice")

        var cancelled = FnPushToTalkState.idle
        _ = apply(.flagsChanged(fnPressed: true, hasOtherModifiers: false), to: &cancelled)
        _ = apply(.keyDown, to: &cancelled)
        try require(apply(.resync(fnPressed: false), to: &cancelled) == .none, "resync after cancel does not stop")
        try require(cancelled == .idle, "but it clears the consumed hold")

        var idle = FnPushToTalkState.idle
        try require(apply(.resync(fnPressed: true), to: &idle) == .none, "resync never starts a recording")
    }

    private static func resyncWhileFnStillHeldKeepsRecording() throws {
        var state = FnPushToTalkState.idle
        _ = apply(.flagsChanged(fnPressed: true, hasOtherModifiers: false), to: &state)
        try require(apply(.resync(fnPressed: true), to: &state) == .none, "still held: nothing to do")
        try require(state.isRecording, "recording continues")
    }
}
