import Foundation
import Mac2MQTTCore

/// Asks macOS which updates it offers. Never installs anything.
final class SoftwareUpdates: @unchecked Sendable {
    /// Of its own, because a search takes several seconds.
    private let queue = DispatchQueue(label: "mac2mqtt-had.software-updates", qos: .utility)
    private let lock = NSLock()
    private var schedule = UpdateCheckSchedule()
    private let simulated: String?
    private let onResult: (SoftwareUpdateList?) -> Void

    /// - Parameters:
    ///   - simulated: a macOS version to add to the list, to test how Home Assistant shows it.
    ///   - onResult: gets every answer; nil if there was none or it was not understood.
    init(simulated: String?, onResult: @escaping (SoftwareUpdateList?) -> Void) {
        self.simulated = simulated
        self.onResult = onResult
    }

    /// Reads what macOS found in its own daily search, without searching itself.
    func checkIfDue() {
        if lock.withLock({ schedule.startIfDue(at: Date()) }) { check(["--list", "--no-scan"], timeout: 60) }
    }

    /// Searches at Apple, as Software Update does when it is opened.
    func search() throws {
        guard lock.withLock({ schedule.startSearch(at: Date()) }) else {
            throw ShellError.failed("a search is running or was started less than a minute ago")
        }
        check(["--list"], timeout: 180)
    }

    private func check(_ arguments: [String], timeout: TimeInterval) {
        queue.async { [self] in
            var list: SoftwareUpdateList?
            do {
                let answer = try ToolRunner.run("/usr/sbin/softwareupdate", arguments, timeout: timeout)
                list = SoftwareUpdateList(status: answer.status, output: answer.output, errors: answer.errors)
                if let list { logMessage("macOS offers \(list.items.count) update(s)") } else {
                    let text = (answer.output + " " + answer.errors).prefix(300)
                    logMessage("The answer of softwareupdate was not understood (exit code \(answer.status)): \(text)", .warning)
                }
            } catch {
                logMessage("softwareupdate gave no answer: \(error)", .warning)
            }
            lock.withLock { schedule.finish(understood: list != nil, at: Date()) }
            if let simulated {
                logMessage("Simulated update to macOS \(simulated), see softwareUpdates.simulate", .warning)
                list = SoftwareUpdateList(items: (list?.items ?? []) + [.init(title: "macOS \(simulated)", version: simulated)])
            }
            onResult(list)
        }
    }
}
