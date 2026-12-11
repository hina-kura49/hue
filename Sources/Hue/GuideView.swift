import SwiftUI
import AppKit
import HueCore

// The first-run guide: five short pages in Hue's violet, each with a big picture and one thing to do.
// Welcome → Applications → App Management → no password (optional) → pick a theme and apply.
// Hue checks each state itself and shows a check mark; the permission page moves on by itself once it is allowed.
// It opens on the first launch, from Help › Hue Guide…, and on the permission page when macOS blocks Hue.

enum GuidePage: Int, CaseIterable {
    case welcome, install, permission, helper, use
}

/// Keys in UserDefaults.
enum GuideKeys {
    /// The guide was finished or skipped once; it doesn't open by itself again.
    static let done = "guide.v2.done"
    /// After "Move to Applications" Hue reopens from Applications and continues on this page.
    static let resumePage = "guide.v2.resumePage"
}

/// What the guide shows. In normal use it follows the app; screenshots (HUE_GUIDE_SHOT) set every value.
@MainActor
final class GuideState: ObservableObject {
    static let shared = GuideState()

    @Published var page: GuidePage = .welcome
    /// The window is on screen (so a permission check doesn't yank the user to another page).
    var isOpen = false

    // Overrides for screenshots; nil means "ask the system".
    @Published var demoPlace: InstallLocation.Place?
    @Published var demoPermission: AppManagement.Status?
    @Published var demoHelper: PrivilegedHelper.State?
    @Published var demoAlreadyThere = false
    /// Where the guide's buttons are (in the window's content, top-left origin), for the README GIFs.
    var targets: [String: CGRect] = [:]

    static var env: [String: String] { ProcessInfo.processInfo.environment }
}

// MARK: - Look

enum GuideLook {
    /// Hue's violet (site/style.css --accent) and the deeper end of the app icon's glow.
    static let accent = Color(red: 0.427, green: 0.290, blue: 1.0)
    static let heroTop = Color(red: 0.58, green: 0.45, blue: 1.0)
    static let heroBottom = Color(red: 0.31, green: 0.19, blue: 0.86)
    static let ok = Color(red: 0.16, green: 0.66, blue: 0.36)

    static func paper(_ scheme: ColorScheme) -> LinearGradient {
        scheme == .dark
            ? LinearGradient(colors: [Color(red: 0.13, green: 0.11, blue: 0.21), Color(red: 0.08, green: 0.07, blue: 0.11)],
                             startPoint: .top, endPoint: .bottom)
            : LinearGradient(colors: [Color(red: 0.96, green: 0.94, blue: 1.0), .white], startPoint: .top, endPoint: .bottom)
    }

    /// Sample icon colors for the pictures (no real app icons).
    static let samples: [Color] = [
        Color(red: 0.98, green: 0.36, blue: 0.33), Color(red: 1.0, green: 0.66, blue: 0.20),
        Color(red: 0.25, green: 0.78, blue: 0.45), Color(red: 0.20, green: 0.56, blue: 1.0),
        Color(red: 0.75, green: 0.36, blue: 0.95),
    ]
}

/// Records a button's frame so the screenshot tool knows where to draw the pointer.
private struct TargetKey: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}

extension View {
    func guideTarget(_ name: String) -> some View {
        background(GeometryReader { g in
            Color.clear.preference(key: TargetKey.self, value: [name: g.frame(in: .named("guide"))])
        })
    }
}

// MARK: - Window

