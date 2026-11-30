//
//  EvaHelperProtocol.swift
//  Shared between eva and EvaHelper
//
//  XPC Protocol for accessibility helper communication
//

import Foundation

/// Protocol for XPC communication between main app and helper
@objc public protocol EvaHelperProtocol {
    /// Get the text cursor screen position for a specific app
    /// - Parameters:
    ///   - pid: Process ID of the target app (0 for system-wide)
    ///   - reply: Callback with (x, y, error). x/y are -1 if not found.
    func getCursorPosition(forPID pid: Int32, reply: @escaping (_ x: Double, _ y: Double, _ error: String?) -> Void)

    /// Get the focused element's frame for a specific app
    /// - Parameters:
    ///   - pid: Process ID of the target app (0 for system-wide)
    ///   - reply: Callback with (x, y, width, height, error). All -1 if not found.
    func getFocusedElementFrame(forPID pid: Int32, reply: @escaping (_ x: Double, _ y: Double, _ width: Double, _ height: Double, _ error: String?) -> Void)

    /// Get the focused window's frame for a specific app
    /// - Parameters:
    ///   - pid: Process ID of the target app
    ///   - reply: Callback with (x, y, width, height, error). All -1 if not found.
    func getFocusedWindowFrame(forPID pid: Int32, reply: @escaping (_ x: Double, _ y: Double, _ width: Double, _ height: Double, _ error: String?) -> Void)

    /// Check if accessibility is trusted
    /// - Parameter reply: Callback with trusted status
    func isAccessibilityTrusted(reply: @escaping (Bool) -> Void)

    /// Request accessibility permission (shows system dialog)
    /// - Parameter reply: Callback with trusted status after request
    func requestAccessibilityPermission(reply: @escaping (Bool) -> Void)

    /// Raise a specific window by matching its bounds
    /// - Parameters:
    ///   - pid: Process ID of the app
    ///   - x: Window X position
    ///   - y: Window Y position
    ///   - width: Window width
    ///   - height: Window height
    ///   - reply: Callback with success status
    func raiseWindow(forPID pid: Int32, x: Double, y: Double, width: Double, height: Double, reply: @escaping (Bool) -> Void)
}

/// XPC service name (bundle identifier of the embedded XPC service)
public let kEvaHelperServiceName = "ai.kolam.eva.helper.EvaHelper"
