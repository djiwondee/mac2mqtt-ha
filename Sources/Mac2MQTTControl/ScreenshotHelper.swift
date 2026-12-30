import AppKit
import ImageIO
import Mac2MQTTCore
import ScreenCaptureKit
import UniformTypeIdentifiers

/// Takes a picture of the main display when the service starts the app with `--screenshot`, without a window,
/// a menu bar symbol or a Dock icon. The picture stays in memory.
enum ScreenshotHelper {
    /// Returns only if the app is to run normally.
    @MainActor static func runIfRequested(_ arguments: [String]) {
        if arguments.contains(Screenshot.permissionArgument) {
            print(CGPreflightScreenCaptureAccess())
            exit(0)
        }
        guard let index = arguments.firstIndex(of: Screenshot.argument) else { return }
        // Whatever hangs, nothing of this stays behind.
        DispatchQueue.global().asyncAfter(deadline: .now() + Screenshot.timeLimit) { exit(1) }
        guard arguments.indices.contains(index + 1), let socket = try? LocalSocket.connect(to: arguments[index + 1]),
              isService(socket),
              let data = try? socket.readAll(maxLength: 100_000, until: Date().addingTimeInterval(5)),
              let request = try? JSONDecoder().decode(ScreenshotRequest.self, from: data) else {
            AppLog.write("Screenshot refused: it was not requested by the service", .warning)
            exit(1)
        }
        // macOS expects an app that was opened to report as started.
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        Task {
            let answer = await take(request)
            do { try socket.write(answer.data) } catch { exit(1) }
            exit(0)
        }
        app.run()
    }

    /// Any program could start the app like this to get around its own missing permission. So the picture only goes
    /// to the program that came with this app, and only to the process that launchd runs as its service.
    private static func isService(_ socket: LocalSocket) -> Bool {
        guard let service = Bundle.main.resourceURL?.appendingPathComponent(AppIdentity.serviceExecutable),
              let partner = socket.partner(running: service) else { return false }
        let (code, text) = run("/bin/launchctl", ["print", "gui/\(getuid())/\(AppIdentity.current.serviceLabel)"])
        return code == 0 && text.split(whereSeparator: \.isNewline).contains { $0.trimmingCharacters(in: .whitespaces) == "pid = \(partner)" }
    }

    private static func take(_ request: ScreenshotRequest) async -> ScreenshotAnswer {
        if let obstacle = Screenshot.currentObstacle() { return ScreenshotAnswer(obstacle) }
        guard CGPreflightScreenCaptureAccess() else { return ScreenshotAnswer(.notAllowed) }
        do {
            guard let filter = try await filter(for: request) else { return ScreenshotAnswer(.noWindow) }
            let image = try await picture(filter)
            // Locked in the meantime: the picture could show the lock screen with its notifications.
            if let obstacle = Screenshot.currentObstacle() { return ScreenshotAnswer(obstacle) }
            guard let jpeg = Screenshot.firstFitting({ encode(image, $0) }) else {
                AppLog.write("The screenshot is too large to send", .warning)
                return ScreenshotAnswer(.failed)
            }
            return ScreenshotAnswer(.succeeded, jpeg: jpeg)
        } catch SCStreamError.userDeclined {
            return ScreenshotAnswer(.notAllowed)
        } catch {
            AppLog.write("macOS took no screenshot: \(error.localizedDescription)", .warning)
            return ScreenshotAnswer(Screenshot.currentObstacle() ?? .failed)
        }
    }

    /// nil if there is no window to show. Never falls back to more than was asked for.
    private static func filter(for request: ScreenshotRequest) async throws -> SCContentFilter? {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let main = CGMainDisplayID()
        guard let display = content.displays.first(where: { $0.displayID == main }) else { throw SCStreamError(.noDisplayList) }
        switch request.area {
        case .screen:
            return SCContentFilter(display: display, excludingWindows: [])
        case .frontApp:
            guard let pid = request.frontApp, let id = Screenshot.frontWindow(of: pid, in: windowsFromTheFront()),
                  let window = content.windows.first(where: { $0.windowID == id }) else { return nil }
            return SCContentFilter(desktopIndependentWindow: window)
        case .allowedApps:
            let apps = content.applications.filter { Screenshot.isAllowed($0.bundleIdentifier, in: request.apps) }
            let pids = Set(apps.map(\.processID))
            guard content.windows.contains(where: { window in
                window.isOnScreen && window.windowLayer == 0 && window.frame.intersects(display.frame)
                    && window.owningApplication.map { pids.contains($0.processID) } ?? false
            }) else { return nil }
            return SCContentFilter(display: display, including: apps, exceptingWindows: [])
        }
    }

    /// ScreenCaptureKit does not promise an order, this list does.
    private static func windowsFromTheFront() -> [Screenshot.Window] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.compactMap { entry in
            guard let id = entry[kCGWindowNumber as String] as? UInt32, let pid = entry[kCGWindowOwnerPID as String] as? Int32,
                  let layer = entry[kCGWindowLayer as String] as? Int, let bounds = entry[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds) else { return nil }
            return .init(id: id, pid: pid, layer: layer, alpha: entry[kCGWindowAlpha as String] as? Double ?? 1,
                         width: frame.width, height: frame.height)
        }
    }

    private static func picture(_ filter: SCContentFilter) async throws -> CGImage {
        let scale = CGFloat(filter.pointPixelScale)
        let size = Screenshot.size(ofDisplay: (Int(filter.contentRect.width * scale), Int(filter.contentRect.height * scale)),
                                   maxWidth: Screenshot.encodings[0].width)
        let configuration = SCStreamConfiguration()
        configuration.width = size.width
        configuration.height = size.height
        configuration.showsCursor = false
        configuration.backgroundColor = .black
        configuration.ignoreShadowsSingleWindow = true
        // Otherwise macOS squeezes the window behind an attached dialog into a picture of the dialog's size.
        if #available(macOS 14.2, *) { configuration.includeChildWindows = false }
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
    }

    private static func encode(_ image: CGImage, _ encoding: Screenshot.Encoding) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        let size = Screenshot.size(ofDisplay: (image.width, image.height), maxWidth: encoding.width)
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: encoding.quality,
                                                        kCGImageDestinationImageMaxPixelSize: max(size.width, size.height)] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }

    // MARK: Permission, in the settings

    private static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!

    /// macOS asks once, and puts the app on the list in System Settings.
    static func requestPermission() { _ = CGRequestScreenCaptureAccess() }

    static func openPermission() {
        requestPermission()   // otherwise the app might not be on the list yet
        NSWorkspace.shared.open(settingsURL)
    }

    /// macOS only says yes or no. Asked in a new process, which knows what was just changed.
    static func permission() async -> PermissionStatus.State? {
        guard let program = Bundle.main.executablePath else { return nil }
        return await Task.detached {
            let (code, text) = run(program, [Screenshot.permissionArgument])
            guard code == 0 else { return nil }
            return text.trimmingCharacters(in: .whitespacesAndNewlines) == "true" ? .allowed : .notAsked
        }.value
    }
}
