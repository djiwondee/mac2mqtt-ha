import AVFoundation
import Foundation
import Mac2MQTTCore
import Network
import VideoToolbox

/// The camera stream runs in a helper process (the same program file with `--stream`) while the switch in
/// Home Assistant is on. The service hands it the settings and the password on standard input and reads
/// short status lines from its standard output (`StreamHelperMessage`). Camera and encoder only run while
/// at least one client receives the picture.
enum CameraStreamHelper {
    static let argument = "--stream"

    /// Returns only if the program should run as the normal service.
    static func runIfRequested(_ arguments: [String]) {
        guard arguments.contains(argument) else { return }
        signal(SIGPIPE, SIG_IGN)
        guard let launch = readLaunch() else { fail("invalid start data") }
        guard !launch.password.isEmpty else { fail("no stream password, set one in the app") }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: break
        case .notDetermined: fail("camera access has not been allowed yet, answer the question on the Mac")
        default: fail("camera access is turned off in System Settings > Privacy & Security > Camera")
        }
        let settings = launch.settings
        for problem in settings.problems { send(.warning("Camera stream: \(problem), using the default")) }
        guard CameraDevices.preferred(uniqueID: launch.device) != nil else {
            fail(launch.device == nil ? "no camera available" : "the chosen camera is not connected")
        }
        // The service ends the helper by closing its standard input or with SIGTERM.
        let server = StreamServer(settings: settings, password: launch.password, device: launch.device)
        let quit = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        signal(SIGTERM, SIG_IGN)
        quit.setEventHandler { server.stop(); exit(0) }
        quit.resume()
        DispatchQueue.global().async {
            _ = FileHandle.standardInput.readDataToEndOfFile()
            DispatchQueue.main.async { server.stop(); exit(0) }
        }
        server.start()
        withExtendedLifetime((server, quit)) { dispatchMain() }
    }

    /// The first line on standard input; the rest of the pipe only signals that the service still runs.
    private static func readLaunch() -> StreamLaunch? {
        var line = Data()
        var byte: UInt8 = 0
        while line.count < 65_536, read(STDIN_FILENO, &byte, 1) == 1 {
            if byte == 0x0A { return try? JSONDecoder().decode(StreamLaunch.self, from: line) }
            line.append(byte)
        }
        return nil
    }

    static func send(_ message: StreamHelperMessage) {
        FileHandle.standardOutput.write(Data((message.line + "\n").utf8))
    }

    static func fail(_ message: String) -> Never {
        send(.warning("Camera stream: \(message)"))
        exit(1)
    }
}

/// One frame from the encoder, ready for RTP.
struct EncodedFrame {
    let nalUnits: [Data]
    let timestamp: UInt32
    let isKeyframe: Bool
}

