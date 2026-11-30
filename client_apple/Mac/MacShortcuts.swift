import AppIntents

/// What Shortcuts, Spotlight and Siri offer on the Mac with no setup: save
/// a note without opening qot, or open it ready to type. No phrase says
/// "note" (see the iPhone's `QotShortcuts` for why).
struct MacShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: AddNoteIntent(),
            phrases: [
                "Capture a thought in \(.applicationName)",
                "Capture in \(.applicationName)",
                "Save a thought in \(.applicationName)",
                "Tell \(.applicationName) something",
            ],
            shortTitle: "Add Note",
            systemImageName: "square.and.pencil")
        AppShortcut(
            intent: OpenCaptureIntent(),
            phrases: ["Open \(.applicationName) to write"],
            shortTitle: "New Note",
            systemImageName: "square.and.pencil.circle")
    }
}
