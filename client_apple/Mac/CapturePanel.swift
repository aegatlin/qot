import AppKit
import Observation
import SwiftUI

/// Quick capture: a small field that floats over whatever app is in front.
/// Type, Return saves the note and syncs, Esc (or clicking away) closes it
/// with what was typed kept for next time. It takes the keyboard without
/// bringing qot's windows forward.
@MainActor
final class CapturePanel: NSObject, NSWindowDelegate {
    private let model: AppModel
    private let draft = CaptureDraft()
    private var panel: Panel?
    /// The panel's top edge: it grows downward as lines are added.
    private var top: CGFloat = 0

    init(model: AppModel) {
        self.model = model
    }

    func toggle() {
        if panel?.isVisible == true { hide() } else { show() }
    }

    func show() {
        let panel = panel ?? make()
        self.panel = panel
        draft.problem = nil
        draft.shown += 1
        place(panel)
        panel.makeKeyAndOrderFront(nil)
    }

    func hide() {
        panel?.orderOut(nil)
    }

    /// Saves first; the sync runs behind, like every capture.
    private func submit() {
        let text = draft.text
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            hide()
            return
        }
        guard model.create(text) != nil else {
            // Keep what was typed and say why it wasn't saved.
            draft.problem = model.error ?? "The note couldn't be saved."
            model.error = nil
            return
        }
        model.syncInBackground()
        draft.text = ""
        hide()
    }

    private func make() -> Panel {
        let panel = Panel(
            contentRect: .zero, styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel],
            backing: .buffered, defer: true)
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            panel.standardWindowButton(button)?.isHidden = true
        }
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .utilityWindow
        panel.delegate = self
        panel.onCancel = { [weak self] in self?.hide() }
        let host = NSHostingController(
            rootView: CaptureView(draft: draft) { [weak self] in self?.submit() })
        host.sizingOptions = [.preferredContentSize]
        // The panel has no title bar to leave room for.
        host.safeAreaRegions = []
        panel.contentViewController = host
        return panel
    }

    /// On the screen the pointer is on, centred, a little above the middle.
    private func place(_ panel: Panel) {
        let pointer = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(pointer, $0.frame, false) } ?? NSScreen.main
        guard let area = screen?.visibleFrame else { return }
        panel.layoutIfNeeded()
        top = area.maxY - area.height * 0.22
        panel.setFrameTopLeftPoint(NSPoint(x: area.midX - panel.frame.width / 2, y: top))
    }

    // MARK: - NSWindowDelegate

    func windowDidResignKey(_ notification: Notification) {
        hide()
    }

    func windowDidResize(_ notification: Notification) {
        guard let panel else { return }
        panel.setFrameTopLeftPoint(NSPoint(x: panel.frame.minX, y: top))
    }

    func windowDidMove(_ notification: Notification) {
        if let panel { top = panel.frame.maxY }
    }
}

/// A panel that takes typing although it has no title bar to click, and
/// closes on Esc.
final class Panel: NSPanel {
    var onCancel: (() -> Void)?

    override var canBecomeKey: Bool { true }

    override func cancelOperation(_ sender: Any?) {
        onCancel?()
    }
}

/// What is being typed in the capture panel; kept while the panel is hidden.
@MainActor @Observable
final class CaptureDraft {
    var text = ""
    var problem: String?
    /// Counts each showing, so the field takes the keyboard again.
    var shown = 0
}

struct CaptureView: View {
    @Bindable var draft: CaptureDraft
    let onSubmit: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: "square.and.pencil")
                    .foregroundStyle(.secondary)
                TextField("New note", text: $draft.text, axis: .vertical)
                    .textFieldStyle(.plain)
                    .lineLimit(1...10)
                    .focused($focused)
                    .onSubmit(onSubmit)
            }
            .font(.title2)
            Text(draft.problem ?? "Return to save · ⌥Return for a new line · Esc to close")
                .font(.caption)
                .foregroundStyle(draft.problem == nil ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.red))
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .frame(width: 560)
        .onChange(of: draft.shown, initial: true) { focused = true }
    }
}
