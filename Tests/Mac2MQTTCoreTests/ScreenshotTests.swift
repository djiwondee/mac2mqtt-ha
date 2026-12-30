import Foundation
import Testing
import Yams
@testable import Mac2MQTTCore

@Suite struct ScreenshotTests {
    private func discovery(on: Bool, _ language: Language = .german) -> Discovery {
        var features = Features()
        features.screenshot = on
        return Discovery(device: .init(id: "abc", name: "m", model: "Mac14,2", osVersion: "15.8", suggestedArea: nil),
                         baseTopic: "b/m", prefix: "homeassistant", version: "1", features: features, language: language)
    }

    @Test func entities() throws {
        let all = discovery(on: true).components
        let image = try #require(all["screenshot"]), button = try #require(all["take_screenshot"]), last = try #require(all["last_screenshot"])
        #expect(image["platform"] as? String == "image" && image["image_topic"] as? String == "b/m/status/screenshot")
        #expect(image["content_type"] as? String == "image/jpeg" && image["image_encoding"] == nil)
        #expect(button["platform"] as? String == "button" && button["name"] as? String == "Screenshot aufnehmen")
        #expect(button["command_topic"] as? String == "b/m/command/screenshot" && button["payload_press"] as? String == "screenshot")
        #expect(last["options"] as? [String] == ["Bereit", "Erfolgreich", "Gesperrt", "Display aus", "Kein Fenster", "Keine Berechtigung", "Fehlgeschlagen"])
    }

    @Test func offByDefaultAndRemovedAgain() throws {
        let off = discovery(on: false)
        #expect(Screenshot.keys.allSatisfy { off.components[$0] == nil })
        let root = try #require(try JSONSerialization.jsonObject(with: Data(off.payload(removingAbsent: true).utf8)) as? [String: Any])
        let removing = try #require(root["components"] as? [String: Any])
        for (key, platform) in ["screenshot": "image", "take_screenshot": "button", "last_screenshot": "sensor"] {
            #expect(removing[key] as? [String: String] == ["platform": platform])
        }
    }

