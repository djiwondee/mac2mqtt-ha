import Foundation
import Testing
@testable import Mac2MQTTCore

@Suite struct PermissionStatusTests {
    @Test func roundTripThroughTheFile() throws {
        let directory = NSTemporaryDirectory() + UUID().uuidString
        try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: directory) }
        #expect(PermissionStatus.read(fromDirectory: directory) == nil)
        let status = PermissionStatus(camera: .allowed, accessibility: .notAsked, automation: .denied)
        try status.write(toDirectory: directory)
        #expect(PermissionStatus.read(fromDirectory: directory) == status)
        #expect(PermissionStatus.read(fromDirectory: directory)?.localNetwork == nil)
    }

    @Test func automationResults() {
        #expect(PermissionStatus.automation(osStatus: 0) == .allowed)
        #expect(PermissionStatus.automation(osStatus: -1743) == .denied)
        #expect(PermissionStatus.automation(osStatus: -1744) == .notAsked)
        #expect(PermissionStatus.automation(osStatus: -600) == nil)   // the app is not running
    }

    @Test func cameraIsAskedInAHelper() {
        for event in [CameraPermissionCheck.Event.started, .refresh, .used(succeeded: false)] {
            #expect(CameraPermissionCheck(after: event, cameraEnabled: true) == .askHelper, "\(event)")
        }
        #expect(CameraPermissionCheck(after: .used(succeeded: true), cameraEnabled: true) == .known(.allowed))
    }

    @Test func noCameraCheckWhileTheCameraIsOff() {
        for event in [CameraPermissionCheck.Event.started, .refresh, .used(succeeded: true), .used(succeeded: false)] {
            #expect(CameraPermissionCheck(after: event, cameraEnabled: false) == .keep, "\(event)")
        }
    }

    @Test func cameraHelperAnswers() {
        for state in [PermissionStatus.State.allowed, .denied, .notAsked] {
            #expect(CameraPermissionCheck.state(helperOutput: Data(state.rawValue.utf8)) == state)
            #expect(CameraPermissionCheck.state(helperOutput: Data("\(state.rawValue)\n".utf8)) == state)
        }
        for other in ["", "yes", "allowed denied"] {
            #expect(CameraPermissionCheck.state(helperOutput: Data(other.utf8)) == nil, "\(other)")
        }
    }

    @Test func localNetworkIsCheckedOncePerLoss() {
        var check = LocalNetworkCheck()
        check.connected()
        #expect(check.lost(intended: false, networkAvailable: true) == .probe)
        for _ in 1...3 { #expect(check.lost(intended: false, networkAvailable: true) == .keep) }
        check.connected()
        #expect(check.lost(intended: false, networkAvailable: true) == .probe)
    }

    @Test func localNetworkIsCheckedWhenTheFirstConnectionFails() {
        var check = LocalNetworkCheck()
        #expect(check.lost(intended: false, networkAvailable: true) == .probe)
    }

    @Test func localNetworkCheckWaitsForTheNetwork() {
        var check = LocalNetworkCheck()
        check.connected()
        #expect(check.lost(intended: false, networkAvailable: false) == .forget)
        #expect(check.lost(intended: false, networkAvailable: true) == .probe)
    }

    @Test func noLocalNetworkCheckForSleepOrQuit() {
        var check = LocalNetworkCheck()
        check.connected()
        #expect(check.lost(intended: true, networkAvailable: true) == .keep)
        #expect(check.lost(intended: false, networkAvailable: true) == .probe)
    }

    @Test func onlyMacOSDecidesThatTheLocalNetworkIsDenied() {
        #expect(LocalNetworkCheck.state(denied: true) == .denied)
        #expect(LocalNetworkCheck.state(denied: false) == nil)
    }

    @Test func eachConnectionOutdatesEarlierAnswers() {
        var check = LocalNetworkCheck()
        let before = check.connections
        check.connected()
        #expect(check.connections != before)
    }

    @Test func localNetworkAddresses() {
        for local in ["192.168.1.20", "10.0.0.5", "172.16.0.1", "172.31.255.1", "169.254.3.4", "fe80::1%en0", "fd12::4", "::ffff:192.168.0.2"] {
            #expect(IPAddress.isLocalNetwork(local), "\(local)")
        }
        for other in ["127.0.0.1", "::1", "8.8.8.8", "172.32.0.1", "2a00:1450::1", "broker.example.com", ""] {
            #expect(!IPAddress.isLocalNetwork(other), "\(other)")
        }
    }
}
