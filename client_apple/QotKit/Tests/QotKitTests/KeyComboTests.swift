import Foundation
import Testing

@testable import QotKit

/// The Mac's quick-capture shortcut: what it is called, whether it may be a
/// global shortcut, and how it is kept.
struct KeyComboTests {
    @Test func theDefaultIsControlOptionN() {
        #expect(KeyCombo.defaultCapture.display == "⌃⌥N")
        #expect(KeyCombo.defaultCapture.isUsable)
    }

    @Test func modifiersShowInApplesOrder() {
        let combo = KeyCombo(keyCode: 49, modifiers: [.command, .shift, .option, .control], label: "Space")
        #expect(combo.display == "⌃⌥⇧⌘Space")
    }

    @Test func aShortcutNeedsCommandControlOrOption() {
        // A bare key, or one with Shift only, is what typing produces.
        #expect(!KeyCombo(keyCode: 45, modifiers: [], label: "N").isUsable)
        #expect(!KeyCombo(keyCode: 45, modifiers: [.shift], label: "N").isUsable)
        #expect(KeyCombo(keyCode: 45, modifiers: [.option], label: "N").isUsable)
        #expect(KeyCombo(keyCode: 45, modifiers: [.command, .shift], label: "N").isUsable)
    }

    @Test func modifiersTranslateToCarbons() {
        // cmdKey 0x100, shiftKey 0x200, optionKey 0x800, controlKey 0x1000.
        #expect(KeyCombo.Modifiers.command.carbon == 0x100)
        #expect(KeyCombo.Modifiers([.control, .option]).carbon == 0x1800)
        #expect(KeyCombo.Modifiers([.command, .shift, .option, .control]).carbon == 0x1B00)
    }

    @Test func aKeyIsNamedByWhatItTypesUnlessItTypesNothingVisible() {
        #expect(KeyCombo.label(keyCode: 45, characters: "n") == "N")
        #expect(KeyCombo.label(keyCode: 41, characters: ";") == ";")
        #expect(KeyCombo.label(keyCode: 49, characters: " ") == "Space")
        #expect(KeyCombo.label(keyCode: 36, characters: "\r") == "Return")
        #expect(KeyCombo.label(keyCode: 122, characters: "\u{F704}") == "F1")
        #expect(KeyCombo.label(keyCode: 126, characters: "\u{F700}") == "↑")
        // A key this table doesn't know and that types nothing has no name.
        #expect(KeyCombo.label(keyCode: 200, characters: "") == nil)
    }

    @Test func nothingSavedMeansTheDefault() {
        #expect(KeyCombo.stored(nil) == .defaultCapture)
    }

    @Test func aSavedShortcutComesBack() {
        let combo = KeyCombo(keyCode: 49, modifiers: [.option], label: "Space")
        #expect(KeyCombo.stored(KeyCombo.encode(combo)) == combo)
    }

    @Test func turnedOffStaysOff() {
        // Off is a choice, not "nothing saved": it must not become the default again.
        #expect(KeyCombo.stored(KeyCombo.encode(nil)) == nil)
    }

    @Test func unreadableDataMeansTheDefault() {
        #expect(KeyCombo.stored(Data("not json".utf8)) == .defaultCapture)
    }
}
