import QotKit
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

/// Settings (⌘,): the quick-capture shortcut and opening at login; the
/// account (sign in, or sync, export, sign out and delete the account).
struct SettingsView: View {
    let model: AppModel
    let shortcut: ShortcutModel
    @Bindable var navigation: MacNavigation

    var body: some View {
        TabView(selection: $navigation.settingsTab) {
            Tab("General", systemImage: "gearshape", value: MacNavigation.SettingsTab.general) {
                GeneralSettings(shortcut: shortcut)
            }
            Tab("Account", systemImage: "person.crop.circle", value: MacNavigation.SettingsTab.account) {
                if let session = model.session {
                    SignedInSettings(model: model, session: session)
                } else {
                    SignInForm(model: model)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct GeneralSettings: View {
    let shortcut: ShortcutModel
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginProblem: String?

    var body: some View {
        Form {
            Section {
                LabeledContent("Quick capture") {
                    ShortcutRecorder(shortcut: shortcut)
                }
            } footer: {
                Text("Opens a field to type a note from any app. Return saves it.")
            }
            Section {
                // A closure, not the method itself: Xcode 26.6's compiler
                // crashes on the method reference here.
                Toggle(
                    "Open qot at login",
                    isOn: Binding(get: { opensAtLogin }, set: { on in setOpensAtLogin(on) }))
                if let loginProblem {
                    Text(loginProblem).foregroundStyle(.secondary)
                }
            } footer: {
                Text("qot stays in the menu bar, so the shortcut works and notes sync while it runs.")
            }
        }
    }

    private func setOpensAtLogin(_ on: Bool) {
        do {
            if on {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            loginProblem = nil
        } catch {
            loginProblem = error.localizedDescription
        }
        opensAtLogin = SMAppService.mainApp.status == .enabled
    }
}

private struct SignedInSettings: View {
    let model: AppModel
    let session: Credentials
    @State private var exporting: NotesFile?
    @State private var confirmingDelete = false
    @State private var confirmation = ""
    @State private var problem: String?

    var body: some View {
        Form {
            Section {
                LabeledContent("Email", value: session.email)
                LabeledContent("Server", value: serverText)
                LabeledContent("Notes not synced", value: "\(model.unsynced)")
                if let problem = model.syncProblem {
                    Text(problem).foregroundStyle(.secondary)
                }
                Button(model.syncing ? "Syncing…" : "Sync Now") {
                    Task { await model.sync() }
                }
                .disabled(model.syncing)
            }
            Section {
                Button("Export Notes…") {
                    if let data = model.export() { exporting = NotesFile(data: data) }
                }
            } footer: {
                Text("Your notes as JSON, the same as `qot export`.")
            }
            Section {
                Button("Sign Out") { Task { await model.signOut() } }
            } footer: {
                Text("Your notes stay on this Mac.")
            }
            Section {
                Button("Delete Account…", role: .destructive) {
                    confirmation = ""
                    confirmingDelete = true
                }
            } footer: {
                Text("Deletes your account and its notes on the server. Notes on this Mac stay.")
            }
            if let problem {
                Section { Text(problem).foregroundStyle(.red) }
            }
        }
        .fileExporter(
            isPresented: Binding(get: { exporting != nil }, set: { if !$0 { exporting = nil } }),
            document: exporting, contentType: .json, defaultFilename: "qot notes"
        ) { result in
            if case .failure(let error) = result { problem = error.localizedDescription }
        }
        .alert("Delete your account?", isPresented: $confirmingDelete) {
            TextField(session.email, text: $confirmation)
                .autocorrectionDisabled()
            Button("Delete", role: .destructive) {
                Task {
                    do {
                        try await model.deleteAccount(confirm: confirmation)
                    } catch {
                        problem = error.localizedDescription
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Type \(session.email) to confirm.")
        }
    }

    private var serverText: String {
        switch ServerLabel.of(session.server) {
        case .production: "production"
        case let label: "\(label.rawValue) (\(session.server.absoluteString))"
        }
    }
}

/// The export as a `.json` file to save.
private struct NotesFile: FileDocument {
    static let readableContentTypes: [UTType] = [.json]
    let data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
