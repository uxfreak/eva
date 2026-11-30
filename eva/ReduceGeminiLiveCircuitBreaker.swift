//
//  ReduceGeminiLiveCircuitBreaker.swift
//  eva
//
//  PURPOSE: Update Gemini Live health after an explicit startup outcome.
//  PURE: Yes.
//  INPUTS: Current breaker state and one startup success/failure event.
//  OUTPUTS: Next state and whether this event opened the breaker.
//  INVARIANTS: Two consecutive startup failures pause Live for 60 seconds; success fully resets it.
//

import Foundation

func reduceGeminiLiveCircuitBreaker(
    _ state: GeminiLiveCircuitBreakerState,
    _ event: GeminiLiveCircuitBreakerEvent
) -> GeminiLiveCircuitBreakerTransition {
    switch event {
    case .startupSucceeded:
        return GeminiLiveCircuitBreakerTransition(state: .closed, didOpen: false)

    case .startupFailed(let date):
        let previousFailures = allowsGeminiLive(state, at: date)
            ? (state.openUntil == nil ? state.consecutiveStartupFailures : 0)
            : state.consecutiveStartupFailures
        let failures = previousFailures + 1
        guard failures >= 2 else {
            return GeminiLiveCircuitBreakerTransition(
                state: GeminiLiveCircuitBreakerState(
                    consecutiveStartupFailures: failures,
                    openUntil: nil
                ),
                didOpen: false
            )
        }

        return GeminiLiveCircuitBreakerTransition(
            state: GeminiLiveCircuitBreakerState(
                consecutiveStartupFailures: failures,
                openUntil: date.addingTimeInterval(60)
            ),
            didOpen: state.openUntil == nil || allowsGeminiLive(state, at: date)
        )
    }
}
