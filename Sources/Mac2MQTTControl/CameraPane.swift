import AppKit
import AVFoundation
import Mac2MQTTCore
import Mac2MQTTKeychain
import SwiftUI
import SystemConfiguration

/// A camera the service may use. Listing needs no camera permission.
struct CameraChoice: Identifiable, Hashable {
    let id: String
    let name: String

    /// Same rules as the service: built-in and connected cameras, never an iPhone (Continuity).
    static func available() -> [CameraChoice] {
        AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInWideAngleCamera, .external], mediaType: .video, position: .unspecified)
            .devices.filter { !$0.isContinuityCamera }
            .map { CameraChoice(id: $0.uniqueID, name: $0.localizedName) }
    }
}

extension SettingsModel {
    private var stream: AppConfig.Stream { config.camera?.stream ?? .init() }

    private func changeStream(_ change: (inout AppConfig.Stream) -> Void) {
        config.camera = with(config.camera ?? .init()) { $0.stream = with($0.stream ?? .init(), change) }
    }

    /// `<name>.local`, as the service puts it into the URL.
    var localHost: String {
        if let name = SCDynamicStoreCopyLocalHostName(nil) as String?, !name.isEmpty { return "\(name).local" }
        return config.computerName
    }

    var streamSettings: StreamSettings { StreamSettings(config.camera?.stream, defaultHost: localHost) }

    /// Empty: automatic choice.
    var cameraDevice: String {
        get { config.camera?.device ?? "" }
        set { config.camera = with(config.camera ?? .init()) { $0.device = newValue.isEmpty ? nil : newValue } }
    }
    var streamAllowed: Bool {
        get { config.streamEnabled }
        set { changeStream { $0.enabled = newValue } }
    }
    var streamHost: String {
        get { stream.host ?? "" }
        set { changeStream { $0.host = newValue.isEmpty ? nil : newValue } }
    }
    var streamPort: String {
        get { String(streamSettings.port) }
        set { changeStream { $0.port = Int(newValue) == StreamSettings.defaultPort ? nil : Int(newValue) } }
    }
    var streamPath: String {
        get { streamSettings.path }
        set { changeStream { $0.path = newValue.isEmpty || newValue == StreamSettings.defaultPath ? nil : newValue } }
    }
    var streamUsername: String {
        get { streamSettings.username }
        set { changeStream { $0.username = newValue.isEmpty || newValue == StreamSettings.defaultUsername ? nil : newValue } }
    }
    var streamResolution: String {
        get { streamSettings.resolution.text }
        set { changeStream { $0.resolution = newValue == StreamSettings.resolutions[0].text ? nil : newValue } }
    }
    var streamFPS: Int {
        get { streamSettings.fps }
        set { changeStream { $0.fps = newValue == StreamSettings.defaultFPS ? nil : newValue } }
    }
    var streamBitrate: Int {
        get { streamSettings.bitrateKbps }
        set { changeStream { $0.bitrateKbps = newValue == StreamSettings.defaultBitrateKbps ? nil : newValue } }
    }
    /// Comma-separated in the field.
    var streamClients: String {
        get { (stream.allowedClients ?? []).joined(separator: ", ") }
        set {
            let list = newValue.split(whereSeparator: { $0 == "," || $0 == " " || $0 == "\n" }).map(String.init)
            changeStream { $0.allowedClients = list.isEmpty ? nil : list }
        }
    }
}

struct CameraPane: View {
    @Bindable var model: SettingsModel
    @State private var cameras: [CameraChoice] = []
    @State private var password = ""
    @State private var showPassword = false
    @State private var keychainError: String?
    @State private var brokerAddress: String?

    private static let frameRates = [5, 10, 15, 20, 25, 30]
    private static let bitrates = [750, 1000, 1500, 2500, 4000, 6000]

