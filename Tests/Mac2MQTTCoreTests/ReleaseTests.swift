import Foundation
import Testing
@testable import Mac2MQTTCore

@Suite struct ReleaseTests {
    private func release(_ tag: String, _ assets: [String], prerelease: Bool = false, draft: Bool = false) -> [String: Any] {
        ["tag_name": tag, "html_url": "https://example.com/\(tag)", "body": NSNull(), "draft": draft, "prerelease": prerelease,
         "assets": assets.map { ["name": $0, "browser_download_url": "https://example.com/\(tag)/\($0)"] }]
    }

    private func newest(_ releases: [[String: Any]], _ architecture: MacArchitecture, beta: Bool = false) throws -> String? {
        try ReleaseInfo.newest(inReleases: JSONSerialization.data(withJSONObject: releases), for: architecture,
                               includePrereleases: beta)?.zipURL.path
    }

    @Test func versionComesFromTheVersionFile() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "../../VERSION").standardized
        #expect(try String(contentsOf: file, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines) == appVersion)
        #expect(AppVersion(appVersion) != nil)
    }

    @Test func versionsAreOrdered() throws {
        let ordered = ["0.9", "0.13", "v0.13.1", "0.14", "1.0-alpha", "1.0-beta", "1.0-beta.2", "1.0-beta.10", "1.0", "1.0.1", "1.10"]
        let versions = try ordered.map { try #require(AppVersion($0)) }
        for (a, b) in zip(versions, versions.dropFirst()) { #expect(a < b && !(b < a)) }
        #expect(AppVersion("1.0") == AppVersion("v1.0.0"))
        #expect(AppVersion("latest") == nil)
    }

    @Test func semanticVersionTagsFollowTheOldOnes() throws {
        let ordered = ["1.1", "2.1b", "2.1b2", "2.1", "v2.2.0-beta.1", "v2.2.0-beta.2", "v2.2.0-beta.10", "v2.2.0", "v2.2.1", "v3.0.0"]
        let versions = try ordered.map { try #require(AppVersion($0)) }
        for (a, b) in zip(versions, versions.dropFirst()) { #expect(a < b && !(b < a)) }
        #expect(try #require(AppVersion("v2.2.0-beta.1")).isPrerelease)
        #expect(try !(#require(AppVersion("v2.2.0")).isPrerelease))
    }

    @Test func eachArchitectureGetsItsOwnFile() throws {
        let both = [release("1.0", ["Mac2MQTT-HA-ARM.zip", "Mac2MQTT-HA-Intel_x64.zip", "Mac2MQTT-HA.zip"])]
        #expect(try newest(both, .arm) == "/1.0/Mac2MQTT-HA-ARM.zip")
        #expect(try newest(both, .intel) == "/1.0/Mac2MQTT-HA-Intel_x64.zip")
    }

    @Test func architecturesMayBeOnDifferentVersions() throws {
        let releases = [release("1.0", ["Mac2MQTT-HA-ARM.zip", "Mac2MQTT-HA-Intel_x64.zip"]), release("1.1", ["Mac2MQTT-HA-ARM.zip"])]
        #expect(try newest(releases, .arm) == "/1.1/Mac2MQTT-HA-ARM.zip")
        #expect(try newest(releases, .intel) == "/1.0/Mac2MQTT-HA-Intel_x64.zip")
        #expect(try newest([release("1.0", ["source.zip"])], .intel) == nil)
    }

    @Test func universalFileServesBoth() throws {
        for architecture in MacArchitecture.allCases {
            #expect(try newest([release("0.14.1", ["Mac2MQTT-HA.zip"])], architecture) == "/0.14.1/Mac2MQTT-HA.zip")
        }
    }

    @Test func prereleasesOnlyOnRequest() throws {
        let file = ["Mac2MQTT-HA-ARM.zip"]
        let releases = [release("1.1-beta", file, prerelease: true), release("1.0", file), release("2.0", file, draft: true)]
        #expect(try newest(releases, .arm) == "/1.0/Mac2MQTT-HA-ARM.zip")
        #expect(try newest(releases, .arm, beta: true) == "/1.1-beta/Mac2MQTT-HA-ARM.zip")
    }
}

@Suite struct ReleaseFeedTests {
    let feed = """
    <?xml version="1.0" encoding="UTF-8"?>
    <feed xmlns="http://www.w3.org/2005/Atom">
      <entry>
        <id>tag:github.com,2008:Repository/1/1.1b</id>
        <title>Mac2MQTT-HA 1.1b</title>
        <content type="html">&lt;p&gt;&lt;strong&gt;New&lt;/strong&gt;&lt;/p&gt;
    &lt;ul&gt;
    &lt;li&gt;Settings &amp;amp; more&lt;/li&gt;
    &lt;/ul&gt;
    &lt;p&gt;&lt;strong&gt;Download&lt;/strong&gt; (macOS 14 or later)&lt;/p&gt;</content>
      </entry>
      <entry>
        <id>tag:github.com,2008:Repository/1/1.0</id>
        <content type="html">&lt;p&gt;First&lt;/p&gt;</content>
      </entry>
    </feed>
    """

    @Test func findsTheNewestReleaseWithoutTheAPI() throws {
        let beta = try #require(ReleaseInfo.newest(inAtomFeed: Data(feed.utf8), repo: "o/r", for: .arm, includePrereleases: true))
        #expect(beta.version == "1.1b")
        #expect(beta.zipURL.absoluteString == "https://github.com/o/r/releases/download/1.1b/Mac2MQTT-HA-ARM.zip")
        #expect(ReleaseNotes.blocks(beta.notes) == [.heading("New"), .bullet("Settings & more")])
        let final = ReleaseInfo.newest(inAtomFeed: Data(feed.utf8), repo: "o/r", for: .intel, includePrereleases: false)
        #expect(final?.version == "1.0")
    }

    @Test func betasAreOfferedByChoiceOrWhileABetaRuns() {
        #expect(AppVersion.offersBetas(choice: nil, current: "2.1b"))
        #expect(!AppVersion.offersBetas(choice: nil, current: "1.1"))
        #expect(AppVersion.offersBetas(choice: true, current: "1.1"))
        #expect(!AppVersion.offersBetas(choice: false, current: "2.1b"))
    }
}
