import Foundation
import Testing
@testable import Mac2MQTTCore

struct ClientIDTests {
    @Test func staysTheSameAndFitsEveryBroker() {
        let id = ClientID.make(device: "a1b2c3", user: 501, service: "x.daemon")
        #expect(id == ClientID.make(device: "a1b2c3", user: 501, service: "x.daemon"))
        #expect(id == "mac2mqtt7a48ed8d3850f30")
        #expect(id.range(of: "^[0-9a-zA-Z]{1,23}$", options: .regularExpression) != nil)
    }

    @Test func differsByMacUserAndService() {
        let ids = [("a", 501, "s"), ("b", 501, "s"), ("a", 502, "s"), ("a", 501, "t")]
            .map { ClientID.make(device: $0.0, user: UInt32($0.1), service: $0.2) }
        #expect(Set(ids).count == 4)
    }

    @Test func onlyFilesOfOurRandomIDsAreOld() {
        let ours = ["cocomqtt-mac2mqtt-had-my-mac-0395A049", "cocomqtt-mac2mqtt-had-Büro Mac-DEADBEEF"]
        let others = [
            "cocomqtt-mac2mqttd-my-mac-0395A049.plist",       // the original app uses this name too
            "cocomqtt-\(ClientID.make(device: "a", user: 501, service: "s")).plist",
            "cocomqtt-other-0395A049.plist", "cocomqtt-.plist", "cocomqtt-mac2mqtt-had-0395A049.plist",
            "cocomqtt-mac2mqtt-had-my-mac-0395a049.plist", "cocomqtt-mac2mqtt-had-my-mac-0395A0491.plist",
            "cocomqtt-mac2mqtt-had-my-mac-0395A049.plist.bak", "x-cocomqtt-mac2mqtt-had-my-mac-0395A049.plist",
            "cocomqtt-mac2mqtt-had-my-mac-0395A049.plist\n",
            "io.github.djiwondee.mac2mqtt-ha.plist"
        ]
        #expect(OldClientFiles.domains(in: others + ours.map { $0 + ".plist" }) == ours)
    }

    @Test func onlyReadableEmptyFilesCountAsEmpty() throws {
        for format in [PropertyListSerialization.PropertyListFormat.binary, .xml] {
            let empty = try PropertyListSerialization.data(fromPropertyList: [String: Any](), format: format, options: 0)
            let used = try PropertyListSerialization.data(fromPropertyList: ["mqtt-4-1": Data([1])], format: format, options: 0)
            #expect(OldClientFiles.isEmpty(empty))
            #expect(!OldClientFiles.isEmpty(used))
        }
        #expect(!OldClientFiles.isEmpty(Data()))
        #expect(!OldClientFiles.isEmpty(Data("nonsense".utf8)))
    }
}
