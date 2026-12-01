import Foundation
import HueIconFS

/// `hue-helper --daemon`: the optional privileged helper, run as root by launchd after the user approves it
/// once (SMAppService, see docs/privileged-helper.md). It is off unless Hue.app was built with
/// PRIVILEGED_HELPER=1 and signed with a Developer ID.
///
/// Only processes signed as Hue.app by the same Team as this daemon may connect (checked by the system via
/// NSXPCConnection.setCodeSigningRequirement). An ad-hoc signed daemon has no Team ID and refuses everyone.
enum HelperDaemon {
    static func run() -> Never {
        guard let team = PrivilegedHelperXPC.ownTeamID(),
              let requirement = PrivilegedHelperXPC.requirement(identifier: PrivilegedHelperXPC.appIdentifier, teamID: team)
        else {
            FileHandle.standardError.write(Data("hue-helper: not signed with a Developer ID; refusing to serve\n".utf8))
            exit(1)
        }
        let delegate = ListenerDelegate(requirement: requirement)
        let listener = NSXPCListener(machServiceName: PrivilegedHelperXPC.label)
        listener.delegate = delegate
        listener.resume()
        withExtendedLifetime(delegate) { dispatchMain() }
    }
}

final class ListenerDelegate: NSObject, NSXPCListenerDelegate {
    let requirement: String
    init(requirement: String) { self.requirement = requirement }

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        // The system rejects every message from a peer that doesn't satisfy the requirement.
        connection.setCodeSigningRequirement(requirement)
        connection.exportedInterface = NSXPCInterface(with: HuePrivilegedHelperProtocol.self)
        connection.exportedObject = HelperService(uid: connection.effectiveUserIdentifier)
        connection.resume()
        return true
    }
}

final class HelperService: NSObject, HuePrivilegedHelperProtocol {
    /// Folders this connection may touch: /Applications and the calling user's ~/Applications only.
    let roots: [String]

    init(uid: uid_t) {
        var homes: [String] = []
        if let pw = getpwuid(uid), let dir = pw.pointee.pw_dir {
            let home = String(cString: dir)
            if home.hasPrefix("/Users/") { homes.append(home) }
        }
        roots = HelperCommand.allowedRoots(homes: homes)
    }

    func run(_ arguments: [String], withReply reply: @escaping (String) -> Void) {
        let commands: [HelperCommand]
        do {
            commands = try HelperCommand.parse(arguments)
        } catch {
            reply("error -: \(error)")
            return
        }
        let lines = commands.map { cmd in
            HelperCommand.run(cmd, roots: roots).map { "error \(cmd.app): \($0)" } ?? "ok \(cmd.app)"
        }
        reply(lines.joined(separator: "\n"))
    }

    func version(withReply reply: @escaping (String) -> Void) {
        reply(PrivilegedHelperXPC.version)
    }
}
