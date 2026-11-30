import QotKit
import SwiftUI

/// A note in the list: its title, then when it was edited and a preview.
struct NoteRow: View {
    let note: NoteItem

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(NoteList.title(of: note))
                .font(.headline)
                .lineLimit(1)
            HStack(spacing: 6) {
                Text(Self.edited(note.updatedAt))
                if note.attachments.contains(where: { $0.kind == "audio" }) {
                    Image(systemName: "waveform").accessibilityLabel("Has a recording")
                }
                let preview = NoteList.preview(of: note.content)
                Text(preview.isEmpty ? "No additional text" : preview)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .font(.subheadline)
        }
        .padding(.vertical, 2)
    }

    /// As Notes shows it: the time today, the weekday this week, else the date.
    static func edited(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) {
            return date.formatted(date: .omitted, time: .shortened)
        }
        if let days = calendar.dateComponents([.day], from: date, to: .now).day, days < 7 {
            return date.formatted(.dateTime.weekday(.wide))
        }
        return date.formatted(date: .numeric, time: .omitted)
    }
}
