<p align="center"><img src="Resources/AppIcon.png" width="160" alt="Hue app icon: a color wheel on glass"></p>

# Hue

**Recolor and unify the app icons on your Mac — one app at a time.**

macOS can tint every icon with a single color. Hue lets you pick a style and colors for each app, apply a
theme to all of them in one click, or give them the Liquid Glass looks of macOS 26 / iOS 26 — Clear, Clear Dark,
Tinted and Dark — and put matching glass widgets on your desktop. You see a before/after preview first, and you can
put every icon back at any time.

![The Hue window in its Liquid Glass style, with the Clear theme previewed on sample icons](docs/window.png)

- **Nine styles:** Original, Tint, Mono, Duotone, Clear, Clear Dark, Tinted, Dark, Metal — with your own colors.
- **Truly see-through:** Clear icons keep real transparency, so your wallpaper, Finder window or Dock shows through.
- **Desktop widgets:** Clock, Calendar, Weather, System, Photo, GitHub stars, ccbar usage and your own JSON widgets, in glass that follows your theme.
- **Desktop icons and launchers:** put apps, files and folders anywhere on your desktop as icons you can drag,
  click to open and right-click; group apps into launchers; press **⌃⌥⌘Space** for a Home overlay of all of them.
- **Desktop filter:** an optional layer that dims, tints, blurs or frosts your desktop picture so icons stand out.
- **Your own images:** drop a PNG, JPEG, HEIC, SVG or ICNS on an app to use it as its icon or as the glyph of a glass style.
- **Recipes:** tune how an app's glyph is cut out, save it as a tiny JSON recipe, and install community recipes for your apps in one click.
- **Photo themes and mosaics:** turn a photo's palette into a theme for icons and widgets, or slice one photo across your Dock.
- **Glass materials:** Frosted, Fluted, Prism, Dew and Photo glass — all still see-through. **Make everything glass** in one click.
- **Honest about glass:** Hue scores how well each icon's glyph separates and warns (and skips it in bulk) when Clear won't look good.
- **Optional Apple renderer:** off by default. If you already have Icon Composer, you can let Apple's renderer draw the Liquid Glass styles.
- **Themes:** Mono, Pastel, Ghostty Dark, Clear, Clear Dark, Tinted, Dark, Metal. Pastel uses each app's own hue.
- **Safe:** Hue only sets each app's Finder icon. It never changes the app's code or signature. **Restore all** undoes everything.
- **Keeps up with updates:** optional menu bar helper re-applies your styles after an app update replaces it.
- **No password for every change (optional):** install the small Hue helper once and apps owned by the system change
  without the administrator prompt.
- **Solid window:** turn off the see-through glass in Hue's own windows if you prefer plain, easy-to-read text.
- **Search, filter, share:** find apps fast, hide the ones you can't change, export/import your setup as JSON.
- Free and open source (MIT). macOS 14 or later, Apple silicon and Intel. Signed with a Developer ID and notarized by Apple.
- **Languages:** English, 日本語, 简体中文, 繁體中文, 한국어, Español, Français, Deutsch, Português (Brasil). Translations are first drafts — [help improve them](docs/TRANSLATIONS.md).

Hue doesn't bundle, download or require any Apple tools. Screenshots use fictional sample icons and the author's own apps.

## Download and open

