import Foundation
import Testing
@testable import Mac2MQTTCore

@Suite struct LogRotationTests {
    @Test func keepsOnlyTheNewestArchives() throws {
        let directory = NSTemporaryDirectory() + UUID().uuidString
        let fm = FileManager.default
        try fm.createDirectory(atPath: directory, withIntermediateDirectories: true)
        defer { try? fm.removeItem(atPath: directory) }

        let log = LogRotation(path: "\(directory)/test.log", archives: 3)
        for number in 1...5 {
            try "Lauf \(number)".write(toFile: log.path, atomically: true, encoding: .utf8)
            try log.rotate()
            #expect(!fm.fileExists(atPath: log.path))
            #expect(try String(contentsOfFile: "\(log.path).0", encoding: .utf8) == "Lauf \(number)")
            if number != 4 { log.compressNewest() }   // 4: Packen unterbrochen
        }
        #expect(try fm.contentsOfDirectory(atPath: directory).sorted() == ["test.log.0.bz2", "test.log.1", "test.log.2.bz2"])
        #expect(try String(contentsOfFile: "\(log.path).1", encoding: .utf8) == "Lauf 4")
    }
}
