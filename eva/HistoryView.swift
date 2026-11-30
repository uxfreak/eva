//
//  HistoryView.swift
//  eva
//
//  PURPOSE: The history window (spec §5.5): transcripts by day, paste or copy again, retry failed ones.
//

import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct HistoryView: View {
    @ObservedObject private var history = HistoryStore.shared
    @EvaState private var query = ""
    @EvaState private var filter: Filter = .all
    @EvaState private var confirmingClear = false
    @EvaState private var copiedID: UUID?

    enum Filter: Hashable { case all, failed }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("history").font(Instrument.sans(26, .semibold)).tracking(-0.5).foregroundStyle(Instrument.ink)
                Spacer()
                EvaReadout(padding: EdgeInsets(top: 7, leading: 10, bottom: 7, trailing: 10)) {
                    TextField("", text: $query, prompt: Text("search").foregroundColor(Instrument.readoutMute))
                        .textFieldStyle(.plain)
                        .font(Instrument.mono(11, .regular))
                        .foregroundStyle(Instrument.readoutText)
                }
                .frame(width: 220)
            }
            .padding(.bottom, 8)
            HStack {
                EvaLegend("kept on this mac \u{00B7} last 30 days \u{00B7} audio kept only for failed ones", color: Instrument.faint)
                Spacer()
                EvaKeyGroup(options: [(Filter.all, "all"), (.failed, "failed")], selection: $filter, keyWidth: 62, height: 32)
            }
            .padding(.bottom, 12)

            if visible.isEmpty {
                VStack(spacing: 8) {
                    Spacer()
                    EvaLegend(history.entries.isEmpty ? "nothing yet" : "no matches", color: Instrument.mute)
                    Text(history.entries.isEmpty ? "Hold fn and say something. It shows up here." : "Try another word.")
                        .font(Instrument.sans(13)).foregroundStyle(Instrument.faint)
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(days, id: \.title) { day in
                            EvaLegend(day.title, color: Instrument.ink).padding(.top, 10).padding(.bottom, 4)
                            ForEach(day.entries) { entry in row(entry) }
                        }
                    }
                }
            }

            HStack(spacing: 6) {
                EvaLegend("\(pasteLastShortcut) pastes the last one anywhere", color: Instrument.faint)
                Spacer()
                if confirmingClear {
                    Text("Delete all history?").font(Instrument.sans(12, .medium)).foregroundStyle(Instrument.ink)
                    EvaKey(label: "cancel", width: 70) { confirmingClear = false }
                    EvaKey(label: "delete", kind: .primary, led: .light, width: 72) {
                        history.clear()
                        confirmingClear = false
                    }
                } else {
                    EvaKey(label: "clear", width: 64) { confirmingClear = true }.disabled(history.entries.isEmpty)
                    EvaKey(label: "export", width: 70) { export() }.disabled(history.entries.isEmpty)
                }
            }
            .padding(.top, 12)
        }
        .padding(.horizontal, 28)
        .padding(.bottom, 22)
    }

    private var pasteLastShortcut: String { shortcutLegend(.pasteLast) ?? "ctrl opt v" }

    private var visible: [HistoryEntry] {
        history.entries.filter { entry in
            (filter == .all || entry.status == .failed)
                && (query.isEmpty || entry.text.localizedCaseInsensitiveContains(query)
                    || (entry.appName ?? "").localizedCaseInsensitiveContains(query))
        }
    }

    private struct Day { let title: String; let entries: [HistoryEntry] }

    private var days: [Day] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: visible) { calendar.startOfDay(for: $0.date) }
        return grouped.keys.sorted(by: >).map { day in
            let title: String
            if calendar.isDateInToday(day) { title = "today" }
            else if calendar.isDateInYesterday(day) { title = "yesterday" }
            else { title = day.formatted(.dateTime.weekday(.wide).day().month(.abbreviated)).lowercased() }
            return Day(title: title, entries: grouped[day] ?? [])
        }
    }

    private func row(_ entry: HistoryEntry) -> some View {
        let failed = entry.status == .failed
        return HStack(spacing: 12) {
            Group {
                if failed { EvaLED(state: .writing) } else { EvaLegend(entry.date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute()), color: Instrument.faint) }
            }
            .frame(width: 48, alignment: .leading)
            VStack(alignment: .leading, spacing: 4) {
                Text(failed ? "Didn\u{2019}t go through: \(entry.failureReason ?? "unknown error"). Audio kept (\(entry.durationMs / 1000) s)." : entry.text)
                    .font(Instrument.sans(13))
                    .foregroundStyle(failed ? Instrument.failedText : Instrument.ink)
                    .lineLimit(2)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                EvaLegend([entry.appName, "\(max(1, entry.durationMs / 1000)) s", entry.mode].compactMap { $0 }.joined(separator: " \u{00B7} "),
                          color: Instrument.faint)
            }
            if failed {
                EvaKey(label: "retry", led: .listening, width: 64, height: 34) { RecordingCoordinator.shared.retry(entry.id) }
            } else {
                EvaKey(label: copiedID == entry.id ? "copied" : "copy", width: 64, height: 34) { copy(entry) }
            }
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 14)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.0001)))
        .contextMenu {
            if !failed { Button("Copy") { copy(entry) } }
            Button("Delete", role: .destructive) { history.remove(entry.id) }
        }
    }

    private func copy(_ entry: HistoryEntry) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(entry.text, forType: .string)
        copiedID = entry.id
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.2))
            if copiedID == entry.id { copiedID = nil }
        }
    }

    private func export() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "eva-history.txt"
        panel.allowedContentTypes = [.plainText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let lines = history.entries.filter { $0.status != .failed }.map {
            "\($0.date.formatted(date: .abbreviated, time: .shortened))\t\($0.appName ?? "")\t\($0.text)"
        }
        try? lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
    }
}
