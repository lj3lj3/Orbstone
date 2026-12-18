<p align="center">
  <img src="Orbit/Assets.xcassets/AppIcon.appiconset/icon_512x512@2x.png" alt="Orbstone app icon" width="120" height="120">
</p>

<h1 align="center">Orbstone</h1>

<p align="center">
  <strong>A native macOS ring launcher: a fixed-slot reticle, glass cards, and keyboard or trackpad gestures.</strong>
</p>

<p align="center">
  <a href="https://github.com/lj3lj3/Orbstone/releases/latest"><img src="https://img.shields.io/github/v/release/lj3lj3/Orbstone?label=release&color=111111" alt="Latest release"></a>
  <img src="https://img.shields.io/badge/version-2.0%20(build%209)-111111" alt="Version 2.0 (build 9)">
  <img src="https://img.shields.io/badge/macOS-26.0%2B-111111?logo=apple&logoColor=white" alt="macOS 26.0 or later">
  <img src="https://img.shields.io/badge/Swift-SwiftUI%20%C2%B7%20AppKit-F05138?logo=swift&logoColor=white" alt="Built with SwiftUI and AppKit">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-GPL--3.0-111111" alt="GPL-3.0 license"></a>
</p>

<p align="center">
  <a href="#quick-start">Quick start</a> ·
  <a href="#how-it-works">How it works</a> ·
  <a href="#features">Features</a> ·
  <a href="#settings">Settings</a> ·
  <a href="#development">Development</a> ·
  <a href="README.zh-TW.md">繁體中文</a>
</p>

Orbstone is a menu bar app that merges the original Orbit switcher with
Charmstone's fixed-slot reticle. Summon the ring around your cursor, pick a card
by direction, and release to switch. Everything is SwiftUI and AppKit, with no
third-party dependencies, no accounts and no network access.

- **A stable reticle.** 4–32 slots in multiples of four, split into Near and Far rings; each slot binds an app, a folder, or stays empty.
- **Several ways in.** `⌘⌥⌃⇧` plus an arrow key (or I/J/K/L), a long press of the combo, or the Rest-to-One trackpad gesture.
- **Glass cards.** Icon-tinted gradients with adjustable saturation, brightness, alpha and fade; card material and accent color follow your choice.
- **A centre that does things.** Cancel, confirm, quit an app, clean up windowless apps, AirDrop, Trash, and failure notices.
- **Local only.** No telemetry and 11 localizations; every tuning knob has a note under its control in Settings.

## Quick start

1. **Requirements:** macOS 26.0 or later, Xcode 26 or later. Current release is `2.0 (build 9)`.
2. **Build and install:**

   ```bash
   xcodebuild -project Orbit.xcodeproj -scheme Orbit -configuration Release \
     -derivedDataPath .build/xcode CODE_SIGNING_ALLOWED=NO build
   codesign --force --sign - .build/xcode/Build/Products/Release/Orbstone.app
   ditto .build/xcode/Build/Products/Release/Orbstone.app /Applications/Orbstone.app
   open -a /Applications/Orbstone.app
   ```

3. **Grant permissions:** Accessibility and Input Monitoring under **System Settings → Privacy & Security**. Both are required for the event tap and the trackpad gesture. Screen Recording is only needed for window previews.
4. **Summon:** hold `⌘⌥⌃⇧`, press an arrow key, then release the modifiers to confirm the highlighted card.

If Gatekeeper blocks the first launch, clear the quarantine flag:

```bash
xattr -dr com.apple.quarantine /Applications/Orbstone.app
open /Applications/Orbstone.app
```

> The bundle identifier is `app.orbstone.local`. If you are coming from `app.orbit.local`, macOS treats Orbstone as a new app and asks for permissions again. Carry settings over with `defaults export app.orbit.local - > /tmp/orbstone-prefs.plist` and `defaults import app.orbstone.local /tmp/orbstone-prefs.plist`.

## How it works

```mermaid
flowchart LR
  A["Hold ⌘⌥⌃⇧ + arrow / I J K L"] --> B["Near ring opens"]
  B --> C{"Pointer or key selects a slot"}
  C -->|"Release / Enter"| D["Activate app or folder"]
  C -->|"Centre sphere / Esc"| E["Cancel and close"]
  B -->|"Move outside / repeated direction"| F["Far ring"]
  F --> C
```

