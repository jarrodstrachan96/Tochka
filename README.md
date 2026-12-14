<p align="center">
  <img src="docs/images/banner.png" alt="Tochka: blur everything except the window you're working in" width="880">
</p>

<p align="center">
  <a href="#just-shake-it">Controls</a> ·
  <a href="#features">Features</a> ·
  <a href="#install">Install</a> ·
  <a href="#privacy">Privacy</a> ·
  <a href="#how-it-works">How it works</a>
</p>

**Tochka** (Russian *точка*, "point") is a small menu bar app for macOS that keeps your attention on one thing. Every window behind the one you're using fades into a soft blur, so chat, mail and the other twelve tabs stop competing for your eyes. Click a blurred window and it comes into focus while everything else steps back.

<p align="center">
  <img src="docs/images/demo.gif" alt="Shaking the pointer turns the blur on, clicking another window moves focus to it, and Shift plus a shake peeks under the blur" width="800">
</p>

## Just shake it

The easiest way to use Tochka is a quick wiggle of the mouse or trackpad. There are no keys to remember, and it works whichever app is in front.

| Gesture | What it does |
| --- | --- |
| **Shake the pointer** | Turn focus on or off on every display |
| <kbd>⌥ Option</kbd> + shake | Turn focus on or off on just the display you shake on |
| <kbd>⇧ Shift</kbd> + shake | Peek: hide the blur for two seconds, or for as long as you hold <kbd>⇧</kbd> |

Each gesture can be turned off or moved to a different modifier (<kbd>⇧</kbd> <kbd>⌃</kbd> <kbd>⌥</kbd> <kbd>⌘</kbd>, or none), and the shake sensitivity is adjustable. You can also peek by resting the pointer in a screen corner you choose.

### Keyboard shortcuts

If you prefer keys, these are the defaults. Every shortcut can be re-recorded or removed in **Settings → Controls**.

| Default | Action |
| --- | --- |
| <kbd>⌃</kbd> <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>F</kbd> | Toggle focus |
| <kbd>⌃</kbd> <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>D</kbd> | Toggle focus on the pointer's display |
| <kbd>⌃</kbd> <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>E</kbd> | Ignore or unignore the front app |
| <kbd>⌃</kbd> <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>,</kbd> | Open Settings |

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/settings-controls-dark.png">
    <img src="docs/images/settings-controls-light.png" alt="Controls settings: shake gestures with modifier pickers, then customisable keyboard shortcuts" width="760">
  </picture>
</p>

## Features

<p align="center">
  <img src="docs/images/before-after.png" alt="The same desktop without Tochka, and with everything except the code editor blurred" width="800">
  <br><sub>Illustration. In the app, the blur comes from the window server itself, so it stays live as windows move and update.</sub>
</p>

### Focus that follows you
- Everything behind the active window is blurred, and the menu bar and Dock stay sharp. Optionally, **blur the menu bar** too: it sharpens as soon as you point at it or open a menu.
- **Each display keeps its own top window sharp**, or switch to **only the active window** and blur every other display completely.
- Turn displays on or off individually from the menu bar.
- Each Space has its own blur, so switching desktops doesn't make it jump around. Fullscreen apps and videos are never blurred.
- In Mission Control every window is sharp. Optionally, keep the thumbnails blurred except the active window and **the one under the pointer** (needs Accessibility access).

### Make it yours
- Blur strength, or turn blur off for a classic dimmed look.
- Tint presets (dark, light, warm, cool), your system accent colour, or any custom colour, with adjustable strength.
- Black & white, film grain, overlay opacity and fade speed.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/settings-appearance-dark.png">
    <img src="docs/images/settings-appearance-light.png" alt="Appearance settings: blur strength, tint, black and white, grain and opacity" width="760">
  </picture>
</p>

### Rules for the apps you use together
- **Never blur** list: those apps are always sharp, and Tochka pauses while one is in front. Finder is on it by default, so clicking the desktop reveals it.
- **Keep the whole app sharp** instead of only its front window.
- **App groups** stay sharp together, such as an editor and a terminal, or a browser and your notes.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/settings-rules-dark.png">
    <img src="docs/images/settings-rules-light.png" alt="Rules settings: never-blur apps and an app group" width="760">
  </picture>
</p>

### Everything from the menu bar
Click the menu bar icon to toggle focus. Right-click it (or set clicking to open it) for a panel with per-display switches, blur and dim sliders, and a one-click button to ignore the front app.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/menu-panel-dark.png">
    <img src="docs/images/menu-panel-light.png" alt="The menu bar panel" width="380">
  </picture>
  &nbsp;&nbsp;
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/settings-general-dark.png">
    <img src="docs/images/settings-general-light.png" alt="General settings" width="440">
  </picture>
</p>

Tochka can also launch at login, start with focus on or off, and rebuilds its overlays after display changes, sleep and unlock.

### One-click updates
**Settings → General → Updates** has **Check Now**. When a new version is out, it's one click: **Update and Relaunch** downloads it, checks it's a genuine Tochka build of that version, swaps it in and relaunches, with focus left as it was. The menu bar panel shows the same **Update** button whenever an update has been found.

Turn on **Update automatically** and Tochka checks once a day and installs new versions in the background. It's **off by default**.

## Install

Tochka needs **macOS 26 Tahoe** or later. There's no download yet, so build it from source. Only the Xcode Command Line Tools are needed; you don't need the full Xcode app.

