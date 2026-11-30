import AppKit
import Foundation

private struct ContractFailure: Error, CustomStringConvertible {
    let description: String
}

private func require(_ condition: @autoclosure () -> Bool, _ message: String) throws {
    guard condition() else { throw ContractFailure(description: message) }
}

@main
@MainActor
struct PasteboardTransactionContractTests {
    static func main() throws {
        let pasteboard = NSPasteboard(name: .init("ai.kolam.eva.contract.\(UUID().uuidString)"))
        let customType = NSPasteboard.PasteboardType("ai.kolam.eva.contract-data")

        let textItem = NSPasteboardItem()
        textItem.setString("original text", forType: .string)
        let customItem = NSPasteboardItem()
        customItem.setData(Data([0x45, 0x56, 0x41]), forType: customType)
        pasteboard.clearContents()
        pasteboard.writeObjects([textItem, customItem])

        let original = EvaPasteboardSnapshot.capture(from: pasteboard)
        pasteboard.clearContents()
        pasteboard.setString("eva transcript", forType: .string)
        let evaChangeCount = pasteboard.changeCount

        try require(
            original.restore(to: pasteboard, ifChangeCountIs: evaChangeCount),
            "Eva could not restore the clipboard it still owned"
        )
        try require(
            pasteboard.pasteboardItems?.first?.string(forType: .string) == "original text",
            "The original text representation was not restored"
        )
        try require(
            pasteboard.pasteboardItems?.last?.data(forType: customType) == Data([0x45, 0x56, 0x41]),
            "A non-text pasteboard representation was not restored"
        )

        let collisionSnapshot = EvaPasteboardSnapshot.capture(from: pasteboard)
        pasteboard.clearContents()
        pasteboard.setString("eva transcript", forType: .string)
        let staleEvaChangeCount = pasteboard.changeCount
        pasteboard.clearContents()
        pasteboard.setString("newer user clipboard", forType: .string)

        try require(
            !collisionSnapshot.restore(
                to: pasteboard,
                ifChangeCountIs: staleEvaChangeCount
            ),
            "Eva overwrote a newer clipboard owner"
        )
        try require(
            pasteboard.string(forType: .string) == "newer user clipboard",
            "A newer clipboard value was mutated"
        )

        print("Pasteboard transaction contract tests passed")
    }
}