    var body: some View {
        Form {
            Section {
                Picker("Camera", selection: $model.cameraDevice) {
                    Text("Automatic (built-in camera)").tag("")
                    ForEach(cameras) { Text($0.name).tag($0.id) }
                    if !model.cameraDevice.isEmpty, !cameras.contains(where: { $0.id == model.cameraDevice }) {
                        Text("Not connected").tag(model.cameraDevice)
                    }
                }
            } footer: {
                Footnote("Used for snapshots and the live stream. iPhone cameras are never used.")
            }

            Section {
                Toggle("Allow camera snapshots from Home Assistant", isOn: $model.snapshots)
            } header: {
                Text("Snapshots")
            } footer: {
                Footnote("Anyone who can write to your broker can then take a picture, and anyone who can read it can see it. Use a broker password, and TLS if you do not trust the network.")
            }

            Section {
                Toggle("Allow the live stream from Home Assistant", isOn: Binding(get: { model.streamAllowed }, set: { allowStream($0) }))
            } header: {
                Text("Live stream")
            } footer: {
                Footnote("Home Assistant can then switch the stream on and off. It is always off after the Mac restarts or wakes. The camera only runs while a client receives the picture.")
            }

            if model.streamAllowed {
                Section {
                    copyRow("URL", model.streamSettings.url)
                    HStack {
                        CommitField("User name", text: $model.streamUsername)
                        Button("Copy") { copy(model.streamSettings.username) }
                    }
                    HStack {
                        Text("Password")
                        Spacer()
                        Text(showPassword ? password : String(repeating: "•", count: min(password.count, 24)))
                            .font(.body.monospaced()).textSelection(.enabled)
                        Button(showPassword ? "Hide" : "Show") { showPassword.toggle() }
                        Button("Copy") { copy(password) }
                        Button("New…", action: replacePassword)
                    }
                    if let keychainError { Text(keychainError).foregroundStyle(.red).font(.caption) }
                } header: {
                    Text("Access for Home Assistant")
                } footer: {
                    Footnote("In Home Assistant, add the integration “Generic Camera”, enter the URL as stream source, user name and password below it, set the authentication to “digest” and choose TCP as RTSP transport. Leave the still image URL empty.")
                }

                Section {
                    Picker("Resolution", selection: $model.streamResolution) {
                        ForEach(StreamSettings.resolutions, id: \.text) { Text($0.text.replacingOccurrences(of: "x", with: " × ")).tag($0.text) }
                    }
                    Picker("Frame rate", selection: $model.streamFPS) {
                        ForEach(Self.frameRates, id: \.self) { Text("\($0) fps").tag($0) }
                    }
                    Picker("Bit rate", selection: $model.streamBitrate) {
                        ForEach(Self.bitrates, id: \.self) { Text("\($0) kbit/s").tag($0) }
                    }
                } header: {
                    Text("Quality")
                } footer: {
                    Footnote("Higher values need more network bandwidth for each client, not more on the broker.")
                }

                Section {
                    CommitField("Allowed clients", text: $model.streamClients, prompt: Text("Any client with the password"))
                    if let brokerAddress, model.streamClients.isEmpty {
                        HStack {
                            Text("Home Assistant usually runs the broker. Allow only \(brokerAddress)?").font(.caption).foregroundStyle(.secondary)
                            Spacer()
                            Button("Use") { model.streamClients = brokerAddress }
                        }
                    }
                } header: {
                    Text("Who may connect")
                } footer: {
                    Footnote("IP addresses separated by commas. Others are refused before they can try a password.")
                }

                Section {
                    CommitField("Host", text: $model.streamHost, prompt: Text(model.localHost))
                    CommitField("Port", text: $model.streamPort)
                    CommitField("Path", text: $model.streamPath)
                } header: {
                    Text("Address of the stream")
                } footer: {
                    Footnote("Together they make up the URL above. Change them only if the port is taken or Home Assistant cannot resolve the host name.")
                }
                if !model.streamSettings.problems.isEmpty {
                    Section {
                        ForEach(model.streamSettings.problems, id: \.self) { Text($0.text).font(.caption).foregroundStyle(.orange) }
                    } header: {
                        Text("Ignored settings")
                    }
                }
            }
            ScreenshotSection(model: model)
        }
        .formStyle(.grouped)
        .onAppear {
            cameras = CameraChoice.available()
            loadPassword()
            resolveBroker()
        }
    }

