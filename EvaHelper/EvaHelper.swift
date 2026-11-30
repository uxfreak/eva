//
//  EvaHelper.swift
//  EvaHelper
//
//  Implementation of the accessibility helper service
//

import Foundation
import Cocoa
import ApplicationServices

// MARK: - Simple File Logger for XPC Helper
private class HelperLogger {
    static let shared = HelperLogger()
    private let fileHandle: FileHandle?
    private let dateFormatter: DateFormatter

    private init() {
        dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"

        let logsDir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/eva/Logs")
        try? FileManager.default.createDirectory(at: logsDir, withIntermediateDirectories: true)

        let logFile = logsDir.appendingPathComponent("helper.log")
        if !FileManager.default.fileExists(atPath: logFile.path) {
            FileManager.default.createFile(atPath: logFile.path, contents: nil)
        }

        fileHandle = try? FileHandle(forWritingTo: logFile)
        fileHandle?.seekToEndOfFile()

        log("=== EvaHelper started ===")
    }

    func log(_ message: String) {
        let timestamp = dateFormatter.string(from: Date())
        let line = "\(timestamp) [EvaHelper] \(message)\n"
        if let data = line.data(using: .utf8) {
            fileHandle?.write(data)
            try? fileHandle?.synchronize()
        }
        NSLog("[EvaHelper] %@", message)
    }
}

private func helperLog(_ message: String) {
    HelperLogger.shared.log(message)
}

/// AX APIs return untyped CF objects. Validate their runtime type before
/// bridging so malformed or stale accessibility responses cannot crash the
/// helper with a forced cast.
private func asAXElement(_ value: AnyObject) -> AXUIElement? {
    guard CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
    return unsafeBitCast(value, to: AXUIElement.self)
}

/// Implementation of the helper service - handles accessibility queries
class EvaHelper: NSObject, EvaHelperProtocol {

    func getCursorPosition(forPID pid: Int32, reply: @escaping (Double, Double, String?) -> Void) {
        helperLog("getCursorPosition called for PID: \(pid)")

        guard AXIsProcessTrusted() else {
            helperLog("Accessibility not trusted!")
            reply(-1, -1, "Accessibility not trusted")
            return
        }

        // Check if this is an app that needs special handling
        let bundleID = getBundleIdentifier(forPID: pid)
        let isTerminal = bundleID == "com.apple.Terminal" ||
                         bundleID == "com.googlecode.iterm2" ||
                         bundleID == "com.github.wez.wezterm" ||
                         bundleID == "io.alacritty" ||
                         bundleID == "co.zeit.hyper" ||
                         bundleID?.contains("terminal") == true

        // Check if this Terminal is running Claude Code
        let isRunningClaudeCode = isTerminal && bundleID == "com.apple.Terminal" && isClaudeCode(forTerminalPID: pid)

        helperLog("bundleID: \(bundleID ?? "nil"), isTerminal: \(isTerminal), isClaudeCode: \(isRunningClaudeCode)")

        // Get app element for attribute setting
        let appElement: AXUIElement
        if pid > 0 {
            appElement = AXUIElementCreateApplication(pid)

            // Enable accessibility for Chromium-based apps (Electron, CEF, Chrome, etc.)
            // This forces them to build their accessibility tree
            if isChromiumBased(forPID: pid) {
                AXUIElementSetAttributeValue(appElement, "AXEnhancedUserInterface" as CFString, true as CFTypeRef)
                AXUIElementSetAttributeValue(appElement, "AXManualAccessibility" as CFString, true as CFTypeRef)
            }
        } else {
            appElement = AXUIElementCreateSystemWide()
        }

        // Get focused element
        let element: AXUIElement
        var focusedValue: AnyObject?
        let focusAttr = pid > 0 ? kAXFocusedUIElementAttribute : kAXFocusedUIElementAttribute
        let status = AXUIElementCopyAttributeValue(appElement, focusAttr as CFString, &focusedValue)
        guard status == .success, let focused = focusedValue,
              let focusedElement = asAXElement(focused) else {
            helperLog("Could not get focused element for PID \(pid)")
            reply(-1, -1, "Could not get focused element for PID \(pid)")
            return
        }
        element = focusedElement

        // Try to get cursor position using selected text range
        if let position = getCursorPositionFromElement(element, isTerminal: isTerminal, isClaudeCode: isRunningClaudeCode) {
            helperLog("getCursorPositionFromElement returned: (\(position.x), \(position.y))")
            // Only reject clearly invalid positions (negative or exactly zero)
            if position.x >= 0 && position.y >= 0 && (position.x > 0 || position.y > 0) {
                helperLog("Returning cursor position: (\(position.x), \(position.y))")
                reply(Double(position.x), Double(position.y), nil)
                return
            }
            helperLog("Position invalid (zero or negative), trying fallback")
        } else {
            helperLog("getCursorPositionFromElement returned nil, trying fallback")
        }

        // Fallback: get element frame and position near it
        if let frame = getElementFrame(element) {
            let screenHeight = NSScreen.main?.frame.height ?? 900
            let flippedY = screenHeight - frame.origin.y - frame.size.height

            // Position to the right of the element, vertically centered
            let x = frame.origin.x + frame.size.width + 12
            let y = flippedY + frame.size.height / 2
            helperLog("Using element frame fallback: (\(x), \(y))")
            reply(Double(x), Double(y), nil)
            return
        }

        helperLog("Could not determine cursor position, returning -1,-1")
        reply(-1, -1, "Could not determine cursor position")
    }

    private func getBundleIdentifier(forPID pid: Int32) -> String? {
        guard pid > 0 else { return nil }
        return NSRunningApplication(processIdentifier: pid)?.bundleIdentifier
    }

    /// Detects if the focused Terminal window is running Claude Code
    /// Uses shell command to check if "claude" process is running in any terminal
    private func isClaudeCode(forTerminalPID pid: Int32) -> Bool {
        guard pid > 0 else { return false }

        // First try AppleScript (works if not sandboxed)
        let script = """
        tell application "Terminal"
            try
                set procs to processes of selected tab of front window
                if procs contains "claude" then
                    return "yes"
                else
                    return "no"
                end if
            on error
                return "error"
            end try
        end tell
        """

        var error: NSDictionary?
        if let scriptObject = NSAppleScript(source: script) {
            let result = scriptObject.executeAndReturnError(&error)
            if error == nil {
                let resultStr = result.stringValue ?? ""
                helperLog("isClaudeCode AppleScript result: \(resultStr)")
                if resultStr == "yes" {
                    return true
                } else if resultStr == "no" {
                    return false
                }
                // If "error", fall through to alternative detection
            } else {
                helperLog("isClaudeCode AppleScript error: \(error ?? [:])")
            }
        }

        // Fallback: Use shell to check if "claude" is running in any TTY
        // This is less accurate (doesn't tell us which window) but better than nothing
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "ps -eo tty,comm | grep -q 'ttys.*claude' && echo yes || echo no"]

