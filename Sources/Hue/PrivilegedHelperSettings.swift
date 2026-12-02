import SwiftUI
import HueCore

/// Settings › Permissions rows for the optional privileged helper. Shows nothing unless this build bundles the
/// helper and is Developer ID signed (see docs/privileged-helper.md), so unsigned builds look as before.
struct PrivilegedHelperSettings: View {
    @State private var state = PrivilegedHelper.state
    @State private var error: String?

    var body: some View {
        if state != .unavailable {
            LabeledContent("Change all apps without a password") {
                Text(state == .installed ? L("On") : state == .needsApproval ? L("Waiting for approval") : L("Off"))
                    .foregroundStyle(state == .installed ? .green : .secondary)
            }
            switch state {
            case .installed:
                Button("Uninstall the Hue helper") {
                    Task {
                        do { try await PrivilegedHelper.uninstall() } catch { self.error = error.localizedDescription }
                        state = PrivilegedHelper.state
                    }
                }
            case .needsApproval:
                Button("Open Login Items settings") { PrivilegedHelper.openApprovalSettings(); state = PrivilegedHelper.state }
                    .help("Switch Hue on under System Settings › General › Login Items › Allow in the Background")
            default:
                Button("Allow changing all apps…") {
                    do { try PrivilegedHelper.install() } catch { self.error = error.localizedDescription }
                    state = PrivilegedHelper.state
                }
                .help("Installs a small helper once (macOS asks for your administrator password). It can only set or remove custom icons of apps in /Applications and ~/Applications.")
            }
            Text("The helper runs as root, accepts requests only from this copy of Hue (checked by its code signature), and can do nothing but set or remove custom app icons in /Applications and ~/Applications. Uninstall it here at any time.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if let error {
                Text(error).font(.callout).foregroundStyle(.red)
            }
        }
    }
}
