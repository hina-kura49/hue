# Recipes

A **recipe** is a small JSON file that tells Hue how to handle one app's icon in the glass styles (Clear, Clear Dark,
Tinted, Dark, Metal): how to separate the glyph, which style suits the app, and small per-style tweaks. Recipes are
keyed by bundle ID and are **data only**: numbers, colors and short text. They never contain images, icons, code or
links that Hue opens.

![Automatic separation vs. a recipe, on fictional sample icons and the author's own apps](recipes-auto-vs-tuned.png)

## Using recipes in Hue

- **Tune** (inspector › *Tune glyph*): pick where the glyph comes from, adjust the threshold, border, padding,
  color or region, and watch the preview and the glass quality score update live.
  - **Save as recipe** keeps the tuning for this app on this Mac.
  - **Export recipe…** writes `<bundle id>.json` to share or contribute.
  - **Import…** installs recipe files.
- **Browse recipes** (toolbar › *Recipes*): downloads the community catalog's `index.json`, lists which of your
  apps have a recipe, and installs, updates or removes one with a click. The catalog is cached, so the list also
  works offline. Default catalog: `https://raw.githubusercontent.com/hina-kura49/hue-recipes/main/index.json`
  (change it in *Hue › Settings… › Recipes*). *Import from URL* installs a single recipe from an https address.
- Installed recipes are **applied automatically** whenever you style the app (themes, the inspector, *Make
  everything glass*). The card shows a *Recipe* badge. Turn a recipe off for one app with the switch in *Tune
  glyph*.
- Recipes count in the **glass quality** score: a tuned separation was checked by a person, so its base score is
  higher and each penalty counts half. Apps that were skipped as *Low glass* can pass once they have a recipe.

Installed recipes live in `~/Library/Application Support/Hue/recipes/` (`installed/<bundle id>.json`,
`state.json` for turned-off apps and where each recipe came from, `index-cache.json` for the catalog).

## Safety

- Every recipe is validated against [`recipes.schema.json`](recipes.schema.json) before it is used (Hue has its own
  validator, kept in sync with the schema by a unit test): unknown fields, wrong types and out-of-range numbers are
  rejected.
- Size limits: 32 KB per recipe, 1 MB and 5000 entries for the catalog index.
- Catalog downloads must use https. Each recipe's SHA-256 must match the index; entries whose path leaves the
  catalog (`..`, absolute paths, other hosts) are dropped.
- A recipe needs a Hue at least as new as its `minHueVersion`.
- Hue re-encodes recipes when it installs them, so the stored file contains only fields Hue understands.
- Nothing in a recipe is executed. Notes are shown as plain text.

## Format

```json
{
  "schema": 1,
  "bundleID": "com.example.Notes",
  "name": "Notes",
  "author": "your-handle",
  "minHueVersion": "1.1.0",
  "revision": 2,
  "notes": "The white page is the glyph; the blue plate is left out.",
  "glyph": {
    "source": "color",
    "color": "#FFFFFF",
    "tolerance": 0.25,
    "padding": 0.04
  },
  "recommended": { "style": "clear", "theme": "glass-fluted", "material": "fluted" },
  "styles": {
    "tinted": { "color": "#FFB340", "glyph": { "padding": 0.1 } },
    "clear-dark": { "material": "dew" }
  }
}
```

| Field | Type | Meaning |
| --- | --- | --- |
| `schema` | `1` | Format version (required). |
| `bundleID` | string | The app's `CFBundleIdentifier` (required). |
| `name`, `author` | string ≤ 80 | Shown in Browse recipes. |
| `notes` | string ≤ 1000 | Plain text: what the recipe changes and why. |
| `minHueVersion` | `"1.2.0"` | Oldest Hue that understands the recipe. |
| `revision` | integer ≥ 1 | Raise it with every change; Hue offers catalog updates when it grows. |
| `glyph` | object | How to separate the glyph (below). |
| `recommended` | object | `style`, `theme` and `material` that suit the app. Shown as a suggestion with a *Use* button. |
| `styles` | object | Per-style tweaks keyed by style id: `glyph` (overrides the base `glyph` field by field), `color` (the style's color: Tint, Tinted, Clear Dark glyph, Metal plate tint) and `material`. Applied automatically. |

### `glyph`

| Field | Range | Default | Meaning |
| --- | --- | --- | --- |
| `source` | `auto`, `color`, `luminance`, `alpha` | `auto` | `auto`: Hue's separation (color separation, Vision, brightness). `color`: pixels close to `color`. `luminance`: the brightest parts. `alpha`: the icon's own transparency (for icons without a plate). |
| `threshold` | 0.05–0.9 | 0.28 | `auto`: how different from the background a pixel must be to be solid glyph. Lower keeps more. |
| `inset` | 0–0.3 | 0.022 | Border of the icon body to ignore, as a fraction of the body: frames, glows, rims. |
| `padding` | 0–0.5 | 0 | Extra room around the glyph on the new plate. |
| `color` | `#RRGGBB` | white | The glyph color for `source: color`. |
| `tolerance` | 0.02–0.8 | 0.18 | How far from `color` still counts. |
| `region` | `x`, `y`, `width`, `height` in 0–1 | whole icon | Only this part of the 1024 pt canvas (top-left origin) can be glyph. Hue centers what it finds there on the plate — useful for marks in a corner. |
| `invert` | boolean | false | Swap glyph and background: `color` keeps everything *except* that color; `luminance` keeps the darkest parts; `auto` keeps the plate shape minus the separated glyph. |

Style ids: `original`, `tint`, `monochrome`, `duotone`, `clear`, `clear-dark`, `tinted`, `dark`, `glass` (Metal).
Materials: `frosted`, `fluted`, `prism`, `dew`, `photo` (Photo glass needs the user's own photo, so recipes can
suggest it but Hue never applies it from a recipe).

## The community catalog

The catalog is a GitHub repository with one file per app (`recipes/<bundle id>.json`), the schema, a script that
validates every recipe and writes `index.json`, and a workflow that runs it on every pull request. `index.json`:

```json
{
  "format": "hue-recipe-index",
  "version": 1,
  "recipes": [
    { "bundleID": "com.example.Notes", "name": "Notes", "author": "your-handle", "revision": 2,
      "path": "recipes/com.example.Notes.json", "sha256": "…64 hex…", "bytes": 512,
      "minHueVersion": "1.1.0", "recommendedStyle": "clear", "notes": "…" }
  ]
}
```

`huectl recipe-check FILE…` validates recipes locally; `huectl quality --recipe FILE APP` and
`huectl render --recipe FILE --style clear --out out.png APP` show what a recipe does.
