import Testing
@testable import Mac2MQTTCore

@Suite struct AppIdentityTests {
    @Test func betaKeepsAwayFromTheRelease() {
        let release = AppIdentity.release, beta = AppIdentity.beta
        #expect(!release.isBeta && beta.isBeta)
        #expect(release.instanceSuffix == "" && beta.instanceSuffix == "-beta")
        #expect(beta.supportDirectory(home: "/h") != release.supportDirectory(home: "/h"))
        #expect(beta.launchAgentPath(home: "/h") != release.launchAgentPath(home: "/h"))
        #expect(beta.logPath(home: "/h") != release.logPath(home: "/h"))
        #expect(beta.keychainService != release.keychainService)
        #expect(beta.bundleID != release.bundleID && beta.serviceLabel != release.serviceLabel)
    }

    /// Tests and the GitHub release build use the release identity.
    @Test func testsRunAsTheRelease() {
        #expect(AppIdentity.current == .release)
    }
}
