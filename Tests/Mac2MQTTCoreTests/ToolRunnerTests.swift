import Foundation
import Testing
@testable import Mac2MQTTCore

@Suite struct ToolRunnerTests {
    @Test func readsBothOutputsInEnglish() throws {
        let result = try ToolRunner.run("/bin/sh", ["-c", "echo $LANG; echo problem >&2; exit 3"], timeout: 10)
        #expect(result == .init(status: 3, output: "en_US.UTF-8\n", errors: "problem\n"))
    }

    @Test func aLongOutputDoesNotBlock() throws {
        #expect(try ToolRunner.run("/usr/bin/seq", ["1", "50000"], timeout: 10).output.count > 200_000)
    }

    @Test func stopsAtTheTimeLimit() {
        #expect(throws: ToolRunner.Failure.timedOut) { try ToolRunner.run("/bin/sleep", ["20"], timeout: 0.2) }
    }
}
