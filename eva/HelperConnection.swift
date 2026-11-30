//
//  HelperConnection.swift
//  eva
//
//  XPC client for communicating with EvaHelper
//

import Foundation
import Cocoa

/// Delivers a helper reply exactly once: the first of reply, proxy error or
/// timeout wins and every later attempt is ignored.
nonisolated final class HelperReplyOnce<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var completion: ((Value) -> Void)?

    init(_ completion: @escaping (Value) -> Void) {
        self.completion = completion
    }

    /// Returns true if this call delivered the value.
    @discardableResult
    func resolve(_ value: Value) -> Bool {
        lock.lock()
        let pending = completion
        completion = nil
        lock.unlock()
        pending?(value)
        return pending != nil
    }
}

/// Manages XPC connection to the accessibility helper.
/// `connection` is confined to the main thread; XPC handlers hop to main and
/// only clear the connection they belong to.
final class HelperConnection {
    static let shared = HelperConnection()

    /// A reply that has not arrived by then resolves with the call's fallback.
    private static let replyTimeout: TimeInterval = 1.0

    private var connection: NSXPCConnection?

    private init() {}

    // MARK: - Connection Management

    private func getConnection() -> NSXPCConnection {
        MainActor.assertIsolated("HelperConnection is confined to the main thread")
        if let existing = connection {
            return existing
        }

        let newConnection = NSXPCConnection(serviceName: kEvaHelperServiceName)
        newConnection.remoteObjectInterface = NSXPCInterface(with: EvaHelperProtocol.self)

        newConnection.invalidationHandler = { [weak self, weak newConnection] in
            DispatchQueue.main.async {
                // An old connection's late invalidation must not drop a newer one.
                guard let self, let newConnection, self.connection === newConnection else { return }
                self.connection = nil
            }
        }

        newConnection.interruptionHandler = {
            // The helper exited or crashed. The connection stays valid and
            // launchd relaunches the service on the next message; replies that
            // were outstanding get the proxy error handler.
            logError("XPC helper connection interrupted")
        }

        newConnection.resume()
        connection = newConnection
        return newConnection
    }

    /// Start one helper call whose completion runs exactly once: with the
    /// helper's reply, or with `fallback` on a proxy error or after the timeout.
    private func call<Value: Sendable>(
        _ name: String,
        fallback: Value,
        completion: @escaping (Value) -> Void,
        _ send: (EvaHelperProtocol, HelperReplyOnce<Value>) -> Void
    ) {
        let once = HelperReplyOnce(completion)
        let proxy = getConnection().remoteObjectProxyWithErrorHandler { error in
            logError("XPC error (\(name)): \(error.localizedDescription)")
            once.resolve(fallback)
        }
        guard let helper = proxy as? EvaHelperProtocol else {
            logDebug("HelperConnection.\(name): no helper proxy")
            once.resolve(fallback)
            return
        }

        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + Self.replyTimeout) {
            if once.resolve(fallback) {
                logError("XPC helper \(name) timed out after \(Self.replyTimeout)s")
            }
        }

        send(helper, once)
    }

    // MARK: - Public API

    /// Get cursor screen position for a specific app
    func getCursorPosition(forPID pid: pid_t, completion: @escaping (NSPoint?) -> Void) {
        logDebug("HelperConnection.getCursorPosition called for PID: \(pid)")
        call("getCursorPosition", fallback: nil, completion: completion) { helper, once in
            helper.getCursorPosition(forPID: pid) { x, y, error in
                if let error = error {
                    logDebug("getCursorPosition error: \(error)")
                    once.resolve(nil)
                    return
                }

                if x < 0 || y < 0 {
                    logDebug("getCursorPosition: invalid coordinates (\(x), \(y))")
                    once.resolve(nil)
                    return
                }

                logDebug("getCursorPosition: returning (\(x), \(y))")
                once.resolve(NSPoint(x: x, y: y))
            }
        }
    }

    /// Get focused element frame for a specific app
    func getFocusedElementFrame(forPID pid: pid_t, completion: @escaping (NSRect?) -> Void) {
        call("getFocusedElementFrame", fallback: nil, completion: completion) { helper, once in
            helper.getFocusedElementFrame(forPID: pid) { x, y, width, height, error in
                if let error = error {
                    logDebug("getFocusedElementFrame error: \(error)")
                    once.resolve(nil)
                    return
                }

                if x < 0 || y < 0 {
                    once.resolve(nil)
                    return
                }

                once.resolve(NSRect(x: x, y: y, width: width, height: height))
            }
        }
    }

    /// Get focused window frame for a specific app
    func getFocusedWindowFrame(forPID pid: pid_t, completion: @escaping (NSRect?) -> Void) {
        call("getFocusedWindowFrame", fallback: nil, completion: completion) { helper, once in
            helper.getFocusedWindowFrame(forPID: pid) { x, y, width, height, error in
                if let error = error {
                    logDebug("getFocusedWindowFrame error: \(error)")
                    once.resolve(nil)
                    return
                }

                if x < 0 || y < 0 {
                    once.resolve(nil)
                    return
                }

                once.resolve(NSRect(x: x, y: y, width: width, height: height))
            }
        }
    }

    /// Check if accessibility is trusted
    func isAccessibilityTrusted(completion: @escaping (Bool) -> Void) {
        call("isAccessibilityTrusted", fallback: false, completion: completion) { helper, once in
            helper.isAccessibilityTrusted { trusted in
                once.resolve(trusted)
            }
        }
    }

    /// Request accessibility permission
    func requestAccessibilityPermission(completion: @escaping (Bool) -> Void) {
        call("requestAccessibilityPermission", fallback: false, completion: completion) { helper, once in
            helper.requestAccessibilityPermission { trusted in
                once.resolve(trusted)
            }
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
        call("raiseWindow", fallback: false, completion: completion) { helper, once in
            helper.raiseWindow(forPID: pid, x: Double(bounds.origin.x), y: Double(bounds.origin.y),
                              width: Double(bounds.size.width), height: Double(bounds.size.height)) { success in
                once.resolve(success)
            }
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
