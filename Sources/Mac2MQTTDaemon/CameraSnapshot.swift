import AVFoundation
import CoreImage
import Foundation
import Mac2MQTTCore

/// Nimmt ein Einzelbild der Mac-Kamera auf. Das geschieht in einem kurzlebigen zweiten Prozess
/// (dieselbe Programmdatei mit „--snapshot“): So belegt die Kameratechnik im Dienst keinen Speicher,
/// und ein hängender Kameratreiber kann ihn nicht aufhalten.
///
/// macOS verlangt für den Zugriff eine Begründung in der Info.plist. Der Dienst hat kein Bundle,
/// deshalb steckt sie in der Programmdatei selbst (siehe Package.swift).
enum CameraSnapshot {
    static let snapshotArgument = "--snapshot"
    static let permissionArgument = "--camera-permission"
    static let statusArgument = "--camera-status"

    private static let timeout: TimeInterval = 15

    // MARK: Im Dienst

    static let deviceArgument = "--device"

    /// - Parameter device: unique ID of the chosen camera, nil for the default one.
    static func capture(device: String?) throws -> Data {
        try runSelf([snapshotArgument] + (device.map { [deviceArgument, $0] } ?? []))
    }

    /// Fragt einmal um Erlaubnis; hat der Benutzer schon entschieden, antwortet macOS ohne Rückfrage.
    /// Kehrt erst nach der Antwort zurück.
    static func requestPermission() throws {
        _ = try runSelf([permissionArgument])
    }

    /// The current camera permission, without making macOS ask. nil if the helper gave no answer.
    static func permissionState() -> PermissionStatus.State? {
        (try? runSelf([statusArgument])).flatMap(CameraPermissionCheck.state(helperOutput:))
    }

    private static func runSelf(_ arguments: [String]) throws -> Data {
        guard let executable = Bundle.main.executableURL else { throw ShellError.failed("own program file not found") }
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        let output = Pipe(), errors = Pipe()
        process.standardOutput = output
        process.standardError = errors
        try process.run()
        // Vor dem Warten lesen: Ein Bild passt nicht in den Puffer der Pipe.
        let data = output.fileHandleForReading.readDataToEndOfFile()
        let text = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            // Die Systembibliotheken schreiben eigene Meldungen davor; unsere ist die letzte.
            throw ShellError.failed(text.split(whereSeparator: \.isNewline).last.map(String.init) ?? "camera process failed")
        }
        return data
    }

    // MARK: Im zweiten Prozess

    /// Kehrt nur zurück, wenn das Programm als normaler Dienst laufen soll.
    static func runIfRequested(_ arguments: [String]) {
        if arguments.contains(statusArgument) {
            DispatchQueue.global().asyncAfter(deadline: .now() + 5) { fail("macOS did not answer in time") }
            try? FileHandle.standardOutput.write(contentsOf: Data(Permissions.camera().rawValue.utf8))
            exit(0)
        }
        if arguments.contains(permissionArgument) {
            AVCaptureDevice.requestAccess(for: .video) { granted in
                granted ? exit(0) : fail("camera access is turned off in System Settings > Privacy & Security > Camera")
            }
            dispatchMain()
        }
        guard arguments.contains(snapshotArgument) else { return }

        DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { fail("camera did not deliver a picture in time") }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: break
        case .notDetermined: fail("camera access has not been allowed yet, answer the question on the Mac")
        default: fail("camera access is turned off in System Settings > Privacy & Security > Camera")
        }
        let chosen = arguments.firstIndex(of: deviceArgument).flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
        guard let camera = CameraDevices.preferred(uniqueID: chosen) else {
            fail(chosen == nil ? "no camera available" : "the chosen camera is not connected")
        }
        let recorder = Recorder { jpeg in
            do { try FileHandle.standardOutput.write(contentsOf: jpeg) } catch { fail("picture could not be handed over") }
            exit(0)
        }
        do { try recorder.start(camera) } catch { fail("camera could not be started: \(error.localizedDescription)") }
        withExtendedLifetime(recorder) { dispatchMain() }
    }

    private static func fail(_ message: String) -> Never {
        FileHandle.standardError.write(Data("\(message)\n".utf8))
        exit(1)
    }
}

private final class Recorder: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    /// Die ersten Bilder sind oft zu dunkel, bis sich Belichtung und Weißabgleich eingestellt haben.
    private static let settleTime = CMTime(value: 3, timescale: 2)

    private let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "mac2mqtt-had.camera")
    private let onPicture: (Data) -> Void
    private var firstFrame: CMTime?

    init(onPicture: @escaping (Data) -> Void) {
        self.onPicture = onPicture
    }

    func start(_ camera: AVCaptureDevice) throws {
        let input = try AVCaptureDeviceInput(device: camera)
        let output = AVCaptureVideoDataOutput()
        output.setSampleBufferDelegate(self, queue: queue)
        guard session.canAddInput(input), session.canAddOutput(output) else { throw ShellError.failed("camera is not usable") }
        session.addInput(input)
        session.addOutput(output)
        if session.canSetSessionPreset(.hd1280x720) { session.sessionPreset = .hd1280x720 }
        session.startRunning()
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        let time = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        guard let firstFrame else {
            self.firstFrame = time
            return
        }
        guard CMTimeSubtract(time, firstFrame) >= Self.settleTime, let frame = CMSampleBufferGetImageBuffer(sampleBuffer),
              let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let jpeg = CIContext().jpegRepresentation(of: CIImage(cvImageBuffer: frame), colorSpace: colorSpace,
                                                        options: [kCGImageDestinationLossyCompressionQuality as CIImageRepresentationOption: 0.8])
        else { return }
        session.stopRunning()
        onPicture(jpeg)
    }
}
