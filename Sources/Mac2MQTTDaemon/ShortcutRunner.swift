import Foundation
import Mac2MQTTCore

/// Runs shortcuts one after the other on a queue of its own, so that volume and other commands never wait for one.
final class ShortcutRunner: @unchecked Sendable {
    private static let tool = "/usr/bin/shortcuts"
    private static let timeLimit: TimeInterval = 600

    private let queue = DispatchQueue(label: "mac2mqtt-had.shortcuts", qos: .userInitiated)
    private let lock = NSLock()
    private var requests = ShortcutQueue()
    private var current: (process: CancellableProcess, status: ShortcutStatus)?
    /// Called in the order of the changes, with the lock held: only pass it on.
    private let onChange: (ShortcutStatus) -> Void

    init(onChange: @escaping (ShortcutStatus) -> Void) { self.onChange = onChange }

    /// The shortcuts of this user with their present names; nil if macOS gave no answer.
    static func list() -> [Shortcut]? {
        guard let answer = try? ToolRunner.run(tool, ["list", "--show-identifiers"], timeout: 10), answer.status == 0 else { return nil }
        return [Shortcut](listing: answer.output)
    }

    /// Returns at once, also if the shortcut has to wait.
    func run(_ request: ShortcutRequest) throws {
        try lock.withLock {
            if let next = try requests.add(request) { start(next) }
        }
    }

    /// Before sleep and when the service ends. Whatever waits is forgotten: nobody expects it hours later.
    func cancelAll(reason: String) {
        lock.withLock {
            let waiting = requests.waiting.count
            requests.removeAll()
            guard let (process, status) = current else { return }
            current = nil
            process.cancel()
            finish(status, .cancelled, "\(reason)\(waiting > 0 ? ", \(waiting) waiting dropped" : "")")
        }
    }

    /// Only with the lock held.
    private func start(_ request: ShortcutRequest) {
        let process = CancellableProcess(Self.tool, request.arguments, input: request.text)
        let status = ShortcutStatus(state: .running, name: request.shortcut.title, startedAt: Date())
        current = (process, status)
        onChange(status)
        queue.async { [self] in
            let outcome = Result { try process.run(timeout: Self.timeLimit) }
            lock.withLock {
                // Cancelled, and already reported.
                guard current?.process === process else { return }
                current = nil
                switch outcome {
                case .success(.exited(0)): finish(status, .succeeded, nil)
                case .success(.exited(let code)): finish(status, .failed, "exit code \(code)")
                case .success(.timedOut): finish(status, .cancelled, "time limit of \(Int(Self.timeLimit / 60)) minutes")
                case .success(.cancelled): finish(status, .cancelled, nil)
                case .failure(let error): finish(status, .failed, error.localizedDescription)
                }
                if let next = requests.finish() { start(next) }
            }
        }
    }

    /// Only with the lock held.
    private func finish(_ started: ShortcutStatus, _ state: ShortcutStatus.State, _ detail: String?) {
        var status = started
        status.state = state
        status.duration = status.startedAt.map { max(0, Date().timeIntervalSince($0)) }
        let time = String(format: "%.1f s", status.duration ?? 0)
        logMessage("Shortcut \(state.rawValue): \(status.name ?? "") (\(time)\(detail.map { ", \($0)" } ?? ""))", state == .succeeded ? .notice : .warning)
        onChange(status)
    }
}
