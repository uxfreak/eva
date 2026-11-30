//
//  HistoryStore.swift
//  eva
//
//  PURPOSE: Local transcript history (spec §6.1): recent list, paste last, retry of failed audio.
//  STORAGE: ~/Library/Application Support/eva/History/history.json (+ Audio/<id>.wav for failed only).
//  INVARIANTS: Local only. 30 days or 500 entries, whichever is smaller. Audio exists only for failed
//              entries and is deleted on successful retry, removal, clear or prune. Writes are atomic.
//

import Combine
import Foundation

struct HistoryEntry: Codable, Identifiable, Equatable, Sendable {
    enum Status: String, Codable, Sendable { case pasted, copied, failed }

    let id: UUID
    var date: Date
    var text: String
    var appName: String?
    var durationMs: Int
    var route: String
    var mode: String
    var language: String
    var status: Status
    var audioFile: String?
    var failureReason: String?
}

@MainActor
final class HistoryStore: ObservableObject {
    static let shared = HistoryStore()
    static let keepKey = "keepHistory"
    static let maxEntries = 500
    static let maxAge: TimeInterval = 30 * 24 * 3600

    @Published private(set) var entries: [HistoryEntry] = []

    var isEnabled: Bool {
        get { UserDefaults.standard.object(forKey: Self.keepKey) as? Bool ?? true }
        set {
            UserDefaults.standard.set(newValue, forKey: Self.keepKey)
            objectWillChange.send()
        }
    }

    nonisolated static var directory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("eva/History", isDirectory: true)
    }
    nonisolated static var audioDirectory: URL { directory.appendingPathComponent("Audio", isDirectory: true) }
    nonisolated static var fileURL: URL { directory.appendingPathComponent("history.json") }

    var lastSuccessful: HistoryEntry? { entries.first { $0.status != .failed && !$0.text.isEmpty } }
    var newestFailed: HistoryEntry? { entries.first { $0.status == .failed && $0.audioFile != nil } }

    private init() {
        load()
    }

    /// For `--render-ui --demo`: sample entries shown in renders; nothing is written to disk.
    func showDemoEntries() {
        let now = Date()
        func entry(_ minutes: Double, _ text: String, _ app: String, _ seconds: Int, status: HistoryEntry.Status = .pasted) -> HistoryEntry {
            HistoryEntry(id: UUID(), date: now.addingTimeInterval(-minutes * 60), text: text, appName: app, durationMs: seconds * 1000,
                         route: "codex", mode: "regular", language: "auto", status: status,
                         audioFile: status == .failed ? "demo.wav" : nil, failureReason: status == .failed ? "network dropped" : nil)
        }
        demo = true
        entries = [
            entry(2, "Ship the new icon on Friday, and send the deck to the team before lunch.", "Notes", 6),
            entry(9, "", "Mail", 14, status: .failed),
            entry(48, "Can we move the review to Thursday afternoon? The morning is packed.", "Slack", 5),
            entry(75, "git commit with message: prefetch live tokens and keep a standby session", "Terminal", 7),
            entry(60 * 20, "Make the LED amber while the text is still arriving.", "Figma", 4),
            entry(60 * 22, "Groceries: oat milk, coffee beans, lemons and the good bread.", "Notes", 6),
        ]
    }

    private var demo = false

    func audioURL(for entry: HistoryEntry) -> URL? {
        entry.audioFile.map { Self.audioDirectory.appendingPathComponent($0) }
    }

    // MARK: - Writes

    func addDelivered(text: String, appName: String?, durationMs: Int, route: String, mode: String,
                      language: String, copiedOnly: Bool) {
        guard isEnabled else { return }
        insert(HistoryEntry(id: UUID(), date: Date(), text: text, appName: appName, durationMs: durationMs,
                            route: route, mode: mode, language: language,
                            status: copiedOnly ? .copied : .pasted, audioFile: nil, failureReason: nil))
    }

    /// Moves the session recording into history so it can be retried. Returns false if it could not.
    @discardableResult
    func addFailed(audioAt source: URL, appName: String?, durationMs: Int, route: String, mode: String,
                   language: String, reason: String) -> Bool {
        let id = UUID()
        let name = "\(id.uuidString).wav"
        do {
            try FileManager.default.createDirectory(at: Self.audioDirectory, withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: source, to: Self.audioDirectory.appendingPathComponent(name))
        } catch {
            logWarning("History: could not keep failed audio: \(error.localizedDescription)")
            return false
        }
        insert(HistoryEntry(id: id, date: Date(), text: "", appName: appName, durationMs: durationMs, route: route,
                            mode: mode, language: language, status: .failed, audioFile: name, failureReason: reason))
        return true
    }

    func markRetried(_ id: UUID, text: String, copiedOnly: Bool) {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        deleteAudio(of: entries[index])
        entries[index].text = text
        entries[index].status = copiedOnly ? .copied : .pasted
        entries[index].audioFile = nil
        entries[index].failureReason = nil
        persist()
    }

    func remove(_ id: UUID) {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        deleteAudio(of: entries[index])
        entries.remove(at: index)
        persist()
    }

    func clear() {
        entries.forEach(deleteAudio)
        entries = []
        persist()
    }

    private func insert(_ entry: HistoryEntry) {
        entries.insert(entry, at: 0)
        prune()
        persist()
    }

    private func prune() {
        let cutoff = Date().addingTimeInterval(-Self.maxAge)
        let keep = entries.enumerated().filter { $0.offset < Self.maxEntries && $0.element.date >= cutoff }.map(\.element)
        let dropped = entries.filter { entry in !keep.contains { $0.id == entry.id } }
        dropped.forEach(deleteAudio)
        entries = keep
    }

    private func deleteAudio(of entry: HistoryEntry) {
        guard let url = audioURL(for: entry) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    // MARK: - Disk

    private func load() {
        guard let data = try? Data(contentsOf: Self.fileURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        entries = (try? decoder.decode([HistoryEntry].self, from: data)) ?? []
        let before = entries.count
        prune()
        if entries.count != before { persist() }
    }

    private var generation = 0
    private let writer = HistoryWriter()

    private func persist() {
        guard !demo else { return }
        generation += 1
        let snapshot = entries
        let generation = generation
        Task { await writer.write(snapshot, generation: generation) }
    }
}

/// Serialises history writes; a write older than the last one written is skipped.
private actor HistoryWriter {
    private var written = 0

    func write(_ snapshot: [HistoryEntry], generation: Int) {
        guard generation > written else { return }
        written = generation
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(snapshot) else { return }
        try? FileManager.default.createDirectory(at: HistoryStore.directory, withIntermediateDirectories: true)
        try? data.write(to: HistoryStore.fileURL, options: .atomic)
    }
}
