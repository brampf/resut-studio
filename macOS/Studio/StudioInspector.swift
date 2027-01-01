import AppKit
import ResutStudioCore
import SwiftUI

struct CopyButton: View {
    let title: String
    let copy: () -> Bool
    @State private var confirmation: UUID?

    var body: some View {
        Button {
            guard copy() else { return }
            confirmation = UUID()
            AccessibilityNotification.Announcement("Copied").post()
        } label: {
            ZStack {
                Text(title).opacity(confirmation == nil ? 1 : 0)
                Label("Copied", systemImage: "checkmark")
                    .labelStyle(.titleAndIcon)
                    .opacity(confirmation == nil ? 0 : 1)
            }
        }
        .accessibilityLabel(confirmation == nil ? title : "Copied")
        .task(id: confirmation) {
            guard confirmation != nil else { return }
            do {
                try await Task.sleep(for: .seconds(2))
                confirmation = nil
            } catch { }
        }
    }
}

struct StudioInspector: View {
    @Bindable var studio: StudioModel
    @State private var scrollerStyle = NSScroller.preferredScrollerStyle

    var body: some View {
        Form {
            if studio.hasImageDetails {
                if !studio.displayedPrompt.isEmpty {
                    Section("Prompt") { Text(studio.displayedPrompt).textSelection(.enabled) }
                }
                Section("Image") {
                    if let model = studio.selectedHistory?.modelName ?? studio.effective.map({ CatalogModel.displayName(of: $0.model) }) {
                        LabeledContent("Model", value: model)
                    }
                    if let precision = studio.displayedPrecision {
                        LabeledContent("Precision", value: InstalledPrecision.label(precision))
                    }
                    if let width = studio.selectedHistory?.width ?? studio.effective?.width,
                       let height = studio.selectedHistory?.height ?? studio.effective?.height {
                        LabeledContent("Size", value: "\(width) × \(height)")
                    }
                    if let seed = studio.selectedHistory?.seed ?? studio.effective?.seed {
                        LabeledContent("Seed", value: seed).textSelection(.enabled)
                    }
                    Button("Use These Settings") { studio.useDisplayedSettings() }
                        .help("Starts a new image with this prompt, these settings and this seed.")
                }
                let performance = TechnicalDetails.performance(studio.measurements ?? [], duration: studio.displayedDuration)
                if !performance.isEmpty {
                    Section("Performance") {
                        cardRows(performance) { row in
                            LabeledContent(row.label, value: row.value)
                                .help(row.help)
                                .accessibilityHint(row.help)
                        }
                    }
                }
                if let reproduction = studio.reproduction {
                    Section("Reproduce") {
                        CopyButton(title: "Copy Command") { studio.copy(reproduction.invocation) }
                            .help("Copies a Terminal command that creates this image again.")
                        CopyButton(title: "Copy Request") { studio.copy(reproduction.requestJSON) }
                            .help("Copies the request as JSON for scripts.")
                    }
                }
                if let result = studio.result {
                    Section {
                        DisclosureRow(isExpanded: $studio.showTechnicalDetails, label: Text("Technical Details"))
                    }
                    if studio.showTechnicalDetails { technicalDetails(TechnicalDetails(result)) }
                }
            } else {
                Text("Details appear when the image is finished.").foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .contentMargins(.trailing, scrollerStyle == .legacy ? 16 : nil, for: .scrollContent)
        .onReceive(NotificationCenter.default.publisher(for: NSScroller.preferredScrollerStyleDidChangeNotification)) { _ in
            scrollerStyle = NSScroller.preferredScrollerStyle
        }
        .accessibilityLabel("Details")
    }

    // Give each nonempty section a fixed first row. A lone ForEach can lose the card background.
    @ViewBuilder
    private func cardRows<Item, Content: View>(_ items: [Item], @ViewBuilder content: @escaping (Item) -> Content) -> some View {
        content(items[0])
        ForEach(items.dropFirst().enumerated(), id: \.offset) { _, item in content(item) }
    }

    @ViewBuilder
    private func technicalDetails(_ details: TechnicalDetails) -> some View {
        if !details.time.isEmpty {
            Section("Time") { rows(details.time) }
        }
        if !details.memory.isEmpty {
            Section {
                rows(details.memory)
            } header: {
                Text("Memory")
            } footer: {
                Text(TechnicalDetails.memoryCaption).font(.caption).foregroundStyle(.secondary)
            }
        }
        if !details.calculation.isEmpty {
            Section("Calculation") {
                rows(details.calculation)
                if !details.parts.isEmpty { precisionGrid(details.parts) }
                if !details.optimizations.isEmpty { rows(details.optimizations) }
            }
        }
        Section("Origin") { rows(details.origin, copyable: true) }
        if !details.notes.isEmpty {
            Section("Notes") {
                cardRows(details.notes) { note in
                    Text(note).lineLimit(1).help(note).accessibilityHint(note)
                }
            }
        }
        Section {
            CopyButton(title: "Copy All Details") {
                studio.copy(details.plainText(prompt: studio.displayedPrompt, precision: studio.displayedPrecision,
                                              duration: studio.displayedDuration))
            }
        }
    }

    private func rows(_ rows: [TechnicalDetails.Row], copyable: Bool = false) -> some View {
        cardRows(rows) { row in
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(row.label).layoutPriority(copyable ? 1 : 0)
                    Spacer(minLength: 0)
                    Text("\(row.text)\(Text(row.hash ?? "").monospaced())")
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .truncationMode(.middle)
                        .layoutPriority(copyable ? 0 : 1)
                }
                if let secondary = row.secondary {
                    Text(secondary).font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(.leading, row.indented ? 10 : 0)
            .lineLimit(1)
            .minimumScaleFactor(copyable ? 1 : 0.75)
            .accessibilityElement(children: .combine)
            .help(row.help)
            .accessibilityHint(row.help)
            .contextMenu {
                if copyable { Button("Copy") { studio.copy(row.fullValue) } }
            }
        }
    }

    private func precisionGrid(_ parts: [TechnicalDetails.Part]) -> some View {
        Grid(alignment: .trailing, horizontalSpacing: 5, verticalSpacing: 7) {
            GridRow {
                Text("Part").gridColumnAlignment(.leading)
                Text("Weights").frame(maxWidth: .infinity, alignment: .trailing)
                Text("Math").frame(maxWidth: .infinity, alignment: .trailing)
                Text("Sums").frame(maxWidth: .infinity, alignment: .trailing)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
            ForEach(parts, id: \.name) { part in
                GridRow {
                    Text(part.name)
                    Text(part.weights).foregroundStyle(.secondary)
                    Text(part.math).foregroundStyle(.secondary)
                    Text(part.sums).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(part.sentence)
            }
        }
        .font(.callout)
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
