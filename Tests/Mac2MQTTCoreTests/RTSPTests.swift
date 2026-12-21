import Foundation
import Testing
@testable import Mac2MQTTCore

@Suite struct RTSPParserTests {
    private func items(_ text: String, chunked: Bool = false) throws -> [RTSPParser.Item] {
        var parser = RTSPParser()
        var result: [RTSPParser.Item] = []
        let data = Data(text.utf8)
        for chunk in chunked ? data.map({ Data([$0]) }) : [data] {
            parser.append(chunk)
            while let item = try parser.next() { result.append(item) }
        }
        return result
    }

    @Test func parsesRequestsAlsoWhenTheyArriveByteByByte() throws {
        let text = "OPTIONS rtsp://imac.local:8554/camera RTSP/1.0\r\nCSeq: 1\r\nUser-Agent: Lavf\r\n\r\n"
            + "GET_PARAMETER rtsp://imac.local:8554/camera RTSP/1.0\r\nCSeq: 2\r\nContent-Length: 4\r\n\r\nping"
        for chunked in [false, true] {
            let parsed = try items(text, chunked: chunked)
            #expect(parsed.count == 2)
            guard case .request(let first) = parsed[0], case .request(let second) = parsed[1] else { Issue.record("no requests"); return }
            #expect(first.method == "OPTIONS" && first.cseq == "1" && first.headers["user-agent"] == "Lavf")
            #expect(second.method == "GET_PARAMETER" && second.cseq == "2")
        }
    }

    @Test func skipsRTCPFromTheClient() throws {
        var parser = RTSPParser()
        parser.append(Data([0x24, 1, 0, 3, 9, 9, 9]) + Data("OPTIONS * RTSP/1.0\r\nCSeq: 3\r\n\r\n".utf8))
        #expect(try parser.next() == .interleaved(channel: 1, length: 3))
        guard case .request(let request) = try parser.next() else { Issue.record("no request"); return }
        #expect(request.uri == "*")
    }

    @Test(arguments: [
        "GET / HTTP/1.1\r\nHost: x\r\n\r\n",
        "OPTIONS rtsp://x/camera RTSP/1.0\r\nno colon here\r\n\r\n",
        "OPTIONS rtsp://x/camera RTSP/1.0\r\nContent-Length: 99999\r\n\r\n",
        "OPTIONS rtsp://x/camera RTSP/1.0\r\nContent-Length: -1\r\n\r\n",
        "options rtsp://x/camera RTSP/1.0\r\n\r\n"
    ])
    func rejectsWhatIsNotRTSP(text: String) {
        #expect(throws: RTSPParser.Invalid.self) { try items(text) }
    }

    @Test func rejectsEndlessHeaders() {
        var parser = RTSPParser()
        parser.append(Data(String(repeating: "x", count: RTSPParser.maxHeaderBytes + 1).utf8))
        #expect(throws: RTSPParser.Invalid.self) { try parser.next() }
        var many = RTSPParser()
        many.append(Data(("OPTIONS * RTSP/1.0\r\n" + String(repeating: "X-A: b\r\n", count: 40) + "\r\n").utf8))
        #expect(throws: RTSPParser.Invalid.self) { try many.next() }
    }

    @Test func responseText() {
        let text = RTSPResponse(200, headers: [("Public", "OPTIONS")], body: "v=0\r\n").text(cseq: "7")
        #expect(text == "RTSP/1.0 200 OK\r\nCSeq: 7\r\nServer: Mac2MQTT-HA\r\nPublic: OPTIONS\r\nContent-Length: 5\r\n\r\nv=0\r\n")
    }
}

@Suite struct DigestAuthTests {
    /// The example from RFC 2617, section 3.5.
    @Test func rfcExampleWithQop() {
        let auth = DigestAuth(username: "Mufasa", password: "Circle Of Life", realm: "testrealm@host.com", nonce: "dcd98b7102dd2f0e8b11d0f600bfb0c093")
        let header = #"Digest username="Mufasa", realm="testrealm@host.com", nonce="dcd98b7102dd2f0e8b11d0f600bfb0c093", "#
            + #"uri="/dir/index.html", qop=auth, nc=00000001, cnonce="0a4f113b", response="6629fae49393a05397450978507c4ef1", "#
            + #"opaque="5ccc069c403ebaf9f0171e9517f40e41""#
        #expect(auth.verify(header: header, method: "GET"))
        #expect(!auth.verify(header: header, method: "POST"))
    }