```bash
git clone https://github.com/jarrodstrachan96/Tochka.git
cd Tochka
scripts/build-app.sh --install
open /Applications/Tochka.app
```

The first launch opens Settings. After that Tochka lives in the menu bar, and opening the app again brings Settings back. From then on, Tochka can update itself from this repository's [releases](https://github.com/jarrodstrachan96/Tochka/releases).

## Privacy

Out of the box Tochka asks for **no permissions**: no Screen Recording, no Accessibility, no Input Monitoring. It only reads window positions and which app owns each window, never their contents. The one exception is opt-in: sharpening only the hovered thumbnail in Mission Control needs Accessibility access, which Tochka uses only to read where the thumbnails are. Because builds are signed ad hoc, macOS forgets that access after each update; remove Tochka from the Accessibility list and add it again. There are no analytics, and your settings stay in your local preferences.

The only time Tochka goes online is to check for updates: when you click **Check Now**, or once a day if you've turned on automatic updates (off by default). The check is one request to GitHub's releases API. The download, if you choose to install, comes from the same release.

## How it works

- `FocusEngine` polls the window list with `CGWindowListCopyWindowInfo`, which only reads window geometry and owner IDs, so it needs no permission. It polls every 60 ms, every 16 ms while a mouse button is held (so dragged windows are tracked smoothly), and every 250 ms while focus is off.
- Each display has a click-through `OverlayWindow` at the normal window level, ordered directly below the window that should stay sharp (`order(.below, relativeTo:)`), so that window, the Dock and the menu bar stay on top. Other sharp windows further down the stack (app-wide focus, app groups, ignored apps) are cut out of the overlay with an even-odd mask.
- Each Space gets its own overlay per display, so switching Spaces slides the blur in with that Space's windows instead of rearranging it afterwards. Fullscreen Spaces are left unblurred. Both rely on the private `CGSCopyManagedDisplaySpaces` call; without it, Tochka falls back to one overlay that joins every Space.
- `BackdropView` blurs with the window server's backdrop layer, the same mechanism `NSVisualEffectView` uses. Driving it directly makes the radius and saturation adjustable. `CABackdropLayer` and `CAFilter` are private API, so they're looked up at runtime, with a plain `NSVisualEffectView` as the fallback.
- `Updater` reads the latest release from the GitHub API, downloads the attached `Tochka-<version>.zip`, unpacks it with `ditto` next to the running app, checks the bundle identifier, version and code signature, swaps it in with `FileManager.replaceItemAt`, and relaunches once the old process has quit.
- The optional menu bar blur is a separate strip just above the menu bar (`NSWindow.Level.statusBar`), below open menus. It hides while the pointer is over the menu bar or a window at a menu level (25–101) is on screen, such as an open menu or a menu bar popover.
- Overlays hide during Mission Control (`.transient`). With the hover option on, `MissionControlMonitor` polls the accessibility tree of WindowManager (macOS 26; the Dock on earlier versions) for its `mc.display` group, reads each thumbnail button's frame and window ID (`wid`), and shows a separate overlay with rounded holes over the active window's thumbnail and the one under the pointer.
- Global shortcuts use Carbon `RegisterEventHotKey`, and gestures use a global mouse-moved monitor. Neither needs Accessibility permission.
- `TochkaCore` holds the pure logic (layout, rectangle maths, shake detection, display toggling, settings) and is unit tested.

## Development

```bash
scripts/build-app.sh            # release build → build/Tochka.app
scripts/build-app.sh debug      # debug build
scripts/test.sh                 # unit tests for TochkaCore
scripts/readme-art.sh           # regenerate the images in docs/images
scripts/release.sh 0.2.0        # tag, build, zip and publish a GitHub release
```

The in-app updater installs the newest release that has a `Tochka-<version>.zip` attached, and `scripts/release.sh` produces exactly that. Releases need to be publicly readable, because the app checks without signing in to GitHub. To test the update flow locally, a debug build accepts `TOCHKA_UPDATE_FEED=<url of a JSON file shaped like GitHub's response>` and `TOCHKA_UPDATE_TEST_INSTALL=1` to install straight away.

- The Command Line Tools ship the Swift Testing macro plugin in a folder SwiftPM doesn't search, so `scripts/test.sh` passes `-plugin-path`.
- SwiftUI's `@State` and `@Entry` are macros whose plugin only ships with Xcode, so views keep local state in `ObservableObject`s via `@StateObject`, and environment keys are written out by hand.
- The README screenshots are rendered from the real SwiftUI views by a debug-only mode (`TOCHKA_RENDER_SCREENSHOTS=<folder>`). It uses demo settings in memory and draws the switches itself, because macOS draws a background app's switches in their inactive grey. The banner and desktop scenes are drawn by `scripts/readme-art.swift`.

## Brand

The icon is a T and a blue point inside a focus ring. Accent blue is `#3D6BFF`, ink is `#15171C` and the light tile is `#FAF9F6`. `Resources/AppIcon.icns` and the template `Resources/MenuBarIcon.pdf` come from the icon pack in [`Design/Icon`](Design/Icon), which also has the source SVGs and the dark and blue variants.

## Roadmap

Ideas for later: a URL scheme and Shortcuts actions, auto-hiding the Dock and menu bar while focused, switchable presets, and Developer ID signing with notarisation.
