import Foundation
import Mac2MQTTCore

/// Has the app take a picture of the screen, on a queue of its own so that other commands never wait for it.
///
/// The app is started with `open`: as a plain child process it would count as part of the service, which has no
/// permission to record the screen. It works the same whether the app is already running or not.
final class ScreenshotTaker: @unchecked Sendable {
    private let queue = DispatchQueue(label: "mac2mqtt-had.screenshot", qos: .userInitiated)
    private let lock = NSLock()
    private var gate = ScreenshotGate()
    private let onResult: (ScreenshotAnswer) -> Void

    init(onResult: @escaping (ScreenshotAnswer) -> Void) { self.onResult = onResult }

    /// Returns at once.
    func take() throws {
        try lock.withLock { try gate.begin(at: Date()) }
        queue.async { [self] in
            let started = Date()
            var answer: ScreenshotAnswer, detail = ""
            do { answer = try capture() } catch {
                answer = ScreenshotAnswer(.failed)
                detail = ": \(error)"
            }
            // The app has checked too, but the picture is only sent if the screen is still unlocked now.
            if answer.result == .succeeded, let obstacle = Screenshot.currentObstacle() { answer = ScreenshotAnswer(obstacle) }
            lock.withLock { gate.end() }
            if answer.result == .succeeded {
                logMessage("Screenshot taken (\(answer.jpeg.count / 1000) KB, \(String(format: "%.1f", Date().timeIntervalSince(started))) s)")
            } else {
                logMessage("No screenshot: \(answer.result.logText)\(detail)", .warning)
            }
            onResult(answer)
        }
    }

    private func capture() throws -> ScreenshotAnswer {
        if let obstacle = Screenshot.currentObstacle() { return ScreenshotAnswer(obstacle) }
        guard let app = AppLocation.read(fromDirectory: supportDir), FileManager.default.fileExists(atPath: app) else {
            throw ShellError.failed("the app was not found, open it once")
        }
        let deadline = Date().addingTimeInterval(Screenshot.timeLimit)
        return try LocalSocket.listening { socket, path in
            _ = try runProcess("/usr/bin/open", ["-n", "-g", "-j", app, "--args", Screenshot.argument, path])
            let data = try socket.accept(until: deadline).readAll(maxLength: ScreenshotAnswer.maxLength, until: deadline)
            guard let answer = ScreenshotAnswer(data: data) else { throw ShellError.failed("the app gave no usable answer") }
            return answer
        }
    }
}

private extension Screenshot.Result {
    var logText: String {
        switch self {
        case .ready, .succeeded: rawValue
        case .locked: "the screen is locked"
        case .displayOff: "the display is off"
        case .notAllowed: "the app may not record the screen, see System Settings > Privacy & Security"
        case .failed: "failed"
        }
    }
}
