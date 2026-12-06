# Tochka icon pack

App icon and menu bar icon for **Tochka** (Точка, "point"). The design is a T and a blue point inside a focus ring, with faint lens arcs around it.

- Accent blue: `#3D6BFF`
- Ink: `#15171C`
- Light tile: `#FAF9F6`

## What's here

| Path | Use |
|---|---|
| `Assets.xcassets/AppIcon.appiconset/` | macOS app icon, every size from 16 to 1024 px, with `Contents.json` |
| `Assets.xcassets/MenuBarIcon.imageset/` | Menu bar icon: a vector PDF set to render as a **template** image |
| `icns/Tochka.icns` | Ready-made `.icns` for builds that don't use an asset catalog (SwiftPM, scripts) |
| `png/` | Loose PNGs: `AppIcon-16…1024.png`, the dark and blue 1024 versions, `MenuBarIcon.png` / `@2x` / `@3x` |
| `svg/` | Source SVGs. `-small` is used for 32–64 px and `-tiny` for 16 px. Both drop the lens arcs and thicken the lines so the icon stays crisp. |

## Wiring it in (instructions for Claude / Xcode)

**Xcode project:** merge `AppIcon.appiconset` and `MenuBarIcon.imageset` into the app's existing `Assets.xcassets`, replacing any existing AppIcon. Under the target's General tab, check that the App Icon is set to `AppIcon`.

**Menu bar (`NSStatusItem`):**

```swift
let image = NSImage(named: "MenuBarIcon")
image?.isTemplate = true          // macOS tints it for light/dark menu bars
image?.size = NSSize(width: 18, height: 18)
statusItem.button?.image = image
```

In SwiftUI `MenuBarExtra`, use `Image("MenuBarIcon").renderingMode(.template)`.

**No asset catalog (SwiftPM or a hand-built .app bundle):** copy `icns/Tochka.icns` into `Contents/Resources/` and set `CFBundleIconFile` to `Tochka` in `Info.plist`. For the menu bar, load `MenuBarIcon.png` / `@2x` from the bundle and set `isTemplate = true`.

## Notes

- The dark (`AppIcon-dark`) and blue (`AppIcon-blue`) versions are extras. If you want a dark-mode app icon on macOS 26 or later, build it with Apple's Icon Composer from `svg/AppIcon-dark.svg`.
- The menu bar icon must stay pure black on a transparent background. macOS does the colouring, so don't add the accent blue to it.
