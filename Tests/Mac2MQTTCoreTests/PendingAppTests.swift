import Foundation
import Testing
@testable import Mac2MQTTCore

@Suite struct PendingAppTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    /// What comes to the front when the Mac is unlocked after so many seconds.
    private func unlocked(_ choices: [String], after seconds: TimeInterval) -> [String?] {
        var pending = PendingApp()
        for name in choices { pending.choose(name, at: now) }
        return [pending.take(at: now + seconds), pending.take(at: now + seconds)]
    }

    @Test func onlyTheLastOneAndOnlyOnce() {
        #expect(unlocked(["Mail", "Safari"], after: 30) == ["Safari", nil])
        #expect(unlocked([], after: 0) == [nil, nil])
    }

    @Test func notAfterTenMinutes() {
        #expect(unlocked(["Mail"], after: 600) == ["Mail", nil])
        #expect(unlocked(["Mail"], after: 601) == [nil, nil])
        #expect(unlocked(["Mail"], after: -5) == [nil, nil])   // the clock was set back
    }
}
