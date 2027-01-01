import Foundation

// AppKit supplies the marketing version and adds parentheses only for a nonempty build.
public func studioBuild(_ info: [String: Any]) -> String {
    guard let commit = info["ResutGitCommit"] as? String,
          Wire.matches(commit, #"\A[0-9a-fA-F]{40}\z"#) else { return "" }
    // NSNumber(1) also casts to Bool, but is not a plist boolean.
    let modified = (info["ResutGitModified"] as? NSNumber) === kCFBooleanTrue
    return String(commit.prefix(8)) + (modified ? " · modified" : "")
}

public struct EngineBuildDetails {
    public struct Row {
        public let label: String
        public let value: String
        public let help: String?
        public let digest: Bool

        init(_ label: String, _ value: String, help: String? = nil, digest: Bool = false) {
            self.label = label
            self.value = value
            self.help = help
            self.digest = digest
        }
    }

    public struct Group {
        public let title: String?
        public let rows: [Row]

        init(_ title: String?, _ build: BuildIdentity, cli: String?, service: String?) {
            self.title = title
            var rows = [
                Row("Version", build.engineVersion),
                Row("Build", String(build.gitCommit.prefix(8)) + (build.dirty ? " · modified" : ""),
                    help: build.dirty ? "Built from source files that differ from this commit." : nil),
                Row("Variant", build.variant.capitalized)
            ]
            if let cli { rows.append(Row("Checksum of resut", cli, help: cli, digest: true)) }
            if let service { rows.append(Row("Checksum of resutd", service, help: service, digest: true)) }
            self.rows = rows
        }
    }

    public let summary: String
    public let groups: [Group]
    public let caption: String?

    public init(chosen: BuildIdentity, daemon: DaemonStatus?) {
        let running = daemon.flatMap { $0.state == .stopped ? nil : $0.engine }
        let active = running ?? chosen
        summary = "Engine \(active.engineVersion) · \(active.gitCommit.prefix(8))"
        if let running, daemon?.isDifferentBuild(from: chosen) == true {
            groups = [
                Group("Running now", running, cli: nil, service: running.binarySha256),
                Group("Chosen", chosen, cli: chosen.binarySha256, service: nil)
            ]
            caption = "A different Engine is still running. Turn it off and on to use the chosen one."
        } else {
            groups = [Group(nil, active, cli: chosen.binarySha256, service: running?.binarySha256)]
            caption = running == nil ? "The service's checksum appears once the Engine is on." : nil
        }
    }

    public func copyText(studio: [String: Any]) -> String {
        let version = studio["CFBundleShortVersionString"] as? String ?? ""
        let build = studioBuild(studio)
        let header = "Resut Studio \(version)" + (build.isEmpty ? "" : " (\(build))")
        let lines = groups.flatMap { group in
            [group.title].compactMap { $0 } + group.rows.map { "\($0.label): \($0.value)" }
        }
        return ([header] + lines).joined(separator: "\n")
    }
}