1. Download **Hue-1.2.0-macOS.dmg** from [Releases](https://github.com/hina-kura49/hue/releases/latest) and open it.
2. In the window that opens, drag **Hue** onto the **Applications** folder next to it, then eject the DMG.
   (A **Hue-1.2.0-macOS.zip** with the same app is there too: unzip it and move Hue.app to Applications.)
3. Open **Hue** from Applications. Hue is signed with a Developer ID and notarized by Apple, so it opens like any other
   app. A short guide opens on the first launch (see [Getting started](#getting-started) below). Opened Hue from the
   DMG or Downloads by mistake? The guide's **Move to Applications** button copies it there and reopens it.
4. Follow the three steps at the top of the window: pick a theme, check the previews (click an app to fine-tune
   it), then press **Apply to N apps** at the bottom right (⌘↩). The bar at the bottom shows what changed with an
   **Undo** button, and **Restore all…** puts every original icon back at any time. A button that can't be used
   yet looks flat with a dashed outline; hover or click it to see why.

If the Dock still shows an old icon, choose **More › Restart Dock**.

## Getting started

No Terminal and no settings files. The first time Hue opens, a five-page guide (in your Mac's language) walks you
through everything, and checks each step by itself:

1. **Welcome**: what Hue does, and that every icon can be put back.
2. **Applications**: a check mark when Hue is in Applications, or a **Move to Applications** button.
3. **Permission**: **Open System Settings**, turn on the switch next to Hue, come back. Hue sees it and moves on.
4. **No password (optional)**: install the small helper once so system-owned apps don't ask for your password.
5. **Use**: pick a theme, check the previews, press **Apply**. **Undo** and **Restore all** put the icons back.

Open it again any time from **Help › Hue Guide…**. A step-by-step page with pictures is on the site:
[Getting started](https://hina-kura49.github.io/hue/start.html).

<img src="docs/guide-en.gif" width="420" alt="The first-run guide: Next, Move to Applications, Open System Settings, a check mark appears, the optional helper, then Start">

### はじめての使い方（日本語）

ターミナルも設定ファイルも使いません。はじめて開くと、5 枚の案内が Mac の言語で出て、それぞれの手順が済んだかを Hue が自分で
確かめて ✓ を出します。

1. **ようこそ**: Hue が何をするか。アイコンはいつでも元に戻せること。
2. **アプリケーション**: Hue がアプリケーション フォルダにあれば ✓。無ければ **「アプリケーションに移す」** を押すだけです。
3. **許可**: **「システム設定を開く」** を押し、一覧の Hue のスイッチをオンにして戻ります。Hue が気づいて次へ進みます。
4. **パスワードを省く（しなくてもよい）**: 小さな手伝い役を一度入れると、システムのアプリでもパスワードを聞かれません。
5. **使う**: テーマを選び、見本を確かめて **「適用」**。**「取り消す」** と **「すべて元に戻す」** で元に戻ります。

案内は、メニューの **「ヘルプ › 使い方ガイド…」** からいつでも開けます。絵付きの手順はサイトの
[はじめての使い方](https://hina-kura49.github.io/hue/start.ja.html) にあります。

<img src="docs/guide-ja.gif" width="420" alt="初回の案内：「次へ」→「アプリケーションに移す」→「システム設定を開く」→ ✓ →（しなくてもよい）パスワードを省く →「はじめる」">

## Styles

![Eight sample apps in every style, on a wallpaper](docs/styles.png)

| Style | What it does |
| --- | --- |
| Tint | Maps the icon's light and shadow onto one color. |
| Mono | Neutral grayscale. |
| Duotone | Shadows in one color, highlights in another (under *More styles*). |
| Clear | The macOS 26 / iOS 26 “Clear” look: an almost invisible glass plate (your wallpaper shows through), a frosted white glyph and a thin bright rim. |
| Clear Dark | Clear on smoked glass: a dark translucent plate with a white glyph (or a softly tinted one — pick a glyph color). |
| Tinted | Clear with the glyph and rim in one color of your choice. |
| Dark | The app's own glyph colors on a dark plate. |
| Metal | Under *More styles* in the inspector (and *More* in the theme bar). Hue 1.0's “Glass”: an opaque, polished plate in the icon's own colors. Renamed because it reads as metal, not glass; kept because it has its own charm. |

For the glass styles, Hue separates the glyph from the icon's background. Edges are unmixed from the old
background so there is no halo; when the background is too busy, Hue falls back to on-device Vision
segmentation, and if that fails too, it keeps the icon's brightest structure as the glyph.

### Glass quality

Clear, Clear Dark and Tinted keep only the shape of an icon's glyph. Hue scores each app (how cleanly the glyph
separates, how fragmented it is, hairline strokes, many colors). For low scores the card shows **Low glass** and
the inspector says *“Clear styles may not look good for this app — try Tint/Mono or import your own image.”*
Applying a Clear theme to many apps skips those apps; **Include anyway** in the status bar adds them back.
`huectl quality APP…` prints the scores.

### Recipes

Some icons need help: a frame, a scanline screen or four loud colors defeat automatic separation. Open **Tune glyph**
in the inspector to pick where the glyph comes from (automatic, a color, the brightest parts or the icon's shape),
ignore the border, add padding or pick a region — the preview and the glass score update live. **Save as recipe**
keeps it; **Export recipe…** writes a small JSON file to share. **Recipes** in the toolbar browses the community
catalog, shows which of your apps have a recipe and installs one with a click (cached for offline use). Recipes are
data only (no images, no code), validated against a schema and checksummed; they apply automatically and can be
turned off per app. See [docs/recipes.md](docs/recipes.md).

![Automatic separation vs. a recipe](docs/recipes-auto-vs-tuned.png)

### Photo themes and photo mosaics

**Photo › Theme from photo…**: drop a photo and Hue picks 3–5 colors (deterministic median cut + k-means), then makes
a theme — accent, tint, glass tint and gradient — in four looks: Tint, Clear Tinted, Duotone and Photo glass. Widgets
follow it too. Saved themes sit under **Photo** in the theme bar; exported theme files hold only the palette unless
you choose to include the photo.

![A theme made from a photo](docs/photo-theme.png)

**Photo › Photo mosaic…**: each icon's plate shows one slice of a photo, so the apps side by side form the whole
picture, with the glyph on top in white glass. Order the apps by your Dock (Hue only reads the Dock's settings),
A–Z, or drag them by hand, and check the strip preview before you apply.

![One photo across ten icons](docs/mosaic.png)

### Glass materials

Clear, Clear Dark and Tinted can use a material: **Frosted** (the classic look), **Fluted** (vertical reeded glass
that bends the glyph into stripes), **Prism** (rainbow dispersion on the edges), **Dew** (water droplets) or **Photo
glass** (your photo behind frosted glass). Every material keeps the plate translucent. **Glass › Make everything
glass** puts one material on every app Hue can change and leaves out apps whose glass would look poor (the same rule
as Clear).

![Glass materials on sample icons](docs/glass-patterns.png)

### Your own images

Drop an image on an app card or the inspector (or click **Choose…**): PNG, JPEG, HEIC, SVG, ICNS, TIFF, GIF or WebP.
**Icon** fits the picture into the squircle (transparent logos get a plate; use **Padding** to give them room).
**Glyph** makes it the shape that Clear, Clear Dark, Tinted, Dark and Metal put on their glass. Hue keeps a copy in
`~/Library/Application Support/Hue/custom-images`. Exported themes include these images (never the apps' own
icons), so only use pictures you own or may share.

### Apple's renderer (optional, off by default)

Hue draws every style itself. If **Icon Composer** is already on your Mac — it comes with Xcode 26 or later, or as a
[free app from Apple](https://developer.apple.com/icon-composer/) — you can turn on
**Hue › Settings… › Liquid Glass rendering › Use Apple's renderer when Xcode/Icon Composer is installed**. Hue then
puts each separated glyph into a tiny Icon Composer document and asks Apple's `ictool` to render it (keying out the
neutral gray that its Clear still images sit on). Hue never bundles or downloads Apple's tools. `huectl` uses Hue's
renderer unless you pass `--engine apple`.

![Liquid Glass styles from Apple's renderer and from Hue's own, on sample icons](docs/liquid-glass.png)

## Desktop widgets

![Desktop widgets in the Clear theme on a soft wallpaper, above sample icons in the Dock](docs/widgets.png)

Open **Widgets** in the toolbar. **+ Add Widget** opens a gallery with live previews; click a widget (or a Quick
start set) and it appears on your desktop: below your windows, on every Space, in the glass style of the Hue theme
you picked last (or a theme you choose per widget). Drag a widget you can click (such as an App Launcher) to put it
anywhere, like a macOS desktop widget; a plain click still opens the app. **Move widgets** also moves widgets that
let clicks pass through, snapping them to the grid. Hue remembers positions for each display. **Clicks pass through** keeps them below the desktop icons
and out of the mouse's way; turn it off to put them above the icons. Each widget has Small/Medium/Large sizes, its own options and an optional background picture.

| Widget | Shows | Data |
| --- | --- | --- |
| Clock | Digital or analog time, any time zone | — |
| Calendar | Today and your next events | EventKit; macOS asks for Calendar access only when you add it |
| Weather | Temperature, hourly bars, 5-day forecast | [Open-Meteo](https://open-meteo.com), no account; you type the city (no location access) |
| System | CPU, memory and battery gauges | This Mac |
| Photo | A picture of yours in a glass frame | Imported image |
| GitHub Stars | Star counts of public repos | GitHub API without a token (cached 30 min); optional token kept in the Keychain |
| ccbar usage | The 7-day usage [ccbar](https://github.com/hina-kura49/ccbar) records | Reads `~/Library/Caches/ccbar/state.json`; no credentials |
| Custom (JSON) | A number, gauge, label or bar chart | A command or https URL you add and approve |

Want each app on its own instead of in one grid? **Place Apps Separately** in a launcher's settings swaps its widget
for one **App Icon** per app, laid out like the grid, and each icon can then be dragged anywhere on its own, like the
icons macOS puts on the desktop. The Home overlay still shows the launcher's apps, and **Group into a Launcher** puts
them back together. Dropping apps from Finder or the Dock on the Widgets window adds single app icons too.

App icons aren't limited to apps: drop any file or folder from Finder on the Widgets window (or pick one with
**Choose…**) and it gets its own icon on the desktop. A click opens it with its default app (folders open in Finder),
and the right-click menu has **Open**, **Show in Finder** and **Remove from Desktop**. With Finder's own desktop icons
hidden, this makes Hue's icons your desktop. If an item is moved or deleted, its icon turns into a dimmed placeholder.

Widgets are drawn by Hue itself (not WidgetKit), with SwiftUI's Liquid Glass on macOS 26 and a behind-window blur on
earlier versions. They run while Hue is open; Hue keeps running when you close its window as long as widgets are on
the desktop. Want another widget? See [docs/widgets.md](docs/widgets.md) — a widget is one small Swift file, or a
few lines of JSON.

![The Desktop Widgets settings](docs/widgets-settings.png)

Clear is designed for wallpapers and the Dock. On a plain white Finder window a white glyph has little contrast,
just like on iOS; use Clear Dark or Tinted there. The inspector can preview on a wallpaper, light or dark background.

### Lock screen saver

![Hue's screen saver: clock, weather, a redacted calendar, system and photo widgets on a blurred backdrop](docs/lock-screen-saver.png)

**Widgets › Lock Screen › Set up…** copies `Hue.saver` to `~/Library/Screen Savers` and opens
**System Settings › Screen Saver**, where you pick “Hue” yourself (Hue never changes your screen saver or lock
settings). It shows your widgets, or a preset (big clock; clock + weather + system), in Liquid Glass on a blurred
copy of your wallpaper or a gradient. The whole layout drifts slowly so nothing burns in, the clock ticks, and each
display gets its own copy.

A screen saver is visible to **anyone at your locked Mac**, so every widget has a *Show on lock screen saver*
setting: **Show**, **Redacted** (only the widget's name and a summary such as “3 events today”) or **Hide** (its
data is never written for the saver). Defaults: clock, weather, system and photo are shown; calendar is redacted;
ccbar usage, GitHub, custom JSON and community widgets are hidden.

The saver runs inside Apple's sandboxed `legacyScreenSaver` host and has no network access or credentials of its
own. Hue writes the layout, the last values it fetched (weather, GitHub…) and the pictures it needs to
`~/Library/Application Support/Hue/LockScreen` and refreshes them every 15 minutes while it runs; the saver only
reads that folder. Clock and CPU/memory are updated by the saver itself. **Uninstall** removes the saver and the
folder.

## Launchers and the Home overlay

Open **Launcher** in the toolbar. **New Launcher** makes a set of apps: drop apps from Finder or the Dock, use
**Add Apps…** or **Choose from Hue's App List…**, drag to reorder, and pick the grid (columns, rows, icon size,
spacing, app names). **Add to Desktop** puts the launcher on your desktop, as **Icons only** (like neatly arranged
desktop icons) or in a **Glass panel** like the other widgets. Click an icon to open the app. Launchers always take
clicks, even when other widgets let clicks pass through; drag one to move it. **Place Apps Separately** turns a
launcher into one desktop icon per app (see [Desktop widgets](#desktop-widgets) for single app, file and folder icons).

**Home overlay.** Press **⌃⌥⌘Space** anywhere to see all your launchers over a blurred screen. Type to filter,
Return opens the first match, Esc closes. Change or turn off the shortcut under **Launcher › Home overlay**. The
shortcut works while Hue is running and needs no Accessibility permission.

**Desktop filter.** Off by default. **Launcher › Desktop filter** adds a layer just above your desktop picture that
dims, tints, blurs or frosts it (*Clear glass*), so icons stand out. It is only Hue's own window: your desktop
picture and system settings are never changed, and the layer goes away when Hue quits.

## Permissions

macOS protects apps in three different ways. Each app card shows which one applies.

| Badge | Apps | What Hue does |
| --- | --- | --- |
| — | Apps you own that macOS doesn't protect | Changes them directly. |
| **App Management** | Apps you own but macOS protects (Slack, VS Code, Obsidian, Raycast…) | Needs Hue to be allowed under **System Settings › Privacy & Security › App Management**. |
| **Admin** | Apps owned by the system account: App Store apps, Chrome, Zoom, many installers | macOS shows its administrator dialog when you apply. |
| **System** | Apple's apps on the read-only system volume (Safari, Mail…) | Cannot be changed by anyone. Hidden unless you check *System apps*. |

**App Management.** Hue checks it with a harmless test write (it sets and immediately removes a private
extended attribute on one app). When macOS blocks it, Hue opens its guide on the permission page, with pictures and an
**Open System Settings** button. Turn Hue on in that list (use **+** if it isn't there), come back, and Hue checks
again on its own and shows a check mark.

<img src="docs/onboarding.png" width="420" alt="The permission page of the guide">

**Administrator apps.** Hue prepares the icon itself, then asks macOS to run its small bundled tool,
`hue-helper`, with administrator rights. You type your password into the standard macOS dialog; Hue never sees
or stores it. The tool can do exactly two things: install or remove the custom icon of an `.app` that sits in
`/Applications` or `~/Applications` (no symlinks, nothing on the system volume). All selected admin apps share one
prompt. Some App Store apps may also need the App Management permission.

**Change all apps without a password (optional).** Release builds include a small privileged helper. In
**Hue › Settings… › Permissions**, click **Allow changing all apps…**. macOS asks for your administrator password
once, or asks you to approve Hue in **System Settings › General › Login Items** (under *Allow in the Background*);
**Open Login Items settings** takes you there, and the row shows *Waiting for approval* until you switch Hue on.
After that, apps owned by the system change without a prompt, and auto re-apply updates them too. The helper runs
as root, accepts requests only from this copy of Hue (checked by its code signature) and can do nothing but set or
remove custom icons of apps in `/Applications` and `~/Applications`. **Uninstall the Hue helper** in the same place
removes it and brings back the password prompt. Details: [docs/privileged-helper.md](docs/privileged-helper.md).

**Auto re-apply.** Off by default. Turn it on in **Hue › Settings…**. Hue then installs a per-user login item
(`~/Library/LaunchAgents/io.github.hina-kura49.hue.watcher.plist`) that starts `Hue --background`: a palette icon
in the menu bar and a file system watcher on `/Applications` and `~/Applications`. When an update replaces an app
you styled, it re-applies the saved style about 15 seconds later. Apps that need an administrator password are
never changed silently; the menu lists them and asks first. Turn it off in Settings or from the menu.

## FAQ

**Does Hue modify the apps?** No. It sets a Finder custom icon: an invisible `Icon` file inside the app folder and
a flag on the folder, the same as pasting an image in Finder's Get Info. Code signatures and updates are not affected.

**How do I undo everything?** **More › Restore all**. Every change is recorded in
`~/Library/Application Support/Hue/applied.json` together with the original icon, and restoring also puts back
the folder's original modification date.

**An app lost its new icon after an update.** Updates replace the whole app. Use **More › Re-apply all**, or turn
on auto re-apply.

**I allowed Hue in App Management but it is still blocked.** Quit and reopen Hue. If you built Hue yourself,
every rebuild has a new ad-hoc signature, so macOS treats it as a new app: toggle it off and on again.

**Hue's window is hard to read on my wallpaper.** Turn on **Hue › Settings… › Appearance › Solid window (no
transparency)**. It only changes Hue's own windows; your icons and widgets keep their glass.

**Can I share my look?** **More › Export theme…** writes a small JSON file. **Import theme…** on another Mac
previews it; apps are matched by bundle ID first, then by name.

**Is there a command line?** Yes, `huectl` (build it with `swift build -c release --product huectl`):
`huectl list`, `huectl apply-theme --theme clear Slack Notion`, `huectl restore-all`, `huectl styles --out grid.png APP…`,
`huectl backdrop --bg wallpaper --engines apple,hue --out sheet.png APP…`. Add `--engine hue` to skip Icon Composer.

## Limitations

- Desktop widgets only run while Hue is open (there is no separate widget login item yet). Live glass needs a real
  screen; README widget images are composed by Hue with demo data.
- The lock screen saver shows Hue's last exported values: if Hue isn't running, weather and other data can be
  hours old. Its glass is Hue's own blur of the backdrop (not the system's live glass). macOS only draws screen
  savers; widgets on the password screen itself (like WidgetScreen does) would need private window server APIs,
  which Hue doesn't use.
- The glass styles are still images. The plate really is transparent, but there is no live refraction, blur or
  wallpaper tinting like the system's own Liquid Glass icons.
- Glyph separation is automatic and can't be perfect. Icons with busy, photographic backgrounds are shown as a
  floating inset instead.
- Without the optional helper, changing apps owned by the system needs an administrator password each time (macOS
  remembers it for a few minutes). Builds you make yourself without a Developer ID can't use the helper.
- macOS may show a “Background items added” notice when you turn on auto re-apply.
- The Dock caches icons; sometimes only **Restart Dock** refreshes it.
- Desktop icons, launchers, the Home overlay and the desktop filter only work while Hue is running.

## Build from source

Requires macOS 14+ and Xcode 16 / Swift 6 (Command Line Tools are enough; Xcode itself is not needed to build).

```sh
swift build
swift test
./scripts/make-app.sh          # universal build/Hue.app (with Hue.saver inside) + build/Hue-1.2.0-macOS.zip
./scripts/make-dmg.sh          # build/Hue-1.2.0-macOS.dmg around that app (installs dmgbuild in a venv on first use)
./scripts/make-saver.sh        # just build/Hue.saver
open build/Hue.app
```

`ARCHS=native ./scripts/make-app.sh` builds only for your Mac. Set `SIGN_IDENTITY` to sign with a Developer ID.

The first-run guide's images: `HUE_GUIDE_SHOT=/tmp/guide/en build/Hue.app/Contents/MacOS/Hue -AppleLanguages '(en)'`
renders every page (and the states before and after each button) to PNG, then
`python3 scripts/guide-gif.py /tmp/guide/en en docs/guide-en.gif` builds the GIF (needs Pillow; uses ffmpeg when
installed).

The DMG window (Hue, an arrow and the Applications link) is laid out in `scripts/dmg/settings.py`; its background is
`Resources/dmg/background.svg`, rendered to `background.png` and `background@2x.png` with
`swift scripts/dmg/render-background.swift Resources/dmg/background.svg Resources/dmg/background`.

The app icon's source is the Icon Composer document `Resources/AppIcon.icon`. SwiftPM can't compile `.icon` files
(that needs Xcode's `actool`), so the build ships the committed `Resources/AppIcon.icns`. After editing the icon in
Icon Composer, run `./scripts/make-icns.sh` to regenerate `AppIcon.icns` and `AppIcon.png` (needs Icon Composer).

Layout: `Sources/HueCore` (rendering, scanning, applying, widget data and settings), `Sources/HueWidgets` (the
widget protocol, built-in widgets, desktop windows and the lock screen export/scene), `Sources/HueSaver` (the
`ScreenSaverView`, built as a dynamic library and wrapped into `Hue.saver` by `scripts/make-saver.sh`;
`scripts/saver-snapshot.swift` renders a `.saver` offscreen to PNG), `Sources/HueIconFS` + `Sources/hue-helper` (the
Foundation-only privileged tool), `Sources/Hue` (SwiftUI app and menu bar watcher), `Sources/huectl` (CLI),
`site/` (product page).

## License

MIT © kura

App names and icons belong to their owners; Hue is not affiliated with, endorsed by or sponsored by Apple or any
app maker. Hue's screenshots use fictional sample icons (`huectl samples`) and the author's own apps.
