import Foundation

/// Runs a program that may take minutes, with a time limit and a way to stop it early. Its output goes
/// nowhere: it can be private or large, and nobody needs it. Never through a shell.
public final class CancellableProcess: @unchecked Sendable {
    public enum Outcome: Equatable, Sendable {
        case exited(Int32), timedOut, cancelled
    }

    private let process = Process()
    private let input: Data?
    private let lock = NSLock()
    private var ended = false
    private var cancelled = false
    /// Signalled when the program has ended and when somebody wants it to end.
    private let event = DispatchSemaphore(value: 0)

    /// - Parameter input: for the standard input, a few kilobytes at most, so that it fits into the pipe.
    public init(_ path: String, _ arguments: [String], input: String? = nil) {
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        self.input = input.map { Data($0.utf8) }
    }

    /// Blocks until the program has ended. Call it once.
    public func run(timeout: TimeInterval) throws -> Outcome {
        process.terminationHandler = { [self] _ in
            lock.withLock { ended = true }
            event.signal()
        }
        let pipe = input.map { _ in Pipe() }
        process.standardInput = pipe ?? FileHandle.nullDevice
        let started = try lock.withLock {
            if !cancelled { try process.run() }
            return !cancelled
        }
        guard started else { return .cancelled }
        if let pipe, let input {
            // A program that has ended without reading must not end the service with SIGPIPE.
            _ = fcntl(pipe.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
            try? pipe.fileHandleForWriting.write(contentsOf: input)
            try? pipe.fileHandleForWriting.close()
        }

        let inTime = event.wait(timeout: .now() + timeout) == .success
        if !lock.withLock({ ended }) { stop() }
        if lock.withLock({ cancelled }) { return .cancelled }
        return inTime ? .exited(process.terminationStatus) : .timedOut
    }

    /// From any thread, also before `run` and more than once.
    public func cancel() {
        lock.withLock {
            guard !ended, !cancelled else { return }
            cancelled = true
            // Right here and not in `run`: the service may be about to exit.
            if process.isRunning { process.terminate() }
        }
        event.signal()
    }

    private func stop() {
        process.terminate()
        let deadline = Date().addingTimeInterval(2)
        while !lock.withLock({ ended }), Date() < deadline { usleep(50_000) }
        if !lock.withLock({ ended }) { kill(process.processIdentifier, SIGKILL) }
        process.waitUntilExit()
    }
}
