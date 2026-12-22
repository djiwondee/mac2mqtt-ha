import Testing
@testable import Mac2MQTTCore

@Suite struct WakeReasonTests {
    @Test func networkAndDeviceWakesCount() {
        #expect(WakeReason.cameFromOutside(reason: "XHC2 XHC1", type: nil))          // seen for a magic packet on an iMac
        #expect(WakeReason.cameFromOutside(reason: "GIGE", type: ""))
        #expect(WakeReason.cameFromOutside(reason: "EC.LidOpen", type: "UserActivity Assertion"))
    }

    /// Seen on a MacBook 12 seconds after it went to sleep; Home Assistant then took it for online.
    @Test func aTypeLeftOverFromTheLastWakeDoesNot() {
        #expect(!WakeReason.cameFromOutside(reason: nil, type: "UserActivity Assertion"))
        #expect(!WakeReason.cameFromOutside(reason: "", type: "UserActivity Assertion"))
    }

    @Test func timedWakesDoNot() {
        #expect(!WakeReason.cameFromOutside(reason: "RTC (Maintenance)", type: nil))
        #expect(!WakeReason.cameFromOutside(reason: "EC.SleepTimer (SleepTimer)", type: nil))
        #expect(!WakeReason.cameFromOutside(reason: "XHC1", type: "Maintenance"))
        #expect(!WakeReason.cameFromOutside(reason: nil, type: "SleepService"))
        #expect(!WakeReason.cameFromOutside(reason: nil, type: nil))
        #expect(!WakeReason.cameFromOutside(reason: "smc.sysState.Wake(0x70070000) wifibt SMC.OutboxNotEmpty", type: nil))
        #expect(!WakeReason.cameFromOutside(reason: " ", type: ""))
    }
}
