import Foundation

/// A keyboard shortcut that works from anywhere on the Mac (quick capture).
/// The rules are here, pure, so they are tested without a keyboard; the app
/// registers it with the system and records a new one.
public struct KeyCombo: Codable, Equatable, Sendable {
    public struct Modifiers: OptionSet, Codable, Equatable, Sendable {
        public let rawValue: UInt8
        public init(rawValue: UInt8) { self.rawValue = rawValue }

        public static let control = Modifiers(rawValue: 1 << 0)
        public static let option = Modifiers(rawValue: 1 << 1)
        public static let shift = Modifiers(rawValue: 1 << 2)
        public static let command = Modifiers(rawValue: 1 << 3)

        /// As Carbon's hot keys take them (`controlKey`, `optionKey`,
        /// `shiftKey`, `cmdKey`).
        public var carbon: UInt32 {
            var bits: UInt32 = 0
            if contains(.command) { bits |= 0x100 }
            if contains(.shift) { bits |= 0x200 }
            if contains(.option) { bits |= 0x800 }
            if contains(.control) { bits |= 0x1000 }
            return bits
        }

        /// In the order Apple writes them: ⌃⌥⇧⌘.
        var symbols: String {
            var text = ""
            if contains(.control) { text += "⌃" }
            if contains(.option) { text += "⌥" }
            if contains(.shift) { text += "⇧" }
            if contains(.command) { text += "⌘" }
            return text
        }
    }

    /// The key's virtual key code: where it is on the keyboard.
    public let keyCode: UInt16
    public let modifiers: Modifiers
    /// What the key is called, taken when the shortcut was recorded, since
    /// that depends on the keyboard layout.
    public let label: String

    public init(keyCode: UInt16, modifiers: Modifiers, label: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.label = label
    }

    /// ⌃⌥N, until someone picks their own.
    public static let defaultCapture = KeyCombo(keyCode: 45, modifiers: [.control, .option], label: "N")

    /// e.g. `⌃⌥N`.
    public var display: String { modifiers.symbols + label }

    /// A shortcut that works everywhere must not be something typing
    /// produces: it needs Command, Control or Option.
    public var isUsable: Bool {
        !modifiers.isDisjoint(with: [.command, .control, .option])
    }

    /// A key's name: what it types, in capitals, or the name of a key that
    /// types nothing visible. Nil for a key with neither.
    public static func label(keyCode: UInt16, characters: String) -> String? {
        if let name = named[keyCode] { return name }
        let typed = characters.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = typed.unicodeScalars.first, !(0xF700...0xF8FF).contains(first.value) else {
            return nil
        }
        return typed.uppercased()
    }

    private static let named: [UInt16: String] = [
        36: "Return", 48: "Tab", 49: "Space", 51: "Delete", 53: "Esc", 117: "⌦",
        115: "Home", 119: "End", 116: "Page Up", 121: "Page Down",
        123: "←", 124: "→", 125: "↓", 126: "↑",
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6",
        98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12",
    ]

    // MARK: - Keeping it

    /// The shortcut to use, from what was saved: nothing saved (or something
    /// unreadable) is the default; a saved "off" stays off (nil).
    public static func stored(_ data: Data?) -> KeyCombo? {
        guard let data, let saved = try? JSONDecoder().decode(Saved.self, from: data) else {
            return .defaultCapture
        }
        return saved.combo
    }

    /// What to save for a shortcut, or for turning it off (nil).
    public static func encode(_ combo: KeyCombo?) -> Data {
        (try? JSONEncoder().encode(Saved(combo: combo))) ?? Data()
    }

    private struct Saved: Codable {
        let combo: KeyCombo?
    }
}
