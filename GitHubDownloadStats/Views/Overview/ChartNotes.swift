import Charts
import SwiftData
import SwiftUI

/// The user's notes drawn on time-based charts: a solid line with a note glyph, unlike releases' dashed amber lines.
struct NoteMarkerContent: ChartContent {
    let notes: [ChartNote]
    var unit: Calendar.Component? = nil

    var body: some ChartContent {
        ForEach(notes, id: \.persistentModelID) { note in
            rule(note)
                .foregroundStyle(BrandPalette.series[1].opacity(0.55))
                .lineStyle(StrokeStyle(lineWidth: 1))
                .annotation(position: .top, alignment: .trailing, spacing: 2,
                            overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                    HStack(spacing: 2) {
                        Image(systemName: "note.text")
                        if notes.count <= 4 { Text(note.text).lineLimit(1) }
                    }
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: 140, alignment: .trailing)
                    .help(note.text)
                }
        }
    }

    private func rule(_ note: ChartNote) -> RuleMark {
        if let unit { RuleMark(x: .value("Note", note.date, unit: unit)) } else { RuleMark(x: .value("Note", note.date)) }
    }

    /// The repository's notes within `range`, oldest first.
    static func notes(for repository: TrackedRepository, in range: ClosedRange<Date>?) -> [ChartNote] {
        guard let range else { return [] }
        return repository.notes.filter { range.contains($0.date) }.sorted { $0.date < $1.date }
    }
}

/// Add Note button with its popover, for a chart card's header row.
struct AddNoteButton: View {
    let repository: TrackedRepository
    @Environment(\.modelContext) private var context
    @State private var isPresented = false
    @State private var date = Date.now
    @State private var text = ""

    var body: some View {
        Button { date = .now; text = ""; isPresented = true } label: { Label("Add Note…", systemImage: "note.text.badge.plus") }
            .help("Note something that happened on a date, such as a post or an announcement. It’s shown on the history and trend charts.")
            .popover(isPresented: $isPresented, arrowEdge: .bottom) {
                Form {
                    TextField("Note", text: $text, prompt: Text("Posted on Reddit"))
                    DatePicker("Date", selection: $date, in: ...Date.now)
                    HStack {
                        Spacer()
                        Button("Cancel", role: .cancel) { isPresented = false }.keyboardShortcut(.cancelAction)
                        Button("Add", action: add)
                            .buttonStyle(.accentProminent)
                            .keyboardShortcut(.defaultAction)
                            .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                .padding(16)
                .frame(width: 320)
            }
    }

    private func add() {
        let note = ChartNote(date: date, text: text.trimmingCharacters(in: .whitespacesAndNewlines))
        context.insert(note)
        note.repository = repository
        try? context.save()
        isPresented = false
    }
}

/// The repository's notes, newest first, each with a Delete button. Shown under the download history.
struct NotesList: View {
    let repository: TrackedRepository
    @Environment(\.modelContext) private var context

    var body: some View {
        let notes = repository.notes.sorted { $0.date > $1.date }
        if !notes.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("Notes").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                ForEach(notes, id: \.persistentModelID) { note in
                    HStack(spacing: 8) {
                        Image(systemName: "note.text").foregroundStyle(.secondary)
                        Text(note.date.formatted(date: .abbreviated, time: .omitted))
                            .foregroundStyle(.secondary).monospacedDigit()
                        Text(note.text).lineLimit(2)
                        Spacer()
                        Button(role: .destructive) {
                            context.delete(note)
                            try? context.save()
                        } label: { Image(systemName: "trash") }
                            .buttonStyle(.borderless)
                            .help("Delete this note")
                            .accessibilityLabel("Delete note \(note.text)")
                    }
                    .font(.callout)
                }
            }
        }
    }
}
