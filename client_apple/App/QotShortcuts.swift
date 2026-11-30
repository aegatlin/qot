import AppIntents

/// Siri phrases that work with no setup, and the shortcuts Spotlight and
/// the Action button offer. No phrase says "note": Siri hands "add a note
/// in qot" to Apple Notes, whose Siri extension then crashed ("something
/// went wrong", 2026-11-09). "Quantum of Thought" also works as the app's
/// name (`INAlternativeAppNames` in Info.plist).
struct QotShortcuts: AppShortcutsProvider {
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
            intent: StartMemoIntent(),
            phrases: [
                "Record a memo in \(.applicationName)",
                "Record in \(.applicationName)",
                "Start a voice memo in \(.applicationName)",
            ],
            shortTitle: "Record Voice Memo",
            systemImageName: "mic")
        AppShortcut(
            intent: StopMemoIntent(),
            phrases: [
                "Stop recording in \(.applicationName)",
                "Stop the memo in \(.applicationName)",
            ],
            shortTitle: "Stop Voice Memo",
            systemImageName: "stop.circle")
        AppShortcut(
            intent: OpenCaptureIntent(),
            phrases: ["Open \(.applicationName) to write"],
            shortTitle: "New Note",
            systemImageName: "square.and.pencil.circle")
    }
}
