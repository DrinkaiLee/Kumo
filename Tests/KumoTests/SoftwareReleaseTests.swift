import Foundation
import Testing

@testable import AtlasCore

struct SoftwareReleaseTests {
    private typealias Release = SoftwareRelease
    private let base = "https://github.com/DrinkaiLee/Kumo/releases/"

    private func response(
        _ location: String, status: Int = 200, fields: [String: String] = ["Content-Length": "100"]
    ) -> HTTPURLResponse {
        HTTPURLResponse(url: URL(string: location)!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: fields)!
    }

    @Test func newReleaseUsesPublicPagesAndPinnedFiles() async throws {
        let cdn = "https://release-assets.githubusercontent.com/github-production-release-asset/asset"
        let tag = "v1.10.0"
        let files = [
            base + "download/" + tag + "/appcast.xml",
            base + "download/" + tag + "/Kumo-" + tag + "-macOS-arm64.zip",
        ]
        let result = try await Release.check(installed: "1.9.9") { url in
            let request = Release.request(url)
            #expect(request.httpMethod == "HEAD")
            #expect(request.url?.host == "github.com")
            #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
            if url.absoluteString == base + "latest" { return response(base + "tag/" + tag) }
            #expect(files.contains(url.absoluteString))
            return response(cdn)
        }
        guard case .newer(let candidate) = result else {
            Issue.record("Missing stable release")
            return
        }
        #expect(candidate.supportsInstall)
        #expect(candidate.feed.absoluteString == files[0])
        #expect(candidate.archive.absoluteString == files[1])
        #expect(candidate.page.absoluteString == base + "tag/" + tag)
    }

    @Test func equalAndAheadOnlyLookUpTheVersion() async throws {
        for version in ["1.10.0", "2.0.0"] {
            let result = try await Release.check(installed: version) { url in
                #expect(url == Release.latest)
                return response(base + "tag/v1.10.0")
            }
            #expect(result == (version == "2.0.0" ? .ahead : .current))
        }
    }

    @Test func rejectUnexpectedRedirectsAndUnstableVersions() async {
        let invalid = [
            "v2.0.0-rc.1", "v2.0.0/file", "latest", "v2..9", "v2.1.0?x=1", "v2.1.0#test", "v2.1.-1", "v2.01.0",
        ]
        let pages =
            invalid.map { base + "tag/" + $0 } + [
                "https://github.com/Other/Kumo/releases/tag/v2.0.0", "https://github.com/login",
                "https://example.com/DrinkaiLee/Kumo/releases/tag/v2.0.0", base + "latest",
            ]
        for page in pages {
            await #expect(throws: Release.Failure.invalidRelease) {
                try await Release.check(installed: "1.5.0") { _ in response(page) }
            }
        }
    }

    @Test func incompleteReleaseStillOffersItsOwnPage() async throws {
        let cdn = "https://release-assets.githubusercontent.com/asset"
        for bad in [
            response(cdn, status: 404), response(cdn, fields: ["Content-Length": "0"]),
            response("https://github.com/login"), response("http://example.com/file"),
        ] {
            for ext in ["xml", "zip"] {
                let result = try await Release.check(installed: "1.5.0") { url in
                    if url == Release.latest { return response(base + "tag/v1.6.0") }
                    return url.pathExtension == ext ? bad : response(url.absoluteString)
                }
                guard case .newer(let release) = result else {
                    Issue.record("Missing manual download")
                    return
                }
                #expect(!release.supportsInstall)
                #expect(release.page.absoluteString == base + "tag/v1.6.0")
            }
        }
    }

    @Test func distinguishesRateLimitFromOtherFailures() async {
        let headers = ["X-RateLimit-Remaining": "0", "X-RateLimit-Reset": "1797844505"]
        await #expect(throws: Release.Failure.rateLimited(Date(timeIntervalSince1970: 1_797_844_505))) {
            try await Release.check(installed: "1.5.0") { _ in response(base, status: 403, fields: headers) }
        }
        await #expect(throws: Release.Failure.rateLimited(nil)) {
            try await Release.check(installed: "1.5.0") { _ in response(base, status: 429) }
        }
        for status in [403, 404, 500] {
            await #expect(throws: Release.Failure.unavailable) {
                try await Release.check(installed: "1.5.0") { _ in response(base, status: status) }
            }
        }
    }

    @Test func distinguishesOfflineCheckFromUnreachableAssets() async throws {
        await #expect(throws: URLError.self) {
            try await Release.check(installed: "1.5.0") { _ in throw URLError(.notConnectedToInternet) }
        }
        let result = try await Release.check(installed: "1.5.0") { url in
            if url == Release.latest { return response(base + "tag/v1.6.0") }
            throw URLError(.timedOut)
        }
        guard case .newer(let release) = result else {
            Issue.record("No release page")
            return
        }
        #expect(!release.supportsInstall)
    }
}
