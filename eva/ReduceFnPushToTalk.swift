//
//  ReduceFnPushToTalk.swift
//  eva
//
//  PURPOSE: Decide what one observed keyboard event means for Fn push-to-talk.
//  PURE: Yes. The function is deterministic and performs no I/O.
//  INPUTS: Current FnPushToTalkState and one FnPushToTalkEvent.
//  OUTPUTS: The next state plus at most one action for HotKeyManager to post.
//  INVARIANTS: Fn alone starts; release stops once; Fn used as a modifier for
//  another key (arrows, Delete, F-keys) cancels and Fn stays consumed until it
//  is released; a resync after a lost event stops a recording Fn no longer holds.
//

import Foundation

struct FnPushToTalkState: Equatable {
    /// Eva saw Fn go down and has not yet seen it go up.
    var isFnDown = false
    /// The current Fn hold started a recording that has not been stopped or cancelled.
    var isRecording = false

    static let idle = FnPushToTalkState()
}

enum FnPushToTalkEvent: Equatable {
    /// A flagsChanged event. `hasOtherModifiers` covers Command, Option, Control and Shift.
    case flagsChanged(fnPressed: Bool, hasOtherModifiers: Bool)
    /// A non-modifier key went down (modifier keys only produce flagsChanged).
    case keyDown
    /// The tap was re-enabled after being disabled; `fnPressed` is the live
    /// combined-session modifier state, since events may have been missed.
    case resync(fnPressed: Bool)
}

enum FnPushToTalkAction: Equatable {
    case none
    case start
    case stop
    case cancel
}

func reduceFnPushToTalk(
    _ state: FnPushToTalkState,
    _ event: FnPushToTalkEvent
) -> (state: FnPushToTalkState, action: FnPushToTalkAction) {
    switch event {
    case .flagsChanged(let fnPressed, let hasOtherModifiers):
        if fnPressed && !hasOtherModifiers && !state.isFnDown {
            return (FnPushToTalkState(isFnDown: true, isRecording: true), .start)
        }
        if !fnPressed && state.isFnDown {
            return (.idle, state.isRecording ? .stop : .none)
        }
        return (state, .none)

    case .keyDown:
        // Fn is acting as a modifier for another key: this was never dictation.
        if state.isFnDown && state.isRecording {
            return (FnPushToTalkState(isFnDown: true, isRecording: false), .cancel)
        }
        return (state, .none)

    case .resync(let fnPressed):
        if state.isFnDown && !fnPressed {
            return (.idle, state.isRecording ? .stop : .none)
        }
        return (state, .none)
    }
}
