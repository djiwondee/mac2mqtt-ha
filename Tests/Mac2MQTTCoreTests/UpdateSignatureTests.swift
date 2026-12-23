import Foundation
import Security
import Testing
@testable import Mac2MQTTCore

/// Signs small apps with throwaway certificates, so these tests need neither the real key nor any
/// trust settings. The tools get their own HOME, so the user's keychain search list stays as it is.
@Suite struct UpdateSignatureTests {
    private static let identifier = AppIdentity.current.bundleID

    @Test func acceptsAnAppSignedWithAPinnedCertificate() throws {
        let bench = try Bench()
        let app = try bench.makeApp()
        try bench.sign(app, with: bench.ours)
        try UpdateSignature.check(app: app, certificates: [bench.ours])
        // During a certificate change the list holds the old and the new one.
        try UpdateSignature.check(app: app, certificates: [bench.other, bench.ours])
    }

    @Test func rejectsAppsFromOthers() throws {
        let bench = try Bench()
        let app = try bench.makeApp()
        try bench.sign(app, with: "-")
        #expect(throws: UpdateSignature.Failure.notFromThisProject) { try UpdateSignature.check(app: app, certificates: [bench.ours]) }
        try bench.sign(app, with: bench.other)
        #expect(throws: UpdateSignature.Failure.notFromThisProject) { try UpdateSignature.check(app: app, certificates: [bench.ours]) }
        try bench.run("/usr/bin/codesign", ["--remove-signature", app.path])
        #expect(throws: UpdateSignature.Failure.self) { try UpdateSignature.check(app: app, certificates: [bench.ours]) }
    }

    @Test func rejectsAnotherIdentifier() throws {
        let bench = try Bench()
        let app = try bench.makeApp(identifier: "io.github.example.other")
        try bench.sign(app, with: bench.ours)
        #expect(throws: UpdateSignature.Failure.notFromThisProject) { try UpdateSignature.check(app: app, certificates: [bench.ours]) }
    }

    @Test(arguments: ["Contents/Resources/mac2mqtt-had", "Contents/Info.plist", "Contents/MacOS/mac2mqtt-ha"])
    func rejectsAChangedFile(file: String) throws {
        let bench = try Bench()
        let app = try bench.makeApp()
        try bench.sign(app, with: bench.ours)
        let url = app.appending(path: file)
        var data = try Data(contentsOf: url)
        data[data.count / 2] ^= 0xFF
        try data.write(to: url)
        #expect(throws: UpdateSignature.Failure.self) { try UpdateSignature.check(app: app, certificates: [bench.ours]) }
    }

    @Test func rejectsAnAddedFile() throws {
        let bench = try Bench()
        let app = try bench.makeApp()
        try bench.sign(app, with: bench.ours)
        try Data("x".utf8).write(to: app.appending(path: "Contents/Resources/extra"))
        #expect(throws: UpdateSignature.Failure.self) { try UpdateSignature.check(app: app, certificates: [bench.ours]) }
    }

    @Test func rejectsALinkToASignedApp() throws {
        let bench = try Bench()
        let app = try bench.makeApp()
        try bench.sign(app, with: bench.ours)
        let link = bench.folder.appending(path: "Link.app")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: app)
        #expect(throws: UpdateSignature.Failure.notFromThisProject) { try UpdateSignature.check(app: link, certificates: [bench.ours]) }
    }

    @Test func rejectsEverythingWithoutAPinnedCertificate() throws {
        let bench = try Bench()
        let app = try bench.makeApp()
        try bench.sign(app, with: bench.ours)
        #expect(throws: UpdateSignature.Failure.notFromThisProject) { try UpdateSignature.check(app: app, certificates: []) }
        // The throwaway certificate is not the real one.
        #expect(throws: UpdateSignature.Failure.notFromThisProject) { try UpdateSignature.check(app: app) }
    }

    @Test func pinnedFingerprintsAreComplete() {
        #expect(!UpdateSignature.pinnedCertificates.isEmpty)
        for fingerprint in UpdateSignature.pinnedCertificates {
            #expect(fingerprint.count == 40 && fingerprint.allSatisfy(\.isHexDigit))
        }
    }
}