    @Test func settingAndCommand() throws {
        let minimal = "computerName: m\nmqtt: {host: h, port: 1883, useTLS: false, keepAliveSeconds: 30}\ntopics: {base: b}\n"
        let off = try YAMLDecoder().decode(AppConfig.self, from: minimal), on = try YAMLDecoder().decode(AppConfig.self, from: minimal + "screenshot: {enabled: true}\n")
        func parse(_ config: AppConfig, _ payload: String) throws -> Command {
            try Command.parse(name: "screenshot", payload: payload, features: Features(config: config, hasBattery: false, hasBrightness: false, screenSavers: []))
        }
        #expect(!off.screenshotEnabled && on.screenshotEnabled)
        #expect(try parse(on, "screenshot") == .screenshot)
        #expect(try YAMLDecoder().decode(AppConfig.self, from: try YAMLEncoder().encode(on)) == on)
        #expect(throws: Command.Rejected.self) { try parse(off, "screenshot") }
        for payload in ["", "snapshot", "/tmp/x.jpg"] { #expect(throws: Command.Rejected.self) { try parse(on, payload) } }
    }

    @Test func areaIsNeverGuessed() throws {
        func area(_ yaml: String) throws -> AppConfig {
            try YAMLDecoder().decode(AppConfig.self, from: "computerName: m\nmqtt: {host: h, port: 1883, useTLS: false, keepAliveSeconds: 30}\ntopics: {base: b}\nscreenshot: {enabled: true\(yaml)}\n")
        }
        #expect(try area("").screenshotArea == .screen)
        for known in Screenshot.Area.allCases { #expect(try area(", area: \(known.rawValue)").screenshotArea == known) }
        for wrong in ["frontapp", "''", "5", "all"] { #expect(try area(", area: \(wrong)").screenshotArea == nil, "\(wrong)") }
        #expect(try area(", area: allowedApps, apps: [' com.apple.iCal ', '']").screenshotApps == ["com.apple.iCal"])
        #expect(try area(", area: nope").logSummary(hasPassword: false).contains("screenshot on (unknown area)"))
    }

    @Test func frontWindowIsANormalOneOfThatApp() {
        func window(_ id: UInt32, _ pid: Int32, layer: Int = 0, alpha: Double = 1, size: Double = 500) -> Screenshot.Window {
            .init(id: id, pid: pid, layer: layer, alpha: alpha, width: size, height: size)
        }
        let all = [window(1, 7, layer: 25), window(2, 8), window(3, 7, alpha: 0), window(4, 7, size: 20), window(5, 7), window(6, 7)]
        #expect(Screenshot.frontWindow(of: 7, in: all) == 5)
        #expect(Screenshot.frontWindow(of: 9, in: all) == nil)
        #expect(Screenshot.frontWindow(of: 7, in: Array(all.prefix(4))) == nil)
    }

    @Test func onlyExactlyTheAllowedApps() {
        #expect(Screenshot.isAllowed("com.apple.ical", in: ["com.apple.iCal"]))
        #expect(!Screenshot.isAllowed("com.apple.iCal.helper", in: ["com.apple.iCal"]))
        #expect(!Screenshot.isAllowed("", in: []))
    }

    @Test func requestSurvivesTheSocket() throws {
        let request = ScreenshotRequest(area: .allowedApps, apps: ["a.b"], frontApp: 5)
        #expect(try JSONDecoder().decode(ScreenshotRequest.self, from: JSONEncoder().encode(request)) == request)
        #expect(throws: (any Error).self) { try JSONDecoder().decode(ScreenshotRequest.self, from: Data(#"{"area":"all","apps":[]}"#.utf8)) }
    }

    @Test func neverLargerThanTheDisplay() {
        #expect(Screenshot.size(ofDisplay: (5120, 2880), maxWidth: 1920) == (1920, 1080))
        #expect(Screenshot.size(ofDisplay: (3456, 2234), maxWidth: 1920) == (1920, 1241))
        #expect(Screenshot.size(ofDisplay: (1440, 900), maxWidth: 1920) == (1440, 900))
    }

    @Test func picksTheFirstSmallEnoughPicture() {
        var tried: [Screenshot.Encoding] = []
        func pick(_ sizes: [Int]) -> Int? {
            tried = []
            return Screenshot.firstFitting(maxBytes: 100) { tried.append($0); return Data(count: sizes[tried.count - 1]) }?.count
        }
        #expect(pick([100, 1, 1]) == 100 && tried.count == 1)
        #expect(pick([101, 90, 1]) == 90 && tried.last == .init(width: 1920, quality: 0.6))
        #expect(pick([300, 200, 101]) == nil && tried.count == 3)
        #expect(Screenshot.maxBytes + 1000 < 2_000_000)   // Mosquitto disconnects above this
    }

    @Test func obstacles() {
        #expect(Screenshot.obstacle(locked: false, onConsole: true, displayAsleep: false) == nil)
        #expect(Screenshot.obstacle(locked: true, onConsole: true, displayAsleep: false) == .locked)
        #expect(Screenshot.obstacle(locked: false, onConsole: false, displayAsleep: false) == .locked)
        #expect(Screenshot.obstacle(locked: true, onConsole: true, displayAsleep: true) == .displayOff)
    }

    @Test func answers() {
        let jpeg = Data([0xFF, 0xD8, 0xFF, 0x0A, 1])
        for answer in [ScreenshotAnswer(.succeeded, jpeg: jpeg), ScreenshotAnswer(.locked)] { #expect(ScreenshotAnswer(data: answer.data) == answer) }
        let good = ScreenshotAnswer(.succeeded, jpeg: jpeg).data
        #expect(ScreenshotAnswer(data: good.dropLast()) == nil)   // cut off
        for bad in ["", "succeeded 0\n", "succeeded 3\nabc", "locked 1\nx", "other 0\n", "locked -1\n"] { #expect(ScreenshotAnswer(data: Data(bad.utf8)) == nil, "\(bad)") }
    }

    @Test func oneAtATimeAndNotTooOften() throws {
        var gate = ScreenshotGate()
        let now = Date()
        try gate.begin(at: now)
        #expect(throws: ScreenshotGate.Refusal.running) { try gate.begin(at: now + 60) }
        gate.end()
        #expect(throws: ScreenshotGate.Refusal.tooSoon) { try gate.begin(at: now + 4.9) }
        try gate.begin(at: now + 5)
        gate.end()
        try gate.begin(at: now - 3600)   // the clock was set back
    }

    @Test func socketHandsOverAndLeavesNothing() throws {
        let sent = Data((0..<700_000).map { UInt8($0 % 251) })
        var folder = ""
        let received = try LocalSocket.listening { socket, path in
            folder = (path as NSString).deletingLastPathComponent
            #expect(try FileManager.default.attributesOfItem(atPath: folder)[.posixPermissions] as? Int == 0o700)
            Thread.detachNewThread { try? LocalSocket.connect(to: path).write(sent) }
            return try socket.accept(until: Date() + 5).readAll(maxLength: 1_000_000, until: Date() + 5)
        }
        #expect(received == sent)
        #expect(!folder.isEmpty && !FileManager.default.fileExists(atPath: folder))
        #expect(throws: LocalSocket.Failure.self) { try LocalSocket.listening { socket, _ in _ = try socket.accept(until: Date() + 0.1) } }
    }

    @Test func partnerIsRecognisedByItsProgram() throws {
        try LocalSocket.listening { socket, path in
            let client = try LocalSocket.connect(to: path)
            let server = try socket.accept(until: Date() + 5)
            _ = server
            var buffer = [CChar](repeating: 0, count: 4096)
            #expect(proc_pidpath(getpid(), &buffer, UInt32(buffer.count)) > 0)
            let own = String(decoding: buffer.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
            #expect(client.partner(running: URL(fileURLWithPath: own)) == getpid())
            #expect(client.partner(running: URL(fileURLWithPath: "/bin/ls")) == nil)
        }
    }
}