/// Camera and hardware encoder. Starts on demand and stops when nobody watches.
final class StreamEncoder: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    private let settings: StreamSettings
    private let device: String?
    private let queue = DispatchQueue(label: "mac2mqtt-had.stream.camera")
    /// The server's queue; frames and parameter sets are delivered there.
    private let target: DispatchQueue
    private let onFrame: (EncodedFrame) -> Void
    private var session: AVCaptureSession?
    private var compression: VTCompressionSession?
    private var lastFrameTime: CMTime?
    private var forceKeyframe = false
    /// Keeps the Mac from idle sleep while the camera runs, so a stream does not end when the
    /// sleep timer runs out. The display may still turn off. Sleep on demand is not prevented.
    private var awake: NSObjectProtocol?

    /// SPS and PPS of the running encoder; read on the target queue.
    private(set) var parameters: (sps: Data, pps: Data)?
    var isRunning: Bool { session != nil }

    init(settings: StreamSettings, device: String?, target: DispatchQueue, onFrame: @escaping (EncodedFrame) -> Void) {
        self.settings = settings
        self.device = device
        self.target = target
        self.onFrame = onFrame
    }

    /// Called on the target queue.
    func start() throws {
        guard session == nil else { return }
        guard let camera = CameraDevices.preferred(uniqueID: device) else { throw ShellError.failed("the camera is not connected") }
        let session = AVCaptureSession()
        let input = try AVCaptureDeviceInput(device: camera)
        let output = AVCaptureVideoDataOutput()
        output.alwaysDiscardsLateVideoFrames = true
        // NV12 is what the camera delivers and the encoder takes, without conversion.
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange]
        output.setSampleBufferDelegate(self, queue: queue)
        guard session.canAddInput(input), session.canAddOutput(output) else { throw ShellError.failed("the camera is not usable") }
        session.beginConfiguration()
        session.addInput(input)
        session.addOutput(output)
        let preset: AVCaptureSession.Preset = settings.resolution.height >= 1080 ? .hd1920x1080 : .hd1280x720
        session.sessionPreset = session.canSetSessionPreset(preset) ? preset : .high
        session.commitConfiguration()
        configureFrameRate(camera)
        self.session = session
        awake = ProcessInfo.processInfo.beginActivity(options: .idleSystemSleepDisabled, reason: "Camera stream has a viewer")
        queue.async { self.lastFrameTime = nil }
        session.startRunning()
    }

    /// Called on the target queue.
    func stop() {
        guard let session else { return }
        session.stopRunning()
        self.session = nil
        if let awake { ProcessInfo.processInfo.endActivity(awake) }
        awake = nil
        parameters = nil
        queue.sync {
            if let compression {
                VTCompressionSessionCompleteFrames(compression, untilPresentationTimeStamp: .invalid)
                VTCompressionSessionInvalidate(compression)
            }
            compression = nil
        }
    }

    /// The next frame becomes a keyframe, so that a new client sees a picture at once.
    func requestKeyframe() { queue.async { self.forceKeyframe = true } }

    /// Lowers the camera's own frame rate where it can; otherwise frames are skipped below.
    private func configureFrameRate(_ camera: AVCaptureDevice) {
        let duration = CMTime(value: 1, timescale: CMTimeScale(settings.fps))
        let supported = camera.activeFormat.videoSupportedFrameRateRanges.contains {
            $0.minFrameDuration <= duration && duration <= $0.maxFrameDuration
        }
        guard supported, (try? camera.lockForConfiguration()) != nil else { return }
        camera.activeVideoMinFrameDuration = duration
        camera.activeVideoMaxFrameDuration = duration
        camera.unlockForConfiguration()
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let image = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let time = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        // Keep the frame rate even when the camera delivers more.
        let interval = CMTime(value: 1, timescale: CMTimeScale(settings.fps))
        if let last = lastFrameTime, CMTimeSubtract(time, last) < CMTimeMultiplyByFloat64(interval, multiplier: 0.9) { return }
        lastFrameTime = time
        if compression == nil {
            compression = makeCompression(width: Int32(CVPixelBufferGetWidth(image)), height: Int32(CVPixelBufferGetHeight(image)))
        }
        guard let compression else { return }
        var properties: CFDictionary?
        if forceKeyframe {
            properties = [kVTEncodeFrameOptionKey_ForceKeyFrame: true] as CFDictionary
            forceKeyframe = false
        }
        VTCompressionSessionEncodeFrame(compression, imageBuffer: image, presentationTimeStamp: time, duration: interval,
                                        frameProperties: properties, infoFlagsOut: nil) { [weak self] status, _, sample in
            guard status == noErr, let sample, let self else { return }
            self.deliver(sample)
        }
    }

    private func makeCompression(width: Int32, height: Int32) -> VTCompressionSession? {
        var made: VTCompressionSession?
        // Hardware if the Mac has it; VideoToolbox falls back to software otherwise.
        let specification = [kVTVideoEncoderSpecification_EnableHardwareAcceleratedVideoEncoder: true] as CFDictionary
        guard VTCompressionSessionCreate(allocator: nil, width: width, height: height, codecType: kCMVideoCodecType_H264,
                                         encoderSpecification: specification, imageBufferAttributes: nil,
                                         compressedDataAllocator: nil, outputCallback: nil, refcon: nil,
                                         compressionSessionOut: &made) == noErr, let made
        else {
            CameraStreamHelper.send(.warning("Camera stream: the H.264 encoder could not be started"))
            return nil
        }
        let bitrate = settings.bitrateKbps * 1000
        let values: [CFString: Any] = [
            kVTCompressionPropertyKey_RealTime: true,
            kVTCompressionPropertyKey_ProfileLevel: kVTProfileLevel_H264_Main_AutoLevel,
            kVTCompressionPropertyKey_AllowFrameReordering: false,   // no B-frames: less delay, simpler for clients
            kVTCompressionPropertyKey_AverageBitRate: bitrate,
            // At most 1.5 times the average within one second, so that a scene change does not flood the network.
            kVTCompressionPropertyKey_DataRateLimits: [bitrate * 3 / 2 / 8, 1] as CFArray,
            kVTCompressionPropertyKey_ExpectedFrameRate: settings.fps,
            kVTCompressionPropertyKey_MaxKeyFrameIntervalDuration: 2,
            kVTCompressionPropertyKey_MaxKeyFrameInterval: settings.fps * 2
        ]
        for (key, value) in values { VTSessionSetProperty(made, key: key, value: value as CFTypeRef) }
        VTCompressionSessionPrepareToEncodeFrames(made)
        var hardware: CFBoolean?
        _ = withUnsafeMutablePointer(to: &hardware) {
            VTSessionCopyProperty(made, key: kVTCompressionPropertyKey_UsingHardwareAcceleratedVideoEncoder, allocator: nil, valueOut: $0)
        }
        CameraStreamHelper.send(.log("Camera stream: encoding \(width)x\(height) at \(settings.fps) fps, \(settings.bitrateKbps) kbit/s, "
            + ((hardware.map { CFBooleanGetValue($0) } ?? false) ? "hardware" : "software")))
        return made
    }

    private func deliver(_ sample: CMSampleBuffer) {
        guard let block = CMSampleBufferGetDataBuffer(sample) else { return }
        var length = 0
        var pointer: UnsafeMutablePointer<CChar>?
        guard CMBlockBufferGetDataPointer(block, atOffset: 0, lengthAtOffsetOut: nil, totalLengthOut: &length, dataPointerOut: &pointer) == noErr,
              let pointer else { return }
        let units = H264.nalUnits(avcc: Data(bytes: pointer, count: length))
        let keyframe = H264.isKeyframe(units)
        let parameterSets = keyframe ? CMSampleBufferGetFormatDescription(sample).flatMap(Self.parameterSets) : nil
        let pts = CMSampleBufferGetPresentationTimeStamp(sample)
        let timestamp = UInt32(truncatingIfNeeded: Int64(CMTimeGetSeconds(pts) * Double(RTPPacketizer.clockRate)))
        target.async {
            var all = units
            if let parameterSets {
                self.parameters = parameterSets
                // Parameter sets in-band before every keyframe: a client may join at any keyframe.
                all = [parameterSets.0, parameterSets.1] + units
            }
            self.onFrame(EncodedFrame(nalUnits: all, timestamp: timestamp, isKeyframe: keyframe))
        }
    }

    private static func parameterSets(_ format: CMFormatDescription) -> (Data, Data)? {
        func set(_ index: Int) -> Data? {
            var pointer: UnsafePointer<UInt8>?
            var size = 0
            guard CMVideoFormatDescriptionGetH264ParameterSetAtIndex(format, parameterSetIndex: index, parameterSetPointerOut: &pointer,
                                                                     parameterSetSizeOut: &size, parameterSetCountOut: nil,
                                                                     nalUnitHeaderLengthOut: nil) == noErr, let pointer
            else { return nil }
            return Data(bytes: pointer, count: size)
        }
        guard let sps = set(0), let pps = set(1) else { return nil }
        return (sps, pps)
    }
}

