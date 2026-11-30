import SwiftUI

/// The list's record button: one tap starts a voice memo, the next stops
/// and saves it.
struct RecordButton: View {
    let recorder: MemoRecorder

    var body: some View {
        Button {
            Task { await recorder.toggle() }
        } label: {
            Label(
                recorder.recording ? "Stop Recording" : "Record Voice Memo",
                systemImage: recorder.recording ? "stop.circle.fill" : "mic")
        }
        .tint(recorder.recording ? .red : nil)
        .symbolEffect(.pulse, isActive: recorder.recording)
    }
}
