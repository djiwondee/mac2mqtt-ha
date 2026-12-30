import Foundation
import Security

/// A socket in a folder that only this user can open, for handing something over between the app and the service.
public final class LocalSocket {
    public struct Failure: Error, CustomStringConvertible {
        public let description: String
        init(_ what: String) { description = "\(what): \(String(cString: strerror(errno)))" }
        init(text: String) { description = text }
    }

    public let descriptor: Int32

    init(descriptor: Int32) {
        self.descriptor = descriptor
        // A partner that is gone must be an error, not the end of this process.
        var on: Int32 = 1
        setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
    }

    deinit { close(descriptor) }

    /// Listens in a new folder, which is removed again when the closure returns.
    public static func listening<T>(_ body: (_ socket: LocalSocket, _ path: String) throws -> T) throws -> T {
        var template = Array((NSTemporaryDirectory() + "mac2mqtt-ha.XXXXXX").utf8CString)
        guard mkdtemp(&template) != nil else { throw Failure("temporary folder") }   // rights 0700
        let folder = String(decoding: template.dropLast().map(UInt8.init(bitPattern:)), as: UTF8.self), path = folder + "/s"
        defer { unlink(path); rmdir(folder) }
        let socket = try open()
        guard try withAddress(path, { bind(socket.descriptor, $0, $1) }) == 0, listen(socket.descriptor, 1) == 0 else { throw Failure("socket") }
        return try body(socket, path)
    }

    public static func connect(to path: String) throws -> LocalSocket {
        let socket = try open()
        guard try withAddress(path, { Darwin.connect(socket.descriptor, $0, $1) }) == 0 else { throw Failure("connection") }
        return socket
    }

    private static func open() throws -> LocalSocket {
        let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
        guard descriptor >= 0 else { throw Failure("socket") }
        _ = fcntl(descriptor, F_SETFD, FD_CLOEXEC)
        return LocalSocket(descriptor: descriptor)
    }

    private static func withAddress(_ path: String, _ body: (UnsafePointer<sockaddr>, socklen_t) -> Int32) throws -> Int32 {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else { throw Failure(text: "socket path is too long") }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }
        return withUnsafePointer(to: &address) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { body($0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }
    }

    public func accept(until deadline: Date) throws -> LocalSocket {
        try wait(until: deadline)
        let descriptor = Darwin.accept(self.descriptor, nil, nil)
        guard descriptor >= 0 else { throw Failure("connection") }
        _ = fcntl(descriptor, F_SETFD, FD_CLOEXEC)
        return LocalSocket(descriptor: descriptor)
    }

    /// Everything until the partner closes the connection.
    public func readAll(maxLength: Int, until deadline: Date) throws -> Data {
        var data = Data(), buffer = [UInt8](repeating: 0, count: 65536)
        while true {
            try wait(until: deadline)
            let count = read(descriptor, &buffer, buffer.count)
            if count == 0 { return data }
            guard count > 0 else { throw Failure("reading") }
            data.append(contentsOf: buffer.prefix(count))
            guard data.count <= maxLength else { throw Failure(text: "answer is too long") }
        }
    }

    public func write(_ data: Data) throws {
        try data.withUnsafeBytes { bytes in
            var sent = 0
            while sent < bytes.count {
                let count = Darwin.write(descriptor, bytes.baseAddress! + sent, bytes.count - sent)
                if count < 0, errno == EINTR { continue }
                guard count > 0 else { throw Failure("writing") }
                sent += count
            }
        }
    }

    /// The partner has everything now; an answer can still come.
    public func finishWriting() { shutdown(descriptor, SHUT_WR) }

    private func wait(until deadline: Date) throws {
        while true {
            var entry = pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)
            let result = poll(&entry, 1, Int32(max(0, deadline.timeIntervalSinceNow * 1000)))
            if result > 0 { return }
            if result == 0 { throw Failure(text: "no answer in time") }
            guard errno == EINTR else { throw Failure("waiting") }
        }
    }

    // MARK: Who is at the other end

    /// The process at the other end, only if it runs exactly the program in this file, as macOS itself knows it.
    /// A path or a process number could belong to something else by now, the audit token cannot.
    public func partner(running program: URL) -> pid_t? {
        var token = audit_token_t(), size = socklen_t(MemoryLayout<audit_token_t>.size)
        guard getsockopt(descriptor, SOL_LOCAL, LOCAL_PEERTOKEN, &token, &size) == 0 else { return nil }
        let tokenData = withUnsafeBytes(of: &token) { Data($0) }

        var file: SecStaticCode?, information: CFDictionary?, requirement: SecRequirement?, code: SecCode?
        guard SecStaticCodeCreateWithPath(program as CFURL, [], &file) == errSecSuccess, let file,
              SecCodeCopySigningInformation(file, [], &information) == errSecSuccess,
              let hash = (information as? [String: Any])?[kSecCodeInfoUnique as String] as? Data,
              SecRequirementCreateWithString("cdhash H\"\(hash.map { String(format: "%02x", $0) }.joined())\"" as CFString, [], &requirement) == errSecSuccess,
              SecCodeCopyGuestWithAttributes(nil, [kSecGuestAttributeAudit: tokenData] as CFDictionary, [], &code) == errSecSuccess, let code,
              SecCodeCheckValidity(code, [], requirement) == errSecSuccess else { return nil }
        return pid_t(bitPattern: token.val.5)
    }
}
