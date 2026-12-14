import AppKit
import Observation
import ResutStudioCore
import SwiftUI
import UniformTypeIdentifiers

@Observable @MainActor
final class StudioModel {
    private let preferences = Preferences()
    private var session: Session?
    private var client: EngineClient?
    private(set) var configuration = EngineConfiguration()
    private(set) var identity: BuildIdentity?
    private(set) var capabilities: Capabilities?
    private(set) var daemon: DaemonStatus?
    private(set) var connecting = false
    private(set) var generating = false
    private(set) var cancelling = false
    private(set) var jobID: String?
    private(set) var message: String?
    private(set) var error: String?
    private(set) var progress: JobEvent.Progress?
    private(set) var image: NSImage?
    private(set) var output: VerifiedImage?
    private(set) var effective: EffectiveSettings?
    var confirmStop = false

    var modelID: String? {
        didSet {
            guard oldValue != modelID else { return }
            steps = ""
            guidance = ""
            if let model = selectedModel {
                if !model.width.contains(Int(width) ?? 0) { width = String(model.width.min) }
                if !model.height.contains(Int(height) ?? 0) { height = String(model.height.min) }
            }
        }
    }

    var prompt = ""
    var width = "256"
    var height = "256"
    var steps = ""
    var guidance = ""
    var seed = GenerationRequest.randomSeed()
    var lockSeed = false

    var selectedModel: ModelCapability? { capabilities?.models.first { $0.id == modelID } }
    var busy: Bool { connecting || generating || cancelling }
    var canGenerate: Bool {
        !busy && daemon?.state == .ready && daemon?.maintenanceLocked == false &&
        selectedModel?.canGenerate == true && !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    init() {
        do {
            configuration = try preferences.load()
            let support = try FileManager.default.url(
                for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
            )
            let directory = support.appending(path: "de.brampf.resut.studio/session", directoryHint: .isDirectory)
            session = try Session(directory: directory, clearPrevious: true)
        } catch {
            self.error = error.localizedDescription
        }
    }

    func apply(_ value: EngineConfiguration) async throws {
        guard !busy else { return }
        try preferences.save(value)
        configuration = value
        await connect()
    }

    func connect() async {
        guard !busy, let session else { return }
        connecting = true
        defer { connecting = false }
        error = nil
        message = nil
        client = nil
        daemon = nil
        capabilities = nil
        identity = nil
        guard !configuration.cliPath.isEmpty else { return }
        do {
            let client = try EngineClient(configuration: configuration, session: session)
            identity = try await client.version()
            daemon = try await client.status()
            if daemon?.state != .stopped { updateCapabilities(try await client.capabilities()) }
            self.client = client
        } catch {
            self.error = error.localizedDescription
        }
    }

    func start() async {
        guard !busy, let client else { return }
        await lifecycle {
            daemon = try await client.start()
            updateCapabilities(try await client.discover())
        }
    }

    func requestStop() async {
        guard !busy, let client else { return }
        await lifecycle {
            daemon = try await client.status()
            if daemon?.hasWork == true {
                confirmStop = true
            } else {
                daemon = try await client.stop()
            }
        }
    }

    func stop() async {
        guard !busy, let client else { return }
        await lifecycle { daemon = try await client.stop() }
    }

    private func lifecycle(_ operation: () async throws -> Void) async {
        connecting = true
        error = nil
        defer { connecting = false }
        do {
            try await operation()
        } catch {
            self.error = error.localizedDescription
        }
    }

    func generate() async {
        guard canGenerate, let model = selectedModel, let client else { return }
        generating = true
        defer {
            generating = false
            jobID = nil
            progress = nil
        }
        error = nil
        message = "Submitting…"
        do {
            let seed = lockSeed ? self.seed.lowercased() : GenerationRequest.randomSeed()
            self.seed = seed
            let request = try GenerationRequest(
                model: model, prompt: prompt, width: integer(width, label: "width"),
                height: integer(height, label: "height"), seed: seed,
                steps: steps.isEmpty ? nil : integer(steps, label: "step count"),
                guidance: guidance.isEmpty ? nil : decimal(guidance)
            )
            let result = try await client.generate(request) { event in await self.receive(event) }
            if result.outcome.state == .cancelled {
                message = "Generation cancelled"
            } else {
                message = "Exporting PNG…"
                let output = try await client.exportPNG(result)
                let bytes = try await Task.detached { try output.verifiedBytes() }.value
                guard let image = NSImage(data: bytes) else {
                    throw EngineFailure.protocolError("The verified output could not be opened as an image.")
                }
                self.output = output
                self.image = image
                effective = result.outcome.effectiveSettings
                message = "Finished"
            }
        } catch {
            self.error = error.localizedDescription
            message = nil
        }
        if let latest = try? await client.capabilities() { updateCapabilities(latest) }
        if let status = try? await client.status() { daemon = status }
    }

    func cancel() async {
        guard generating, !cancelling, let client, let jobID else { return }
        cancelling = true
        defer { cancelling = false }
        do {
            let job = try await client.cancel(jobID)
            if self.jobID == jobID && [.cancelling, .cancelled].contains(job.state) { message = "Cancelling…" }
        } catch {
            if generating { self.error = error.localizedDescription }
        }
    }

    func save() async {
        guard let output else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "Resut-\(output.artifact.sha256.prefix(8)).png"
        guard await panel.begin() == .OK, let url = panel.url else { return }
        do {
            try await Task.detached { try output.save(to: url) }.value
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func updateCapabilities(_ new: Capabilities) {
        capabilities = new
        if let modelID, new.models.contains(where: { $0.id == modelID }) { return }
        modelID = new.models.first(where: \.canGenerate)?.id ?? new.models.first?.id
    }

    private func receive(_ event: JobEvent) {
        jobID = event.jobId
        switch event.event.type {
        case .queued: message = "Queued"
        case .transition:
            message = event.event.transition?.to.rawValue.capitalized
            progress = nil
        case .progress:
            if let stage = event.event.stage {
                message = stage.replacingOccurrences(of: "_", with: " ").capitalized
            }
            progress = event.event.progress
        case .result:
            jobID = nil
            progress = nil
        }
    }

    private func integer(_ value: String, label: String) throws -> Int {
        guard let number = Int(value) else {
            throw EngineFailure.input("Enter a whole number for \(label).")
        }
        return number
    }

    private func decimal(_ value: String) throws -> Double {
        guard let number = Double(value), number.isFinite else {
            throw EngineFailure.input("Enter a number for guidance.")
        }
        return number
    }
}