struct GuideView: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var state = GuideState.shared
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(\.colorScheme) private var scheme

    @State private var copyError: String?
    @State private var alreadyThere: URL?
    @State private var helperError: String?

    static let size = CGSize(width: 620, height: 720)

    var body: some View {
        VStack(spacing: 0) {
            GuideHero(page: state.page, done: pageDone)
                .frame(height: 205)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    pageBody
                }
                .padding(.horizontal, 36)
                .padding(.top, 24)
                .padding(.bottom, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
            footer
        }
        .ignoresSafeArea()
        .frame(width: Self.size.width, height: Self.size.height)
        .background(GuideLook.paper(scheme))
        .coordinateSpace(name: "guide")
        .onPreferenceChange(TargetKey.self) { value in MainActor.assumeIsolated { state.targets = value } }
        .tint(GuideLook.accent)
        .onAppear {
            state.isOpen = true
            if let raw = UserDefaults.standard.object(forKey: GuideKeys.resumePage) as? Int, let p = GuidePage(rawValue: raw) {
                state.page = p
                UserDefaults.standard.removeObject(forKey: GuideKeys.resumePage)
            }
            refresh()
        }
        .onDisappear {
            state.isOpen = false
            // Closed without allowing: don't open again by itself in this session (an Apply that macOS blocks does).
            model.dismissOnboarding()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in refresh() }
        .onChange(of: state.page) { refresh() }
        .onChange(of: permission) { old, new in
            // Back from System Settings with the switch on: show the check mark, then go on by itself.
            if state.page == .permission, old == .denied, new == .allowed {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                    if state.page == .permission { state.page = .helper }
                }
            }
        }
    }

    private func refresh() {
        model.refreshPrivilegedHelper()
        if !model.apps.isEmpty { model.checkAppManagement() }
    }

    // MARK: State

    var place: InstallLocation.Place {
        if let p = state.demoPlace { return p }
        let url = Bundle.main.bundleURL
        guard url.pathExtension == "app" else { return .applications }  // `swift run`: nothing to move
        return InstallLocation.place(of: url)
    }

    var permission: AppManagement.Status { state.demoPermission ?? model.appManagement }
    var helper: PrivilegedHelper.State { state.demoHelper ?? model.helperState }
    var existing: URL? { state.demoAlreadyThere ? URL(fileURLWithPath: "/Applications/Hue.app") : alreadyThere }

    /// Whether the page's check is done (the big picture gets a check mark).
    var pageDone: Bool {
        switch state.page {
        case .welcome, .use: false
        case .install: place.isInApplications
        case .permission: permission != .denied
        case .helper: helper == .installed
        }
    }

    // MARK: Pages

    @ViewBuilder private var pageBody: some View {
        switch state.page {
        case .welcome: welcome
        case .install: install
        case .permission: permissionPage
        case .helper: helperPage
        case .use: use
        }
    }

    private var welcome: some View {
        Group {
            title(L("Welcome to Hue"))
            lead(L("Hue changes the colors of your apps' icons. The apps themselves stay as they are, and you can put every icon back at any time."))
            Text(L("This guide takes about a minute.")).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var install: some View {
        title(L("Put Hue in Applications"))
        if place.isInApplications {
            statusRow(ok: true, L("Hue is in your Applications folder."))
            lead(L("Nothing to do here. Press Next."))
        } else if let existing {
            statusRow(ok: false, L("Hue isn't in the Applications folder yet."))
            lead(L("There is already a Hue in Applications. Hue won't replace it. Open that one, or move the old one to the Trash and press the button again."))
            HStack {
                bigButton(L("Open the one in Applications"), target: "open-existing") { relaunch(existing) }
                Button(L("Try again")) { moveToApplications() }.buttonStyle(.borderless)
            }
        } else {
            statusRow(ok: false, L("Hue isn't in the Applications folder yet."))
            lead(L("Press the button. Hue copies itself into Applications and opens again from there."))
            bigButton(L("Move to Applications"), target: "move") { moveToApplications() }
            Text(L("The copy you opened now is left where it is. You can delete it afterwards."))
                .font(.callout).foregroundStyle(.secondary)
        }
        if let copyError {
            Text(L("Hue couldn't copy itself: \(copyError)")).font(.callout).foregroundStyle(.red)
        }
        details(L("Hue copies itself to /Applications (or ~/Applications when /Applications isn't writable), never replaces an existing Hue.app, and leaves the copy you opened in place."))
    }

    @ViewBuilder private var permissionPage: some View {
        title(L("Allow Hue to change app icons"))
        switch permission {
        case .allowed: statusRow(ok: true, L("Allowed. You are all set."))
        case .unknown: statusRow(ok: true, L("Nothing to allow right now."))
        case .denied: statusRow(ok: false, L("Not allowed yet."))
        }
        lead(L("macOS protects some apps. Turn Hue on once in System Settings, and Hue can change those icons too."))
        if permission == .denied {
            VStack(alignment: .leading, spacing: 10) {
                StepRow(n: 1, text: L("Press “Open System Settings” below.")) { StepArt.button(L("Open System Settings")) }
                StepRow(n: 2, text: L("Turn on the switch next to Hue. If Hue isn't in the list, press + and choose Hue.")) {
                    StepArt.toggleRow(title: L("App Management"))
                }
                StepRow(n: 3, text: L("Come back to Hue. It checks by itself and shows a check mark.")) { StepArt.check() }
            }
            bigButton(L("Open System Settings"), target: "open-settings") { model.openAppManagementSettings() }
        }
        details(L("System Settings › Privacy & Security › App Management. Hue checks it with a harmless test: it sets and immediately removes a private extended attribute on one of your apps."))
    }

    @ViewBuilder private var helperPage: some View {
        title(L("Skip the password (optional)"))
        switch helper {
        case .installed: statusRow(ok: true, L("On"))
        case .needsApproval: statusRow(ok: false, L("Waiting for approval"))
        case .notInstalled: statusRow(ok: false, L("Off"))
        case .unavailable: statusRow(ok: false, L("Not available in this copy of Hue."))
        }
        lead(L("Some apps belong to the system, so your Mac asks for your password each time Hue changes them. Install Hue's small helper once and it won't ask again."))
        switch helper {
        case .notInstalled:
            bigButton(L("Allow changing all apps…"), target: "helper") {
                do { try PrivilegedHelper.install() } catch { helperError = error.localizedDescription }
                model.refreshPrivilegedHelper()
            }
        case .needsApproval:
            StepRow(n: 1, text: L("In Login Items, turn on Hue under “Allow in the Background”.")) {
                StepArt.toggleRow(title: L("Login Items"))
            }
            bigButton(L("Open Login Items settings"), target: "helper") { PrivilegedHelper.openApprovalSettings() }
        case .installed, .unavailable:
            EmptyView()
        }
        if let helperError { Text(helperError).font(.callout).foregroundStyle(.red) }
        Text(L("You can skip this. Hue then asks for your password when it needs it."))
            .font(.callout).foregroundStyle(.secondary)
        details(L("A privileged helper (a launch daemon registered with SMAppService). It accepts requests only from this signed copy of Hue and can only set or remove custom icons of apps in /Applications and ~/Applications. Remove it in Hue › Settings › Permissions."))
    }

    @ViewBuilder private var use: some View {
        title(L("Pick a theme and apply"))
        VStack(alignment: .leading, spacing: 10) {
            StepRow(n: 1, text: L("Pick a theme at the top of the window.")) { StepArt.themes() }
            StepRow(n: 2, text: L("Check the previews. Click an app to fine-tune it.")) { StepArt.preview() }
            StepRow(n: 3, text: L("Press Apply at the bottom right.")) { StepArt.button(L("Apply")) }
        }
        lead(L("Changed your mind? Undo, or Restore all, puts the original icons back."))
        Text(L("You can open this guide again from Help › Hue Guide.")).font(.callout).foregroundStyle(.secondary)
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 14) {
            if state.page == .welcome {
                Button(L("Later")) { finish() }.buttonStyle(.borderless).guideTarget("skip")
            } else {
                Button(L("Back")) { go(-1) }.buttonStyle(.borderless).guideTarget("back")
            }
            Spacer()
            HStack(spacing: 7) {
                ForEach(GuidePage.allCases, id: \.self) { p in
                    Circle().fill(p == state.page ? GuideLook.accent : GuideLook.accent.opacity(0.25))
                        .frame(width: 7, height: 7)
                }
            }
            Spacer()
            if state.page == .use {
                bigButton(L("Start"), target: "next") { finish() }.keyboardShortcut(.defaultAction)
            } else {
                bigButton(L("Next"), target: "next") { go(1) }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 16)
        .background(.background.opacity(0.4))
        .overlay(alignment: .top) { Divider() }
    }

    private func go(_ delta: Int) {
        if let p = GuidePage(rawValue: state.page.rawValue + delta) { state.page = p }
    }

    private func finish() {
        UserDefaults.standard.set(true, forKey: GuideKeys.done)
        dismissWindow(id: "guide")
        state.page = .welcome
    }

    // MARK: Actions

    private func moveToApplications() {
        copyError = nil
        do {
            switch try InstallLocation.copy(Bundle.main.bundleURL) {
            case .copied(let url):
                UserDefaults.standard.set(GuidePage.permission.rawValue, forKey: GuideKeys.resumePage)
                relaunch(url)
            case .alreadyThere(let url):
                alreadyThere = url
            }
        } catch {
            copyError = error.localizedDescription
        }
    }

    /// Opens Hue from `url` and quits this copy.
    private func relaunch(_ url: URL) {
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: url, configuration: config) { _, error in
            DispatchQueue.main.async {
                if let error { copyError = error.localizedDescription } else { NSApp.terminate(nil) }
            }
        }
    }

    // MARK: Pieces

    private func title(_ s: String) -> some View {
        Text(s).font(.system(size: 26, weight: .bold)).fixedSize(horizontal: false, vertical: true)
    }

    private func lead(_ s: String) -> some View {
        Text(s).font(.system(size: 15)).fixedSize(horizontal: false, vertical: true)
    }

    private func statusRow(ok: Bool, _ s: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: ok ? "checkmark.circle.fill" : "circle.dashed")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(ok ? GuideLook.ok : .secondary)
            Text(s).font(.system(size: 15, weight: .semibold)).foregroundStyle(ok ? GuideLook.ok : .primary)
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 10).fill((ok ? GuideLook.ok : GuideLook.accent).opacity(0.10)))
        .guideTarget("status")
    }

    private func bigButton(_ s: String, target: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(s).font(.system(size: 14, weight: .semibold))
        }
        .buttonStyle(GuideButtonStyle())
        .guideTarget(target)
    }

    private func details(_ s: String) -> some View {
        DisclosureGroup(L("Show details (for developers)")) {
            Text(s).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true).padding(.top, 4)
        }
        .font(.callout)
    }
}

