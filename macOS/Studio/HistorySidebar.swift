import SwiftUI
import ResutStudioCore

struct HistorySidebar: View {
    let studio: StudioModel
    @State private var query = ""

    var body: some View {
        let groups = HistorySection.groups(studio.history, running: studio.imageSelection.running, query: query)
        List(selection: Binding(
            get: { studio.imageSelection.rowID },
            set: { id in
                // Filtering or trimming the list must not clear the canvas.
                if id == nil, !groups.contains(where: { $0.rows.contains { $0.id == studio.imageSelection.rowID } }) { return }
                studio.selectHistory(id)
            }
        )) {
            ForEach(groups, id: \.day) { group in
                Section(title(for: group.day)) {
                    ForEach(group.rows) { row in
                        HistoryRow(row: row, studio: studio)
                            .tag(row.id)
                            .contextMenu {
                                switch row {
                                case .running:
                                    Button("Cancel") { Task { await studio.cancel() } }.disabled(!studio.canCancel)
                                case .saved:
                                    Button("Delete", role: .destructive) { studio.deleteHistoryEntry(row.id) }
                                }
                            }
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .navigationTitle("History")
        .searchable(text: $query, placement: .sidebar, prompt: "Search history")
        .onDeleteCommand {
            if let id = studio.imageSelection.historyID { studio.deleteHistoryEntry(id) }
        }
        .overlay {
            if groups.isEmpty {
                ContentUnavailableView(query.isEmpty ? "No images yet" : "No matches",
                                       systemImage: query.isEmpty ? "photo.on.rectangle" : "magnifyingglass")
            }
        }
    }

    private func title(for day: Date?) -> String {
        guard let day else { return "Earlier" }
        let calendar = Calendar.current
        if calendar.isDateInToday(day) { return "Today" }
        if calendar.isDateInYesterday(day) { return "Yesterday" }
        return day.formatted(date: .abbreviated, time: .omitted)
    }
}

private struct HistoryRow: View {
    let row: HistorySection.Row
    let studio: StudioModel

    var body: some View {
        switch row {
        case .running(let job):
            let caption = studio.drawing?.caption ?? studio.stageLabel
            content(job.prompt, caption: caption) {
                ModelProgress(value: studio.drawing?.fraction)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(job.prompt)
            .accessibilityValue(caption)
        case .saved(let entry):
            content(entry.prompt, caption: "\(entry.modelName) · \(entry.width) × \(entry.height)") {
                if let data = entry.preview, let image = NSImage(data: data) {
                    Image(nsImage: image).resizable().scaledToFill()
                } else {
                    Image(systemName: "photo").foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
        }
    }

    private func content(_ prompt: String, caption: String, @ViewBuilder tile: () -> some View) -> some View {
        HStack(spacing: 9) {
            tile()
                .frame(width: 40, height: 40)
                .background(.quaternary)
                .clipShape(.rect(cornerRadius: 6))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(prompt).lineLimit(2)
                Text(caption).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .padding(.vertical, 3)
    }
}