/// The RTSP server: one listener, at most `maxClients` connections, everything on one serial queue.
final class StreamServer: @unchecked Sendable {
    static let maxClients = 2
    /// Camera and encoder keep running this long after the last client, for a quick reconnect.
    static let idleStop: TimeInterval = 10
    /// How long DESCRIBE waits for the encoder's first keyframe.
    static let describeWait: TimeInterval = 5

    let settings: StreamSettings
    private let password: String
    private let queue = DispatchQueue(label: "mac2mqtt-had.stream.server")
    private var listener: NWListener?
    private var clients: [ObjectIdentifier: StreamClient] = [:]
    private lazy var encoder = StreamEncoder(settings: settings, device: device, target: queue) { [weak self] frame in self?.broadcast(frame) }
    private let device: String?
    private var idleTimer: DispatchWorkItem?
    private var reportedClients = -1
    private var waitingForParameters: [@Sendable () -> Void] = []

    init(settings: StreamSettings, password: String, device: String?) {
        self.settings = settings
        self.password = password
        self.device = device
    }

    func start() {
        queue.async { [self] in
            do {
                let parameters = NWParameters.tcp
                parameters.allowLocalEndpointReuse = true
                let listener = try NWListener(using: parameters, on: NWEndpoint.Port(rawValue: UInt16(settings.port))!)
                listener.stateUpdateHandler = { state in
                    switch state {
                    case .ready:
                        CameraStreamHelper.send(.log("Camera stream: listening on \(self.settings.logText)"))
                        CameraStreamHelper.send(.ready)
                        self.reportClients()
                    case .failed(let error):
                        CameraStreamHelper.fail("port \(self.settings.port) is not available: \(error)")
                    default: break
                    }
                }
                listener.newConnectionHandler = { [weak self] connection in self?.accept(connection) }
                listener.start(queue: queue)
                self.listener = listener
            } catch {
                CameraStreamHelper.fail("port \(settings.port) is not available: \(error)")
            }
        }
    }