    private func header(_ auth: DigestAuth, user: String = "ha", password: String = "secret", method: String = "DESCRIBE",
                        uri: String = "rtsp://imac.local:8554/camera", nonce: String? = nil) -> String {
        let ha1 = DigestAuth.md5("\(user):\(auth.realm):\(password)"), ha2 = DigestAuth.md5("\(method):\(uri)")
        let nonce = nonce ?? auth.nonce
        return #"Digest username="\#(user)", realm="\#(auth.realm)", nonce="\#(nonce)", uri="\#(uri)", response="\#(DigestAuth.md5("\(ha1):\(nonce):\(ha2)"))""#
    }

    @Test func withoutQopAsFFmpegSendsIt() {
        let auth = DigestAuth(username: "ha", password: "secret")
        #expect(auth.verify(header: header(auth), method: "DESCRIBE"))
        #expect(!auth.verify(header: header(auth, password: "wrong"), method: "DESCRIBE"))
        #expect(!auth.verify(header: header(auth, user: "other"), method: "DESCRIBE"))
        #expect(!auth.verify(header: header(auth, nonce: "0123"), method: "DESCRIBE"))
        #expect(!auth.verify(header: "Basic aGE6c2VjcmV0", method: "DESCRIBE"))
        #expect(!auth.verify(header: nil, method: "DESCRIBE"))
        #expect(!auth.verify(header: "Digest username=\"ha", method: "DESCRIBE"))
    }

    @Test func emptyPasswordNeverLetsAnyoneIn() {
        let auth = DigestAuth(username: "ha", password: "")
        #expect(!auth.verify(header: header(auth, password: ""), method: "DESCRIBE"))
    }

    @Test func challengeNamesRealmAndNonce() {
        let auth = DigestAuth(username: "ha", password: "x", nonce: "abc")
        #expect(auth.challenge == #"Digest realm="Mac2MQTT-HA", nonce="abc", algorithm=MD5"#)
        #expect(DigestAuth.makeNonce().count == 32 && DigestAuth.makeNonce() != DigestAuth.makeNonce())
    }
}

@Suite struct RTPTests {
    @Test func smallNALUnitsGoWholeWithMarkerOnTheLast() {
        var packetizer = RTPPacketizer(ssrc: 0x01020304, sequence: 0xFFFF)
        let packets = packetizer.packets(nalUnits: [Data([0x67, 1, 2]), Data([0x68, 3]), Data([0x65, 4, 5])], timestamp: 0x0A0B0C0D)
        #expect(packets.count == 3)
        #expect(packets[0] == Data([0x80, 96, 0xFF, 0xFF, 0x0A, 0x0B, 0x0C, 0x0D, 1, 2, 3, 4, 0x67, 1, 2]))
        #expect(packets[1][2...3] == Data([0, 0]))   // the sequence number wraps around
        #expect(packets[2][1] == 0x80 | 96)
        #expect(packets[0][1] == 96 && packets[1][1] == 96)
        #expect(packetizer.sequence == 2)
    }

    @Test func largeNALUnitsAreSplitIntoFUA() {
        var packetizer = RTPPacketizer(ssrc: 1, sequence: 0)
        let unit = Data([0x65] + (0..<3000).map { UInt8($0 % 251) })
        let packets = packetizer.packets(nalUnits: [unit], timestamp: 0)
        #expect(packets.count == 3)
        #expect(packets.allSatisfy { $0.count <= 12 + RTPPacketizer.maxPayload })
        #expect(packets.map { $0[12] } == [0x7C, 0x7C, 0x7C])   // NRI of the unit, type 28
        #expect(packets.map { $0[13] } == [0x85, 0x05, 0x45])   // start, middle, end, type 5
        #expect(packets.map { $0[1] & 0x80 } == [0, 0, 0x80])
        let joined = packets.reduce(Data([0x65])) { $0 + $1.dropFirst(14) }
        #expect(joined == unit)
    }

