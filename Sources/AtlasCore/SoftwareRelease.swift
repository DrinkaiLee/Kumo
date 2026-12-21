import Foundation

/// GitHub's latest release redirect supplies a version, never an installation URL.
/// Sparkle independently verifies the signed feed, bundle ID and archive.
public struct SoftwareRelease: Equatable, Sendable {
    public static let releases = URL(string: "https://github.com/DrinkaiLee/Kumo/releases")!
    public static let latest = releases.appendingPathComponent("latest")

    public let version: String
    public let supportsInstall: Bool
    public var page: URL { Self.releases.appendingPathComponent("tag/v" + version) }
    public var feed: URL { Self.releases.appendingPathComponent("download/v\(version)/appcast.xml") }
    public var archive: URL {
        Self.releases.appendingPathComponent("download/v\(version)/Kumo-v\(version)-macOS-arm64.zip")
    }

    public enum Result: Equatable, Sendable {
        case current, ahead
        case newer(SoftwareRelease)
    }

    public enum Failure: Error, Equatable {
        case invalidRelease
        case rateLimited(Date?)
        case unavailable
    }

    private static func components(_ value: String) throws -> [Int] {
        let parts = value.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3 else { throw Failure.invalidRelease }
        return try parts.map { part in
            guard let number = Int(part), number >= 0, String(number) == part else { throw Failure.invalidRelease }
            return number
        }
    }

    static func request(_ url: URL) -> URLRequest {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.httpMethod = "HEAD"
        request.setValue("Kumo-macOS", forHTTPHeaderField: "User-Agent")
        return request
    }

    private static func checkStatus(_ response: HTTPURLResponse) throws {
        let retry = response.value(forHTTPHeaderField: "Retry-After").flatMap(Int.init)
        let exhausted = response.value(forHTTPHeaderField: "X-RateLimit-Remaining") == "0"
        if response.statusCode == 429 || (response.statusCode == 403 && (exhausted || retry != nil)) {
            if let retry, retry > 0 { throw Failure.rateLimited(Date().addingTimeInterval(Double(retry))) }
            let reset = response.value(forHTTPHeaderField: "X-RateLimit-Reset").flatMap(Int.init)
            throw Failure.rateLimited(reset.map { Date(timeIntervalSince1970: Double($0)) })
        }
        guard response.statusCode == 200 else { throw Failure.unavailable }
    }

    private static func available(_ url: URL, head: @Sendable (URL) async throws -> HTTPURLResponse) async -> Bool {
        do {
            let response = try await head(url)
            guard response.statusCode == 200, response.expectedContentLength > 0,
                let final = response.url, final.scheme == "https"
            else { return false }
            return final == url || final.host == "release-assets.githubusercontent.com"
                || final.host == "objects.githubusercontent.com"
        } catch {
            // Keep the verified release page reachable even if its assets aren't available yet.
            return false
        }
    }

    static func check(installed: String, head: @Sendable (URL) async throws -> HTTPURLResponse) async throws -> Result {
        let local = try components(installed)
        let response = try await head(latest)
        try checkStatus(response)
        let prefix = releases.absoluteString + "/tag/v"
        guard let destination = response.url?.absoluteString, destination.hasPrefix(prefix) else {
            throw Failure.invalidRelease
        }
        let version = String(destination.dropFirst(prefix.count))
        let remote = try components(version)
        if remote == local { return .current }
        guard local.lexicographicallyPrecedes(remote) else { return .ahead }

        // Probe only the two pinned assets for a newer release, without downloading either one.
        let candidate = SoftwareRelease(version: version, supportsInstall: true)
        async let feed = available(candidate.feed, head: head)
        async let archive = available(candidate.archive, head: head)
        let files = await (feed, archive)
        try Task.checkCancellation()
        if files.0 && files.1 { return .newer(candidate) }
        return .newer(SoftwareRelease(version: version, supportsInstall: false))
    }

    public static func check(installed: String) async throws -> Result {
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        return try await check(installed: installed) { url in
            let (_, response) = try await session.data(for: request(url))
            guard let http = response as? HTTPURLResponse else { throw Failure.unavailable }
            return http
        }
    }
}
