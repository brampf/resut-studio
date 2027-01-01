import ResutStudioCore
import SwiftUI

struct StudioCanvas: View {
    let studio: StudioModel
    let compact: Bool
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Group {
            if !studio.showingCreation, studio.selectedHistory != nil || studio.image != nil {
                GeometryReader { area in
                    let image = studio.image ?? studio.historyPreview
                    let size = studio.imageSelection.frameSize(in: area.size, imageSize: image?.size ?? .zero)
                    ZStack {
                        picture(image)
                            .clipShape(.rect(cornerRadius: 12))
                        if studio.openingHistory {
                            HistoryProgress().id(studio.imageSelection.revision)
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                        }
                        historyNotice
                            .frame(width: min(area.size.width, max(220, size.width - 16), 420))
                            .padding(.bottom, 8)
                            .frame(maxHeight: .infinity, alignment: .bottom)
                    }
                    .frame(width: size.width, height: size.height)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .transaction { $0.animation = nil }
            } else {
                ViewThatFits(in: .vertical) {
                    status
                    ScrollView { status.frame(maxWidth: .infinity) }
                }
            }
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 22)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.background)
    }

    @ViewBuilder private func picture(_ image: NSImage?) -> some View {
        if let image {
            Image(nsImage: image)
                .resizable().interpolation(.high)
                .overlay {
                    if let output = studio.output, let filename = studio.outputFilename {
                        PreviewDrag(image: image, output: output, filename: filename)
                            .accessibilityHidden(true)
                            .help("Drag to save a PNG")
                    }
                }
                .accessibilityLabel(studio.canExport ? "Generated image" : "Image preview")
                .contextMenu {
                    if studio.canExport {
                        Button("Copy Image") { Task { await studio.copyImage() } }
                        Button("Save PNG…") { Task { await studio.save() } }
                        StudioShareLink(studio: studio)
                    }
                }
        } else {
            Rectangle().fill(.quaternary)
                .overlay { Image(systemName: "photo").font(.largeTitle).foregroundStyle(.secondary) }
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder private var historyNotice: some View {
        if let entry = studio.selectedHistory, !studio.openingHistory,
           studio.historyImageState != nil || entry.jobID == nil {
            VStack(spacing: 6) {
                Text(studio.historyImageState?.notice ?? "This prompt has no saved image. Create it again.")
                    .fixedSize(horizontal: false, vertical: true)
                if studio.historyImageState == .engineStopped {
                    Button("Open Full Image") { Task { await studio.openFullHistoryImage() } }
                        .disabled(studio.busy)
                }
            }
            .padding(10)
            .background(.regularMaterial, in: .rect(cornerRadius: 10))
        }
    }

    private var status: some View {
        Group {
            if studio.showingCreation {
                working
            } else if studio.needsEngine {
                VStack(spacing: 8) {
                    StudioEye(progress: 0, compact: compact)
                    Text("Connect the Resut Engine").font(.title2.weight(.semibold))
                    Text("The Engine creates images on this Mac.").foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 5) {
                        Text("1. Build the Engine by following its guide.")
                        Text("2. Choose the finished resut file.")
                    }
                    .padding(.vertical, 4)
                    HStack {
                        Link("Open Guide", destination: URL(string: "https://github.com/brampf/resut-engine")!).tint(.accentColor).foregroundStyle(Color.accentColor)
                        Button("Choose Engine…") { Task { await studio.chooseEngine() } }
                    }
                    if let error = studio.error { Text(error).font(.callout).foregroundStyle(.secondary) }
                }
            } else if studio.models.inventoryCheck == .checking || studio.initialModelCheck == .failed {
                modelCheck
            } else if studio.needsModel && studio.selectionError == nil {
                VStack(spacing: 8) {
                    StudioEye(progress: 0, compact: compact)
                    if studio.models.legacyEngine {
                        Text("Update the Engine").font(.title2.weight(.semibold))
                        Text(ModelManager.legacyMessage).foregroundStyle(.secondary)
                        Button("Open Settings…") { openSettings() }
                    } else {
                        Text(studio.modelNotice == nil ? "Choose a model" : "No models ready").font(.title2.weight(.semibold))
                        Text(studio.modelNotice ?? "Choose a model to create images on this Mac.").foregroundStyle(.secondary)
                        Button("Choose a Model…") { studio.panelOpen = true }
                    }
                }
            } else {
                VStack(spacing: 8) {
                    StudioEye(progress: 0, compact: compact)
                    Text("What would you like to see?").font(.title2.weight(.semibold))
                    if let error = studio.selectionError {
                        Text(error).foregroundStyle(.secondary)
                        Button("Choose Engine…") { openSettings() }
                    } else {
                        Text("Describe it below. Everything is created on this Mac.").foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private var modelCheck: some View {
        VStack(spacing: 8) {
            StudioEye(progress: 0, compact: compact)
            if studio.models.inventoryCheck == .checking {
                Text("Checking your models…").font(.title2.weight(.semibold))
                if studio.models.checks.first {
                    Text("This reads every model file once and can take a few minutes. You can write your description now.")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ModelProgress()
                Button("Cancel") { studio.models.cancelStoreCheck() }
                    .accessibilityLabel("Cancel model check")
            } else {
                Text("Studio couldn’t check your models.").font(.title2.weight(.semibold))
                HStack {
                    Button("Try Again") { studio.retryModelCheck() }
                    Button("Manage Models…") { studio.panelOpen = true }
                }
            }
        }
    }

    private var working: some View {
        VStack(spacing: 8) {
            StudioEye(progress: studio.drawing?.fraction ?? 0, compact: compact)
            Text(studio.stageLabel).font(.title2.weight(.semibold))
            if studio.cancelling, studio.jobState?.isTerminal != true {
                Text("Waiting for the Engine to stop the job.").foregroundStyle(.secondary)
            } else if studio.jobState == .queued, let status = studio.daemon, studio.jobID != status.activeJob, status.waitingJobs > 0 {
                Text("In line · \(status.waitingJobs) waiting").foregroundStyle(.secondary)
            }
            if let start = studio.startedAt {
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    Text("Elapsed \(studioDuration(start.duration(to: .now)))")
                        .monospacedDigit().foregroundStyle(.secondary)
                }
            }
            if let drawing = studio.drawing {
                ProgressView(value: drawing.fraction) { Text(drawing.stepLabel).font(.caption).monospacedDigit() }
                    .frame(width: 210)
                if let remaining = studio.remainingTime {
                    Text(remaining).font(.callout).foregroundStyle(.secondary)
                        .help(StepEstimate.hint)
                        .accessibilityHint(StepEstimate.hint)
                }
            } else {
                ProgressView().controlSize(.small).accessibilityLabel("Image progress")
            }
        }
    }
}

private struct HistoryProgress: View {
    @State private var visible = false

    var body: some View {
        ZStack {
            if visible {
                ProgressView().controlSize(.small)
                    .accessibilityLabel("Image progress")
                    .padding(8).background(.regularMaterial, in: .circle)
                    .padding(8)
            }
        }
        .task {
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { visible = true }
        }
    }
}
