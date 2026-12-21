import Foundation

/// GitHub advertises the release. Only the signed Sparkle feed can authorize
/// an install. Never follow arbitrary download URLs from the GitHub JSON.
public struct SoftwareRelease: Equatable, Sendable {
    public static let releases = URL(string: "https://github.com/DrinkaiLee/Kumo/releases")!
    public static let endpoint = URL(string: "https://api.github.com/repos/DrinkaiLee/Kumo/releases/latest")!

    public let version: String
    public let supportsInstall: Bool
    public var page: URL { Self.releases.appendingPathComponent("tag/v" + version) }
    public var feed: URL { Self.releases.appendingPathComponent("download/v\(version)/appcast.xml") }
    public var archive: URL {
        Self.releases.appendingPathComponent("download/v\(version)/Kumo-v\(version)-macOS-arm64.zip")
    }

    public enum Result: Equatable, Sendable {
        case current, ahead, newer(SoftwareRelease)
    }

    public enum Failure: Error { case invalidRelease, rateLimited, unavailable }

    private struct Release: Decodable {
        struct Asset: Decodable { let name: String; let state: String; let size: Int }
        let tag_name: String
        let draft: Bool
        let prerelease: Bool
        let assets: [Asset]
    }

    private static func components(_ value: String) throws -> [Int] {
        let parts = value.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3 else { throw Failure.invalidRelease }
        return try parts.map { part in
            guard let number = Int(part), number >= 0, String(number) == part else { throw Failure.invalidRelease }
            return number
        }
    }

    public static func compare(_ data: Data, installed: String) throws -> Result {
        let release = try JSONDecoder().decode(Release.self, from: data)
        guard !release.draft, !release.prerelease, release.tag_name.hasPrefix("v") else {
            throw Failure.invalidRelease
        }
        let version = String(release.tag_name.dropFirst())
        let local = try components(installed)
        let remote = try components(version)
        if remote == local { return .current }
        guard local.lexicographicallyPrecedes(remote) else { return .ahead }
        let files = Set(release.assets.filter { $0.state == "uploaded" && $0.size > 0 }.map(\.name))
        let ready = files.contains("appcast.xml") && files.contains("Kumo-v\(version)-macOS-arm64.zip")
        return .newer(SoftwareRelease(version: version, supportsInstall: ready))
    }

    public static func check(installed: String) async throws -> Result {
        var request = URLRequest(url: endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Kumo-macOS", forHTTPHeaderField: "User-Agent")
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw Failure.unavailable }
        if http.statusCode == 403 || http.statusCode == 429 { throw Failure.rateLimited }
        guard http.statusCode == 200, http.url == endpoint else { throw Failure.unavailable }
        return try compare(data, installed: installed)
    }
}
