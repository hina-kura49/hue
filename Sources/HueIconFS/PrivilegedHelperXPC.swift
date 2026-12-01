import Foundation
import Security

/// The XPC interface of the optional privileged helper daemon (see docs/privileged-helper.md).
///
/// It is only used when Hue.app was built with `PRIVILEGED_HELPER=1` and signed with a Developer ID. The
/// daemon accepts exactly the `HelperCommand` language (set or remove the custom icon of an .app under
/// /Applications or the caller's ~/Applications) and nothing else.
@objc public protocol HuePrivilegedHelperProtocol {
    /// Runs `HelperCommand` arguments and replies with one "ok <path>" / "error <path>: why" line per command.
    func run(_ arguments: [String], withReply reply: @escaping (String) -> Void)
    /// Replies with the daemon's version, so the app can tell when an older daemon is still installed.
    func version(withReply reply: @escaping (String) -> Void)
}

public enum PrivilegedHelperXPC {
    /// launchd label and Mach service name of the daemon.
    public static let label = "io.github.hina-kura49.hue.helper"
    /// File name of the launchd plist inside Hue.app/Contents/Library/LaunchDaemons.
    public static let plistName = label + ".plist"
    /// Code-signing identifiers of the app and the helper.
    public static let appIdentifier = "io.github.hina-kura49.hue"
    public static let helperIdentifier = label
    /// Bumped when the protocol or the daemon's rules change.
    public static let version = "1"

    /// The Team ID the running process is signed with, or nil when it is ad-hoc signed or unsigned.
    public static func ownTeamID() -> String? {
        var code: SecCode?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code else { return nil }
        var staticCode: SecStaticCode?
        guard SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode else { return nil }
        var info: CFDictionary?
        guard SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let dict = info as? [String: Any] else { return nil }
        return dict[kSecCodeInfoTeamIdentifier as String] as? String
    }

    /// A code-signing requirement for a Developer ID signed `identifier` from `teamID`.
    /// Team IDs are 10 upper-case letters and digits; anything else yields nil so a bad value can't widen the rule.
    public static func requirement(identifier: String, teamID: String) -> String? {
        guard teamID.count == 10, teamID.allSatisfy({ $0.isASCII && ($0.isUppercase || $0.isNumber) }) else { return nil }
        return "anchor apple generic and identifier \"\(identifier)\" and certificate leaf[subject.OU] = \"\(teamID)\""
    }
}
