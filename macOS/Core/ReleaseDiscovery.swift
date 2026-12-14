import Foundation

/// GitHub supplies candidate locations. Only EngineReleaseVerifier authenticates an offer.
struct ReleaseDiscovery {
    struct Candidate {
        let version: ReleaseVersion
        let tag: String
        private let assetNames: Set<String>

        fileprivate init(version: ReleaseVersion, tag: String, assetNames: Set<String>) {
            self.version = version
            self.tag = tag
            self.assetNames = assetNames
        }

        var manifestURL: URL { assetURL(ReleaseManifest.manifestName) }
        var signatureURL: URL { assetURL(ReleaseManifest.signatureName) }

        func archiveURL(for metadata: EngineReleaseVerifier.VerifiedMetadata) -> URL? {
            guard metadata.manifest.tag == tag, assetNames.contains(metadata.archive.filename) else { return nil }
            return assetURL(metadata.archive.filename)
        }

        private func assetURL(_ name: String) -> URL {
            URL(string: "https://github.com")!
                .appending(path: ReleaseManifest.repositoryID)
                .appending(path: "releases/download")
                .appending(component: tag)
                .appending(component: name)
        }
    }

    enum DiscoveryError: Error, Equatable {
        case unexpectedResponse
        case httpStatus(Int)
        case responseTooLarge
        case tooManyPages
        case duplicateTag
    }

    private struct ListedRelease: Decodable {
        struct Asset: Decodable {
            let name: String
        }

        let tagName: String
        let draft: Bool
        let prerelease: Bool
        let assets: [Asset]
    }

    typealias Transport = @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse)
    private let fetch: Transport
    private static let maximumResponseBytes = 16 * 1024 * 1024
    private static let pageSize = 100
    private static let maximumPages = 100

    init(fetch: @escaping Transport = Self.fetchPage) {
        self.fetch = fetch
    }

    func candidates(allowPrerelease: Bool = false) async throws -> [Candidate] {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        var offers: [String: Candidate] = [:]
        for page in 1...Self.maximumPages {
            var url = URLComponents()
            url.scheme = "https"
            url.host = "api.github.com"
            url.path = "/repos/\(ReleaseManifest.repositoryID)/releases"
            url.queryItems = [URLQueryItem(name: "per_page", value: String(Self.pageSize)),
                              URLQueryItem(name: "page", value: String(page))]
            var request = URLRequest(url: url.url!)
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            let (bytes, response) = try await fetch(request)
            guard response.url == request.url else { throw DiscoveryError.unexpectedResponse }
            guard response.statusCode == 200 else { throw DiscoveryError.httpStatus(response.statusCode) }
            guard bytes.count <= Self.maximumResponseBytes else { throw DiscoveryError.responseTooLarge }

            let releases = try decoder.decode([ListedRelease].self, from: bytes)
            guard releases.count <= Self.pageSize else { throw DiscoveryError.unexpectedResponse }
            for release in releases {
                guard !release.draft, release.tagName.hasPrefix("v"),
                      let version = ReleaseVersion(String(release.tagName.dropFirst())),
                      version.isPrerelease == release.prerelease,
                      allowPrerelease || !version.isPrerelease else { continue }
                let names = Set(release.assets.map(\.name))
                guard names.count == release.assets.count,
                      names.contains(ReleaseManifest.manifestName),
                      names.contains(ReleaseManifest.signatureName) else { continue }
                let candidate = Candidate(version: version, tag: release.tagName, assetNames: names)
                guard offers.updateValue(candidate, forKey: candidate.tag) == nil else {
                    throw DiscoveryError.duplicateTag
                }
            }
            if releases.count < Self.pageSize {
                return offers.values.sorted { $0.version > $1.version }
            }
        }
        throw DiscoveryError.tooManyPages
    }

    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest) async -> URLRequest? { nil }
    }

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        configuration.timeoutIntervalForResource = 60
        return URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
    }()

    private static func fetchPage(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (stream, response) = try await session.bytes(for: request)
        guard let response = response as? HTTPURLResponse else { throw DiscoveryError.unexpectedResponse }
        guard response.statusCode == 200 else { throw DiscoveryError.httpStatus(response.statusCode) }
        guard response.expectedContentLength <= maximumResponseBytes else { throw DiscoveryError.responseTooLarge }
        var data = Data()
        for try await byte in stream {
            guard data.count < maximumResponseBytes else { throw DiscoveryError.responseTooLarge }
            data.append(byte)
        }
        return (data, response)
    }
}