    @Test func interleavedFraming() {
        #expect(RTPPacketizer.interleaved(Data(repeating: 7, count: 300), channel: 2).prefix(4) == Data([0x24, 2, 0x01, 0x2C]))
    }

    @Test func nalUnitsFromAVCC() {
        let avcc = Data([0, 0, 0, 2, 0x67, 1, 0, 0, 0, 1, 0x65, 0, 0, 0, 9])   // the last length runs past the end
        let units = H264.nalUnits(avcc: avcc)
        #expect(units == [Data([0x67, 1]), Data([0x65])])
        #expect(H264.isKeyframe(units))
        #expect(!H264.isKeyframe([Data([0x41, 0])]))
    }

    @Test func sdpCarriesProfileAndParameterSets() {
        let sdp = SDP.describe(sps: Data([0x67, 0x64, 0x00, 0x1F, 0xAC]), pps: Data([0x68, 0xEE]), fps: 15, sessionID: 42)
        #expect(sdp.contains("a=rtpmap:96 H264/90000\r\n"))
        #expect(sdp.contains("profile-level-id=64001F;sprop-parameter-sets=Z2QAH6w=,aO4="))
        #expect(sdp.contains("a=control:trackID=0\r\n"))
        #expect(sdp.hasPrefix("v=0\r\no=- 42 1 IN IP4 0.0.0.0\r\n"))
    }
}

@Suite struct RTSPConnectionTests {
    private let uri = "rtsp://imac.local:8554/camera"
    private let parameters = (sps: Data([0x67, 0x42, 0xC0, 0x1F]), pps: Data([0x68, 0xCE]))

    private func connection() -> (RTSPConnection, DigestAuth) {
        let auth = DigestAuth(username: "mac2mqtt", password: "secret", nonce: "n1")
        return (RTSPConnection(settings: StreamSettings(nil, defaultHost: "imac.local"), auth: auth, sessionID: "S1"), auth)
    }

    private func request(_ method: String, _ uri: String, auth: DigestAuth?, _ extra: [String: String] = [:]) -> RTSPRequest {
        var headers = extra
        headers["cseq"] = "1"
        if let auth {
            let ha1 = DigestAuth.md5("mac2mqtt:\(auth.realm):secret"), ha2 = DigestAuth.md5("\(method):\(uri)")
            headers["authorization"] = #"Digest username="mac2mqtt", realm="\#(auth.realm)", nonce="\#(auth.nonce)", uri="\#(uri)", response="\#(DigestAuth.md5("\(ha1):\(auth.nonce):\(ha2)"))""#
        }
        return RTSPRequest(method: method, uri: uri, headers: headers)
    }

    @Test func onlyAVerifiedDescribeMayStartTheCamera() {
        let (rtsp, auth) = connection()
        let otherNonce = DigestAuth(username: "mac2mqtt", password: "secret", nonce: "n2")
        #expect(rtsp.needsParameters(request("DESCRIBE", uri, auth: auth)))
        #expect(!rtsp.needsParameters(request("DESCRIBE", uri, auth: nil)))
        #expect(!rtsp.needsParameters(request("DESCRIBE", uri, auth: otherNonce)))
        #expect(!rtsp.needsParameters(request("DESCRIBE", "rtsp://imac.local:8554/other", auth: auth)))
        #expect(!rtsp.needsParameters(request("SETUP", uri, auth: auth)))
    }