/// A filled violet button that looks the same whether the window is active or not.
struct GuideButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.white)
            .padding(.horizontal, 18).padding(.vertical, 9)
            .background(Capsule().fill(GuideLook.accent.opacity(configuration.isPressed ? 0.75 : 1)))
            .shadow(color: GuideLook.accent.opacity(0.35), radius: 6, y: 3)
            .contentShape(Capsule())
    }
}

/// One numbered step with a small picture on the left.
struct StepRow<Art: View>: View {
    let n: Int
    let text: String
    @ViewBuilder var art: () -> Art

    var body: some View {
        HStack(spacing: 14) {
            art()
                .frame(width: 150, height: 58)
                .background(RoundedRectangle(cornerRadius: 10).fill(GuideLook.accent.opacity(0.08)))
                .overlay(alignment: .topLeading) {
                    Text(verbatim: "\(n)").font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 20, height: 20).background(Circle().fill(GuideLook.accent)).offset(x: -6, y: -6)
                }
            Text(text).font(.system(size: 14)).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }
}

/// The small pictures in the steps: drawn, so they follow the language and never show anyone's real apps.
enum StepArt {
    static func button(_ label: String) -> some View {
        ZStack {
            Text(label).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(Capsule().fill(GuideLook.accent))
            Image(systemName: "cursorarrow").font(.system(size: 18, weight: .bold))
                .foregroundStyle(.black, .white).offset(x: 34, y: 14)
        }
        .padding(.horizontal, 8)
    }

