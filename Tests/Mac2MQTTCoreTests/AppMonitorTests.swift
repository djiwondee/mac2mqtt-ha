import Foundation
import Testing
import Yams
@testable import Mac2MQTTCore

private let safari = MonitoredApp(bundleID: "com.apple.Safari", name: "Safari")
private let mail = MonitoredApp(bundleID: "com.apple.mail", name: "Mail")

private func discovery(_ apps: [MonitoredApp], language: Language = .english) -> Discovery {
    var features = Features()
    features.monitoredApps = apps
    return Discovery(device: .init(id: "abc", name: "m", model: "Mac14,2", osVersion: "15.8", suggestedArea: nil),
                     baseTopic: "mac2mqtt/m", prefix: "homeassistant", version: "2.5", features: features, language: language)
}

@Suite struct AppMonitorTests {
    @Test func keyIsStableAndAllowedInHomeAssistant() {
        #expect(safari.key == "app_running_com_apple_safari")
        #expect(MonitoredApp(bundleID: "COM.apple.safari", name: "Anders").key == safari.key)
        #expect(MonitoredApp(bundleID: "de.büro.App-1/+#", name: "x").key == "app_running_de_b_ro_app-1___")
    }

    @Test func statesFollowTheRunningApps() {
        var state = AppMonitorState(apps: [safari, mail], language: .english)
        #expect(state.statuses == [safari.key: "false", mail.key: "false", "active_app": "Other"])
        state.setRunning(["com.apple.finder", "com.apple.safari"])
        state.setActive("com.apple.Safari")
        #expect(state.statuses == [safari.key: "true", mail.key: "false", "active_app": "Safari"])
        state.setActive(nil)
        #expect(state.statuses["active_app"] == "Other")
    }

    @Test func anAppRunsUntilItsLastInstanceHasQuit() {
        var state = AppMonitorState(apps: [safari], language: .english)
        state.setRunning([safari.bundleID, safari.bundleID])
        let two = state
        state.setRunning([safari.bundleID])
        #expect(state == two)   // nothing to publish
        state.setRunning([])
        #expect(state.statuses[safari.key] == "false")
    }

    @Test func otherAppsAreNeverNamed() {
        var state = AppMonitorState(apps: [safari], language: .german)
        let before = state
        state.setRunning(["com.example.secret"])
        state.setActive("com.example.secret")
        #expect(state == before)   // not even a change is visible
        #expect(!"\(state)".contains("secret"))
        #expect(state.statuses["active_app"] == "Andere")
    }

    @Test func nothingWithoutMonitoredApps() throws {
        #expect(AppMonitorState(apps: [], language: .english).statuses.isEmpty)
        #expect(discovery([]).variableComponents.isEmpty)
        #expect(!discovery([]).entities.contains { $0.key.hasPrefix("app_running_") || $0.key == "active_app" })
        #expect(discovery([]).absentComponents["active_app"] == "sensor")
    }

    @Test func entitiesMatchTheStates() throws {
        for language in Language.allCases {
            let all = discovery([safari, mail], language: language).components
            let entity = try #require(all[safari.key])
            #expect(entity["platform"] as? String == "binary_sensor")
            #expect(entity["device_class"] as? String == "running")
            #expect(entity["name"] as? String == "Safari")
            #expect(entity["unique_id"] as? String == "mac2mqtt_abc_app_running_com_apple_safari")
            #expect(entity["payload_on"] as? String == "true")
            let active = try #require(all["active_app"])
            #expect(active["name"] as? String == (language == .german ? "Aktive App" : "Active app"))
            // Home Assistant rejects a state that is not among the options.
            let options = try #require(active["options"] as? [String])
            var state = AppMonitorState(apps: [safari, mail], language: language)
            for front in [safari.bundleID, mail.bundleID, nil] {
                state.setActive(front)
                #expect(options.contains(try #require(state.statuses["active_app"])))
            }
            for topic in state.statuses.keys { #expect(all[topic]?["state_topic"] as? String == "mac2mqtt/m/status/\(topic)") }
        }
    }

    @Test func appsWithTheSameNameGiveOneOption() throws {
        let twin = MonitoredApp(bundleID: "com.example.safari", name: "Safari")
        #expect(discovery([safari, twin]).components["active_app"]?["options"] as? [String] == ["Safari", "Other"])
    }

    @Test func anAppThatLeftTheListIsRemoved() throws {
        var known = VariableEntities()
        _ = known.remember(discovery([safari, mail]).variableComponents)
        var now = discovery([mail])
        now.announcedBefore = known
        #expect(now.absentComponents[safari.key] == "binary_sensor")
        #expect(now.absentComponents[mail.key] == nil)
    }

    @Test func settingIsOffByDefaultAndSurvivesSaving() throws {
        let yaml = "computerName: m\nmqtt: {host: h, port: 1883, useTLS: false, keepAliveSeconds: 30}\ntopics: {base: mac2mqtt}\n"
        #expect(try YAMLDecoder().decode(AppConfig.self, from: yaml).monitoredAppIDs.isEmpty)
        let config = try YAMLDecoder().decode(AppConfig.self, from: yaml + "appMonitor: [com.apple.Safari, ' ', com.apple.safari, com.apple.mail]\n")
        #expect(config.monitoredAppIDs == ["com.apple.Safari", "com.apple.mail"])
        #expect(try YAMLDecoder().decode(AppConfig.self, from: try YAMLEncoder().encode(config)) == config)
        #expect(config.logSummary(hasPassword: false).contains("monitored apps com.apple.Safari, com.apple.mail"))
    }

    @Test func appNamesFollowTheLanguageOfTheEntities() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        func app(_ name: String, info: [String: Any], file: String, _ texts: [String: Any]) throws -> URL {
            let app = folder.appending(path: "\(name).app"), target = app.appending(path: "Contents/Resources/\(file)")
            try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            for (url, content) in [(app.appending(path: "Contents/Info.plist"), info), (target, texts)] {
                try PropertyListSerialization.data(fromPropertyList: content, format: .xml, options: 0).write(to: url)
            }
            return app
        }
        let apple = try app("Notes", info: ["LSHasLocalizedDisplayName": true], file: "InfoPlist.loctable", ["de": ["CFBundleDisplayName": "Notizen"]])
        #expect(AppName.localized(app: apple, language: .german) == "Notizen")
        #expect(AppName.localized(app: apple, language: .english) == "Notes")
        let strings = try app("Mail", info: ["LSHasLocalizedDisplayName": "1"], file: "de.lproj/InfoPlist.strings", ["CFBundleName": "Post"])
        #expect(AppName.localized(app: strings, language: .german) == "Post")
        let plain = try app("Visual Studio Code", info: [:], file: "de.lproj/InfoPlist.strings", ["CFBundleName": "Code"])
        #expect(AppName.localized(app: plain, language: .german) == "Visual Studio Code")
        #expect(AppName.localized(app: folder.appending(path: "Gone.app"), language: .german) == "Gone")
    }
}
