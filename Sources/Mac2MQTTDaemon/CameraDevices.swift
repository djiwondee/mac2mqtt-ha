import AVFoundation

/// The cameras the service may use, for snapshots and the stream alike. iPhone (Continuity) cameras are
/// never used: they should not switch on from afar. A camera of a closed MacBook is suspended and skipped.
enum CameraDevices {
    static func available() -> [AVCaptureDevice] {
        AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInWideAngleCamera, .external], mediaType: .video, position: .unspecified)
            .devices.filter { !$0.isContinuityCamera && !$0.isSuspended }
    }

    /// The chosen camera; without a choice, or if it is not connected, the built-in one, then the first other one.
    static func preferred(uniqueID: String?) -> AVCaptureDevice? {
        let found = available()
        if let uniqueID, !uniqueID.isEmpty {
            // A chosen camera that is missing is not silently replaced: the picture would show another room.
            return found.first { $0.uniqueID == uniqueID }
        }
        return found.first { $0.deviceType == .builtInWideAngleCamera } ?? found.first
    }
}
