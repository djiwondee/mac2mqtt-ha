import Foundation

/// Einträge der App im Protokoll des Dienstes, damit alles an einer Stelle steht. Gleiches Format,
/// aber mit dem Namen der App statt mac2mqtt-had. Das Archivieren übernimmt der Dienst.
enum AppLog {
    enum Level: String { case notice = "Notice", warning = "Warning", error = "Error" }

    private static let lock = NSLock()

    static func write(_ message: String, _ level: Level = .notice) {
        let time = Date().ISO8601Format(.init(timeZoneSeparator: .colon, timeZone: .current))
        var buffer = [CChar](repeating: 0, count: 256)
        let host = gethostname(&buffer, buffer.count - 1) == 0
            ? String(decoding: buffer.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self).split(separator: ".").first.map(String.init) ?? "localhost"
            : "localhost"
        let text = message.split(whereSeparator: \.isNewline).joined(separator: " ")
        let line = "\(time) \(host) Mac2MQTT-HA[\(getpid())] <\(level.rawValue)>: \(text)\n"
        lock.lock()
        defer { lock.unlock() }
        // Anhängen mit O_APPEND: Zeilen von App und Dienst geraten nicht durcheinander.
        let fd = open(Paths.logsPath, O_WRONLY | O_APPEND | O_CREAT, 0o644)
        guard fd >= 0 else { return }
        defer { close(fd) }
        _ = line.withCString { Darwin.write(fd, $0, strlen($0)) }
    }
}