    func stop() {
        queue.sync {
            listener?.cancel()
            for client in clients.values { client.close() }
            clients.removeAll()
            encoder.stop()
        }
    }

    private func accept(_ connection: NWConnection) {
        let address = Self.address(of: connection.endpoint)
        guard settings.allows(client: address) else {
            CameraStreamHelper.send(.warning("Camera stream: connection from \(address) refused, not in the allowed clients"))
            connection.cancel()
            return
        }
        guard clients.count < Self.maxClients else {
            CameraStreamHelper.send(.warning("Camera stream: connection from \(address) refused, already \(Self.maxClients) clients"))
            connection.cancel()
            return
        }
        let client = StreamClient(connection: connection, address: address, server: self, queue: queue)
        clients[ObjectIdentifier(client)] = client
        client.start()
    }

    // MARK: Called by the clients on the server queue

    func auth() -> DigestAuth { DigestAuth(username: settings.username, password: password) }

    /// Starts camera and encoder if needed and calls back once SPS and PPS are known, or with nil after a timeout.
    func whenParametersReady(_ completion: @escaping @Sendable ((sps: Data, pps: Data)?) -> Void) {
        idleTimer?.cancel()
        if let parameters = encoder.parameters { return completion(parameters) }
        if !encoder.isRunning {
            do {
                try encoder.start()
                CameraStreamHelper.send(.log("Camera stream: camera on"))
            } catch {
                CameraStreamHelper.send(.warning("Camera stream: camera could not be started: \(error)"))
                return completion(nil)
            }
        }
        let once = Once()
        waitingForParameters.append { once.run { completion(self.encoder.parameters) } }
        queue.asyncAfter(deadline: .now() + Self.describeWait) { once.run { completion(nil); self.scheduleIdleStop() } }
    }

