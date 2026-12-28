import CoreServices
import Foundation
import Mac2MQTTCore

/// Follows Time Machine through `tmutil`, without Full Disk Access. Use only on the given queue.
final class TimeMachine: @unchecked Sendable {
    private static let runningInterval: TimeInterval = 30
    /// Minutes between checks without a backup, in case macOS changes the file in another way one day.
    private static let idleMinutes = 10
    /// Time Machine writes its settings right before and after a backup starts. The service only
    /// learns that the file has changed; reading it would need Full Disk Access.
    static let settingsFile = "/Library/Preferences/com.apple.TimeMachine.plist"

    private let queue: DispatchQueue
    private let onChange: () -> Void
    private var history = BackupHistory.read(fromDirectory: supportDir)
    private var timer: DispatchSourceTimer?
    private var problemLogged = false
    private var idleTicks = 0
    private var fileEvents: FSEventStreamRef?
    private var laterCheck: DispatchWorkItem?
    private(set) var status: BackupStatus?
    var finishedAt: Date? { history.finishedAt }

    init(queue: DispatchQueue, onChange: @escaping () -> Void) {
        self.queue = queue
        self.onChange = onChange
    }

    /// Whether there is a backup disk. Once found it counts until the service restarts, so that a
    /// failed question does not remove the entities.
    private(set) var hasDisk = false
    func lookForDisk() {
        guard !hasDisk, let answer = try? ToolRunner.run("/usr/bin/tmutil", ["destinationinfo", "-X"], timeout: 10) else { return }
        hasDisk = BackupStatus.hasDestination(plist: answer.output) ?? false
        if hasDisk { watchSettingsFile() }
    }

    /// Called once a minute.
    func minuteTick() {
        guard timer == nil else { return }
        idleTicks += 1
        if idleTicks % Self.idleMinutes == 0 { refresh() }
    }

    private func watchSettingsFile(_ path: String = settingsFile) {
        guard fileEvents == nil else { return }
        // The service keeps this object until it ends.
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(), retain: nil, release: nil, copyDescription: nil)
        let changed: FSEventStreamCallback = { _, info, _, _, _, _ in
            guard let info else { return }
            Unmanaged<TimeMachine>.fromOpaque(info).takeUnretainedValue().settingsFileChanged()
        }
        guard let stream = FSEventStreamCreate(nil, changed, &context, [path] as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 2,
                                               UInt32(kFSEventStreamCreateFlagFileEvents)) else { return }
        FSEventStreamSetDispatchQueue(stream, queue)
        FSEventStreamStart(stream)
        fileEvents = stream
    }

    /// The first change comes up to half a minute before the backup counts as running.
    private func settingsFileChanged() {
        refresh()
        guard timer == nil else { return }
        laterCheck?.cancel()
        let check = DispatchWorkItem { [weak self] in self?.refresh() }
        laterCheck = check
        queue.asyncAfter(deadline: .now() + 40, execute: check)
    }

    func refresh() {
        guard hasDisk else { return }
        let answer = try? ToolRunner.run("/usr/bin/tmutil", ["status", "-X"], timeout: 10)
        guard let new = answer.flatMap({ BackupStatus(plist: $0.output) }) else {
            if !problemLogged { logMessage("The state of Time Machine could not be read", .warning) }
            problemLogged = true
            return
        }
        problemLogged = false
        let started = new.running && status?.running != true
        let ended = history.update(running: new.running, at: Date())
        if started { logMessage("Backup is running") }
        if ended {
            logMessage("Backup run ended")
            do { try history.write(toDirectory: supportDir) } catch {
                logMessage("The end of the backup could not be saved: \(error.localizedDescription)", .warning)
            }
        }
        follow(new.running)
        guard new != status || ended else { return }
        status = new
        onChange()
    }

    /// Before sleep. The end of a run that nobody saw has no known time.
    func pause() {
        laterCheck?.cancel()
        follow(false)
        history.pause()
    }

    private func follow(_ running: Bool) {
        guard running != (timer != nil) else { return }
        timer?.cancel()
        timer = nil
        guard running else { return }
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + Self.runningInterval, repeating: Self.runningInterval, leeway: .seconds(3))
        timer.setEventHandler { [weak self] in self?.refresh() }
        timer.resume()
        self.timer = timer
    }
}
