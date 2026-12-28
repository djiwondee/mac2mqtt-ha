import Foundation
import Testing
import Yams
@testable import Mac2MQTTCore

private let idA = "0A1B2C3D-0000-4000-8000-00000000000A", idB = "0A1B2C3D-0000-4000-8000-00000000000B"
private let lamp = Shortcut(id: idA, name: "Lamp"), note = Shortcut(id: idB, name: "Note", input: true)

private func features(_ shortcuts: [Shortcut]) -> Features {
    var features = Features()
    features.shortcuts = shortcuts
    return features
}

private func discovery(_ shortcuts: [Shortcut], language: Language = .english) -> Discovery {
    Discovery(device: .init(id: "abc", name: "m", model: "Mac14,2", osVersion: "15.8", suggestedArea: nil),
              baseTopic: "mac2mqtt/m", prefix: "homeassistant", version: "2.7", features: features(shortcuts), language: language)
}

private func parse(_ name: String, _ payload: String, _ list: [Shortcut] = [lamp, note]) throws -> Command {
    try Command.parse(name: name, payload: payload, features: features(list))
}

@Suite struct ShortcutTests {
    @Test func readsTheList() {
        let list = [Shortcut](listing: """
        Lamp (\(idA))
        Report (weekly) (v2) (\(idB))
        No identifier
        Wrong (0A1B2C3D)
        (\(idA.lowercased()))

        """)
        #expect(list == [Shortcut(id: idA, name: "Lamp"), Shortcut(id: idB, name: "Report (weekly) (v2)"),
                         Shortcut(id: idA.lowercased(), name: "")])
        #expect(list[2].title == idA.lowercased())
        #expect([Shortcut](listing: "").isEmpty)
    }

    @Test func namesFollowTheShortcutsApp() {
        let current = [Shortcut(id: idA.lowercased(), name: "Desk lamp")]
        #expect([lamp, note].renamed(after: current) == [Shortcut(id: idA, name: "Desk lamp"), note])
        #expect(lamp.key == Shortcut(id: idA.lowercased(), name: "Desk lamp").key)
    }

    @Test func theSettingsShowAllowedOnesFirst() {
        let zoo = Shortcut(id: UUID().uuidString, name: "Zoo"), attic = Shortcut(id: UUID().uuidString, name: "attic")
        let rows = ShortcutChoice.all(allowed: [note, lamp], available: [zoo, Shortcut(id: idA.lowercased(), name: "Desk lamp"), attic])
        #expect(rows.map(\.shortcut.title) == ["Desk lamp", "Note", "attic", "Zoo"])
        #expect(rows.map(\.allowed) == [true, true, false, false])
        #expect(rows.map(\.missing) == [false, true, false, false])
        #expect(rows.allowed == [Shortcut(id: idA, name: "Desk lamp"), note])
        // Not readable: nothing is called missing.
        #expect(ShortcutChoice.all(allowed: [lamp], available: nil) == [.init(shortcut: lamp, allowed: true, missing: false)])
    }

    @Test func theSearchIgnoresCaseAndAccents() {
        let row = ShortcutChoice(shortcut: .init(id: idA, name: "mac2MQTT Büro (Licht)"), allowed: true, missing: false)
        for search in ["", "  ", "MAC2mqtt", "buro", "BÜRO", "(licht", " Licht "] { #expect(row.matches(search), "\(search)") }
        for search in ["Lampe", "mac2MQTT Licht", ".*"] { #expect(!row.matches(search), "\(search)") }
    }

    @Test func settingIsOffByDefaultAndSurvivesSaving() throws {
        let yaml = "computerName: m\nmqtt: {host: h, port: 1883, useTLS: false, keepAliveSeconds: 30}\ntopics: {base: mac2mqtt}\n"
        #expect(try YAMLDecoder().decode(AppConfig.self, from: yaml).allowedShortcuts.isEmpty)
        let config = try YAMLDecoder().decode(AppConfig.self, from: yaml
            + "shortcuts: [{id: \(idA), name: Lamp}, {id: Lamp}, {id: \(idA.lowercased())}, {id: \(idB), name: Note, input: true}]\n")
        #expect(config.allowedShortcuts == [lamp, note])
        #expect(try YAMLDecoder().decode(AppConfig.self, from: try YAMLEncoder().encode(config)) == config)
        let summary = config.logSummary(hasPassword: false)
        #expect(summary.contains("shortcuts 2") && !summary.contains("Lamp"))
    }

    @Test func onlyListedIdentifiersAreAccepted() throws {
        #expect(try parse("shortcut/\(idA.lowercased())", "run") == .shortcut(.init(shortcut: lamp)))
        #expect(try parse("shortcut/\(idB)", " Buy milk ") == .shortcut(.init(shortcut: note, text: "Buy milk")))
        for (name, payload) in [("shortcut/\(idA)", "Lamp"), ("shortcut/\(idA)", ""), ("shortcut/\(idB)", " "), ("shortcut/Lamp", "run"),
                                ("shortcut/", "run"), ("shortcut", "run"), ("shortcut/\(UUID().uuidString)", "run"),
                                ("shortcut/\(idB)", String(repeating: "a", count: Command.maxTextLength + 1))] {
            #expect(throws: Command.Rejected.self, "\(name)") { try parse(name, payload) }
        }
        #expect(throws: Command.Rejected.self) { try parse("shortcut/\(idA)", "run", []) }
    }

    @Test func theTextStaysOutOfTheLogAndOfTheArguments() throws {
        let command = try parse("shortcut/\(idB)", "secret")
        #expect(command.logText == "shortcut Note (6 characters)")
        #expect(ShortcutRequest(shortcut: note, text: "--secret").arguments == ["run", idB, "--input-path", "-"])
        #expect(ShortcutRequest(shortcut: lamp).arguments == ["run", idA])
    }

    @Test func entitiesMatchTheCommands() throws {
        for language in Language.allCases {
            let all = discovery([lamp, note], language: language).components
            let button = try #require(all["shortcut_\(idA.lowercased())"]), notify = try #require(all["shortcut_text_\(idB.lowercased())"])
            #expect(button["platform"] as? String == "button" && button["name"] as? String == "Lamp")
            #expect(notify["platform"] as? String == "notify" && notify["name"] as? String == "Note")
            for entity in [button, notify] {
                let topic = try #require(entity["command_topic"] as? String)
                let name = String(topic.dropFirst("mac2mqtt/m/command/".count))
                let command = try parse(name, entity["payload_press"] as? String ?? "text")
                guard case .shortcut = command else { Issue.record("\(name) is no shortcut"); continue }
            }
            let last = try #require(all["last_shortcut"]), options = try #require(last["options"] as? [String])
            #expect(last["name"] as? String == (language == .german ? "Letzter Kurzbefehl" : "Last shortcut"))
            #expect(options.count == ShortcutStatus.State.allCases.count)
            #expect(options == ShortcutStatus.State.allCases.map(language.name(of:)))
        }
    }

    @Test func shortcutsThatLeftTheListAreRemoved() throws {
        var known = VariableEntities()
        _ = known.remember(discovery([lamp, note]).variableComponents)
        var now = discovery([Shortcut(id: idA, name: "Lamp", input: true)])   // now with text, the other one is gone
        _ = known.remember(now.variableComponents)
        now.announcedBefore = known
        #expect(now.absentComponents[lamp.key] == "button")
        #expect(now.absentComponents[note.key] == "notify")
        #expect(now.components["shortcut_text_\(idA.lowercased())"] != nil)
        #expect(discovery([]).absentComponents["last_shortcut"] == "sensor")
        #expect(discovery([]).components["last_shortcut"] == nil)
    }

    @Test func oneRunsAndFiveWait() throws {
        var queue = ShortcutQueue()
        func request(_ text: String) -> ShortcutRequest { .init(shortcut: note, text: text) }
        let first = try queue.add(request("0"))
        #expect(first == request("0"))
        for number in 1...ShortcutQueue.limit {
            let next = try queue.add(request("\(number)"))
            #expect(next == nil)
        }
        #expect(throws: ShortcutQueue.Refusal.duplicate) { try queue.add(request("0")) }
        #expect(throws: ShortcutQueue.Refusal.duplicate) { try queue.add(request("3")) }
        #expect(throws: ShortcutQueue.Refusal.full) { try queue.add(request("6")) }
        for number in 1...ShortcutQueue.limit {
            let next = queue.finish()
            #expect(next == request("\(number)"))
        }
        let end = queue.finish()
        #expect(end == nil)
        let again = try queue.add(request("0"))
        #expect(again == request("0"))
        queue.removeAll()
        #expect(queue == ShortcutQueue())
    }

    @Test func statusIsJSONInBothLanguages() throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(ShortcutStatus(state: .succeeded, name: "Say \"hi\"", startedAt: start, duration: 1.26).payload(language: .english)
            == #"{"duration":1.3,"shortcut":"Say \"hi\"","started_at":"2027-01-15T08:00:00Z","state":"Succeeded"}"#)
        #expect(ShortcutStatus().payload(language: .german) == #"{"duration":null,"shortcut":null,"started_at":null,"state":"Bereit"}"#)
    }
}

@Suite struct CancellableProcessTests {
    @Test func reportsTheExitCode() throws {
        #expect(try CancellableProcess("/usr/bin/true", []).run(timeout: 10) == .exited(0))
        #expect(try CancellableProcess("/bin/sh", ["-c", "exit 3"]).run(timeout: 10) == .exited(3))
        #expect(throws: (any Error).self) { try CancellableProcess("/nowhere", []).run(timeout: 10) }
    }

    @Test func aLongOutputDoesNotBlock() throws {
        #expect(try CancellableProcess("/bin/sh", ["-c", "seq 1 100000; seq 1 100000 >&2"]).run(timeout: 10) == .exited(0))
    }

    @Test func passesTheTextOnTheStandardInput() throws {
        let text = "ä --x $(id)\n" + String(repeating: "€", count: 2000)
        // Compared with a file: Foundation changes "ä" in arguments to two characters.
        let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try Data(text.utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        #expect(try CancellableProcess("/usr/bin/cmp", ["-s", "-", file.path], input: text).run(timeout: 10) == .exited(0))
        #expect(try CancellableProcess("/usr/bin/cmp", ["-s", "-", file.path], input: "other").run(timeout: 10) == .exited(1))
        #expect(try CancellableProcess("/usr/bin/true", [], input: text).run(timeout: 10) == .exited(0))   // ends without reading it
    }

    @Test func stopsAtTheTimeLimitAlsoIfTheProgramRefuses() throws {
        #expect(try CancellableProcess("/bin/sleep", ["20"]).run(timeout: 0.2) == .timedOut)
        let start = Date()
        #expect(try CancellableProcess("/bin/sh", ["-c", "trap '' TERM; while :; do sleep 0.1; done"]).run(timeout: 0.3) == .timedOut)
        #expect(Date().timeIntervalSince(start) < 10)
    }

    @Test func canBeCancelled() throws {
        let early = CancellableProcess("/bin/sleep", ["20"])
        early.cancel()
        #expect(try early.run(timeout: 10) == .cancelled)

        let process = CancellableProcess("/bin/sleep", ["20"])
        Thread.detachNewThread {
            usleep(300_000)
            process.cancel()
            process.cancel()
        }
        let start = Date()
        #expect(try process.run(timeout: 15) == .cancelled)
        #expect(Date().timeIntervalSince(start) < 10)
        process.cancel()
    }
}
