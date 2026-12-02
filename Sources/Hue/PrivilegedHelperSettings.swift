import SwiftUI
import AppKit
import HueCore

/// Settings › Permissions rows for the optional privileged helper. Shows nothing unless this build bundles the
/// helper and is Developer ID signed (see docs/privileged-helper.md), so unsigned builds look as before.
///
/// The user approves the helper in System Settings, outside Hue, so the state is read again when the rows appear,
/// whenever Hue becomes active, and every couple of seconds for a minute after Allow / Open Login Items.
struct PrivilegedHelperSettings: View {
    @EnvironmentObject var model: AppModel
    @State private var error: String?
    @State private var polling: Task<Void, Never>?

    /// How often and how long to re-check after sending the user to System Settings.
    static let pollInterval: Duration = .seconds(2)
    static let pollAttempts = 30

    private var state: PrivilegedHelper.State { model.helperState }

    var body: some View {
        Group {
            if state != .unavailable {
                rows
            }
        }
        .onAppear { model.refreshPrivilegedHelper() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refreshPrivilegedHelper()
        }
        .onDisappear { polling?.cancel(); polling = nil }
    }

    @ViewBuilder private var rows: some View {
        LabeledContent("Change all apps without a password") {
            Text(state == .installed ? L("On") : state == .needsApproval ? L("Waiting for approval") : L("Off"))
                .foregroundStyle(state == .installed ? .green : .secondary)
        }
        switch state {
        case .installed:
            Button("Uninstall the Hue helper") {
                Task {
                    do { try await PrivilegedHelper.uninstall() } catch { self.error = error.localizedDescription }
                    model.refreshPrivilegedHelper()
                }
            }
        case .needsApproval:
            Button("Open Login Items settings") { PrivilegedHelper.openApprovalSettings(); pollForApproval() }
                .help("Switch Hue on under System Settings › General › Login Items › Allow in the Background")
        default:
            Button("Allow changing all apps…") {
                do { try PrivilegedHelper.install() } catch { self.error = error.localizedDescription }
                pollForApproval()
            }
            .help("Installs a small helper once (macOS asks for your administrator password). It can only set or remove custom icons of apps in /Applications and ~/Applications.")
        }
        Text("The helper runs as root, accepts requests only from this copy of Hue (checked by its code signature), and can do nothing but set or remove custom app icons in /Applications and ~/Applications. Uninstall it here at any time.")
            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        if let error {
            Text(error).font(.callout).foregroundStyle(.red)
        }
    }

    /// Re-reads the state now and then briefly, until the helper is on or a minute has passed.
    private func pollForApproval() {
        model.refreshPrivilegedHelper()
        polling?.cancel()
        polling = Task { @MainActor in
            for _ in 0..<Self.pollAttempts {
                try? await Task.sleep(for: Self.pollInterval)
                if Task.isCancelled { return }
                model.refreshPrivilegedHelper()
                if model.helperState == .installed { return }
            }
        }
    }
}