    static func toggleRow(title: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary).lineLimit(1)
            HStack(spacing: 6) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 18, height: 18)
                Text(verbatim: "Hue").font(.system(size: 11, weight: .semibold))
                Spacer()
                Capsule().fill(GuideLook.ok).frame(width: 30, height: 17)
                    .overlay(alignment: .trailing) { Circle().fill(.white).frame(width: 13, height: 13).padding(2) }
            }
            .padding(.horizontal, 6).padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 6).fill(Color(nsColor: .textBackgroundColor)))
        }
        .padding(.horizontal, 10)
    }

    static func check() -> some View {
        ZStack {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 40, height: 40)
            Image(systemName: "checkmark.circle.fill").font(.system(size: 18, weight: .bold))
                .foregroundStyle(.white, GuideLook.ok).offset(x: 18, y: 14)
        }
    }

    static func themes() -> some View {
        HStack(spacing: 5) {
            ForEach(0..<3) { i in
                Capsule().fill(i == 1 ? GuideLook.accent : GuideLook.accent.opacity(0.2))
                    .frame(width: 36, height: 16)
            }
        }
    }

    static func preview() -> some View {
        HStack(spacing: 6) {
            ForEach(0..<4) { i in
                RoundedRectangle(cornerRadius: 7).fill(GuideLook.accent.opacity(0.35 + Double(i) * 0.15))
                    .frame(width: 26, height: 26)
            }
        }
    }
}

