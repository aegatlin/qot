import AuthenticationServices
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
                    SignInSettings(model: model)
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

/// Sign in with Apple, or the email device sign-in (email, then the code to
/// type on the emailed page; waits for approval).
private struct SignInSettings: View {
    let model: AppModel
    @State private var email = ""
    @State private var server = ServerChoice.production
    @State private var customServer = "http://localhost:4000"
    @State private var started: DeviceStart?
    @State private var working = false
    @State private var problem: String?
    @State private var waiting: Task<Void, Never>?
    /// The raw nonce of the Apple request in flight; Apple gets its SHA-256.
    @State private var nonce = ""
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Form {
            if let started {
                Section {
                    Text(started.userCode)
                        .font(.system(.largeTitle, design: .monospaced).weight(.semibold))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                    HStack {
                        ProgressView().controlSize(.small)
                        Text("Waiting for you to type the code…").foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Your code")
                } footer: {
                    Text(
                        "We emailed a sign-in link to \(email). Open it and type this code there. The code is never in the email."
                    )
                }
                Section {
                    Button("Start Over", role: .cancel, action: reset)
                }
            } else {
                Section {
                    SignInWithAppleButton(.signIn, onRequest: appleRequest, onCompletion: appleDone)
                        .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
                        .frame(height: 32)
                        .disabled(working)
                } footer: {
                    Text(
                        "To use qot on your other devices, share your email with qot rather than hiding it: every device signs in with that email."
                    )
                }
                Section {
                    TextField("Email", text: $email, prompt: Text(verbatim: "you@example.com"))
                        .textContentType(.emailAddress)
                        .autocorrectionDisabled()
                        .onSubmit(start)
                    Button(working ? "Sending…" : "Email Me a Sign-In Link", action: start)
                        .disabled(working || !email.contains("@"))
                } header: {
                    Text("Or use your email")
                } footer: {
                    Text("We email you a link to approve this Mac.")
                }
                Section {
                    Picker("Server", selection: $server) {
                        ForEach(ServerChoice.allCases) { Text($0.label).tag($0) }
                    }
                    if server == .custom {
                        TextField("URL", text: $customServer, prompt: Text(verbatim: "http://localhost:4000"))
                            .autocorrectionDisabled()
                    }
                }
            }
            if let problem {
                Section { Text(problem).foregroundStyle(.red) }
            }
        }
        .onDisappear { waiting?.cancel() }
    }

    private var serverURL: URL? { server.url(custom: customServer) }

    private func start() {
        guard let url = serverURL, email.contains("@") else { return }
        working = true
        problem = nil
        Task {
            defer { working = false }
            do {
                let start = try await model.startSignIn(email: email, server: url)
                started = start
                waiting = Task {
                    do {
                        try await model.finishSignIn(start, server: url)
                    } catch is CancellationError {
                    } catch {
                        problem = error.localizedDescription
                        started = nil
                    }
                }
            } catch {
                problem = error.localizedDescription
            }
        }
    }

    private func appleRequest(_ request: ASAuthorizationAppleIDRequest) {
        nonce = AppleSignIn.randomNonce()
        request.requestedScopes = [.email]
        request.nonce = AppleSignIn.sha256(nonce)
    }

    private func appleDone(_ result: Result<ASAuthorization, Error>) {
        problem = nil
        switch result {
        case .failure(let error as ASAuthorizationError) where error.code == .canceled:
            return
        case .failure(let error):
            problem = error.localizedDescription
        case .success(let authorization):
            guard let apple = AppleSignIn.token(from: authorization), let url = serverURL else {
                problem = "Apple didn't return a sign-in token. Try again."
                return
            }
            working = true
            Task {
                defer { working = false }
                do {
                    try await model.signInWithApple(
                        identityToken: apple.identityToken, nonce: nonce,
                        authorizationCode: apple.authorizationCode, server: url)
                } catch {
                    problem = error.localizedDescription
                }
            }
        }
    }

    private func reset() {
        waiting?.cancel()
        started = nil
        problem = nil
    }
}
