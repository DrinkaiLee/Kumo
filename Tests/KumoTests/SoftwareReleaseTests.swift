import AtlasCore
import Foundation
import Testing

struct SoftwareReleaseTests {
    private func response(
        _ tag: String, prerelease: Bool = false, draft: Bool = false,
        feed: String = "uploaded", cpu: String = "arm64", bytes: Int = 100
    ) throws -> Data {
        try JSONSerialization.data(withJSONObject: [
            "tag_name": tag, "prerelease": prerelease, "draft": draft,
            "assets": [
                ["name": "appcast.xml", "state": feed, "size": 1024],
                ["name": "Kumo-\(tag)-macOS-\(cpu).zip", "state": "uploaded", "size": bytes],
            ],
        ])
    }

    @Test func versionOrderingAndReleaseURLs() throws {
        let data = try response("v1.10.0")
        #expect(try SoftwareRelease.compare(data, installed: "1.10.0") == .current)
        #expect(try SoftwareRelease.compare(data, installed: "2.0.0") == .ahead)
        guard case .newer(let candidate) = try SoftwareRelease.compare(data, installed: "1.9.9") else {
            Issue.record("Missing stable release")
            return
        }
        #expect(candidate.supportsInstall)
        let base = "https://github.com/DrinkaiLee/Kumo/releases/"
        #expect(candidate.feed.absoluteString == base + "download/v1.10.0/appcast.xml")
        #expect(candidate.archive.absoluteString == base + "download/v1.10.0/Kumo-v1.10.0-macOS-arm64.zip")
        #expect(candidate.page.absoluteString == base + "tag/v1.10.0")
    }

    @Test func rejectUnstableAndMalformedVersions() throws {
        for data in try [
            response("v2.0.0", prerelease: true), response("v2.0.0", draft: true),
            response("v2.0.0-rc.1"), response("v2.0../other"), response("latest"), response("v2..9"),
            response("v2.1.0?x=1"), response("v2.1.-1"), Data("{}".utf8)
        ] {
            #expect(throws: (any Error).self) { try SoftwareRelease.compare(data, installed: "1.4.0") }
        }
    }

    @Test func oldAndIncompleteAssetsNeverTriggerInstallation() throws {
        for data in try [
            response("v2.0.0", feed: "starter"), response("v2.0.0", cpu: "x86_64"),
            response("v2.0.0", bytes: 0)
        ] {
            guard case .newer(let candidate) = try SoftwareRelease.compare(data, installed: "1.4.0") else {
                Issue.record("Missing manual release link")
                return
            }
            #expect(!candidate.supportsInstall)
        }
    }
}
