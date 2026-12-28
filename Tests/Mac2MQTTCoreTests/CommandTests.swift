import Testing
@testable import Mac2MQTTCore

private func parse(_ name: String, _ payload: String, _ change: (inout Features) -> Void = { _ in }) throws -> Command {
    var features = Features()
    features.apps = ["Safari", "com.apple.mail"]
    features.screenSavers = ["Fliqlo"]
    features.snapshots = true
    features.brightness = true
    change(&features)
    return try Command.parse(name: name, payload: payload, features: features)
}

@Suite struct CommandTests {
    @Test(arguments: [
        ("volume", "0", Command.volume(0)), ("volume", " 100\n", .volume(100)),
        ("brightness", "0", .brightness(0)), ("brightness", "100", .brightness(100)),
        ("mute", "true", .mute(true)), ("mute", "false", .mute(false)),
        ("sleep", "sleep", .sleep), ("shutdown", "shutdown", .shutdown), ("lock", "lock", .lock),
        ("display", "wake", .display(on: true)), ("display", "sleep", .display(on: false)),
        ("displaysleep", "displaysleep", .display(on: false)), ("displaywake", "displaywake", .display(on: true)),
        ("media_playback", "pause", .media(.pause)), ("play_pause", "", .media(.toggle)),
        ("screensaver", "start", .startScreenSaver), ("screensaver", "fliqlo", .screenSaver("Fliqlo")),
        ("app", "safari", .app("Safari")), ("app", "com.apple.mail", .app("com.apple.mail")),
        ("say", "-o /tmp/x", .say("-o /tmp/x")), ("snapshot", "snapshot", .snapshot)
    ])
    func valid(name: String, payload: String, expected: Command) throws {
        #expect(try parse(name, payload) == expected)
    }

    @Test(arguments: [
        ("volume", "101"), ("volume", "-1"), ("volume", "12.5"), ("volume", ""),
        ("brightness", "101"), ("brightness", "-1"), ("brightness", "0.5"), ("brightness", ""),
        ("mute", "yes"), ("mute", ""), ("sleep", ""), ("sleep", "now"), ("shutdown", "true"), ("lock", ""), ("lock", "unlock"),
        ("display", "off"), ("media_playback", "stop"), ("screensaver", "Unbekannt"),
        ("app", "Terminal"), ("app", "/tmp/evil.command"), ("app", ""), ("say", "  "),
        ("notification", ""), ("notification", #"{"title":"x"}"#), ("shell", "ls"),
        ("snapshot", ""), ("snapshot", "/tmp/x.jpg")
    ])
    func rejected(name: String, payload: String) {
        #expect(throws: Command.Rejected.self) { try parse(name, payload) }
    }

    /// So schicken es die Entitäten: Der Name des Zuhauses gilt, wenn kein eigener Titel dabei ist.
    @Test func notificationUsesTheHomeNameAsDefaultTitle() throws {
        #expect(try parse("notification", #"{"default_title":"Zuhause","message":"Hallo"}"#) == .notification(title: "Zuhause", message: "Hallo"))
        #expect(try parse("notification", #"{"default_title":"Zuhause","message":"{\"title\":\"Tür\",\"message\":\"Offen\"}"}"#)
            == .notification(title: "Tür", message: "Offen"))
        #expect(try parse("notification", #"{"default_title":"Zuhause","message":"{\"message\":\"Offen\"}"}"#)
            == .notification(title: "Zuhause", message: "Offen"))
        #expect(try parse("notification", #"{"default_title":null,"message":"Hallo"}"#) == .notification(title: "Mac2MQTT-HA", message: "Hallo"))
        #expect(throws: Command.Rejected.self) { try parse("notification", #"{"default_title":"Zuhause","message":""}"#) }
    }

    @Test func notificationAcceptsTextAndJSON() throws {
        #expect(try parse("notification", "Hallo") == .notification(title: "Mac2MQTT-HA", message: "Hallo"))
        #expect(try parse("notification", #"{"title":"Tür","message":"Offen"}"#) == .notification(title: "Tür", message: "Offen"))
    }

    @Test func snapshotNeedsTheSetting() {
        #expect(throws: Command.Rejected.self) { try parse("snapshot", "snapshot") { $0.snapshots = false } }
    }

    @Test func brightnessNeedsTheSetting() {
        #expect(throws: Command.Rejected.self) {
            try parse("brightness", "50") { $0.brightness = false }
        }
    }

    @Test(arguments: [("lock", "lock"), ("media_playback", "play"), ("play_pause", "")])
    func turnedOffFeaturesAreRejected(name: String, payload: String) {
        #expect(throws: Command.Rejected.self) {
            try parse(name, payload) { $0.lock = false; $0.media = false }
        }
    }

    @Test func textLengthIsLimited() {
        #expect(throws: Never.self) { try parse("say", String(repeating: "a", count: Command.maxTextLength)) }
        #expect(throws: Command.Rejected.self) { try parse("say", String(repeating: "a", count: Command.maxTextLength + 1)) }
    }

    @Test func logTextHidesMessages() throws {
        #expect(try !parse("say", "geheim").logText.contains("geheim"))
        #expect(try !parse("notification", "geheim").logText.contains("geheim"))
    }
}