/// A temporary folder with a keychain, two throwaway certificates and an app to sign.
private final class Bench {
    let folder: URL
    private(set) var ours = ""    // SHA-1 fingerprints
    private(set) var other = ""
    private var keychain: String { folder.appending(path: "test.keychain-db").path }

    init() throws {
        folder = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appending(path: "mac2mqtt-signature-\(UUID().uuidString)")
        for name in ["home/Library/Preferences", "home/Library/Keychains"] {
            try FileManager.default.createDirectory(at: folder.appending(path: name), withIntermediateDirectories: true)
        }
        try run("/usr/bin/security", ["create-keychain", "-p", "test", keychain])
        try run("/usr/bin/security", ["set-keychain-settings", keychain])
        try run("/usr/bin/security", ["unlock-keychain", "-p", "test", keychain])
        try run("/usr/bin/security", ["list-keychains", "-d", "user", "-s", keychain])   // only for this HOME
        ours = try makeCertificate("ours")
        other = try makeCertificate("other")
        try run("/usr/bin/security", ["set-key-partition-list", "-S", "apple-tool:,apple:,codesign:", "-s", "-k", "test", keychain])
    }

    deinit { try? FileManager.default.removeItem(at: folder) }

    func makeApp(identifier: String = AppIdentity.current.bundleID) throws -> URL {
        let app = folder.appending(path: "Test.app")
        let fm = FileManager.default
        for name in ["MacOS", "Resources"] {
            try fm.createDirectory(at: app.appending(path: "Contents/\(name)"), withIntermediateDirectories: true)
        }
        for file in ["MacOS/\(AppIdentity.appExecutable)", "Resources/\(AppIdentity.serviceExecutable)"] {
            try fm.copyItem(atPath: "/usr/bin/true", toPath: app.appending(path: "Contents/\(file)").path)
        }
        let info = ["CFBundleIdentifier": identifier, "CFBundleExecutable": AppIdentity.appExecutable, "CFBundlePackageType": "APPL"]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: app.appending(path: "Contents/Info.plist"))
        return app
    }

    func sign(_ app: URL, with identity: String) throws {
        try run("/usr/bin/codesign", ["--force", "--timestamp=none", "--sign", identity, "--keychain", keychain, app.path])
    }

    private func makeCertificate(_ name: String) throws -> String {
        let file = { (suffix: String) in self.folder.appending(path: "\(name).\(suffix)").path }
        try """
        [req]
        distinguished_name = name
        prompt = no
        x509_extensions = extensions
        [name]
        CN = Mac2MQTT-HA throwaway test \(name)
        [extensions]
        basicConstraints = critical, CA:FALSE
        keyUsage = critical, digitalSignature
        extendedKeyUsage = critical, codeSigning
        """.write(toFile: file("cnf"), atomically: true, encoding: .utf8)
        try run("/usr/bin/openssl", ["req", "-x509", "-newkey", "rsa:2048", "-nodes", "-sha256", "-days", "2", "-config", file("cnf"),
                                     "-keyout", file("key"), "-out", file("pem")])
        try run("/usr/bin/openssl", ["pkcs12", "-export", "-inkey", file("key"), "-in", file("pem"), "-out", file("p12"), "-passout", "pass:test"])
        try run("/usr/bin/security", ["import", file("p12"), "-k", keychain, "-P", "test", "-T", "/usr/bin/codesign"])
        let fingerprint = try run("/usr/bin/openssl", ["x509", "-in", file("pem"), "-noout", "-fingerprint", "-sha1"])
        return try #require(fingerprint.split(separator: "=").last).replacingOccurrences(of: ":", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    @discardableResult
    func run(_ tool: String, _ arguments: [String]) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.environment = ["HOME": folder.appending(path: "home").path, "PATH": "/usr/bin:/bin",
                               "TMPDIR": FileManager.default.temporaryDirectory.path]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        try #require(process.terminationStatus == 0, "\(tool): \(output)")
        return output
    }
}
