import AuthenticationServices
import QotKit
import SwiftUI

/// Signing in on the Mac. Nothing asks for it before the app can be used:
/// the empty window offers it (`WelcomeView`), the row under the note list
/// is always there (`AccountRow`), and both lead to the same form, on a
/// sheet (`SignInSheet`) or in Settings.

/// The Sign in with Apple button and what happens after Apple answers.
struct AppleSignInButton: View {
    let model: AppModel
    let server: URL?
    @Binding var problem: String?
    /// The raw nonce of the request in flight; Apple gets its SHA-256.
    @State private var nonce = ""
    @State private var working = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        SignInWithAppleButton(.signIn, onRequest: request, onCompletion: done)
            .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
            .disabled(working)
    }

    private func request(_ request: ASAuthorizationAppleIDRequest) {
        nonce = AppleSignIn.randomNonce()
        request.requestedScopes = [.email]
        request.nonce = AppleSignIn.sha256(nonce)
    }

    private func done(_ result: Result<ASAuthorization, Error>) {
        problem = nil
        switch result {
        case .failure(let error as ASAuthorizationError) where error.code == .canceled:
            return
        case .failure(let error):
            problem = error.localizedDescription
        case .success(let authorization):
            guard let apple = AppleSignIn.token(from: authorization), let server else {
                problem = "Apple didn't return a sign-in token. Try again."
                return
            }
            working = true
            Task {
                defer { working = false }
                do {
                    try await model.signInWithApple(
                        identityToken: apple.identityToken, nonce: nonce,
                        authorizationCode: apple.authorizationCode, server: server)
                } catch {
                    problem = error.localizedDescription
                }
            }
        }
    }
}

/// What the notes window shows signed out with no notes: what signing in
/// is for, and the way to do it, without being in the way of writing.
struct WelcomeView: View {
    let model: AppModel
    let useEmail: () -> Void
    @State private var problem: String?

    var body: some View {
        VStack(spacing: 0) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 88, height: 88)
                .accessibilityHidden(true)
            Text("Welcome to qot")
                .font(.title.weight(.semibold))
                .padding(.top, 12)
            Text("Sign in to have your notes on every device.")
                .font(.title3)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)
            AppleSignInButton(model: model, server: ServerLabel.productionURL, problem: $problem)
                .frame(width: 260, height: 40)
                .padding(.top, 28)
            Button("Use Email Instead…", action: useEmail)
                .buttonStyle(.link)
                .padding(.top, 12)
            if let problem {
                Text(problem)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 12)
            }
            Text("Or press ⌘N and start writing. Notes stay on this Mac until you sign in.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 36)
        }
        .frame(maxWidth: 380)
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The sign-in form on a sheet over the notes window. Closes itself once
/// signed in.
struct SignInSheet: View {
    let model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            Text("Sign In to qot")
                .font(.headline)
                .padding(.top, 20)
            SignInForm(model: model)
                .formStyle(.grouped)
                .scrollDisabled(true)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding([.horizontal, .bottom], 20)
        }
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
        .onChange(of: model.session) {
            if model.session != nil { dismiss() }
        }
    }
}

/// Under the note list, always: who is signed in and whether the notes
/// have reached the server, or the way to sign in.
struct AccountRow: View {
    let model: AppModel
    let signIn: () -> Void
    let openAccount: () -> Void

    var body: some View {
        Button(action: model.session == nil ? signIn : openAccount) {
            HStack(spacing: 10) {
                avatar
                VStack(alignment: .leading, spacing: 1) {
                    Text(model.session?.email ?? "Sign In")
                        .fontWeight(.medium)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text([count, detail].compactMap { $0 }.joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(model.session == nil ? "Sign in to have your notes on every device" : "Account Settings")
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }

    @ViewBuilder private var avatar: some View {
        if let email = model.session?.email {
            Text(email.prefix(1).uppercased())
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(Color.accentColor, in: Circle())
        } else {
            Image(systemName: "person.crop.circle")
                .font(.system(size: 26))
                .foregroundStyle(.secondary)
                .frame(width: 28, height: 28)
        }
    }

    private var count: String {
        model.notes.count == 1 ? "1 Note" : "\(model.notes.count) Notes"
    }

    private var detail: String? {
        if model.session == nil {
            return "On this Mac only"
        } else if model.syncProblem != nil {
            return "Not synced"
        } else if model.syncing {
            return "Syncing…"
        } else if model.unsynced > 0 {
            return "\(model.unsynced) not synced yet"
        }
        return nil
    }
}

/// Sign in with Apple, or the email device sign-in (email, then the code to
/// type on the emailed page; waits for approval).
struct SignInForm: View {
    let model: AppModel
    @State private var email = ""
    @State private var server = ServerChoice.production
    @State private var customServer = "http://localhost:4000"
    @State private var started: DeviceStart?
    @State private var working = false
    @State private var problem: String?
    @State private var waiting: Task<Void, Never>?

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
                    AppleSignInButton(model: model, server: serverURL, problem: $problem)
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

    private func reset() {
        waiting?.cancel()
        started = nil
        problem = nil
    }
}

#Preview("Sheet") {
    SignInSheet(
        model: AppModel(
            store: try? NoteStore(directory: .temporaryDirectory), credentials: MemoryCredentialStore()))
}
