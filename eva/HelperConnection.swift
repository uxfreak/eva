//
//  HelperConnection.swift
//  eva
//
//  XPC client for communicating with EvaHelper
//

import Foundation
import Cocoa

/// Manages XPC connection to the accessibility helper
final class HelperConnection {
    static let shared = HelperConnection()

    private var connection: NSXPCConnection?
    private let queue = DispatchQueue(label: "ai.kolam.eva.helper-connection")

    private init() {}

    // MARK: - Connection Management

    private func getConnection() -> NSXPCConnection {
        if let existing = connection, existing.invalidationHandler != nil {
            return existing
        }

        let newConnection = NSXPCConnection(serviceName: kEvaHelperServiceName)
        newConnection.remoteObjectInterface = NSXPCInterface(with: EvaHelperProtocol.self)

        newConnection.invalidationHandler = { [weak self] in
            self?.queue.async {
                self?.connection = nil
            }
        }

        newConnection.interruptionHandler = { [weak self] in
            self?.queue.async {
                self?.connection = nil
            }
        }

        newConnection.resume()
        connection = newConnection
        return newConnection
    }

    private func getHelper() -> EvaHelperProtocol? {
        let conn = getConnection()
        return conn.remoteObjectProxyWithErrorHandler { error in
            logError("XPC error: \(error.localizedDescription)")
        } as? EvaHelperProtocol
    }

    // MARK: - Public API

    /// Get cursor screen position for a specific app
    func getCursorPosition(forPID pid: pid_t, completion: @escaping (NSPoint?) -> Void) {
        logDebug("HelperConnection.getCursorPosition called for PID: \(pid)")
        guard let helper = getHelper() else {
            logDebug("HelperConnection.getCursorPosition: getHelper() returned nil")
            completion(nil)
            return
        }

        helper.getCursorPosition(forPID: pid) { x, y, error in
            if let error = error {
                logDebug("getCursorPosition error: \(error)")
                completion(nil)
                return
            }

            if x < 0 || y < 0 {
                logDebug("getCursorPosition: invalid coordinates (\(x), \(y))")
                completion(nil)
                return
            }

            logDebug("getCursorPosition: returning (\(x), \(y))")
            completion(NSPoint(x: x, y: y))
        }
    }

    /// Get focused element frame for a specific app
    func getFocusedElementFrame(forPID pid: pid_t, completion: @escaping (NSRect?) -> Void) {
        guard let helper = getHelper() else {
            completion(nil)
            return
        }

        helper.getFocusedElementFrame(forPID: pid) { x, y, width, height, error in
            if let error = error {
                logDebug("getFocusedElementFrame error: \(error)")
                completion(nil)
                return
            }

            if x < 0 || y < 0 {
                completion(nil)
                return
            }

            completion(NSRect(x: x, y: y, width: width, height: height))
        }
    }

    /// Get focused window frame for a specific app
    func getFocusedWindowFrame(forPID pid: pid_t, completion: @escaping (NSRect?) -> Void) {
        guard let helper = getHelper() else {
            completion(nil)
            return
        }

        helper.getFocusedWindowFrame(forPID: pid) { x, y, width, height, error in
            if let error = error {
                logDebug("getFocusedWindowFrame error: \(error)")
                completion(nil)
                return
            }

            if x < 0 || y < 0 {
                completion(nil)
                return
            }

            completion(NSRect(x: x, y: y, width: width, height: height))
        }
    }

    /// Check if accessibility is trusted
    func isAccessibilityTrusted(completion: @escaping (Bool) -> Void) {
        guard let helper = getHelper() else {
            completion(false)
            return
        }

        helper.isAccessibilityTrusted { trusted in
            completion(trusted)
        }
    }

    /// Request accessibility permission
    func requestAccessibilityPermission(completion: @escaping (Bool) -> Void) {
        guard let helper = getHelper() else {
            completion(false)
            return
        }

        helper.requestAccessibilityPermission { trusted in
            completion(trusted)
        }
    }

    // MARK: - Synchronous API (for compatibility)

    /// Get cursor position synchronously (blocks current thread)
    func getCursorPositionSync(forPID pid: pid_t) -> NSPoint? {
        var result: NSPoint?
        let semaphore = DispatchSemaphore(value: 0)

        getCursorPosition(forPID: pid) { point in
            result = point
            semaphore.signal()
        }

        _ = semaphore.wait(timeout: .now() + 0.5)
        return result
    }

    /// Get focused element frame synchronously
    func getFocusedElementFrameSync(forPID pid: pid_t) -> NSRect? {
        var result: NSRect?
        let semaphore = DispatchSemaphore(value: 0)

        getFocusedElementFrame(forPID: pid) { rect in
            result = rect
            semaphore.signal()
        }

        _ = semaphore.wait(timeout: .now() + 0.5)
        return result
    }

    /// Get focused window frame synchronously
    func getFocusedWindowFrameSync(forPID pid: pid_t) -> NSRect? {
        var result: NSRect?
        let semaphore = DispatchSemaphore(value: 0)

        getFocusedWindowFrame(forPID: pid) { rect in
            result = rect
            semaphore.signal()
        }

        _ = semaphore.wait(timeout: .now() + 0.5)
        return result
    }

    /// Check accessibility trusted synchronously
    func isAccessibilityTrustedSync() -> Bool {
        var result = false
        let semaphore = DispatchSemaphore(value: 0)

        isAccessibilityTrusted { trusted in
            result = trusted
            semaphore.signal()
        }

        _ = semaphore.wait(timeout: .now() + 0.5)
        return result
    }

    /// Raise a specific window by its bounds
    func raiseWindow(forPID pid: pid_t, bounds: CGRect, completion: @escaping (Bool) -> Void) {
        guard let helper = getHelper() else {
            completion(false)
            return
        }

        helper.raiseWindow(forPID: pid, x: Double(bounds.origin.x), y: Double(bounds.origin.y),
                          width: Double(bounds.size.width), height: Double(bounds.size.height)) { success in
            completion(success)
        }
    }

    /// Raise a specific window synchronously
    func raiseWindowSync(forPID pid: pid_t, bounds: CGRect) -> Bool {
        var result = false
        let semaphore = DispatchSemaphore(value: 0)

        raiseWindow(forPID: pid, bounds: bounds) { success in
            result = success
            semaphore.signal()
        }

        _ = semaphore.wait(timeout: .now() + 0.5)
        return result
    }
}