    @Test func fullExchangeAsFFmpegDoesIt() {
        var (rtsp, auth) = connection()
        #expect(rtsp.handle(request("OPTIONS", uri, auth: nil), parameters: nil).0.status == 200)

        let challenge = rtsp.handle(request("DESCRIBE", uri, auth: nil), parameters: parameters)
        #expect(challenge.0.status == 401 && challenge.1 == .none)
        #expect(challenge.0.header("WWW-Authenticate")?.contains(#"nonce="n1""#) == true)

        let describe = rtsp.handle(request("DESCRIBE", uri, auth: auth), parameters: parameters)
        #expect(describe.0.status == 200)
        #expect(describe.0.header("Content-Base") == uri + "/")
        #expect(describe.0.body.contains("sprop-parameter-sets="))

        let setup = rtsp.handle(request("SETUP", uri + "/trackID=0", auth: auth, ["transport": "RTP/AVP/TCP;unicast;interleaved=2-3"]),
                                parameters: parameters)
        #expect(setup.0.status == 200)
        #expect(setup.0.header("Transport") == "RTP/AVP/TCP;unicast;interleaved=2-3")
        #expect(setup.0.header("Session") == "S1;timeout=60")

        let play = rtsp.handle(request("PLAY", uri + "/", auth: auth, ["session": "S1"]), parameters: parameters)
        #expect(play.0.status == 200 && play.1 == .play(channel: 2))
        #expect(rtsp.state == .playing)

        #expect(rtsp.handle(request("GET_PARAMETER", uri, auth: auth, ["session": "S1"]), parameters: nil).0.status == 200)
        #expect(rtsp.handle(request("TEARDOWN", uri, auth: auth, ["session": "S1"]), parameters: nil).1 == .close)
    }

    @Test func wrongPasswordIsReported() {
        var (rtsp, _) = connection()
        let wrong = DigestAuth(username: "mac2mqtt", password: "secret", nonce: "other")
        let response = rtsp.handle(request("DESCRIBE", uri, auth: wrong), parameters: parameters)
        #expect(response.0.status == 401 && response.1 == .authFailed)
    }

    @Test func onlyTheOnePathExists() {
        var (rtsp, auth) = connection()
        for other in ["rtsp://imac.local:8554/other", "rtsp://imac.local:8554/camera/x/y", "http://imac.local/camera"] {
            #expect(rtsp.handle(request("DESCRIBE", other, auth: auth), parameters: parameters).0.status == 404, "\(other)")
        }
    }

    @Test func recordingAndUDPAreRefused() {
        var (rtsp, auth) = connection()
        #expect(rtsp.handle(request("ANNOUNCE", uri, auth: auth), parameters: nil).0.status == 405)
        #expect(rtsp.handle(request("RECORD", uri, auth: auth), parameters: nil).0.status == 405)
        let udp = request("SETUP", uri + "/trackID=0", auth: auth, ["transport": "RTP/AVP;unicast;client_port=5000-5001"])
        #expect(rtsp.handle(udp, parameters: nil).0.status == 461)
    }

    @Test func playNeedsSetupAndTheRightSession() {
        var (rtsp, auth) = connection()
        #expect(rtsp.handle(request("PLAY", uri, auth: auth), parameters: nil).0.status == 455)
        _ = rtsp.handle(request("SETUP", uri + "/trackID=0", auth: auth, ["transport": "RTP/AVP/TCP;interleaved=0-1"]), parameters: nil)
        #expect(rtsp.handle(request("PLAY", uri, auth: auth, ["session": "WRONG"]), parameters: nil).0.status == 454)
    }

    @Test func describeWaitsForTheEncoder() {
        var (rtsp, auth) = connection()
        #expect(rtsp.handle(request("DESCRIBE", uri, auth: auth), parameters: nil).0.status == 503)
    }

    @Test func transportVariants() {
        #expect(RTSPConnection.interleavedChannels("RTP/AVP/TCP;unicast;interleaved=4-5")! == (4, 5))
        #expect(RTSPConnection.interleavedChannels("RTP/AVP;unicast;client_port=1-2,RTP/AVP/TCP;interleaved=0-1")! == (0, 1))
        #expect(RTSPConnection.interleavedChannels("RTP/AVP/TCP;unicast")! == (0, 1))
        #expect(RTSPConnection.interleavedChannels("RTP/AVP;unicast;client_port=1-2") == nil)
    }
}
