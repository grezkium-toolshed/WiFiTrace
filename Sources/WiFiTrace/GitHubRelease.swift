import Foundation

/// WiFiTrace ships stable, three-part numeric versions. Never interpolate a raw
/// tag or a URL supplied by the release API into an install request.
struct ReleaseVersion: Comparable, Sendable, CustomStringConvertible {
    private let parts: [Int]

    init?(_ string: String) {
        let fields = string.split(separator: ".", omittingEmptySubsequences: false)
        guard fields.count == 3 else { return nil }
        let numbers = fields.compactMap { Int($0) }
        guard numbers.count == 3, numbers.allSatisfy({ $0 >= 0 }),
              numbers.map(String.init).joined(separator: ".") == string else { return nil }
        parts = numbers
    }

    var description: String { parts.map(String.init).joined(separator: ".") }

    static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.parts.lexicographicallyPrecedes(rhs.parts)
    }
}

struct GitHubRelease: Equatable, Sendable {
    enum Failure: Error { case invalid, rateLimited }

    let version: ReleaseVersion
    let hasInstaller: Bool
    private static let releases = "https://github.com/grezkium-toolshed/WiFiTrace/releases"
    private static let endpoint = URL(string: "https://api.github.com/repos/grezkium-toolshed/WiFiTrace/releases/latest")!
    private var download: String { "\(Self.releases)/download/v\(version)" }
    var releaseNotes: URL { URL(string: "\(Self.releases)/tag/v\(version)")! }
    var feed: URL { URL(string: "\(download)/appcast.xml")! }
    var image: URL { URL(string: "\(download)/WiFiTrace-\(version).dmg")! }

    static func parse(_ data: Data) throws -> Self {
        struct Entry: Decodable {
            struct Asset: Decodable {
                let name: String
                let state: String
                let size: Int
            }
            let tag_name: String
            let draft, prerelease: Bool
            let assets: [Asset]
        }
        let entry = try JSONDecoder().decode(Entry.self, from: data)
        guard !entry.draft, !entry.prerelease, entry.tag_name.first == "v",
              let version = ReleaseVersion(String(entry.tag_name.dropFirst())) else { throw Failure.invalid }
        let uploaded = Set(entry.assets.filter { $0.state == "uploaded" && $0.size > 0 }.map(\.name))
        return Self(version: version, hasInstaller: uploaded.contains("appcast.xml") &&
                    uploaded.contains("WiFiTrace-\(version).dmg"))
    }

    static func latest() async throws -> Self {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.urlCredentialStorage = nil
        config.httpCookieStorage = nil
        config.timeoutIntervalForResource = 20
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: endpoint)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("WiFiTrace", forHTTPHeaderField: "User-Agent")
        let (bytes, response) = try await session.bytes(for: request, delegate: NoRedirect())
        guard let http = response as? HTTPURLResponse, http.url == endpoint else { throw Failure.invalid }
        if [403, 429].contains(http.statusCode) { throw Failure.rateLimited }
        guard http.statusCode == 200 else { throw Failure.invalid }
        var data = Data()
        for try await byte in bytes {
            guard data.count < 512 * 1024 else { throw Failure.invalid }
            data.append(byte)
        }
        return try parse(data)
    }

    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest) async -> URLRequest? { nil }
    }
}