    private func copyRow(_ title: LocalizedStringKey, _ value: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value).font(.body.monospaced()).textSelection(.enabled).lineLimit(1).truncationMode(.middle)
            Button("Copy") { copy(value) }
        }
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private func allowStream(_ allowed: Bool) {
        if allowed, password.isEmpty {
            // The first time: a strong random password, so that nobody has to think one up.
            guard save(StreamPassword.generate()) else { return }
        }
        model.streamAllowed = allowed
    }

    private func replacePassword() {
        let alert = NSAlert()
        alert.messageText = String(localized: "Create a new stream password?")
        alert.informativeText = String(localized: "Home Assistant can no longer connect until you enter the new password there.")
        alert.addButton(withTitle: String(localized: "New Password"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        _ = save(StreamPassword.generate())
    }

    @discardableResult
    private func save(_ new: String) -> Bool {
        do {
            try StreamPassword.save(new)
            password = new
            keychainError = nil
            return true
        } catch {
            keychainError = error.localizedDescription
            return false
        }
    }

    private func loadPassword() {
        do {
            password = try StreamPassword.read() ?? ""
            keychainError = nil
        } catch {
            keychainError = error.localizedDescription
        }
    }

    /// The broker's IPv4 address, as a suggestion for the allowed clients.
    private func resolveBroker() {
        let host = model.config.mqtt.host
        Task.detached {
            let address = Self.ipv4(of: host)
            await MainActor.run { brokerAddress = address.flatMap { $0.hasPrefix("127.") ? nil : $0 } }
        }
    }

    nonisolated private static func ipv4(of host: String) -> String? {
        if IPAddress.normalized(host) != nil { return IPAddress.normalized(host) }
        var hints = addrinfo(ai_flags: 0, ai_family: AF_INET, ai_socktype: SOCK_STREAM, ai_protocol: 0, ai_addrlen: 0,
                             ai_canonname: nil, ai_addr: nil, ai_next: nil)
        var result: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, nil, &hints, &result) == 0, let first = result else { return nil }
        defer { freeaddrinfo(result) }
        var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
        guard let address = first.pointee.ai_addr else { return nil }
        let sin = address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee }
        var inAddr = sin.sin_addr
        guard inet_ntop(AF_INET, &inAddr, &buffer, socklen_t(buffer.count)) != nil else { return nil }
        return String(decoding: buffer.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
    }
}

extension StreamSettings.Problem {
    var text: String {
        switch self {
        case .host(let host): String(localized: "Host: “\(host)” is not a host name or IP address.")
        case .port(let port): String(localized: "Port: \(String(port)) is not between 1024 and 65535.")
        case .path(let path): String(localized: "Path: “\(path)” may only contain letters, digits, _ and -.")
        case .resolution(let text): String(localized: "Resolution: “\(text)” is not offered.")
        case .fps(let fps): String(localized: "Frame rate: \(String(fps)) is not between \(String(StreamSettings.fpsRange.lowerBound)) and \(String(StreamSettings.fpsRange.upperBound)).")
        case .bitrate(let rate): String(localized: "Bit rate: \(String(rate)) is not between \(String(StreamSettings.bitrateRange.lowerBound)) and \(String(StreamSettings.bitrateRange.upperBound)).")
        case .client(let client): String(localized: "Allowed clients: “\(client)” is not an IP address.")
        case .username(let name): String(localized: "User name: “\(name)” may not contain a colon or a quotation mark.")
        }
    }
}
