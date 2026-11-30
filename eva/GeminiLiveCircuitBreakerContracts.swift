//
//  GeminiLiveCircuitBreakerContracts.swift
//  eva
//
//  PURPOSE: Describe bounded provider-health state for Gemini Live startup.
//  PURE: Yes. Contains only explicit value contracts.
//  INPUTS: Timestamped startup successes and failures.
//  OUTPUTS: Closed or temporarily open health state.
//  INVARIANTS: The breaker affects only Live startup; recorded Gemini remains available.
//

import Foundation

struct GeminiLiveCircuitBreakerState: Equatable, Sendable {
    var consecutiveStartupFailures = 0
    var openUntil: Date?

    static let closed = GeminiLiveCircuitBreakerState()
}

enum GeminiLiveCircuitBreakerEvent: Equatable, Sendable {
    case startupFailed(at: Date)
    case startupSucceeded
}

struct GeminiLiveCircuitBreakerTransition: Equatable, Sendable {
    let state: GeminiLiveCircuitBreakerState
    let didOpen: Bool
}
