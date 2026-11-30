import QotKit
import SwiftUI

/// One note in the window's right side, saving as you type, with the
/// iPhone editor's rules: a new note (`noteID` nil) is created with its
/// first non-blank text; a note left empty is discarded, unless it has an
/// attachment (a recording), which shows above the text and can be removed
/// with the text kept.
struct MacNoteEditor: View {
    let model: AppModel
    /// Told the id a new note got, so the list can select it.
    let onCreated: (String) -> Void
    @State private var noteID: String?
    @State private var text: String
    /// The text as last saved, to tell typing apart from edits that arrive
    /// by sync while the note is open.
    @State private var saved: String
    @State private var pendingSave: Task<Void, Never>?
    /// The recording "Remove Audio" is asking about.
    @State private var removing: QotKit.Attachment?
    @FocusState private var focused: Bool

    init(model: AppModel, noteID: String?, onCreated: @escaping (String) -> Void) {
        self.model = model
        self.onCreated = onCreated
        let content = noteID.flatMap { model.note(id: $0)?.content } ?? ""
        _noteID = State(initialValue: noteID)
        _text = State(initialValue: content)
        _saved = State(initialValue: content)
    }

    private var note: NoteItem? { noteID.flatMap(model.note(id:)) }

    var body: some View {
        VStack(spacing: 0) {
            if let attachments = note?.attachments, !attachments.isEmpty {
                AttachmentList(attachments: attachments, model: model)
                    .padding(.horizontal, 20)
                    .padding(.top, 12)
            }
            TextEditor(text: $text)
                .font(.system(size: 14))
                .lineSpacing(3)
                .focused($focused)
                .scrollContentBackground(.hidden)
                .padding(.horizontal, 14)
                .padding(.top, 12)
        }
        .background(.background)
        .navigationTitle(note.map { NoteList.title(of: $0) } ?? "New Note")
        .navigationSubtitle(
            note.map { "Edited \($0.updatedAt.formatted(.relative(presentation: .named)))" } ?? "")
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                ForEach(note?.attachments.filter { $0.kind == "audio" } ?? [], id: \.id) { audio in
                    Button("Remove Audio", systemImage: "waveform.slash") { removing = audio }
                        .help("Remove Audio")
                }
                ShareLink(item: text)
                    .disabled(text.isEmpty)
                Button("Delete", systemImage: "trash", action: delete)
                    .help("Delete")
                    .disabled(noteID == nil)
            }
        }
        .confirmationDialog(
            "Remove the audio from this note?", isPresented: removingShown, presenting: removing
        ) { attachment in
            Button("Remove Audio", role: .destructive) {
                if let noteID {
                    model.removeAttachment(noteID: noteID, attachmentID: attachment.id)
                }
            }
        } message: { _ in
            Text("The recording is deleted from all your devices. The note's text stays.")
        }
        .onAppear { if noteID == nil { focused = true } }
        .onChange(of: text) { scheduleSave() }
        .onChange(of: note?.content) { _, synced in
            // An edit from another device or process: take it unless there
            // is typing here that hasn't been saved yet.
            guard let synced, text == saved, synced != saved else { return }
            text = synced
            saved = synced
        }
        .onDisappear(perform: leave)
    }

    private var removingShown: Binding<Bool> {
        Binding(get: { removing != nil }, set: { if !$0 { removing = nil } })
    }

    private func scheduleSave() {
        pendingSave?.cancel()
        pendingSave = Task {
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            save()
        }
    }

    private func save() {
        guard text != saved else { return }
        if let noteID {
            if model.update(id: noteID, content: text) != nil { saved = text }
        } else if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if let created = model.create(text) {
                noteID = created.id
                saved = text
                onCreated(created.id)
            }
        }
    }

    private func leave() {
        pendingSave?.cancel()
        // Deleted while open (from the list, or on another device): there
        // is nothing left to save to.
        if noteID != nil, note == nil { return }
        let blank = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if blank, note?.attachments.isEmpty ?? true {
            if let noteID { model.delete(id: noteID) }
        } else {
            save()
        }
    }

    private func delete() {
        pendingSave?.cancel()
        // The list closes this editor when its note goes.
        if let noteID { model.delete(id: noteID) }
    }
}