// MARK: - The big picture at the top

struct GuideHero: View {
    let page: GuidePage
    let done: Bool

    var body: some View {
        ZStack {
            LinearGradient(colors: [GuideLook.heroTop, GuideLook.heroBottom], startPoint: .topLeading, endPoint: .bottomTrailing)
            // Hue's colors, as soft glows behind the picture (gradients, so they also render off screen).
            ForEach(0..<5) { i in
                let angle = Double(i) / 5 * 2 * .pi
                Circle()
                    .fill(RadialGradient(colors: [GuideLook.samples[i].opacity(0.55), .clear], center: .center,
                                         startRadius: 0, endRadius: 120))
                    .frame(width: 240, height: 240)
                    .offset(x: cos(angle) * 150, y: sin(angle) * 50)
            }
            art.offset(y: 10)
        }
        .clipped()
    }

    private var icon: Image { Image(nsImage: NSApp.applicationIconImage) }

    @ViewBuilder private var art: some View {
        switch page {
        case .welcome: welcome
        case .install: install
        case .permission: permission
        case .helper: helper
        case .use: use
        }
    }

    private func squircle(_ color: Color, _ size: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: size * 0.23, style: .continuous).fill(color.gradient)
            .frame(width: size, height: size)
            .overlay(Circle().fill(.white.opacity(0.85)).frame(width: size * 0.36))
            .shadow(color: .black.opacity(0.2), radius: 6, y: 3)
    }

    private func checkBadge(_ show: Bool) -> some View {
        Image(systemName: "checkmark.circle.fill").font(.system(size: 34, weight: .bold))
            .foregroundStyle(.white, GuideLook.ok)
            .background(Circle().fill(.white).padding(4))
            .opacity(show ? 1 : 0)
            .scaleEffect(show ? 1 : 0.4)
            .animation(.spring(duration: 0.4), value: show)
    }

    private var welcome: some View {
        ZStack {
            ForEach(0..<5) { i in
                let angle = Double(i) / 5 * 2 * .pi - .pi / 2
                squircle(GuideLook.samples[i], 44).offset(x: cos(angle) * 130, y: sin(angle) * 70)
            }
            icon.resizable().frame(width: 120, height: 120).shadow(color: .black.opacity(0.3), radius: 12, y: 6)
        }
    }

    private var install: some View {
        HStack(spacing: 22) {
            icon.resizable().frame(width: 92, height: 92).shadow(color: .black.opacity(0.3), radius: 10, y: 5)
            Image(systemName: "arrow.right").font(.system(size: 30, weight: .bold)).foregroundStyle(.white.opacity(0.9))
            ZStack(alignment: .bottomTrailing) {
                VStack(spacing: 6) {
                    Image(systemName: "folder.fill").font(.system(size: 84)).foregroundStyle(.white)
                        .overlay(Image(systemName: "a.circle.fill").font(.system(size: 26)).foregroundStyle(GuideLook.heroBottom).offset(y: 6))
                    Text(L("Applications")).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                }
                checkBadge(done).offset(x: 10, y: -14)
            }
        }
    }

    private var permission: some View {
        ZStack(alignment: .topTrailing) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "hand.raised.fill").foregroundStyle(.white).padding(5)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Color.blue))
                    Text(L("App Management")).font(.system(size: 15, weight: .bold))
                }
                HStack(spacing: 10) {
                    icon.resizable().frame(width: 34, height: 34)
                    Text(verbatim: "Hue").font(.system(size: 15, weight: .semibold))
                    Spacer()
                    Capsule().fill(done ? GuideLook.ok : Color.gray.opacity(0.4)).frame(width: 46, height: 26)
                        .overlay(alignment: done ? .trailing : .leading) {
                            Circle().fill(.white).frame(width: 22, height: 22).padding(2).shadow(radius: 1)
                        }
                        .animation(.spring(duration: 0.35), value: done)
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.gray.opacity(0.1)))
            }
            .foregroundStyle(Color.black.opacity(0.85))
            .padding(16)
            .frame(width: 320)
            .background(RoundedRectangle(cornerRadius: 16).fill(.white))
            .shadow(color: .black.opacity(0.25), radius: 14, y: 6)
            checkBadge(done).offset(x: 16, y: -16)
        }
    }

    private var helper: some View {
        HStack(spacing: 24) {
            VStack(spacing: 8) {
                Image(systemName: "lock.fill").font(.system(size: 40)).foregroundStyle(.white)
                Text(verbatim: "••••••").font(.system(size: 22, weight: .bold)).foregroundStyle(.white)
                    .overlay(Rectangle().fill(.white).frame(height: 3).rotationEffect(.degrees(-12)))
            }
            .padding(22)
            .background(RoundedRectangle(cornerRadius: 18).fill(.white.opacity(0.18)))
            Image(systemName: "arrow.right").font(.system(size: 28, weight: .bold)).foregroundStyle(.white.opacity(0.9))
            ZStack(alignment: .bottomTrailing) {
                Image(systemName: "lock.open.fill").font(.system(size: 64)).foregroundStyle(.white)
                checkBadge(done).offset(x: 14, y: 10)
            }
        }
    }

    private var use: some View {
        VStack(spacing: 16) {
            HStack(spacing: 16) {
                HStack(spacing: 8) { ForEach(0..<3) { squircle(GuideLook.samples[$0 + 1], 46) } }
                Image(systemName: "arrow.right").font(.system(size: 26, weight: .bold)).foregroundStyle(.white.opacity(0.9))
                HStack(spacing: 8) { ForEach(0..<3) { _ in squircle(Color(red: 0.62, green: 0.52, blue: 1.0), 46) } }
            }
            HStack(spacing: 6) {
                Image(systemName: "arrow.uturn.backward.circle.fill")
                Text(L("Restore all")).font(.system(size: 13, weight: .semibold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(Capsule().fill(.white.opacity(0.2)))
        }
    }
}

// MARK: - Screenshots

/// HUE_GUIDE_SHOT=<dir>: renders every page (and the states before and after each action) to PNG, with the
/// frames of the buttons in <name>.json, then quits. Used for the README and site images.
@MainActor
enum GuideShots {
    struct Shot {
        let name: String
        let page: GuidePage
        var place: InstallLocation.Place = .applications
        var permission: AppManagement.Status = .allowed
        var helper: PrivilegedHelper.State = .notInstalled
    }

    static let shots: [Shot] = [
        Shot(name: "1-welcome", page: .welcome),
        Shot(name: "2-install-before", page: .install, place: .diskImage),
        Shot(name: "2-install-after", page: .install, place: .applications),
        Shot(name: "3-permission-before", page: .permission, permission: .denied),
        Shot(name: "3-permission-after", page: .permission, permission: .allowed),
        Shot(name: "4-helper-before", page: .helper, helper: .notInstalled),
        Shot(name: "4-helper-after", page: .helper, helper: .installed),
        Shot(name: "5-use", page: .use),
    ]

    static func run(to dir: String) async {
        let state = GuideState.shared
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        for shot in shots {
            state.demoPlace = shot.place
            state.demoPermission = shot.permission
            state.demoHelper = shot.helper
            state.page = shot.page
            try? await Task.sleep(nanoseconds: 900_000_000)
            guard let window = NSApp.windows.first(where: { $0.identifier?.rawValue.contains("guide") == true && $0.isVisible }),
                  let view = window.contentView,
                  let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { print("no guide window"); continue }
            view.cacheDisplay(in: view.bounds, to: rep)
            let base = URL(fileURLWithPath: dir).appendingPathComponent(shot.name)
            try? rep.representation(using: .png, properties: [:])?.write(to: base.appendingPathExtension("png"))
            let frames = state.targets.mapValues { [$0.minX, $0.minY, $0.width, $0.height] }
            let json: [String: Any] = ["size": [view.bounds.width, view.bounds.height], "targets": frames]
            if let data = try? JSONSerialization.data(withJSONObject: json, options: [.sortedKeys]) {
                try? data.write(to: base.appendingPathExtension("json"))
            }
            print("guide shot: \(base.path).png")
        }
    }
}
