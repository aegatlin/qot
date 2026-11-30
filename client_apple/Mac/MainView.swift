import QotKit
import SwiftUI

/// The notes window: the list on the left (grouped by last edit, as on the
/// iPhone; the rules are `NoteList`), the selected note on the right.
struct MainView: View {
    static let windowID = "main"

    @Bindable var model: AppModel
    let navigation: MacNavigation
    @State private var selection: String?
    /// The editor that is open. Its key changes only when another note is
    /// opened, not when a new note gets its id, so typing isn't interrupted.
    @State private var editing: Editing?
    @State private var query = ""

    private struct Editing: Equatable {
        let key = UUID()
        let noteID: String?
    }

    var body: some View {
        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(min: 220, ideal: 280, max: 420)
        } detail: {
            if let editing {
                MacNoteEditor(model: model, noteID: editing.noteID) { created in
                    selection = created
                }
                .id(editing.key)
            } else {
                ContentUnavailableView {
                    Label(model.notes.isEmpty ? "No Notes" : "No Note Selected", systemImage: "note.text")
                } description: {
                    Text("Press ⌘N to write one.")
                }
            }
        }
        .searchable(text: $query, placement: .sidebar)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("New Note", systemImage: "square.and.pencil", action: compose)
                    .help("New Note (⌘N)")
            }
        }
        .onAppear(perform: follow)
        .onChange(of: navigation.pending) { follow() }
        .onChange(of: model.notes) {
            // The open note was deleted, here or on another device.
            if let selection, model.note(id: selection) == nil {
                self.selection = nil
                editing = nil
            }
        }
        .alert(
            "Something went wrong",
            isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })
        ) {
            Button("OK") { model.error = nil }
        } message: {
            Text(model.error ?? "")
        }
    }

    @ViewBuilder private var sidebar: some View {
        let matching = NoteList.search(model.notes, for: query)
        let sections = NoteList.sections(matching, now: .now, calendar: .current)
        List(selection: Binding(get: { selection }, set: { open($0) })) {
            ForEach(sections, id: \.title) { section in
                Section(section.title) {
                    ForEach(section.notes) { note in
                        NoteRow(note: note)
                            .tag(note.id)
                            .contextMenu {
                                Button("Delete", systemImage: "trash", role: .destructive) {
                                    delete(note.id)
                                }
                            }
                    }
                }
            }
        }
        .onDeleteCommand { if let selection { delete(selection) } }
        .overlay {
            if !model.notes.isEmpty, matching.isEmpty {
                ContentUnavailableView.search(text: query)
            }
        }
        .safeAreaInset(edge: .bottom) {
            SidebarStatus(model: model, navigation: navigation)
        }
    }

    private func open(_ id: String?) {
        guard id != selection else { return }
        selection = id
        editing = id.map { Editing(noteID: $0) }
    }

    private func compose() {
        selection = nil
        editing = Editing(noteID: nil)
    }

    private func delete(_ id: String) {
        if selection == id {
            selection = nil
            editing = nil
        }
        model.delete(id: id)
    }

    /// Takes a request made outside the window (the menu bar, the menus).
    private func follow() {
        guard let route = navigation.pending else { return }
        navigation.pending = nil
        switch route {
        case .compose: compose()
        case .note(let id): open(id)
        }
    }
}

/// Under the list: how many notes, and whether they've reached the server.
struct SidebarStatus: View {
    let model: AppModel
    let navigation: MacNavigation
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        VStack(spacing: 4) {
            Text([count, detail].compactMap { $0 }.joined(separator: " · "))
                .font(.caption)
                .foregroundStyle(.secondary)
            // Signed out, the way in is here and not only in Settings.
            if model.session == nil {
                Button("Sign In…") {
                    navigation.settingsTab = .account
                    openSettings()
                }
                .buttonStyle(.link)
                .font(.caption)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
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

#Preview {
    MainView(
        model: AppModel(
            store: try? NoteStore(directory: .temporaryDirectory), credentials: MemoryCredentialStore()),
        navigation: MacNavigation())
}
