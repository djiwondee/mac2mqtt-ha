import Foundation
import Security

/// Decides whether a downloaded app may be installed: it must be signed with this project's own
/// certificate and unchanged since. macOS cannot check that by itself, because the certificate is
/// self-signed. No trust settings are needed, since the certificate is compared directly.
public enum UpdateSignature {
    /// SHA-1 fingerprints of the accepted certificates, the form code signing requirements use.
    /// To change the certificate, first release a version that lists the old and the new one, still
    /// signed with the old one. scripts/verify-signature.sh reads the fingerprints from this list.
    public static let pinnedCertificates = [
        "3E0AA45EFCD7F11F30D228823B26DFD27881CEF5"   // Mac2MQTT-HA Code Signing, valid until 2046
    ]

    public enum Failure: Error, Equatable {
        /// Not signed, signed ad hoc or with another certificate, or a different app.
        case notFromThisProject
        /// The signature is broken or files were changed after signing.
        case damaged(OSStatus)
    }

    public static func requirement(identifier: String, certificates: [String]) -> String {
        let leaves = certificates.map { "certificate leaf = H\"\($0)\"" }.joined(separator: " or ")
        return "identifier \"\(identifier)\" and (\(leaves))"
    }

    public static func check(app: URL, identifier: String = AppIdentity.current.bundleID,
                             certificates: [String] = pinnedCertificates) throws {
        // A link would pass with the signature of whatever it points to.
        guard try app.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true else { throw Failure.notFromThisProject }

        var requirement: SecRequirement?
        let text = Self.requirement(identifier: identifier, certificates: certificates)
        guard SecRequirementCreateWithString(text as CFString, [], &requirement) == errSecSuccess, let requirement else {
            throw Failure.notFromThisProject
        }
        var code: SecStaticCode?
        let opened = SecStaticCodeCreateWithPath(app as CFURL, [], &code)
        guard opened == errSecSuccess, let code else { throw Failure.damaged(opened) }

        let flags = SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckAllArchitectures | kSecCSCheckNestedCode)
        switch SecStaticCodeCheckValidity(code, flags, requirement) {
        case errSecSuccess: return
        case errSecCSReqFailed, errSecCSUnsigned: throw Failure.notFromThisProject
        case let status: throw Failure.damaged(status)
        }
    }
}
