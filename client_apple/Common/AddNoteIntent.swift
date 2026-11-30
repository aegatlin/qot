import AppIntents
import QotKit
import WidgetKit

/// Saves a note without opening the app: Siri ("Capture a thought in qot"),
/// Shortcuts, the Action button (via a shortcut) and Spotlight, on the
/// iPhone and the Mac. Saves first, then syncs for at most 3 seconds, like
/// `qot get …`.
struct AddNoteIntent: AppIntent {
    static let title: LocalizedStringResource = "Add Note"
    static let description = IntentDescription("Saves a note in qot without opening it.")

    @Parameter(
        title: "Note", inputOptions: String.IntentInputOptions(multiline: true),
        requestValueDialog: "What's the note?")
    var text: String

    static var parameterSummary: some ParameterSummary {
        Summary("Add \(\.$text) to qot")
    }

    init() {}

    init(text: String) {
        self.text = text
    }

    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let result = try await Capture.onDevice(userAgent: UserAgent.value).add(text)
        WidgetCenter.shared.reloadAllTimelines()
        let dialog: IntentDialog =
            switch result.synced {
            case .synced, .signedOut: "Saved."
            case .later: "Saved. It will sync when qot can reach the server."
            }
        return .result(value: result.note.content, dialog: dialog)
    }
}
