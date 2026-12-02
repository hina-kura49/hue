import Foundation
import AppKit
import ServiceManagement
import HueIconFS

/// The optional privileged helper: a root launchd daemon registered with SMAppService, so the user approves
/// once ("Allow changing all apps") instead of typing a password for every batch of system-owned apps.
///
/// Off by default. It is only offered when Hue.app was built with `PRIVILEGED_HELPER=1` (which bundles the
/// launchd plist) and is signed with a Developer ID (the daemon checks the caller's signature against its own
/// Team ID). Otherwise Hue keeps using the administrator prompt (AdminIconWriter). See docs/privileged-helper.md.
public enum PrivilegedHelper {
    public enum State: Equatable {
        /// This build doesn't include the helper, or isn't Developer ID signed. Hue uses the administrator prompt.
        case unavailable
        case notInstalled
        /// Registered, but the user still has to switch it on in System Settings › General › Login Items.
        case needsApproval
        case installed
    }

    public enum HelperError: LocalizedError {
        case unavailable
        case connection(String)
        public var errorDescription: String? {
            switch self {
            case .unavailable: L("The Hue helper is not available in this build.")
            case .connection(let why): L("Could not reach the Hue helper: \(why)")
            }
        }
    }

    static var service: SMAppService { SMAppService.daemon(plistName: PrivilegedHelperXPC.plistName) }

    /// True when the launchd plist is bundled and Hue itself is signed with a Team ID.
    public static var isBundled: Bool {
        let plist = Bundle.main.bundleURL
            .appendingPathComponent("Contents/Library/LaunchDaemons/\(PrivilegedHelperXPC.plistName)")
        return FileManager.default.fileExists(atPath: plist.path) && PrivilegedHelperXPC.ownTeamID() != nil
    }

    public static var state: State {
        guard isBundled else { return .unavailable }
        switch service.status {
        case .enabled: return .installed
        case .requiresApproval: return .needsApproval
        default: return .notInstalled
        }
    }

    /// Registers the daemon. macOS asks for approval (an administrator password) once; if it wants the user to
    /// switch it on in Login Items instead, this opens that page.
    public static func install() throws {
        guard isBundled else { throw HelperError.unavailable }
        do {
            try service.register()
        } catch {
            if service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems(); return }
            throw error
        }
        if service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
    }

    /// Opens System Settings › General › Login Items, where the user switches the helper on.
    public static func openApprovalSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    /// Unregisters the daemon; Hue goes back to the administrator prompt.
    public static func uninstall() async throws {
        guard isBundled else { return }
        try await service.unregister()
    }

    /// The admin performer used when the daemon is installed: same operations as AdminIconWriter.perform,
    /// sent over XPC instead of through the administrator prompt.
    public static func perform(_ ops: [AdminIconWriter.Operation]) throws -> [String: String] {
        guard !ops.isEmpty else { return [:] }
        guard let team = PrivilegedHelperXPC.ownTeamID(),
              let requirement = PrivilegedHelperXPC.requirement(identifier: PrivilegedHelperXPC.helperIdentifier, teamID: team)
        else { throw HelperError.unavailable }

        let work = FileManager.default.temporaryDirectory.appendingPathComponent("hue-helper-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: work) }
        var commands: [HelperCommand] = []
        for (i, op) in ops.enumerated() {
            switch op {
            case .set(let path, let image):
                let folder = work.appendingPathComponent("\(i)", isDirectory: true)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let ok = DispatchQueue.main.sync_ifNeeded {
                    NSWorkspace.shared.setIcon(IconApplier.iconImage(image), forFile: folder.path, options: [])
                }
                guard ok else { throw AdminIconWriter.AdminError.failed(L("Could not prepare the icon for \(path).")) }
                commands.append(.setIcon(app: path, source: folder.path))
            case .remove(let path, let date):
                commands.append(.removeIcon(app: path, modificationDate: date?.timeIntervalSince1970 ?? 0))
            }
        }

        let connection = NSXPCConnection(machServiceName: PrivilegedHelperXPC.label, options: .privileged)
        connection.remoteObjectInterface = NSXPCInterface(with: HuePrivilegedHelperProtocol.self)
        // Only talk to a daemon signed as hue-helper by our own Team.
        connection.setCodeSigningRequirement(requirement)
        connection.resume()
        defer { connection.invalidate() }

        var failure: Error?
        var output = ""
        let proxy = connection.synchronousRemoteObjectProxyWithErrorHandler { failure = $0 } as? HuePrivilegedHelperProtocol
        proxy?.run(commands.flatMap(\.arguments)) { output = $0 }
        if let failure { throw HelperError.connection(failure.localizedDescription) }
        guard proxy != nil else { throw HelperError.connection("no proxy") }
        return AdminIconWriter.parseResults(output, expected: ops.map(\.path))
    }
}

private extension DispatchQueue {
    func sync_ifNeeded<T>(_ work: () -> T) -> T {
        Thread.isMainThread ? work() : sync(execute: work)
    }
}