        let pipe = Pipe()
        task.standardOutput = pipe

        do {
            try task.run()
            task.waitUntilExit()

            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            let output = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            helperLog("isClaudeCode shell result: \(output)")
            return output == "yes"
        } catch {
            helperLog("isClaudeCode shell error: \(error)")
            return false
        }
    }

    /// Detects if an app is Electron-based by checking for Electron Framework in the bundle
    private func isElectronApp(forPID pid: Int32) -> Bool {
        guard let frameworksPath = getFrameworksPath(forPID: pid) else { return false }

        // Check for Electron Framework (standard Electron apps like VSCode, Slack, Discord, etc.)
        let electronFramework = frameworksPath.appendingPathComponent("Electron Framework.framework")
        return FileManager.default.fileExists(atPath: electronFramework.path)
    }

    /// Detects if an app uses CEF (Chromium Embedded Framework) - used by Spotify, Steam, etc.
    private func isCEFApp(forPID pid: Int32) -> Bool {
        guard let frameworksPath = getFrameworksPath(forPID: pid) else { return false }

        // Check for Chromium Embedded Framework
        let cefFramework = frameworksPath.appendingPathComponent("Chromium Embedded Framework.framework")
        return FileManager.default.fileExists(atPath: cefFramework.path)
    }

    /// Detects any Chromium-based app (Electron, CEF, or Chrome-based browsers)
    private func isChromiumBased(forPID pid: Int32) -> Bool {
        // First check bundle ID for known Chrome-based browsers
        if let bundleID = getBundleIdentifier(forPID: pid) {
            let chromeBrowsers = [
                "com.google.Chrome",
                "com.brave.Browser",
                "com.microsoft.edgemac",
                "com.vivaldi.Vivaldi",
                "com.operasoftware.Opera",
                "org.chromium.Chromium",
                "com.electron.",  // Some Electron apps use com.electron prefix
            ]
            for browser in chromeBrowsers {
                if bundleID.contains(browser) {
                    return true
                }
            }
        }

        // Then check for framework bundles
        return isElectronApp(forPID: pid) || isCEFApp(forPID: pid)
    }

    private func getFrameworksPath(forPID pid: Int32) -> URL? {
        guard pid > 0,
              let app = NSRunningApplication(processIdentifier: pid),
              let bundleURL = app.bundleURL else {
            return nil
        }
        return bundleURL.appendingPathComponent("Contents/Frameworks")
    }

    func getFocusedElementFrame(forPID pid: Int32, reply: @escaping (Double, Double, Double, Double, String?) -> Void) {
        guard AXIsProcessTrusted() else {
            reply(-1, -1, -1, -1, "Accessibility not trusted")
            return
        }

        // Enable accessibility for Chromium-based apps (Electron, CEF, Chrome, etc.)
        if pid > 0 && isChromiumBased(forPID: pid) {
            let appElement = AXUIElementCreateApplication(pid)
            AXUIElementSetAttributeValue(appElement, "AXEnhancedUserInterface" as CFString, true as CFTypeRef)
            AXUIElementSetAttributeValue(appElement, "AXManualAccessibility" as CFString, true as CFTypeRef)
        }

        let element: AXUIElement
        if pid > 0 {
            let appElement = AXUIElementCreateApplication(pid)
            var focusedValue: AnyObject?
            let status = AXUIElementCopyAttributeValue(appElement, kAXFocusedUIElementAttribute as CFString, &focusedValue)
            guard status == .success, let focused = focusedValue,
                  let focusedElement = asAXElement(focused) else {
                reply(-1, -1, -1, -1, "Could not get focused element")
                return
            }
            element = focusedElement
        } else {
            let systemWide = AXUIElementCreateSystemWide()
            var focusedValue: AnyObject?
            let status = AXUIElementCopyAttributeValue(systemWide, kAXFocusedUIElementAttribute as CFString, &focusedValue)
            guard status == .success, let focused = focusedValue,
                  let focusedElement = asAXElement(focused) else {
                reply(-1, -1, -1, -1, "Could not get focused element")
                return
            }
            element = focusedElement
        }

        guard let frame = getElementFrame(element) else {
            reply(-1, -1, -1, -1, "Could not get element frame")
            return
        }

        // Convert to Cocoa coordinates (flip Y)
        let screenHeight = NSScreen.main?.frame.height ?? 900
        let flippedY = screenHeight - frame.origin.y - frame.size.height

        reply(Double(frame.origin.x), Double(flippedY), Double(frame.size.width), Double(frame.size.height), nil)
    }

    func getFocusedWindowFrame(forPID pid: Int32, reply: @escaping (Double, Double, Double, Double, String?) -> Void) {
        guard AXIsProcessTrusted() else {
            reply(-1, -1, -1, -1, "Accessibility not trusted")
            return
        }

        guard pid > 0 else {
            reply(-1, -1, -1, -1, "PID required for window frame")
            return
        }

        let appElement = AXUIElementCreateApplication(pid)
        var windowValue: AnyObject?
        let status = AXUIElementCopyAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, &windowValue)

        guard status == .success, let window = windowValue,
              let windowElement = asAXElement(window) else {
            reply(-1, -1, -1, -1, "Could not get focused window")
            return
        }

        guard let frame = getElementFrame(windowElement) else {
            reply(-1, -1, -1, -1, "Could not get window frame")
            return
        }

        // Convert to Cocoa coordinates (flip Y)
        let screenHeight = NSScreen.main?.frame.height ?? 900
        let flippedY = screenHeight - frame.origin.y - frame.size.height

        reply(Double(frame.origin.x), Double(flippedY), Double(frame.size.width), Double(frame.size.height), nil)
    }

    func isAccessibilityTrusted(reply: @escaping (Bool) -> Void) {
        reply(AXIsProcessTrusted())
    }

    func requestAccessibilityPermission(reply: @escaping (Bool) -> Void) {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        let trusted = AXIsProcessTrustedWithOptions(options)
        reply(trusted)
    }

    func raiseWindow(forPID pid: Int32, x: Double, y: Double, width: Double, height: Double, reply: @escaping (Bool) -> Void) {
        guard AXIsProcessTrusted() else {
            reply(false)
            return
        }

        let targetBounds = CGRect(x: x, y: y, width: width, height: height)
        let appElement = AXUIElementCreateApplication(pid)

        var windowsValue: AnyObject?
        let status = AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowsValue)

        guard status == .success, let windows = windowsValue as? [AXUIElement] else {
            reply(false)
            return
        }

        for window in windows {
            // Get window position
            var positionValue: AnyObject?
            AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &positionValue)
            guard let posRef = positionValue else { continue }

            var position = CGPoint.zero
            AXValueGetValue(posRef as! AXValue, .cgPoint, &position)

            // Check if position matches (within tolerance)
            if abs(position.x - targetBounds.origin.x) < 10 && abs(position.y - targetBounds.origin.y) < 50 {
                // Raise this window
                let raiseResult = AXUIElementPerformAction(window, kAXRaiseAction as CFString)
                reply(raiseResult == .success)
                return
            }
        }
        reply(false)
    }

    // MARK: - Private Helpers

    /// Gets caret position using Carbon TSMDocumentAccess events
    /// Note: This API is deprecated and no longer available in modern macOS SDKs
    /// Kept as stub for reference - the same mechanism was used by DictationIM
    private func getCaretPositionViaTSM() -> NSPoint? {
        helperLog("getCaretPositionViaTSM: TSM Carbon APIs are deprecated, returning nil")
        // Carbon Event Manager APIs (EventRef, CreateEvent, SendTextInputEvent, etc.)
        // are no longer available in macOS. This approach cannot be used.
        return nil
    }

    private func getCursorPositionFromElement(_ element: AXUIElement, isTerminal: Bool, isClaudeCode: Bool) -> NSPoint? {
        // For Claude Code (Ink-based), find the input line and get position there
        if isClaudeCode {
            helperLog("Using Claude Code cursor detection")
            if let pos = getClaudeCodeCursorPosition(element) {
                return pos
            }
            // Fall back to regular terminal detection if Claude Code detection fails
            helperLog("Claude Code detection failed, falling back to terminal detection")
        }

        // For terminal apps, use AXBoundsForRange with length=1
        if isTerminal {
            return getTerminalCursorPosition(element)
        }

        // For regular apps, use standard AXBoundsForRange approach
        return getStandardCursorPosition(element)
    }

    /// Gets cursor position for Claude Code (Ink-based terminal app)
    /// Terminal's AXSelectedTextRange returns end of buffer, NOT actual cursor position
    /// So we use input line parsing to find the input area, then position at end of input
    /// (For now, we assume cursor is at end - detecting mid-input cursor requires pixel detection)
    private func getClaudeCodeCursorPosition(_ element: AXUIElement) -> NSPoint? {
        helperLog("getClaudeCodeCursorPosition: Starting - using input line parsing")

        // For Claude Code, AXSelectedTextRange gives end of terminal buffer, not cursor position
        // We need to parse the terminal content to find the input line and get its bounds
        return getClaudeCodeCursorViaInputParsing(element)
    }

    /// Tactic 1: Previous-character bounds
    /// Query AXBoundsForRange({N-1, 1}) and use the right edge as caret X
    /// Works when bounds for zero-length range at caret are unsupported
    private func getClaudeCodeCursorViaPrevCharBounds(_ element: AXUIElement) -> NSPoint? {
        helperLog("getClaudeCodeCursorViaPrevCharBounds: Starting")
        let screenHeight = NSScreen.main?.frame.height ?? 900

        // Get current selection (caret position)
        var selectionValue: AnyObject?
        guard AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &selectionValue) == .success,
              let selectionRef = selectionValue else {
            helperLog("getClaudeCodeCursorViaPrevCharBounds: Could not get selected text range")
            return nil
        }

        var selectedRange = CFRange(location: 0, length: 0)
        guard AXValueGetValue(selectionRef as! AXValue, .cfRange, &selectedRange) else {
            helperLog("getClaudeCodeCursorViaPrevCharBounds: Could not extract range value")
            return nil
        }

        let caretIndex = selectedRange.location
        helperLog("getClaudeCodeCursorViaPrevCharBounds: Caret at index \(caretIndex)")

        // If caret is at position 0, we need next-char bounds instead
        if caretIndex == 0 {
            helperLog("getClaudeCodeCursorViaPrevCharBounds: Caret at 0, trying next-char bounds")
            return getClaudeCodeCursorViaNextCharBounds(element, caretIndex: caretIndex)
        }

        // Query bounds for previous character {N-1, 1}
        var prevCharRange = CFRange(location: caretIndex - 1, length: 1)
        guard let rangeValue = AXValueCreate(.cfRange, &prevCharRange) else {
            helperLog("getClaudeCodeCursorViaPrevCharBounds: Could not create range value")
            return nil
        }

        var boundsValue: AnyObject?
        let status = AXUIElementCopyParameterizedAttributeValue(
            element,
            kAXBoundsForRangeParameterizedAttribute as CFString,
            rangeValue,
            &boundsValue
        )

        guard status == .success, let boundsRef = boundsValue else {
            helperLog("getClaudeCodeCursorViaPrevCharBounds: AXBoundsForRange failed, status=\(status.rawValue)")
            return nil
        }

        var bounds = CGRect.zero
        guard AXValueGetValue(boundsRef as! AXValue, .cgRect, &bounds) else {
            helperLog("getClaudeCodeCursorViaPrevCharBounds: Could not extract bounds")
            return nil
        }

        helperLog("getClaudeCodeCursorViaPrevCharBounds: Previous char bounds: \(bounds)")

        // Caret X is the RIGHT edge of the previous character
        let caretX = bounds.origin.x + bounds.width
        let cocoaY = screenHeight - bounds.origin.y - bounds.height

        helperLog("getClaudeCodeCursorViaPrevCharBounds: SUCCESS - caret at (\(caretX), \(cocoaY))")
        return NSPoint(x: caretX, y: cocoaY)
    }

    /// Tactic 1b: Next-character bounds (when caret is at position 0)
    /// Query AXBoundsForRange({N, 1}) and use the left edge as caret X
    private func getClaudeCodeCursorViaNextCharBounds(_ element: AXUIElement, caretIndex: Int) -> NSPoint? {
        helperLog("getClaudeCodeCursorViaNextCharBounds: Starting for caret at \(caretIndex)")
        let screenHeight = NSScreen.main?.frame.height ?? 900

        // Query bounds for next character {N, 1}
        var nextCharRange = CFRange(location: caretIndex, length: 1)
        guard let rangeValue = AXValueCreate(.cfRange, &nextCharRange) else {
            helperLog("getClaudeCodeCursorViaNextCharBounds: Could not create range value")
            return nil
        }

        var boundsValue: AnyObject?
        let status = AXUIElementCopyParameterizedAttributeValue(
            element,
            kAXBoundsForRangeParameterizedAttribute as CFString,
            rangeValue,
            &boundsValue
        )

        guard status == .success, let boundsRef = boundsValue else {
            helperLog("getClaudeCodeCursorViaNextCharBounds: AXBoundsForRange failed, status=\(status.rawValue)")
            return nil
        }

        var bounds = CGRect.zero
        guard AXValueGetValue(boundsRef as! AXValue, .cgRect, &bounds) else {
            helperLog("getClaudeCodeCursorViaNextCharBounds: Could not extract bounds")
            return nil
        }

        helperLog("getClaudeCodeCursorViaNextCharBounds: Next char bounds: \(bounds)")

        // Caret X is the LEFT edge of the next character
        let caretX = bounds.origin.x
        let cocoaY = screenHeight - bounds.origin.y - bounds.height

        helperLog("getClaudeCodeCursorViaNextCharBounds: SUCCESS - caret at (\(caretX), \(cocoaY))")
        return NSPoint(x: caretX, y: cocoaY)
    }

    /// Tactic 2: AX Selection Manipulation
    /// Temporarily set selection to length 1, query bounds, restore original
    /// This is read-only from the document's perspective (no text mutation)
    private func getClaudeCodeCursorViaAXSelection(_ element: AXUIElement) -> NSPoint? {
        helperLog("getClaudeCodeCursorViaAXSelection: Starting")
        let screenHeight = NSScreen.main?.frame.height ?? 900

        // Save current selection
        var selectionValue: AnyObject?
        guard AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &selectionValue) == .success,
              let originalSelectionRef = selectionValue else {
            helperLog("getClaudeCodeCursorViaAXSelection: Could not get current selection")
            return nil
        }

        var originalRange = CFRange(location: 0, length: 0)
        guard AXValueGetValue(originalSelectionRef as! AXValue, .cfRange, &originalRange) else {
            helperLog("getClaudeCodeCursorViaAXSelection: Could not extract original range")
            return nil
        }

        helperLog("getClaudeCodeCursorViaAXSelection: Original selection: loc=\(originalRange.location), len=\(originalRange.length)")

        // Try to set selection to length 1 at current position
        var newRange = CFRange(location: originalRange.location, length: 1)
        guard let newRangeValue = AXValueCreate(.cfRange, &newRange) else {
            helperLog("getClaudeCodeCursorViaAXSelection: Could not create new range value")
            return nil
        }

        let setStatus = AXUIElementSetAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, newRangeValue)
        if setStatus != .success {
            helperLog("getClaudeCodeCursorViaAXSelection: Could not set selection (status=\(setStatus.rawValue)), app may not support this")
            return nil
        }

        helperLog("getClaudeCodeCursorViaAXSelection: Set selection to {loc=\(newRange.location), len=1}")

        // Query bounds for the selection
        var boundsValue: AnyObject?
        let boundsStatus = AXUIElementCopyParameterizedAttributeValue(
            element,
            kAXBoundsForRangeParameterizedAttribute as CFString,
            newRangeValue,
            &boundsValue
        )

        // ALWAYS restore original selection, even if bounds query fails
        defer {
            if let restoreValue = AXValueCreate(.cfRange, &originalRange) {
                let restoreStatus = AXUIElementSetAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, restoreValue)
                helperLog("getClaudeCodeCursorViaAXSelection: Restored selection, status=\(restoreStatus.rawValue)")
            }
        }

        guard boundsStatus == .success, let boundsRef = boundsValue else {
            helperLog("getClaudeCodeCursorViaAXSelection: AXBoundsForRange failed, status=\(boundsStatus.rawValue)")
            return nil
        }

        var bounds = CGRect.zero
        guard AXValueGetValue(boundsRef as! AXValue, .cgRect, &bounds) else {
            helperLog("getClaudeCodeCursorViaAXSelection: Could not extract bounds")
            return nil
        }

        helperLog("getClaudeCodeCursorViaAXSelection: Selection bounds: \(bounds)")

        // Caret X is the LEFT edge of the selected character
        let caretX = bounds.origin.x
        let cocoaY = screenHeight - bounds.origin.y - bounds.height

        helperLog("getClaudeCodeCursorViaAXSelection: SUCCESS - caret at (\(caretX), \(cocoaY))")
        return NSPoint(x: caretX, y: cocoaY)
    }
    // NOTE: Phantom character injection (getClaudeCodeCursorViaPhantom) was removed.
    // It didn't work in Terminal/Ink-based apps because Zero-Width Space is filtered out,
    // and the backspace deletion was dangerous (would delete user's real characters if phantom wasn't found).

    /// Gets cursor position by parsing Claude Code's input block (assumes cursor at end)
    /// Claude Code input format:
    /// - Single line: "> some text"
    /// - Multi-line:  "> first line\n  continuation\n  more text"
    /// - Below input: status line with "⏵⏵" or border "───"
    private func getClaudeCodeCursorViaInputParsing(_ element: AXUIElement) -> NSPoint? {
        helperLog("getClaudeCodeCursorViaInputParsing: Starting")
        let screenHeight = NSScreen.main?.frame.height ?? 900

        // Get terminal content
        var valueObj: AnyObject?
        guard AXUIElementCopyAttributeValue(element, kAXValueAttribute as CFString, &valueObj) == .success,
              let value = valueObj as? String else {
            helperLog("getClaudeCodeCursorViaInputParsing: Could not get terminal content")
            return nil
        }

        let lines = value.components(separatedBy: "\n")
        helperLog("getClaudeCodeCursorViaInputParsing: \(lines.count) lines, \(value.count) chars")

        // Find the input block from bottom up
        // Strategy: First find the status/border line, then find the input block above it
        // The input block starts with "> " and may have continuation lines (including empty ones)

        var inputBlockEndLine = -1  // Last line of input (where cursor likely is)
        var inputBlockStartLine = -1  // First line (with ">")
        var inputEndCharIndex = 0

        // Build character offset map for each line
        var lineCharOffsets: [Int] = []
        var offset = 0
        for line in lines {
            lineCharOffsets.append(offset)
            offset += line.count + 1  // +1 for newline
        }

        // First, find the status/border line from the bottom
        var statusLineIndex = -1
        for i in stride(from: lines.count - 1, through: max(0, lines.count - 10), by: -1) {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            // Status line (contains ⏵ or "accept edits" or "running" etc)
            if trimmed.contains("⏵") || trimmed.contains("accept") || trimmed.contains("running") ||
               trimmed.contains("ctrl-") || trimmed.contains("Update available") {
                statusLineIndex = i
                break
            }

            // Border lines
            if line.filter({ $0 == "─" }).count > 10 {
                statusLineIndex = i
                break
            }
        }

        // Now find the input block: search upward from status line (or from bottom if no status)
        let searchStart = statusLineIndex > 0 ? statusLineIndex - 1 : lines.count - 1

        // Find all lines that are part of the input block
        // Input block: starts with "> ", continuation lines are indented or empty
        var foundInputStart = false
        for i in stride(from: searchStart, through: max(0, searchStart - 20), by: -1) {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            // Skip border/status lines (shouldn't happen but just in case)
            if line.filter({ $0 == "─" }).count > 10 { continue }
            if trimmed.contains("⏵") { continue }

            // Check if this is the start of input block (has ">")
            if trimmed.hasPrefix(">") {
                inputBlockStartLine = i
                foundInputStart = true
                helperLog("getClaudeCodeCursorViaInputParsing: Found input start at line \(i): '\(trimmed.prefix(40))'")

                // If we haven't found the end yet, this single line is both start and end
                if inputBlockEndLine < 0 {
                    inputBlockEndLine = i
                    inputEndCharIndex = lineCharOffsets[i]
                }
                break
            }

            // This line is part of the input block (continuation or empty line within input)
            // Only set as end if we haven't found one yet (we want the LAST line)
            if inputBlockEndLine < 0 {
                inputBlockEndLine = i
                inputEndCharIndex = lineCharOffsets[i]
                helperLog("getClaudeCodeCursorViaInputParsing: Found input end at line \(i): '\(trimmed.isEmpty ? "(empty)" : trimmed.prefix(40))'")
            }
        }

        guard inputBlockEndLine >= 0 && foundInputStart else {
            helperLog("getClaudeCodeCursorViaInputParsing: Could not find input block")
            return nil
        }

        // Get the last line of the input block
        let lastInputLine = lines[inputBlockEndLine]
        helperLog("getClaudeCodeCursorViaInputParsing: Input block: lines \(inputBlockStartLine)-\(inputBlockEndLine)")
        helperLog("getClaudeCodeCursorViaInputParsing: Last input line: '\(lastInputLine)'")

        // Calculate the character index for the cursor position
        // For Claude Code:
        // - First line starts with "> " (2 chars)
        // - Continuation lines start with "  " (2 space indent)
        // - Cursor is at the END of actual content (after last non-whitespace char)
        // - For empty/whitespace-only lines, cursor is after the indentation

        let lastInputLineChars = Array(lastInputLine)
        let lineLen = lastInputLine.count

        // Find leading whitespace (indentation)
        var leadingSpaces = 0
        while leadingSpaces < lineLen && (lastInputLineChars[leadingSpaces] == " " || lastInputLineChars[leadingSpaces] == "\t") {
            leadingSpaces += 1
        }

        // Find last non-whitespace character position
        var lastContentIndex = lineLen - 1
        while lastContentIndex >= 0 && (lastInputLineChars[lastContentIndex] == " " || lastInputLineChars[lastContentIndex] == "\t") {
            lastContentIndex -= 1
        }

        // Determine target character index
        let targetCharIndex: Int
        if lastContentIndex < leadingSpaces {
            // Empty or whitespace-only line (no content after indentation)
            // Position at the end of the line (where user would be typing on a new line)
            // For continuation lines, this is after the indentation spaces
            targetCharIndex = inputEndCharIndex + lineLen
            helperLog("getClaudeCodeCursorViaInputParsing: Empty/whitespace line, targeting end of line")
        } else {
            // Has content - position AFTER the last content character
            targetCharIndex = inputEndCharIndex + lastContentIndex + 1
        }

        helperLog("getClaudeCodeCursorViaInputParsing: Target char index: \(targetCharIndex), lastContentIndex: \(lastContentIndex), lineLen: \(lastInputLine.count)")

        // Get bounds using AXBoundsForRange
        var range = CFRange(location: targetCharIndex, length: 1)
        guard let rangeValue = AXValueCreate(.cfRange, &range) else {
            helperLog("getClaudeCodeCursorViaInputParsing: Could not create range value")
            return nil
        }

        var boundsValue: AnyObject?
        let boundsStatus = AXUIElementCopyParameterizedAttributeValue(
            element,
            kAXBoundsForRangeParameterizedAttribute as CFString,
            rangeValue,
            &boundsValue
        )

        guard boundsStatus == .success, let boundsRef = boundsValue else {
            helperLog("getClaudeCodeCursorViaInputParsing: AXBoundsForRange failed, status=\(boundsStatus.rawValue)")
            return nil
        }

        var bounds = CGRect.zero
        guard AXValueGetValue(boundsRef as! AXValue, .cgRect, &bounds) else {
            helperLog("getClaudeCodeCursorViaInputParsing: Could not parse bounds")
            return nil
        }

        helperLog("getClaudeCodeCursorViaInputParsing: bounds=(\(bounds.origin.x), \(bounds.origin.y), \(bounds.width), \(bounds.height))")

        // Validate bounds
        if bounds.origin.x < 0 || bounds.origin.y < 0 || bounds.height <= 0 {
            helperLog("getClaudeCodeCursorViaInputParsing: Invalid bounds")
            return nil
        }

        // X is the LEFT edge of the character after the content (which is where cursor is)
        let x = bounds.origin.x

        // Convert y from screen coordinates (top-left origin) to Cocoa coordinates (bottom-left origin)
        let cocoaY = screenHeight - bounds.origin.y - bounds.height

        helperLog("getClaudeCodeCursorViaInputParsing: SUCCESS x=\(x), screenY=\(bounds.origin.y), cocoaY=\(cocoaY)")
        return NSPoint(x: x, y: cocoaY)
    }

    /// Gets cursor position for terminal apps using AXBoundsForRange with length=1
    /// Key insight: AXBoundsForRange with length=0 returns garbage, but length=1 returns actual screen coordinates
    private func getTerminalCursorPosition(_ element: AXUIElement) -> NSPoint? {
        helperLog("getTerminalCursorPosition: Starting (using AXBoundsForRange len=1)")
        let screenHeight = NSScreen.main?.frame.height ?? 900

        // Get cursor character index
        var selRangeValue: AnyObject?
        guard AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &selRangeValue) == .success,
              let selRangeRef = selRangeValue else {
            helperLog("getTerminalCursorPosition: Could not get selected range")
            return nil
        }
        var selRange = CFRange()
        guard AXValueGetValue(selRangeRef as! AXValue, .cfRange, &selRange) else {
            helperLog("getTerminalCursorPosition: Could not parse selected range")
            return nil
        }
        let cursorCharIndex = selRange.location
        helperLog("getTerminalCursorPosition: cursorCharIndex=\(cursorCharIndex)")

        // Use AXBoundsForRange with length=1 - returns bounds of character at cursor
        var cursorRange = CFRange(location: cursorCharIndex, length: 1)
        guard let cursorRangeValue = AXValueCreate(.cfRange, &cursorRange) else {
            helperLog("getTerminalCursorPosition: Could not create range value")
            return nil
        }

        var boundsValue: AnyObject?
        let boundsStatus = AXUIElementCopyParameterizedAttributeValue(
            element,
            kAXBoundsForRangeParameterizedAttribute as CFString,
            cursorRangeValue,
            &boundsValue
        )

        guard boundsStatus == .success, let boundsRef = boundsValue else {
            helperLog("getTerminalCursorPosition: AXBoundsForRange failed, status=\(boundsStatus.rawValue)")
            return nil
        }

        var bounds = CGRect.zero
        guard AXValueGetValue(boundsRef as! AXValue, .cgRect, &bounds) else {
            helperLog("getTerminalCursorPosition: Could not parse bounds")
            return nil
        }

        helperLog("getTerminalCursorPosition: bounds=(\(bounds.origin.x), \(bounds.origin.y), \(bounds.width), \(bounds.height))")

        // Validate the bounds
        if bounds.origin.x < 0 || bounds.origin.y < 0 || bounds.height <= 0 {
            helperLog("getTerminalCursorPosition: Invalid bounds")
            return nil
        }

        // X is the left edge of the character/cursor position
        let x = bounds.origin.x

        // Convert y from screen coordinates (top-left origin) to Cocoa coordinates (bottom-left origin)
        // bounds.origin.y is the TOP of the character
        let cocoaY = screenHeight - bounds.origin.y - bounds.height

        helperLog("getTerminalCursorPosition: SUCCESS x=\(x), screenY=\(bounds.origin.y), cocoaY=\(cocoaY)")
        return NSPoint(x: x, y: cocoaY)
    }

    /// Gets cursor position for standard apps using AXBoundsForRange
    /// Also attempts AXTextMarker-based APIs for Electron/Chrome apps
    private func getStandardCursorPosition(_ element: AXUIElement) -> NSPoint? {
        let screenHeight = NSScreen.main?.frame.height ?? 900

        // Log available attributes for debugging
        logAvailableAttributes(element)

        // First, try AXTextMarker-based approach (works in Electron/Chrome even when AXSelectedTextRange fails)
        if let position = getTextMarkerBasedCursorPosition(element) {
            helperLog("getStandardCursorPosition: SUCCESS via TextMarker approach")
            return position
        }

        // Fallback to standard AXSelectedTextRange approach
        var rangeValue: AnyObject?
        let rangeStatus = AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &rangeValue)

        guard rangeStatus == .success, let rangeRef = rangeValue else {
            helperLog("getStandardCursorPosition: AXSelectedTextRange failed with status \(rangeStatus.rawValue)")
            return nil
        }

        var range = CFRange(location: 0, length: 0)
        guard AXValueGetValue(rangeRef as! AXValue, .cfRange, &range) else {
            helperLog("getStandardCursorPosition: Could not parse selected range")
            return nil
        }

        helperLog("getStandardCursorPosition: AXSelectedTextRange = location:\(range.location), length:\(range.length)")

        // Create range for cursor position (length 0 at insertion point)
        var cursorRange = CFRange(location: range.location, length: 0)
        guard let cursorRangeValue = AXValueCreate(.cfRange, &cursorRange) else {
            return nil
        }

        // Get bounds for that range
        var boundsValue: AnyObject?
        let boundsStatus = AXUIElementCopyParameterizedAttributeValue(
            element,
            kAXBoundsForRangeParameterizedAttribute as CFString,
            cursorRangeValue,
            &boundsValue
        )

        guard boundsStatus == .success, let boundsRef = boundsValue else {
            helperLog("getStandardCursorPosition: AXBoundsForRange failed with status \(boundsStatus.rawValue)")
            // Even though AXBoundsForRange failed, we have AXSelectedTextRange
            // Try element frame fallback with cursor position estimation
            return getEstimatedCursorPosition(element, cursorLocation: range.location)
        }

        var bounds = CGRect.zero
        guard AXValueGetValue(boundsRef as! AXValue, .cgRect, &bounds) else {
            return nil
        }

        helperLog("getStandardCursorPosition: AXBoundsForRange = x:\(bounds.origin.x), y:\(bounds.origin.y), w:\(bounds.width), h:\(bounds.height)")

        // Check if bounds look valid (standard apps return screen coordinates)
        // If width is 0 but x and y are reasonable, use them
        if bounds.origin.x > 0 && bounds.origin.y > 0 && bounds.origin.y < screenHeight * 2 {
            // Normal case - bounds are in screen coordinates
            // Convert to Cocoa coordinates (flip Y)
            let flippedY = screenHeight - bounds.origin.y
            helperLog("getStandardCursorPosition: SUCCESS via AXBoundsForRange")
            return NSPoint(x: bounds.origin.x, y: flippedY)
        }

        // AXBoundsForRange returned invalid bounds (e.g., Chrome URL bar returns x=0.0, y=screenHeight)
        // Fall back to element frame with cursor position estimation
        helperLog("getStandardCursorPosition: Invalid bounds from AXBoundsForRange, trying element frame fallback")
        return getEstimatedCursorPosition(element, cursorLocation: range.location)
    }

    /// Estimates cursor position using element frame and cursor location
    /// Used when AXBoundsForRange fails but we have AXSelectedTextRange (e.g., Chrome URL bar)
    private func getEstimatedCursorPosition(_ element: AXUIElement, cursorLocation: Int) -> NSPoint? {
        let screenHeight = NSScreen.main?.frame.height ?? 900

        guard let frame = getElementFrame(element) else {
            helperLog("getEstimatedCursorPosition: Could not get element frame")
            return nil
        }

        helperLog("getEstimatedCursorPosition: Element frame = x:\(frame.origin.x), y:\(frame.origin.y), w:\(frame.width), h:\(frame.height)")

        // Get the text content to calculate cursor position
        var textValue: AnyObject?
        let textStatus = AXUIElementCopyAttributeValue(element, kAXValueAttribute as CFString, &textValue)

        var textLength = 0
        if textStatus == .success, let text = textValue as? String {
            textLength = text.count
            helperLog("getEstimatedCursorPosition: Text length = \(textLength), cursor at \(cursorLocation)")
        } else {
            // Try AXNumberOfCharacters
            var numCharsValue: AnyObject?
            let numCharsStatus = AXUIElementCopyAttributeValue(element, "AXNumberOfCharacters" as CFString, &numCharsValue)
            if numCharsStatus == .success, let numChars = numCharsValue as? Int {
                textLength = numChars
                helperLog("getEstimatedCursorPosition: AXNumberOfCharacters = \(textLength)")
            }
        }

        // Estimate horizontal position based on cursor location
        // We'll use a simple linear interpolation across the text field width
        // Account for some padding (typically ~5-10px on each side)
        let padding: CGFloat = 8.0
        let usableWidth = frame.width - (2 * padding)

        var estimatedX: CGFloat
        if textLength > 0 && cursorLocation > 0 {
            // Estimate based on cursor position ratio
            let ratio = CGFloat(cursorLocation) / CGFloat(textLength)
            estimatedX = frame.origin.x + padding + (usableWidth * ratio)
        } else {
            // Cursor at start - use left edge with padding
            estimatedX = frame.origin.x + padding
        }

        // Y position: use element's vertical center
        // frame.origin.y is in screen coordinates (top of element from top of screen)
        let flippedY = screenHeight - frame.origin.y - (frame.height / 2)

        helperLog("getEstimatedCursorPosition: SUCCESS - estimated x=\(estimatedX), y=\(flippedY)")
        return NSPoint(x: estimatedX, y: flippedY)
    }

    /// Log available accessibility attributes for debugging
    private func logAvailableAttributes(_ element: AXUIElement) {
        var attrNames: CFArray?
        let status = AXUIElementCopyAttributeNames(element, &attrNames)
        guard status == .success, let attrs = attrNames as? [String] else {
            helperLog("logAvailableAttributes: Could not get attribute names")
            return
        }

        // Log text-related attributes
        let textAttrs = attrs.filter { $0.contains("Text") || $0.contains("Range") || $0.contains("Marker") || $0.contains("Selection") || $0.contains("Caret") }
        helperLog("logAvailableAttributes: Text-related attrs: \(textAttrs)")

        // Also get parameterized attributes
        var paramAttrNames: CFArray?
        let paramStatus = AXUIElementCopyParameterizedAttributeNames(element, &paramAttrNames)
        if paramStatus == .success, let paramAttrs = paramAttrNames as? [String] {
            let textParamAttrs = paramAttrs.filter { $0.contains("Text") || $0.contains("Range") || $0.contains("Marker") || $0.contains("Bounds") }
            helperLog("logAvailableAttributes: Text-related parameterized attrs: \(textParamAttrs)")
        }
    }

    /// Attempts to get cursor position using AXTextMarker APIs
    /// These APIs are now public as of macOS 12.0 and work in Electron/Chrome
    private func getTextMarkerBasedCursorPosition(_ element: AXUIElement) -> NSPoint? {
        let screenHeight = NSScreen.main?.frame.height ?? 900

        // Try to get AXSelectedTextMarkerRange first
        var selectedMarkerRangeValue: AnyObject?
        let markerRangeStatus = AXUIElementCopyAttributeValue(element, "AXSelectedTextMarkerRange" as CFString, &selectedMarkerRangeValue)

        if markerRangeStatus == .success, let markerRange = selectedMarkerRangeValue {
            helperLog("getTextMarkerBasedCursorPosition: Got AXSelectedTextMarkerRange: \(type(of: markerRange))")

            // Try to get bounds for this marker range using AXBoundsForTextMarkerRange
            var boundsValue: AnyObject?
            let boundsStatus = AXUIElementCopyParameterizedAttributeValue(
                element,
                "AXBoundsForTextMarkerRange" as CFString,
                markerRange,
                &boundsValue
            )

            if boundsStatus == .success, let boundsRef = boundsValue {
                var bounds = CGRect.zero
                if AXValueGetValue(boundsRef as! AXValue, .cgRect, &bounds) {
                    helperLog("getTextMarkerBasedCursorPosition: AXBoundsForTextMarkerRange = x:\(bounds.origin.x), y:\(bounds.origin.y), w:\(bounds.width), h:\(bounds.height)")

                    // Valid bounds - either has width (selection) or has valid x position
                    // Note: height=0 is valid for a caret position (point, not selection)
                    if bounds.origin.x > 0 && bounds.origin.y > 0 {
                        // Convert from screen coordinates (top-left origin) to Cocoa (bottom-left origin)
                        // bounds.origin.y is the TOP of the text in screen coords
                        // We want the TOP of the text line for orb positioning (so it appears next to text, not below)
                        let flippedY = screenHeight - bounds.origin.y
                        return NSPoint(x: bounds.origin.x, y: flippedY)
                    }

                    // Invalid bounds (x=0) - common in Electron search fields with empty caret
                    // Try line-based approach or fall back to element frame positioning
                    if bounds.origin.x == 0 {
                        helperLog("getTextMarkerBasedCursorPosition: Invalid bounds (x=\(bounds.origin.x), h=\(bounds.height)), trying line-based approach")
                        if let linePos = getCaretPositionViaLine(element, markerRange: markerRange) {
                            return linePos
                        }

                        // If line-based approach fails, use the element's frame to get approximate position
                        // This gives us at least the Y position correct for the text field
                        if let frame = getElementFrame(element) {
                            helperLog("getTextMarkerBasedCursorPosition: Using element frame as fallback")
                            let flippedY = screenHeight - frame.origin.y - frame.size.height
                            // Position at left edge of the text field with small offset
                            return NSPoint(x: frame.origin.x + 5, y: flippedY + frame.size.height / 2)
                        }
                    }
                }
            } else {
                helperLog("getTextMarkerBasedCursorPosition: AXBoundsForTextMarkerRange failed with status \(boundsStatus.rawValue)")
            }
        } else {
            helperLog("getTextMarkerBasedCursorPosition: AXSelectedTextMarkerRange not available (status: \(markerRangeStatus.rawValue))")
        }

        // Alternative: Try AXStartTextMarker and navigate to insertion point
        var startMarkerValue: AnyObject?
        let startStatus = AXUIElementCopyAttributeValue(element, "AXStartTextMarker" as CFString, &startMarkerValue)

        if startStatus == .success, let startMarker = startMarkerValue {
            helperLog("getTextMarkerBasedCursorPosition: Got AXStartTextMarker: \(type(of: startMarker))")

            // Try AXInsertionPointLineNumber to find cursor line
            var lineNumValue: AnyObject?
            let lineNumStatus = AXUIElementCopyAttributeValue(element, "AXInsertionPointLineNumber" as CFString, &lineNumValue)
            if lineNumStatus == .success, let lineNum = lineNumValue as? Int {
                helperLog("getTextMarkerBasedCursorPosition: AXInsertionPointLineNumber = \(lineNum)")

                // Try to get bounds for this line using AXTextMarkerRangeForLine
                if let linePos = getPositionForLine(element, lineNumber: lineNum) {
                    return linePos
                }
            }
        }

        return nil
    }

    /// Gets caret position by finding the line marker range and getting its bounds
    private func getCaretPositionViaLine(_ element: AXUIElement, markerRange: AnyObject) -> NSPoint? {
        let screenHeight = NSScreen.main?.frame.height ?? 900

        // Try AXLineTextMarkerRangeForTextMarker - gets the full line containing the marker
        // First, extract the start marker from the range
        // The markerRange should have start/end markers we can use

        // Try getting line number for the current selection
        var lineNumValue: AnyObject?
        let lineNumStatus = AXUIElementCopyAttributeValue(element, "AXInsertionPointLineNumber" as CFString, &lineNumValue)

        if lineNumStatus == .success, let lineNum = lineNumValue as? Int {
            helperLog("getCaretPositionViaLine: Line number = \(lineNum)")

            // Get the text marker range for this line
            var lineRangeValue: AnyObject?
            let lineRangeStatus = AXUIElementCopyParameterizedAttributeValue(
                element,
                "AXTextMarkerRangeForLine" as CFString,
                lineNum as CFTypeRef,
                &lineRangeValue
            )

            if lineRangeStatus == .success, let lineRange = lineRangeValue {
                helperLog("getCaretPositionViaLine: Got line marker range")

                // Get bounds for the line
                var boundsValue: AnyObject?
                let boundsStatus = AXUIElementCopyParameterizedAttributeValue(
                    element,
                    "AXBoundsForTextMarkerRange" as CFString,
                    lineRange,
                    &boundsValue
                )

                if boundsStatus == .success, let boundsRef = boundsValue {
                    var bounds = CGRect.zero
                    if AXValueGetValue(boundsRef as! AXValue, .cgRect, &bounds) {
                        helperLog("getCaretPositionViaLine: Line bounds = x:\(bounds.origin.x), y:\(bounds.origin.y), w:\(bounds.width), h:\(bounds.height)")

                        if bounds.origin.y > 0 && bounds.height > 0 {
                            // Use x from the selection bounds (even if 0) + small offset, and y from line bounds
                            let flippedY = screenHeight - bounds.origin.y - bounds.height
                            // For caret at start, use left edge of the line
                            return NSPoint(x: bounds.origin.x, y: flippedY)
                        }
                    }
                }
            } else {
                helperLog("getCaretPositionViaLine: AXTextMarkerRangeForLine failed with status \(lineRangeStatus.rawValue)")
            }
        }

        return nil
    }

    /// Gets position for a specific line number
    private func getPositionForLine(_ element: AXUIElement, lineNumber: Int) -> NSPoint? {
        let screenHeight = NSScreen.main?.frame.height ?? 900

        // Try AXRangeForLine first (NSRange-based)
        var rangeValue: AnyObject?
        let rangeStatus = AXUIElementCopyParameterizedAttributeValue(
            element,
            "AXRangeForLine" as CFString,
            lineNumber as CFTypeRef,
            &rangeValue
        )

        if rangeStatus == .success, let rangeRef = rangeValue {
            var range = CFRange()
            if AXValueGetValue(rangeRef as! AXValue, .cfRange, &range) {
                helperLog("getPositionForLine: Line \(lineNumber) range = loc:\(range.location), len:\(range.length)")

                // Get bounds for the first character of the line
                var charRange = CFRange(location: range.location, length: 1)
                if let charRangeValue = AXValueCreate(.cfRange, &charRange) {
                    var boundsValue: AnyObject?
                    let boundsStatus = AXUIElementCopyParameterizedAttributeValue(
                        element,
                        kAXBoundsForRangeParameterizedAttribute as CFString,
                        charRangeValue,
                        &boundsValue
                    )

                    if boundsStatus == .success, let boundsRef = boundsValue {
                        var bounds = CGRect.zero
                        if AXValueGetValue(boundsRef as! AXValue, .cgRect, &bounds) {
                            helperLog("getPositionForLine: Line start bounds = x:\(bounds.origin.x), y:\(bounds.origin.y), w:\(bounds.width), h:\(bounds.height)")

                            if bounds.origin.x > 0 && bounds.origin.y > 0 && bounds.height > 0 {
                                let flippedY = screenHeight - bounds.origin.y - bounds.height
                                return NSPoint(x: bounds.origin.x, y: flippedY)
                            }
                        }
                    }
                }
            }
        } else {
            helperLog("getPositionForLine: AXRangeForLine failed with status \(rangeStatus.rawValue)")
        }

        return nil
    }

    private func getElementFrame(_ element: AXUIElement) -> CGRect? {
        var positionValue: AnyObject?
        var sizeValue: AnyObject?

        let posStatus = AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &positionValue)
        let sizeStatus = AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeValue)

        guard posStatus == .success, sizeStatus == .success,
              let posRef = positionValue, let sizeRef = sizeValue else {
            return nil
        }

        var position = CGPoint.zero
        var size = CGSize.zero

        guard AXValueGetValue(posRef as! AXValue, .cgPoint, &position),
              AXValueGetValue(sizeRef as! AXValue, .cgSize, &size) else {
            return nil
        }

        return CGRect(origin: position, size: size)
    }
}
