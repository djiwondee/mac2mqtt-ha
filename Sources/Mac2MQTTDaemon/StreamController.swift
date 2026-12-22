import Foundation
import Mac2MQTTCore
import SystemConfiguration

/// Starts and ends the stream helper (`CameraStreamHelper`) and passes on what it reports.
/// The service itself holds no camera or network code for the stream.
final class StreamController: @unchecked Sendable {
    /// After a crash the helper is started again this often, then the stream stays off.
    static let maxRestarts = 3
    static let restartDelay: TimeInterval = 5

    /// on, clients: called on the controller's queue whenever one of them changes.
    var onChange: (@Sendable (Bool, Int) -> Void)?

    private let queue = DispatchQueue(label: "mac2mqtt-had.stream")
    private var process: Process?
    private var input: FileHandle?
    private var launch: StreamLaunch?
    private var wantedOn = false
    private var restarts = 0
    private var outputBuffer = Data()
    private var clientCount = 0
    var isOn: Bool { queue.sync { wantedOn } }
    var clients: Int { queue.sync { clientCount } }

    /// `<LocalHostName>.local`, the name Bonjour announces for this Mac; else the computer name.
    static func localHost(fallback: String) -> String {
        if let name = SCDynamicStoreCopyLocalHostName(nil) as String?, !name.isEmpty { return "\(name).local" }
        return fallback
    }

    func start(_ launch: StreamLaunch) throws {
        try queue.sync {
            guard !wantedOn else { return }
            self.launch = launch
            restarts = 0
            try spawn()
            wantedOn = true
            report()
        }
    }

    /// - Parameter reason: for the log, e.g. "sleep".
    func stop(reason: String) {
        queue.sync {
            guard wantedOn else { return }
            wantedOn = false
            terminate()
            logMessage("Camera stream off (\(reason))")
            report()
        }
    }

    private func spawn() throws {
        guard let launch, let executable = Bundle.main.executableURL else { throw ShellError.failed("own program file not found") }
        let process = Process()
        process.executableURL = executable
        process.arguments = [CameraStreamHelper.argument]
        let stdin = Pipe(), stdout = Pipe()
        process.standardInput = stdin
        process.standardOutput = stdout
        process.standardError = FileHandle.nullDevice   // system libraries write noise there
        stdout.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard let self else { return }
            self.queue.async { self.consume(data) }
        }
        process.terminationHandler = { [weak self] ended in
            guard let self else { return }
            self.queue.async { self.ended(ended) }
        }
        try process.run()
        // Settings and password as one line through the pipe, not as arguments. The pipe stays open while the
        // helper runs: if this service ends in any way, the helper sees the pipe close and ends too.
        try stdin.fileHandleForWriting.write(contentsOf: try JSONEncoder().encode(launch) + Data([0x0A]))
        self.process = process
        self.input = stdin.fileHandleForWriting
        logMessage("Camera stream helper started (pid \(process.processIdentifier))")
    }

    private func terminate() {
        guard let process else { return }
        self.process = nil
        process.terminationHandler = nil
        (process.standardOutput as? Pipe)?.fileHandleForReading.readabilityHandler = nil
        try? input?.close()
        input = nil
        if process.isRunning { process.terminate() }
        clientCount = 0
    }

    private func consume(_ data: Data) {
        guard !data.isEmpty else { return }
        outputBuffer.append(data)
        if outputBuffer.count > 65_536 { outputBuffer.removeAll() }   // a helper that never ends its line
        while let newline = outputBuffer.firstIndex(of: 0x0A) {
            let line = String(decoding: outputBuffer[outputBuffer.startIndex..<newline], as: UTF8.self)
            outputBuffer.removeSubrange(outputBuffer.startIndex...newline)
            switch StreamHelperMessage(line: line) {
            case .ready?:
                break
            case .clients(let count)?:
                clientCount = count
                report()
            case .log(let text)?:
                logMessage(text)
            case .warning(let text)?:
                logMessage(text, .warning)
            case nil:
                logMessage("Camera stream helper: unexpected output", .warning)
            }
        }
    }

    private func ended(_ ended: Process) {
        guard ended === process else { return }
        process = nil
        try? input?.close()
        input = nil
        clientCount = 0
        guard wantedOn else { return }
        if restarts < Self.maxRestarts, ended.terminationReason == .uncaughtSignal || ended.terminationStatus != 1 {
            restarts += 1
            logMessage("Camera stream helper ended unexpectedly (status \(ended.terminationStatus)), restarting in \(Int(Self.restartDelay)) s", .warning)
            report()
            queue.asyncAfter(deadline: .now() + Self.restartDelay) { [weak self] in
                guard let self, self.wantedOn, self.process == nil else { return }
                do { try self.spawn() } catch {
                    logMessage("Camera stream helper could not be started: \(error)", .error)
                    self.wantedOn = false
                    self.report()
                }
            }
            return
        }
        // Status 1: the helper gave up on purpose and said why (no camera, port taken, no permission).
        logMessage("Camera stream off: the helper ended", .warning)
        wantedOn = false
        report()
    }

    private func report() {
        onChange?(wantedOn, clientCount)
    }
}
