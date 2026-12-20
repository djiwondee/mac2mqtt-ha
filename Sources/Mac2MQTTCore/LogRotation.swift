import Foundation

/// Begrenzt das Protokoll wie `newsyslog` unter macOS (/etc/newsyslog.conf): ab 1000 KB wird es zu
/// „….log.0.bz2“, ältere Archive rücken auf, fünf bleiben. `newsyslog` selbst bräuchte für eigene
/// Dateien einen Eintrag mit Administratorrechten, deshalb erledigt es der Dienst.
public struct LogRotation: Sendable {
    public let path: String
    public let maxBytes: Int
    public let archives: Int

    public init(path: String, maxBytes: Int = 1000 * 1024, archives: Int = 5) {
        self.path = path
        self.maxBytes = maxBytes
        self.archives = archives
    }

    /// Schiebt die Archive weiter und legt das Protokoll als „.0“ ab. Danach fehlt die Datei an ihrem Platz.
    public func rotate() throws {
        let fm = FileManager.default
        for index in (0..<archives).reversed() {
            let plain = "\(path).\(index)", packed = "\(plain).bz2"
            // Liegt noch die unkomprimierte Fassung da, wurde das Packen unterbrochen.
            if fm.fileExists(atPath: plain) { try? fm.removeItem(atPath: packed) }
            for (file, suffix) in [(plain, ""), (packed, ".bz2")] where fm.fileExists(atPath: file) {
                if index == archives - 1 {
                    try fm.removeItem(atPath: file)
                } else {
                    try fm.moveItem(atPath: file, toPath: "\(path).\(index + 1)\(suffix)")
                }
            }
        }
        try fm.moveItem(atPath: path, toPath: "\(path).0")
    }

    /// Packt das neueste Archiv. Scheitert das, bleibt es unkomprimiert liegen.
    public func compressNewest() {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/bzip2")
        process.arguments = ["-f", "\(path).0"]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return }
        process.waitUntilExit()
    }
}
