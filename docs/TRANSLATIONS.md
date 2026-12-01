# Translations

Hue's interface is written in English (the base language) and translated into:

| Language | Code | Status |
| --- | --- | --- |
| Japanese | `ja` | Machine-translated, needs native review |
| Simplified Chinese | `zh-Hans` | Machine-translated, needs native review |
| Traditional Chinese | `zh-Hant` | Machine-translated, needs native review |
| Korean | `ko` | Machine-translated, needs native review |
| Spanish | `es` | Machine-translated, needs native review |
| French | `fr` | Machine-translated, needs native review |
| German | `de` | Machine-translated, needs native review |
| Brazilian Portuguese | `pt-BR` | Machine-translated, needs native review |

macOS terms (System Settings, Privacy & Security, App Management, Screen Saver, Calendars) and the Liquid Glass icon
style names (Clear, Tinted, Dark) were taken from macOS's own localized strings, so they match what people see in
System Settings. Everything else is a first draft that a native speaker should read.

Hue uses the language you set in **System Settings › General › Language & Region** (or per app under
**Applications**). `huectl` stays in English.

## How to improve a translation

All strings live in one String Catalog: [`Sources/HueCore/Localizable.xcstrings`](../Sources/HueCore/Localizable.xcstrings).

1. Fork the repository and open the catalog:
   - **In Xcode** (easiest): open the package folder in Xcode, select `Localizable.xcstrings`, pick your language
     in the sidebar and edit the text. Xcode shows the English source next to each string.
   - **In any text editor**: the file is JSON. Find the English key and change the `value` for your language code.
2. When a translation has been checked by a native speaker, change its `"state"` from `"needs_review"` to
   `"translated"` (Xcode does this when you edit a string).
3. Keep the placeholders exactly: `%@` (text), `%lld` / `%d` (numbers) and `%%` (a percent sign). You may reorder
   them with positions (`%1$@`, `%2$lld`) if your grammar needs it. Keep `**bold**` markers and the `…` on buttons
   that open a window or ask a question.
4. Strings with a plural (for example “Apply to %lld apps”) have `one` / `other` forms (`other` only for Japanese,
   Chinese and Korean). Add the forms your language needs (`zero`, `two`, `few`, `many`).
5. Keep it short: many strings are on small buttons and pills.
6. Compile the catalog into the `.lproj` folders the app ships (needs Xcode's command line tools) and include
   them in your pull request:

   ```sh
   ./scripts/compile-strings.sh
   ```

7. Run the tests — `LocalizationTests` fails if any string is missing for a language or a placeholder doesn't match:

   ```sh
   swift test --filter LocalizationTests
   ```

8. To see your change in the app, build it with `ARCHS=native ./scripts/make-app.sh` and start it in your language:

   ```sh
   build/Hue.app/Contents/MacOS/Hue -AppleLanguages "(de)"
   ```

9. Open a pull request. Please mention your language in the title, e.g. “Improve the German translation”.

## Adding a language

Add the language code to `HueL10n.languages` (`Sources/HueCore/L10n.swift`) and to `CFBundleLocalizations` in
`scripts/make-app.sh` and `scripts/make-saver.sh`, then translate every string in the catalog (Xcode: **+** at the
bottom of the language list). The tests tell you what is still missing. Add a row to the table above.

## For developers

- In SwiftUI views, literal strings (`Text("…")`, `Button("…")`, `.help("…")`) are localized automatically.
- Everything that is a `String` (status lines, tooltips passed as variables, model and widget text) goes through
  `L("…")` from HueCore. Interpolations become placeholders: `L("Apply to \(n) apps")` → `Apply to %lld apps`.
- `scripts/compile-strings.sh` compiles the catalog into `Sources/HueCore/Resources/*.lproj` (checked in, because
  SwiftPM's native build system doesn't compile `.xcstrings`). SwiftPM bundles them as `Hue_HueCore.bundle`;
  `make-app.sh` and `make-saver.sh` copy them into Hue.app and Hue.saver. The screen saver reads them from its own
  bundle. `LocalizationTests` fails if the compiled files are older than the catalog.
- New strings: build once, then Xcode adds them to the catalog. Without Xcode, add them to the JSON by hand (the
  tests catch untranslated ones).
