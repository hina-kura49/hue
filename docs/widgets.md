# Writing a Hue widget

Hue draws its desktop widgets itself. A widget is a small Swift type that conforms to `HueWidget`; Hue provides
the desktop window, the glass panel, theming, sizes, the settings form, refreshing and error display. There are two
ways to add one:

- **Swift widget** (built in, added by pull request): full SwiftUI, any data source.
- **Custom JSON widget** (no code): a command or URL that returns JSON, configured in the app.

## Swift widgets

### The protocol

```swift
public protocol HueWidget: Sendable {
    associatedtype Value: Sendable      // what load() returns and body() shows
    associatedtype Content: View

    var id: String { get }              // stable, lowercase ("moon-phase"); saved in widgets.json
    var name: String { get }            // shown in the Add Widget gallery
    var summary: String { get }         // one line
    var symbol: String { get }          // SF Symbol
    var sizes: [WidgetSize] { get }     // .small (2x2), .medium (4x2), .large (4x4); first = default
    var fields: [WidgetField] { get }   // settings schema; Hue builds the form

    func refreshInterval(_ ctx: WidgetContext) -> TimeInterval   // default 60 s
    func prepare(_ ctx: WidgetContext) async -> String?          // runs once when added: ask permissions here
    func load(_ ctx: WidgetContext) async throws -> Value        // off the main thread; throw to show an error
    func sample(_ ctx: WidgetContext) -> Value?                  // demo data for screenshots (no network/personal data)
    @MainActor func body(_ value: Value?, ctx: WidgetContext) -> Content
}
```

`WidgetContext` gives you the instance (`ctx.size`, `ctx.string("key")`, `ctx.bool`, `ctx.double`), the theme
(`ctx.theme.textColor`, `.secondaryColor`, `.accent`, `.accentGradient`) and `ctx.isSample`.

Field kinds: `.text`, `.multiline`, `.number(min:max:step:)`, `.toggle`, `.choice([...])`, `.image` (imported into
Hue's folder), `.secret` (stored in the Keychain under the field key, never in JSON).

Building blocks that match the Liquid Glass look: `GlassGauge`, `GlassBars`, `GlassPill`, `WidgetHeader`,
`WidgetMessage`. Your `body` is placed on the glass panel; don't draw your own background.

### Template

Create `Sources/HueWidgets/Community/MoonWidget.swift`:

```swift
import SwiftUI
import HueCore

public struct MoonWidget: HueWidget {
    public init() {}
    public let id = "moon"
    public let name = "Moon"
    public let summary = "Today's moon phase."
    public let symbol = "moon.stars"
    public let sizes: [WidgetSize] = [.small]
    public var fields: [WidgetField] {
        [WidgetField("hemisphere", "Hemisphere", .choice([.init("n", "North"), .init("s", "South")]), default: "n")]
    }
    public func refreshInterval(_ ctx: WidgetContext) -> TimeInterval { 3600 }

    public func load(_ ctx: WidgetContext) async throws -> Double {
        // 0 = new moon, 0.5 = full moon (simple synodic approximation).
        let days = Date().timeIntervalSince(Date(timeIntervalSince1970: 947_182_440)) / 86_400
        return (days / 29.530588).truncatingRemainder(dividingBy: 1)
    }
    public func sample(_ ctx: WidgetContext) -> Double? { 0.42 }

    public func body(_ phase: Double?, ctx: WidgetContext) -> some View {
        VStack(alignment: .leading) {
            WidgetHeader("Moon", symbol: "moon.stars", theme: ctx.theme)
            Spacer()
            GlassGauge(value: phase ?? 0, label: "\(Int(((phase ?? 0) * 100).rounded()))%", caption: "cycle", theme: ctx.theme)
        }
        .padding(16)
    }
}
```

Then register it in `WidgetRegistry.builtIn` (`Sources/HueWidgets/HueWidget.swift`):

```swift
AnyHueWidget(MoonWidget()),
```

### Pull request checklist

- The `id` is unique, lowercase, and will never change.
- No network or file access in `body`; do it in `load`. Respect rate limits (cache, long intervals).
- Ask for permissions only in `prepare`, never at launch.
- No API keys in code. Optional secrets use a `.secret` field (Keychain).
- `sample` returns fictional data, so README images never show personal data.
- Works in every theme (try Clear and Clear Dark) and every size you list.
- Add a unit test for any parsing code (see `Tests/HueCoreTests/WidgetTests.swift`).

## Custom JSON widgets

For people who don't write Swift: **Widgets › Custom data** takes a JSON description. Hue runs the command (or
fetches the URL), reads its JSON output and shows one value.

```json
{
  "id": "disk",
  "name": "Disk used",
  "display": "gauge",
  "command": ["/bin/sh", "-c", "df -k / | awk 'NR==2 { printf \"{\\\"used\\\": %d}\", $5 }'"],
  "value": "used",
  "unit": "%",
  "max": 100,
  "interval": 120,
  "timeout": 5
}
```

| Key | Meaning |
| --- | --- |
| `id`, `name` | Identifier and title. |
| `display` | `number`, `gauge` (0…`max`), `label` (text) or `series` (bar chart of a number list). |
| `command` | argv array; the first item must be an absolute path. Not run through a shell unless you call `/bin/sh -c` yourself. |
| `url` | Instead of `command`: an `https://` URL returning JSON. |
| `value`, `label`, `series` | Dotted paths into the JSON (`data.items.0.count`). Empty = the whole output (a bare number works). |
| `unit`, `max` | Shown after the number; gauge maximum (default 100). |
| `interval` | Seconds between runs (minimum 10, default 60). |
| `timeout` | Seconds before the command is stopped (0.5–30, default 5). |

Safety rules:

- Hue only runs sources you added yourself, and only after you click **Approve…**, which shows the exact command.
- The approval is tied to the exact command/URL. Editing it, or importing JSON that claims to be approved, requires
  approving again.
- Commands get a minimal environment (`PATH`, `HOME`, `LANG`), no stdin, a time limit, and at most 256 KB of output.
- Only approve commands you understand: they run as you.

Then add a **Custom (JSON)** widget and pick the source.

## Lock screen saver

Hue's screen saver (`Sources/HueSaver`) draws the same `body` your widget uses, from data Hue exported. Two things
matter for a new widget:

- **Privacy default.** Widgets are hidden on the lock screen unless their id is in `LockPrivacy.visibleByDefault`
  (`Sources/HueCore/Widgets/LockScreen.swift`). Only add yours there if it never shows personal data.
- **Cached values.** If your `Value` is `Codable`, Hue writes the last loaded value for the saver, which has no
  network access, credentials or permissions. Values that aren't `Codable` show the widget's empty state.
  `body` must not do I/O, so it renders the same in the saver.
