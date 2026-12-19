import SwiftUI
import ResutStudioCore

struct HistorySidebar: View {
    let studio: StudioModel
    @State private var query = ""

    var body: some View {
        List(selection: Binding(
            get: { studio.imageSelection.historyID },
            set: { id in Task { await studio.selectHistory(id) } }
        )) {
            ForEach(groups, id: \.day) { group in
                Section(group.title) {
                    ForEach(group.entries) { entry in
                        HistoryRow(entry: entry)
                            .tag(entry.id)
                            .contextMenu {
                                Button("Delete", role: .destructive) { studio.deleteHistoryEntry(entry.id) }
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

    private struct DayGroup {
        let day: Date?
        let entries: [PromptHistoryEntry]

        var title: String {
            guard let day else { return "Earlier" }
            let calendar = Calendar.current
            if calendar.isDateInToday(day) { return "Today" }
            if calendar.isDateInYesterday(day) { return "Yesterday" }
            return day.formatted(date: .abbreviated, time: .omitted)
        }
    }

    private var groups: [DayGroup] {
        let calendar = Calendar.current
        let hits = studio.history.filter {
            query.isEmpty || $0.prompt.localizedStandardContains(query) || $0.modelName.localizedStandardContains(query)
        }
        let byDay = Dictionary(grouping: hits) {
            $0.preview == nil ? nil : $0.completedAt.map { calendar.startOfDay(for: $0) }
        }
        var result = byDay.keys.compactMap { $0 }.sorted(by: >).map { DayGroup(day: $0, entries: byDay[$0] ?? []) }
        if let earlier = byDay[nil] { result.append(DayGroup(day: nil, entries: earlier)) }
        return result
    }
}

private struct HistoryRow: View {
    let entry: PromptHistoryEntry

    var body: some View {
        HStack(spacing: 9) {
            Group {
                if let data = entry.preview, let image = NSImage(data: data) {
                    Image(nsImage: image).resizable().scaledToFill()
                } else {
                    Image(systemName: "photo").foregroundStyle(.secondary)
                }
            }
            .frame(width: 40, height: 40)
            .background(.quaternary)
            .clipShape(.rect(cornerRadius: 6))
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.prompt).lineLimit(2)
                Text("\(entry.modelName) · \(entry.width) × \(entry.height)")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .padding(.vertical, 3)
        .accessibilityElement(children: .combine)
    }
}
