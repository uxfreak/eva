//
//  AllowsGeminiLive.swift
//  eva
//
//  PURPOSE: Decide whether Gemini Live may be attempted at a specific instant.
//  PURE: Yes.
//  INPUTS: Circuit-breaker state and the current timestamp.
//  OUTPUTS: True when closed or when an earlier open interval has expired.
//  INVARIANTS: No wall clock is read implicitly; callers provide time.
//

import Foundation

func allowsGeminiLive(
    _ state: GeminiLiveCircuitBreakerState,
    at date: Date
) -> Bool {
    guard let openUntil = state.openUntil else { return true }
    return date >= openUntil
}
