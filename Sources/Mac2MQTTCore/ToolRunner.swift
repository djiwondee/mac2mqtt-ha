import Foundation

/// Runs a command line tool of macOS with a time limit, in English, and reads both of its outputs.
/// Never through a shell, so arguments are never interpreted.
public struct ToolRunner: Sendable {
    public struct Result: Equatable, Sendable {
        public let status: Int32
        public let output: String
        public let errors: String
    }

    public enum Failure: Error, Equatable {
        case timedOut
    }

    private final class Output: @unchecked Sendable {
        var data = Data()
    }

    public static func run(_ path: String, _ arguments: [String], timeout: TimeInterval) throws -> Result {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.environment = ProcessInfo.processInfo.environment.merging(["LANG": "en_US.UTF-8", "LC_ALL": "en_US.UTF-8"]) { $1 }
        process.standardInput = FileHandle.nullDevice
        let pipes = [Pipe(), Pipe()], outputs = [Output(), Output()]
        process.standardOutput = pipes[0]
        process.standardError = pipes[1]
        let finished = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in finished.signal() }
        try process.run()

        // Read while it runs: a full pipe would block the tool.
        let reading = DispatchGroup()
        for (pipe, output) in zip(pipes, outputs) {
            let handle = pipe.fileHandleForReading
            // A thread of its own: the shared queues can be busy with callers that wait for exactly this.
            reading.enter()
            Thread.detachNewThread {
                output.data = handle.readDataToEndOfFile()
                reading.leave()
            }
        }
        guard finished.wait(timeout: .now() + timeout) == .success else {
            process.terminate()
            if finished.wait(timeout: .now() + 2) == .timedOut { kill(process.processIdentifier, SIGKILL) }
            throw Failure.timedOut
        }
        // A child of the tool could keep the pipe open after the tool has ended.
        guard reading.wait(timeout: .now() + 5) == .success else { throw Failure.timedOut }
        return Result(status: process.terminationStatus, output: String(decoding: outputs[0].data, as: UTF8.self),
                      errors: String(decoding: outputs[1].data, as: UTF8.self))
    }
}