    func clientStartedPlaying() {
        idleTimer?.cancel()
        if !encoder.isRunning {
            do { try encoder.start() } catch {
                CameraStreamHelper.send(.warning("Camera stream: camera could not be started: \(error)"))
            }
        }
        encoder.requestKeyframe()
        reportClients()
    }

    func clientStoppedPlaying() {
        reportClients()
        scheduleIdleStop()
    }

    func clientClosed(_ client: StreamClient) {
        clients[ObjectIdentifier(client)] = nil
        reportClients()
        scheduleIdleStop()
    }

    private func scheduleIdleStop() {
        guard !clients.values.contains(where: \.wantsVideo) else { return }
        idleTimer?.cancel()
        let timer = DispatchWorkItem { [weak self] in
            guard let self, !self.clients.values.contains(where: \.wantsVideo), self.encoder.isRunning else { return }
            self.encoder.stop()
            CameraStreamHelper.send(.log("Camera stream: camera off, no clients"))
        }
        idleTimer = timer
        queue.asyncAfter(deadline: .now() + Self.idleStop, execute: timer)
    }

    private func reportClients() {
        let count = clients.values.filter(\.isPlaying).count
        guard count != reportedClients else { return }
        reportedClients = count
        CameraStreamHelper.send(.clients(count))
    }

    private func broadcast(_ frame: EncodedFrame) {
        if encoder.parameters != nil, !waitingForParameters.isEmpty {
            let waiting = waitingForParameters
            waitingForParameters.removeAll()
            waiting.forEach { $0() }
        }
        for client in clients.values where client.isPlaying { client.send(frame) }
    }

    static func address(of endpoint: NWEndpoint) -> String {
        guard case .hostPort(let host, _) = endpoint else { return "\(endpoint)" }
        switch host {
        case .ipv4(let address): return "\(address)"
        case .ipv6(let address): return "\(address)"
        case .name(let name, _): return name
        @unknown default: return "\(host)"
        }
    }
}

/// One client connection. Lives on the server's queue.
final class StreamClient: @unchecked Sendable {
    /// Unanswered bytes after which frames are dropped until the next keyframe: the client cannot keep up.
    static let maxPendingBytes = 2_000_000
    /// A client that has not started playing within this time, or sends nothing for this long while not playing, is closed.
    static let idleTimeout: TimeInterval = 60
    /// After this many wrong passwords the connection is closed.
    static let maxAuthFailures = 3

    let address: String
    private let connection: NWConnection
    private weak var server: StreamServer?
    private let queue: DispatchQueue
    private var parser = RTSPParser()
    private var rtsp: RTSPConnection
    private var packetizer = RTPPacketizer()
    private var pendingBytes = 0
    private var waitingForKeyframe = true
    private var authFailures = 0
    private var closed = false
    private var busy = false   // a request waits for the encoder or a delay; later ones queue up
    private var queued: [RTSPRequest] = []
    private var lastActivity = Date()
    private(set) var isPlaying = false
    /// Between a successful DESCRIBE and PLAY the client counts too, so that the camera does not stop meanwhile.
    private var described = false
    var wantsVideo: Bool { isPlaying || described }

    init(connection: NWConnection, address: String, server: StreamServer, queue: DispatchQueue) {
        self.connection = connection
        self.address = address
        self.server = server
        self.queue = queue
        self.rtsp = RTSPConnection(settings: server.settings, auth: server.auth())
    }

