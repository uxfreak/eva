//
//  EvaState.swift
//  eva
//
//  PURPOSE: Spell SwiftUI view state so it builds with or without Xcode.
//  WHY: In the macOS 27 SDK `@State` resolves to a macro whose plugin ships
//  only with Xcode. This alias names SwiftUI's State property-wrapper struct
//  directly, so scripts/build-without-xcode.sh can build against the current
//  SDK with the Command Line Tools. Behaviour is SwiftUI's own State.
//

import SwiftUI

typealias EvaState = SwiftUI.State