- **Summon:** the first direction key opens the ring and selects that direction in the same step, so the first keypress is never lost.
- **Select:** move the pointer into a sector, press another direction key, use Tab / 1–9 / letter shortcuts, or switch rings.
- **Confirm:** release the trigger modifiers, press Enter, or click the centre while it shows the confirm state. The centre sphere itself clears the highlight and cancels.
- **Activate:** Orbstone uses macOS cooperative activation, so the target app reliably comes to the front.

## Features

### Reticle and slots

- Slot count is configurable (4, 8, 12 … 32); the four cardinal slots stay centred.
- Near and Far rings are edited with tabs in Settings. Each slot accepts an app, a folder, or an empty card.
- Empty cards keep their position, are drawn with the same glass style, and cannot be selected by pointer, keyboard or trackpad.

### Cards and appearance

- Each glass card gets its gradient from the bound app or folder icon; saturation, brightness, inner/mid alpha, fade positions, and highlight are adjustable.
- Card material (white, black, follow system) drives the whole summon layer through `NSAppearance`, and the accent color can follow macOS or a custom color.
- The centre hub is a seven-state control: cancel, confirm, quit, cleanup, share, trash and failed.

### Centre hub actions

| Action | How |
|---|---|
| Cancel | Click the centre in the cancel state, press Esc, or point inside the centre sphere and release |
| Confirm | Click the centre in the confirm state, press Enter, or release the trigger with a selected card |
| Quit an app | Drag its card into the centre |
| Clean up windowless apps | Drag the Orbit card into the centre (Finder and Orbit are protected) |
| AirDrop | Drop files into the centre |
| Trash | Keep files hovering in the centre for about 0.9 s, then drop |

### Permissions and privacy

Accessibility, Input Monitoring and (optionally) Screen Recording are the only permissions. The Settings window links directly to the correct System Settings panes. No accounts, telemetry or network calls; see [PRIVACY.md](PRIVACY.md).

## Settings

Settings has four tabs: General, Shortcuts, Appearance, and 槽位 (Slots). The Slots tab holds the reticle editor and every tuning knob; a note sits directly beneath each control.

| Group | Controls |
|---|---|
| Reticle | slot count, Near/Far tabs, per-slot app / folder / clear |
| Summon | four modifier toggles, arrow-key summon, I/J/K/L mapping |
| Trackpad gesture | enable, resting finger count, dwell time, radial edge padding |
| Glass gradient | saturation factor/cap, brightness factor/cap, inner white blend, inner/mid alpha, gradient midpoint/end, highlight strength/range |
| Behaviour | hover sector highlight, raise all windows on activation |

Shortcuts cover letter shortcuts, number shortcuts, opening behaviour (cancel or quick switch), instant fan display, and a cheat sheet that follows the actual configuration. Language is selectable from 11 bundled localizations.

## Development

```bash
xcodebuild -project Orbit.xcodeproj -scheme Orbit -configuration Debug \
  -destination 'platform=macOS' -derivedDataPath .build/xcode \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO test -only-testing:OrbitTests
```

- `Orbit/` — app source, configuration, resources and asset catalog.
- `Orbit/Ring/` — ring view model, layout, cards, hub, glass layers and backdrop.
- `Orbit/Services/` — event tap, trackpad gesture, window-server, Accessibility and Apple Events access.
- `Orbit/Config/` and `Orbit/Settings/` — stored settings, fixed geometry and timing, languages and the Settings window.
- `OrbitTests/`, `OrbitUITests/` — interaction and selection tests.
- `scripts/`, `docs/`, `CHANGELOG.md`, `CONTRIBUTING.md` — release tooling, decisions and contribution notes.

The project uses an ad-hoc or Apple Development signature locally; Hardened Runtime is enabled and the app is not sandboxed so it can request to quit other apps.

## License

GPL-3.0, see [LICENSE](LICENSE). The Orbstone name and logo are not part of that grant.

## Links

- [Release notes](CHANGELOG.md) · [Contributing](CONTRIBUTING.md) · [Privacy](PRIVACY.md) · [繁體中文](README.zh-TW.md)
