import AppKit
import QotKit
import SwiftUI

/// qot on the Mac: a notes window, and a menu bar item that stays when the
/// window is closed, so quick capture (a shortcut that works from any app)
/// and live sync are there for as long as the app runs.
@main
struct QotMacApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var app

    var body: some Scene {
        Window("qot", id: MainView.windowID) {
            MainView(model: app.model, navigation: app.navigation)
                .frame(minWidth: 620, minHeight: 360)
        }
        .defaultSize(width: 900, height: 600)
        .commands { QotCommands(app: app) }

        MenuBarExtra("qot", systemImage: "smallcircle.filled.circle") {
            MenuBarMenu(app: app)
        }

        Settings {
            SettingsView(model: app.model, shortcut: app.shortcut, navigation: app.navigation)
        }
    }
}

/// What outlives any window: the model, the capture panel and the shortcut.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel.onDevice()
    let navigation = MacNavigation()
    let shortcut = ShortcutModel()
    private(set) lazy var capture = CapturePanel(model: model)

    func applicationDidFinishLaunching(_ notification: Notification) {
        HotKey.shared.onPress = { [weak self] in self?.capture.toggle() }
        shortcut.register()
        model.becameActive()

        let center = NotificationCenter.default
        center.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.model.becameActive() }
        }
        // The "New Note" shortcut (Shortcuts, Spotlight, Siri) opens the app
        // ready to type: here that is the capture panel.
        center.addObserver(forName: OpenCaptureIntent.focusCapture, object: nil, queue: .main) {
            [weak self] _ in
            MainActor.assumeIsolated { self?.capture.show() }
        }
        // Notes taken elsewhere while the Mac slept should be here when it
        // wakes; the socket has dropped by then, so ask now.
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.model.syncInBackground() }
        }
    }

    /// Closing the window leaves the menu bar item, the shortcut and sync.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}

/// Where the notes window should go next, asked from outside it (the menu
/// bar, the menus). The window takes the request when it is there to.
@MainActor @Observable
final class MacNavigation {
    enum Route: Equatable {
        case compose
        case note(String)
    }

    enum SettingsTab: Hashable {
        case general
        case account
    }

    var pending: Route?
    /// The Settings tab showing; "Sign In…" under the list sets it.
    var settingsTab = SettingsTab.general
}

/// File > New Note and Quick Capture, and Sync Now.
struct QotCommands: Commands {
    let app: AppDelegate
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Note") {
                app.navigation.pending = .compose
                openWindow(id: MainView.windowID)
            }
            .keyboardShortcut("n")
            Button("Quick Capture") { app.capture.show() }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            Divider()
            Button("Sync Now") { app.model.syncInBackground() }
                .keyboardShortcut("r")
                .disabled(app.model.session == nil)
        }
    }
}

/// The menu bar item's menu.
struct MenuBarMenu: View {
    let app: AppDelegate
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Button(captureTitle) { app.capture.show() }
        Button("New Note") { show(.compose) }
        Divider()
        let recent = NoteList.byLastEdit(app.model.notes).prefix(5)
        if !recent.isEmpty {
            Section("Recent") {
                ForEach(recent) { note in
                    Button(Self.short(NoteList.title(of: note))) { show(.note(note.id)) }
                }
            }
            Divider()
        }
        Button("Open qot") { show(nil) }
        Button("Settings…") {
            openSettings()
            NSApp.activate()
        }
        Divider()
        Button("Quit qot") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }

    private var captureTitle: String {
        if let combo = app.shortcut.combo, app.shortcut.problem == nil {
            "Quick Capture  \(combo.display)"
        } else {
            "Quick Capture"
        }
    }

    private func show(_ route: MacNavigation.Route?) {
        if let route { app.navigation.pending = route }
        openWindow(id: MainView.windowID)
        NSApp.activate()
    }

    private static func short(_ title: String) -> String {
        title.count > 44 ? title.prefix(43) + "…" : title
    }
}
