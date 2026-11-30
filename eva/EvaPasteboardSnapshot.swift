//
//  EvaPasteboardSnapshot.swift
//  eva
//
//  PURPOSE: Preserve every readable pasteboard representation while Eva briefly owns Cmd-V delivery.
//  PURE: No. Capture and restore read and mutate one explicitly supplied NSPasteboard.
//  INPUTS: A pasteboard and, for restore, the change count recorded immediately after Eva's write.
//  OUTPUTS: An immutable item snapshot and a Boolean indicating whether conditional restore occurred.
//  INVARIANTS: Restore never overwrites a clipboard another app or the user changed after Eva's write.
//

import AppKit

struct EvaPasteboardSnapshot {
    struct Item {
        let representations: [(type: NSPasteboard.PasteboardType, data: Data)]
    }

    let items: [Item]

    static func capture(from pasteboard: NSPasteboard) -> EvaPasteboardSnapshot {
        let items = (pasteboard.pasteboardItems ?? []).map { item in
            Item(representations: item.types.compactMap { type in
                guard let data = item.data(forType: type) else { return nil }
                return (type: type, data: data)
            })
        }
        return EvaPasteboardSnapshot(items: items)
    }

    @discardableResult
    func restore(
        to pasteboard: NSPasteboard,
        ifChangeCountIs expectedChangeCount: Int
    ) -> Bool {
        guard pasteboard.changeCount == expectedChangeCount else { return false }

        pasteboard.clearContents()
        guard !items.isEmpty else { return true }

        let restoredItems = items.compactMap { snapshot -> NSPasteboardItem? in
            guard !snapshot.representations.isEmpty else { return nil }
            let item = NSPasteboardItem()
            for representation in snapshot.representations {
                item.setData(representation.data, forType: representation.type)
            }
            return item
        }
        if !restoredItems.isEmpty {
            pasteboard.writeObjects(restoredItems)
        }
        return true
    }
}
