# Tochka

A native macOS menu bar app that blurs every window except the one you're working in.

Requires macOS 26 or later. No Screen Recording or Accessibility permission is needed.

## Build and run

Only the Xcode Command Line Tools are needed (Swift 6).

```bash
scripts/build-app.sh            # release build → build/Tochka.app
scripts/build-app.sh debug      # debug build
scripts/build-app.sh --install  # also copies to ~/Applications
open build/Tochka.app
scripts/test.sh                 # unit tests for TochkaCore
```

The first launch opens Settings. After that, Tochka lives in the menu bar. Opening the app again also opens Settings.

## Features (v1)

- **Focus blur:** everything behind the active window is blurred. Clicking a blurred window brings it into focus.
- **Look:** blur strength (or blur off for a dimmed look), tint (presets, system accent, custom), tint strength, black & white, grain, overlay opacity, fade duration.
- **Rules:** apps that are never blurred (Finder by default, so clicking the desktop reveals it); keep all windows of the front app sharp; app groups that stay sharp together.
- **Controls:** rebindable global shortcuts (defaults below); shake the pointer to toggle every display, shake while holding ⌥ to toggle just that display, shake while holding ⇧ to peek (all three modifiers can be changed); peek from chosen screen corners.
- **Displays:** keep the top window on each display sharp, or only the active window. Displays can be turned on or off individually. Peeks can reveal all displays or only the one under the pointer. Overlays are rebuilt after display changes, sleep/wake and unlock.
- **System:** launch at login; the menu bar click can toggle focus or show the menu.

| Shortcut | Action |
| --- | --- |
| ⌃⌥⌘F | Toggle focus |
| ⌃⌥⌘D | Toggle focus on the pointer's display |
| ⌃⌥⌘E | Ignore / unignore the front app |
| ⌃⌥⌘, | Open settings |

## How it works

- `FocusEngine` polls the window list with `CGWindowListCopyWindowInfo`. This only reads window geometry and owner PIDs, so it needs no permission. It polls every 60 ms, every 16 ms while a mouse button is held, and every 250 ms while focus is off.
- Each display has one click-through `OverlayWindow` at the normal window level. It is ordered directly below the window that should stay sharp (`order(.below, relativeTo:)`), so that window, the Dock and the menu bar stay on top. Other sharp windows further down the stack (app-wide focus, app groups, ignored apps) are cut out of the overlay with an even-odd mask.
- Each Space gets its own overlay per display, so switching Spaces slides the blur in with that Space's windows instead of rearranging it afterwards. Fullscreen Spaces (videos, fullscreen apps) are left unblurred. Both rely on the private `CGSCopyManagedDisplaySpaces` call; without it, Tochka falls back to one overlay that joins every Space.
- `BackdropView` blurs using the window server's backdrop layer, the same mechanism `NSVisualEffectView` uses. Driving it directly makes the blur radius and saturation adjustable. `CABackdropLayer` and `CAFilter` are private API, so they're looked up at runtime, and the app falls back to a plain `NSVisualEffectView` if they're missing.
- Global shortcuts use Carbon `RegisterEventHotKey`, and gestures use a global mouse-moved monitor. Neither needs Accessibility permission.
- `TochkaCore` holds the pure logic (layout, rectangle maths, shake detection, display toggling, settings), which is unit tested.

## Icons

`Resources/AppIcon.icns` (app icon) and `Resources/MenuBarIcon.pdf` (template menu bar icon) come from the icon pack in `Design/Icon`, which also has the source SVGs and the dark and blue variants. The accent blue is `#3D6BFF`.

## Toolchain notes

- The Command Line Tools ship the Swift Testing macro plugin in a subfolder that SwiftPM doesn't search, so `scripts/test.sh` passes `-plugin-path`.
- SwiftUI's `@State` is a macro whose plugin only ships with Xcode, so views keep local state in `ObservableObject`s via `@StateObject` instead.

## Not in v1

URL scheme / Shortcuts automation, auto-hiding the Dock and menu bar, switchable presets, licensing and auto-update.
