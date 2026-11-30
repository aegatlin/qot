import AppKit
import Carbon.HIToolbox
import Observation
import QotKit
import SwiftUI

/// The one shortcut that works from any app. Carbon's hot keys are the
/// system's way to have one: they work in the sandbox and need no
/// Accessibility permission (an event tap would).
@MainActor
final class HotKey {
    static let shared = HotKey()

    var onPress: () -> Void = {}
    private var registered: EventHotKeyRef?
    private var listening = false

    /// Registers `combo` in place of the one before; nil only unregisters.
    /// False when the system refuses it (another app has it).
    @discardableResult
    func set(_ combo: KeyCombo?) -> Bool {
        if let registered {
            UnregisterEventHotKey(registered)
            self.registered = nil
        }
        guard let combo else { return true }
        listen()
        let id = EventHotKeyID(signature: 0x716F_7421, id: 1)  // "qot!"
        let status = RegisterEventHotKey(
            UInt32(combo.keyCode), combo.modifiers.carbon, id, GetEventDispatcherTarget(), 0, &registered)
        return status == noErr
    }

    private func listen() {
        guard !listening else { return }
        listening = true
        var pressed = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetEventDispatcherTarget(), hotKeyPressed, 1, &pressed, nil, nil)
    }
}

/// Carbon calls a plain C function; it hands over to the main actor.
private func hotKeyPressed(
    _ call: EventHandlerCallRef?, _ event: EventRef?, _ context: UnsafeMutableRawPointer?
) -> OSStatus {
    Task { @MainActor in HotKey.shared.onPress() }
    return noErr
}

/// The quick-capture shortcut as Settings shows and changes it: the rules
/// are `KeyCombo` (QotKit); this keeps it in the app's defaults and
/// registers it.
@MainActor @Observable
final class ShortcutModel {
    private static let key = "captureShortcut"

    private(set) var combo: KeyCombo?
    /// Why the shortcut isn't working, if the system refused it.
    private(set) var problem: String?

    init() {
        combo = KeyCombo.stored(UserDefaults.standard.data(forKey: Self.key))
    }

    func register() {
        if HotKey.shared.set(combo) {
            problem = nil
        } else {
            problem = "\(combo?.display ?? "That shortcut") is used by another app. Pick another."
        }
    }

    /// A new shortcut, or nil for none.
    func set(_ new: KeyCombo?) {
        combo = new
        UserDefaults.standard.set(KeyCombo.encode(new), forKey: Self.key)
        register()
    }

    /// While a new shortcut is being typed, the old one mustn't fire.
    func suspend() {
        HotKey.shared.set(nil)
    }
}

/// Shows the shortcut; click it and type a new one. Esc keeps the old one.
struct ShortcutRecorder: View {
    let shortcut: ShortcutModel
    @State private var recording = false
    @State private var monitor: Any?
    @State private var hint: String?

    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            HStack(spacing: 6) {
                Button(recording ? "Type a shortcut…" : shortcut.combo?.display ?? "None") {
                    if recording { stop() } else { start() }
                }
                .monospacedDigit()
                if shortcut.combo != nil, !recording {
                    Button("Turn Off", systemImage: "xmark.circle.fill") { shortcut.set(nil) }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .help("Turn the shortcut off")
                }
            }
            if let note = hint ?? shortcut.problem {
                Text(note).font(.caption).foregroundStyle(.secondary)
            }
        }
        .onDisappear(perform: stop)
    }

    private func start() {
        recording = true
        hint = nil
        shortcut.suspend()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            take(event)
            return nil
        }
    }

    private func stop() {
        guard recording else { return }
        recording = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        shortcut.register()
    }

    private func take(_ event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        var modifiers: KeyCombo.Modifiers = []
        if flags.contains(.control) { modifiers.insert(.control) }
        if flags.contains(.option) { modifiers.insert(.option) }
        if flags.contains(.shift) { modifiers.insert(.shift) }
        if flags.contains(.command) { modifiers.insert(.command) }
        if event.keyCode == UInt16(kVK_Escape), modifiers.isEmpty {
            stop()
            return
        }
        guard
            let label = KeyCombo.label(
                keyCode: event.keyCode, characters: event.charactersIgnoringModifiers ?? "")
        else { return }
        let combo = KeyCombo(keyCode: event.keyCode, modifiers: modifiers, label: label)
        guard combo.isUsable else {
            hint = "Hold ⌘, ⌃ or ⌥ with the key."
            return
        }
        hint = nil
        recording = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        shortcut.set(combo)
    }
}
