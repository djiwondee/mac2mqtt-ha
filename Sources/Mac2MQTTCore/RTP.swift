import Foundation

/// Packs H.264 into RTP packets (RFC 6184, packetization mode 1): small NAL units whole,
/// large ones split into FU-A fragments.
public struct RTPPacketizer: Sendable {
    public static let payloadType: UInt8 = 96
    public static let clockRate = 90_000
    /// Leaves room for the IP, TCP and interleaving headers within a 1500-byte Ethernet frame.
    public static let maxPayload = 1400

    public let ssrc: UInt32
    public private(set) var sequence: UInt16

    public init(ssrc: UInt32 = .random(in: 1...UInt32.max), sequence: UInt16 = .random(in: 0...UInt16.max)) {
        self.ssrc = ssrc
        self.sequence = sequence
    }

    /// The packets of one frame. The marker bit is set on the frame's last packet.
    /// - Parameter nalUnits: the frame's NAL units without start codes or length prefixes.
    public mutating func packets(nalUnits: [Data], timestamp: UInt32) -> [Data] {
        var result: [Data] = []
        let units = nalUnits.filter { !$0.isEmpty }
        for (index, unit) in units.enumerated() {
            let last = index == units.count - 1
            if unit.count <= Self.maxPayload {
                result.append(packet(payload: unit, timestamp: timestamp, marker: last))
                continue
            }
            let header = unit[unit.startIndex]
            let indicator = (header & 0xE0) | 28
            var offset = unit.startIndex + 1
            let chunk = Self.maxPayload - 2
            while offset < unit.endIndex {
                let end = min(offset + chunk, unit.endIndex)
                var fu = Data([indicator, header & 0x1F])
                if offset == unit.startIndex + 1 { fu[1] |= 0x80 }   // start
                if end == unit.endIndex { fu[1] |= 0x40 }   // end
                fu.append(unit[offset..<end])
                result.append(packet(payload: fu, timestamp: timestamp, marker: last && end == unit.endIndex))
                offset = end
            }
        }
        return result
    }

    private mutating func packet(payload: Data, timestamp: UInt32, marker: Bool) -> Data {
        var data = Data(capacity: 12 + payload.count)
        data.append(0x80)   // version 2
        data.append((marker ? 0x80 : 0) | Self.payloadType)
        data.append(contentsOf: [UInt8(sequence >> 8), UInt8(sequence & 0xFF)])
        data.append(contentsOf: [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: timestamp >> $0) })
        data.append(contentsOf: [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: ssrc >> $0) })
        data.append(payload)
        sequence &+= 1
        return data
    }

    /// An RTP packet framed for the RTSP connection itself (RFC 2326, section 10.12).
    public static func interleaved(_ packet: Data, channel: UInt8) -> Data {
        var data = Data([0x24, channel, UInt8(packet.count >> 8), UInt8(packet.count & 0xFF)])
        data.append(packet)
        return data
    }
}

public enum H264 {
    /// NAL units from VideoToolbox's output, where each unit starts with its length (AVCC).
    public static func nalUnits(avcc: Data, lengthSize: Int = 4) -> [Data] {
        var units: [Data] = []
        var offset = avcc.startIndex
        while offset + lengthSize <= avcc.endIndex {
            let length = avcc[offset..<offset + lengthSize].reduce(0) { $0 << 8 | Int($1) }
            offset += lengthSize
            guard length > 0, offset + length <= avcc.endIndex else { break }
            units.append(avcc[offset..<offset + length])
            offset += length
        }
        return units
    }

    public static func isKeyframe(_ units: [Data]) -> Bool {
        units.contains { $0.first.map { $0 & 0x1F == 5 } ?? false }
    }
}

/// The session description a client receives for DESCRIBE.
public enum SDP {
    public static let trackID = "trackID=0"

    /// - Parameters:
    ///   - sps, pps: the encoder's parameter sets; clients can start decoding without waiting for a keyframe.
    public static func describe(sps: Data, pps: Data, fps: Int, sessionID: UInt32) -> String {
        let profile = sps.dropFirst().prefix(3).map { String(format: "%02X", $0) }.joined()
        let lines = [
            "v=0",
            "o=- \(sessionID) 1 IN IP4 0.0.0.0",
            "s=Mac2MQTT-HA camera",
            "c=IN IP4 0.0.0.0",
            "t=0 0",
            "a=control:*",
            "a=range:npt=0-",
            "m=video 0 RTP/AVP \(RTPPacketizer.payloadType)",
            "a=rtpmap:\(RTPPacketizer.payloadType) H264/\(RTPPacketizer.clockRate)",
            "a=fmtp:\(RTPPacketizer.payloadType) packetization-mode=1;profile-level-id=\(profile);"
                + "sprop-parameter-sets=\(sps.base64EncodedString()),\(pps.base64EncodedString())",
            "a=framerate:\(fps)",
            "a=control:\(trackID)"
        ]
        return lines.joined(separator: "\r\n") + "\r\n"
    }
}