    func start() {
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled: self?.close()
            default: break
            }
        }
        connection.start(queue: queue)
        receive()
        watchIdle()
    }

    func close() {
        guard !closed else { return }
        closed = true
        let wasPlaying = isPlaying
        isPlaying = false
        connection.cancel()
        if wasPlaying { CameraStreamHelper.send(.log("Camera stream: \(address) stopped watching")) }
        server?.clientClosed(self)
    }

    private func watchIdle() {
        queue.asyncAfter(deadline: .now() + 10) { [weak self] in
            guard let self, !self.closed else { return }
            if !self.isPlaying, Date().timeIntervalSince(self.lastActivity) > Self.idleTimeout {
                self.close()
            } else {
                self.watchIdle()
            }
        }
    }

    private func receive() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [weak self] data, _, complete, error in
            guard let self, !self.closed else { return }
            if let data, !data.isEmpty {
                self.lastActivity = Date()
                self.parser.append(data)
                do {
                    while let item = try self.parser.next() {
                        if case .request(let request) = item { self.queued.append(request) }
                    }
                } catch {
                    CameraStreamHelper.send(.warning("Camera stream: \(self.address) sent an invalid request (\(error)), closing"))
                    return self.close()
                }
                self.process()
            }
            if complete || error != nil { return self.close() }
            self.receive()
        }
    }

    private func process() {
        guard !busy, !closed, !queued.isEmpty else { return }
        let request = queued.removeFirst()
        // Only a client with the right password can switch the camera on.
        if rtsp.needsParameters(request), let server {
            busy = true
            server.whenParametersReady { [weak self] parameters in
                guard let self else { return }
                self.busy = false
                self.answer(request, parameters: parameters)
                self.process()
            }
            return
        }
        answer(request, parameters: nil)
        process()
    }

    private func answer(_ request: RTSPRequest, parameters: (sps: Data, pps: Data)?) {
        guard !closed else { return }
        let (response, event) = rtsp.handle(request, parameters: parameters)
        if request.method == "DESCRIBE", response.status == 200 { described = true }
        let reply: @Sendable () -> Void = { self.write(Data(response.text(cseq: request.cseq).utf8)) }
        switch event {
        case .authFailed:
            authFailures += 1
            CameraStreamHelper.send(.warning("Camera stream: wrong user name or password from \(address)"))
            // Slow down guessing: the answer comes late, and after a few tries the connection closes.
            busy = true
            queue.asyncAfter(deadline: .now() + 2) { [weak self] in
                guard let self, !self.closed else { return }
                self.busy = false
                if self.authFailures >= Self.maxAuthFailures { self.replyThenClose(response, request) } else { reply(); self.process() }
            }
        case .play(let channel):
            reply()
            packetizer = RTPPacketizer()
            waitingForKeyframe = true
            if !isPlaying {
                isPlaying = true
                CameraStreamHelper.send(.log("Camera stream: \(address) is watching (channel \(channel))"))
                server?.clientStartedPlaying()
            }
        case .pause:
            reply()
            described = false
            if isPlaying {
                isPlaying = false
                server?.clientStoppedPlaying()
            }
        case .close:
            replyThenClose(response, request)
        case .none:
            reply()
        }
    }

    func send(_ frame: EncodedFrame) {
        guard isPlaying, !closed else { return }
        if waitingForKeyframe {
            guard frame.isKeyframe else { return }
            waitingForKeyframe = false
        }
        if pendingBytes > Self.maxPendingBytes {
            // Too slow: skip to the next keyframe instead of growing the queue.
            waitingForKeyframe = true
            return
        }
        var data = Data()
        for packet in packetizer.packets(nalUnits: frame.nalUnits, timestamp: frame.timestamp) {
            data.append(RTPPacketizer.interleaved(packet, channel: rtsp.channel))
        }
        write(data)
    }

    private func write(_ data: Data, then: (@Sendable () -> Void)? = nil) {
        pendingBytes += data.count
        connection.send(content: data, completion: .contentProcessed { [weak self] error in
            guard let self else { return }
            self.pendingBytes -= data.count
            if error != nil { self.close() }
            then?()
        })
    }

    /// The client gets the answer before the connection closes.
    private func replyThenClose(_ response: RTSPResponse, _ request: RTSPRequest) {
        busy = true
        write(Data(response.text(cseq: request.cseq).utf8)) { [weak self] in self?.close() }
    }
}

/// Runs its block only the first time; used on one serial queue.
private final class Once: @unchecked Sendable {
    private var done = false

    func run(_ block: () -> Void) {
        guard !done else { return }
        done = true
        block()
    }
}
