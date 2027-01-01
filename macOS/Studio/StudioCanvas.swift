import ResutStudioCore
import SwiftUI

struct StudioCanvas: View {
    let studio: StudioModel
    let compact: Bool
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Group {
            if !studio.showingCreation, let image = studio.image, let output = studio.output {
                Image(nsImage: image)
                    .resizable().scaledToFit()
                    .clipShape(.rect(cornerRadius: 12))
                    .overlay {
                        if let filename = studio.outputFilename {
                            PreviewDrag(image: image, output: output, filename: filename)
                                .accessibilityHidden(true)
                        }
                    }
                    .accessibilityLabel("Generated image")
                    .help("Drag to save a PNG")
                    .contextMenu {
                        Button("Copy Image") { Task { await studio.copyImage() } }
                        Button("Save PNG…") { Task { await studio.save() } }
                        StudioShareLink(studio: studio)
                    }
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

    private var status: some View {
        Group {
            if studio.showingCreation {
                working
            } else if let selected = studio.selectedHistory {
                VStack(spacing: 10) {
                    if let data = selected.preview, let image = NSImage(data: data) {
                        Image(nsImage: image)
                            .clipShape(.rect(cornerRadius: 10))
                            .accessibilityLabel("Image preview")
                    } else {
                        Image(systemName: "photo").font(.largeTitle).foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                    }
                    if studio.openingHistory { ProgressView("Opening image…") }
                    if let state = studio.historyImageState {
                        Text(state.notice).foregroundStyle(.secondary)
                        if state == .engineStopped {
                            Button("Open Full Image") { Task { await studio.openFullHistoryImage() } }
                                .disabled(studio.busy || studio.openingHistory)
                        }
                    } else if selected.jobID == nil {
                        Text("This prompt has no saved image. Create it again.").foregroundStyle(.secondary)
                    }
                }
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

    private var fraction: Double? {
        guard !studio.cancelling, let progress = studio.progress, let count = progress.completed,
              let total = progress.total, total > 0 else { return nil }
        return Double(count) / Double(total)
    }

    private var working: some View {
        VStack(spacing: 8) {
            StudioEye(progress: fraction ?? 0, compact: compact)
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
            if let fraction, let label = studio.stepLabel {
                ProgressView(value: fraction) { Text(label).font(.caption).monospacedDigit() }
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
