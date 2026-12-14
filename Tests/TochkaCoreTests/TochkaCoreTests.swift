import CoreGraphics
import Foundation
import Testing
@testable import TochkaCore

func totalArea(_ rects: [CGRect]) -> CGFloat {
    rects.reduce(0) { $0 + $1.area }
}

@Suite struct RegionTests {
    @Test func subtractingNonOverlappingRectLeavesItUnchanged() {
        let rect = CGRect(x: 0, y: 0, width: 100, height: 100)
        #expect(Region.subtract(CGRect(x: 200, y: 0, width: 10, height: 10), from: rect) == [rect])
    }

    @Test func subtractingCoveringRectLeavesNothing() {
        let rect = CGRect(x: 10, y: 10, width: 50, height: 50)
        #expect(Region.subtract(CGRect(x: 0, y: 0, width: 100, height: 100), from: rect).isEmpty)
    }

    @Test func subtractingCentreLeavesFourDisjointPiecesWithSameArea() {
        let rect = CGRect(x: 0, y: 0, width: 100, height: 100)
        let pieces = Region.subtract(CGRect(x: 25, y: 25, width: 50, height: 50), from: rect)
        #expect(pieces.count == 4)
        #expect(totalArea(pieces) == 7500)
        for (i, a) in pieces.enumerated() {
            for b in pieces[(i + 1)...] {
                #expect(a.intersection(b).area == 0)
            }
        }
    }

    @Test func subtractingSeveralCutsKeepsAreaConsistent() {
        let rect = CGRect(x: 0, y: 0, width: 100, height: 100)
        let pieces = Region.subtract([
            CGRect(x: 0, y: 0, width: 50, height: 50),
            CGRect(x: 25, y: 25, width: 50, height: 50), // overlaps the first cut
        ], from: rect)
        // Removed area = 2500 + 2500 - 625 overlap.
        #expect(totalArea(pieces) == 5625)
    }
}

@Suite struct FocusLayoutTests {
    let left = ScreenInfo(id: 1, frame: CGRect(x: 0, y: 0, width: 1000, height: 800))
    let right = ScreenInfo(id: 2, frame: CGRect(x: 1000, y: 0, width: 1000, height: 800))

    @Test func anchorsBelowFocusedWindowOfFrontApp() {
        let windows = [
            WindowInfo(id: 9, pid: 1, layer: 25, frame: CGRect(x: 0, y: 0, width: 1000, height: 24)), // menu bar
            WindowInfo(id: 10, pid: 50, frame: CGRect(x: 100, y: 100, width: 400, height: 300)),
            WindowInfo(id: 11, pid: 60, frame: CGRect(x: 200, y: 200, width: 400, height: 300)),
        ]
        let layout = FocusLayout.compute(windows: windows, screens: [left], frontPID: 50, sharpPIDs: [], mode: .global)
        #expect(layout[1] == ScreenLayout(anchor: 10, holes: []))
    }

    @Test func ignoresTinyAndTransparentHelperWindows() {
        let windows = [
            WindowInfo(id: 1, pid: 50, frame: CGRect(x: 0, y: 0, width: 10, height: 10)),
            WindowInfo(id: 2, pid: 50, frame: CGRect(x: 0, y: 0, width: 500, height: 500), alpha: 0),
            WindowInfo(id: 3, pid: 50, frame: CGRect(x: 0, y: 0, width: 500, height: 500)),
        ]
        let layout = FocusLayout.compute(windows: windows, screens: [left], frontPID: 50, sharpPIDs: [], mode: .global)
        #expect(layout[1]?.anchor == 3)
    }

    @Test func globalModeBlursWholeOtherDisplay() {
        let windows = [
            WindowInfo(id: 10, pid: 50, frame: CGRect(x: 100, y: 100, width: 400, height: 300)),
            WindowInfo(id: 20, pid: 60, frame: CGRect(x: 1100, y: 100, width: 400, height: 300)),
        ]
        let layout = FocusLayout.compute(windows: windows, screens: [left, right], frontPID: 50, sharpPIDs: [], mode: .global)
        #expect(layout[1]?.anchor == 10)
        #expect(layout[2]?.anchor == nil)
    }

    @Test func perScreenModeKeepsTopWindowOfEachDisplaySharp() {
        let windows = [
            WindowInfo(id: 10, pid: 50, frame: CGRect(x: 100, y: 100, width: 400, height: 300)),
            WindowInfo(id: 20, pid: 60, frame: CGRect(x: 1100, y: 100, width: 400, height: 300)),
            WindowInfo(id: 21, pid: 70, frame: CGRect(x: 1200, y: 100, width: 400, height: 300)),
        ]
        let layout = FocusLayout.compute(windows: windows, screens: [left, right], frontPID: 50, sharpPIDs: [], mode: .perScreen)
        #expect(layout[1]?.anchor == 10)
        #expect(layout[2]?.anchor == 20)
    }

    @Test func focusedWindowMostlyOffScreenStillAnchorsItsDisplay() {
        // Focused window hangs off the bottom edge, so its centre is on no display.
        let windows = [
            WindowInfo(id: 10, pid: 50, frame: CGRect(x: 100, y: 600, width: 800, height: 600)),
            WindowInfo(id: 11, pid: 60, frame: CGRect(x: 300, y: 100, width: 400, height: 300)),
        ]
        let layout = FocusLayout.compute(windows: windows, screens: [left, right], frontPID: 50, sharpPIDs: [], mode: .perScreen)
        #expect(layout[1]?.anchor == 10)
        #expect(layout[2]?.anchor == nil)
    }

    @Test func windowBelongsToDisplayShowingMostOfIt() {
        let windows = [
            WindowInfo(id: 10, pid: 50, frame: CGRect(x: 100, y: 100, width: 400, height: 300)),
            WindowInfo(id: 20, pid: 60, frame: CGRect(x: 700, y: 100, width: 400, height: 300)), // 300pt left, 100pt right
            WindowInfo(id: 21, pid: 70, frame: CGRect(x: 1200, y: 100, width: 400, height: 300)),
        ]
        let layout = FocusLayout.compute(windows: windows, screens: [left, right], frontPID: 50, sharpPIDs: [], mode: .perScreen)
        #expect(layout[2]?.anchor == 21)
    }

    @Test func fullScreenAppWithSeparateToolbarWindowIsNotBlurred() {
        let windows = [
            WindowInfo(id: 30, pid: 50, frame: CGRect(x: 0, y: 0, width: 1000, height: 80)), // toolbar window
            WindowInfo(id: 31, pid: 50, frame: CGRect(x: 0, y: 0, width: 1000, height: 800)), // video
        ]
        for mode in HighlightMode.allCases {
            let layout = FocusLayout.compute(windows: windows, screens: [left], frontPID: 50, sharpPIDs: [], mode: mode)
            #expect(layout[1]?.isFullScreen == true)
        }
    }

    @Test func fullScreenOnOtherDisplayStaysSharpOnlyInPerScreenMode() {
        let windows = [
            WindowInfo(id: 10, pid: 50, frame: CGRect(x: 100, y: 100, width: 400, height: 300)),
            WindowInfo(id: 31, pid: 60, frame: CGRect(x: 1000, y: 0, width: 1000, height: 800)),
        ]
        let perScreen = FocusLayout.compute(windows: windows, screens: [left, right], frontPID: 50, sharpPIDs: [], mode: .perScreen)
        #expect(perScreen[1]?.isFullScreen == false)
        #expect(perScreen[2]?.isFullScreen == true)
        let global = FocusLayout.compute(windows: windows, screens: [left, right], frontPID: 50, sharpPIDs: [], mode: .global)
        #expect(global[2] == ScreenLayout(anchor: nil, holes: []))
    }

    @Test func fullScreenSpaceWithVisibleMenuBarIsNotBlurred() {
        // Recorded from Zen: with the menu bar kept visible the window starts below it,
        // and its toolbar window is transparent until revealed.
        let windows = [
            WindowInfo(id: 22898, pid: 50, frame: CGRect(x: 0, y: 33, width: 1000, height: 68), alpha: 0),
            WindowInfo(id: 7255, pid: 50, frame: CGRect(x: 0, y: 33, width: 1000, height: 767)),
        ]
        let normal = FocusLayout.compute(windows: windows, screens: [left], frontPID: 50, sharpPIDs: [], mode: .perScreen)
        #expect(normal[1]?.isFullScreen == false)
        for mode in HighlightMode.allCases {
            let layout = FocusLayout.compute(
                windows: windows, screens: [left], frontPID: 50, sharpPIDs: [], mode: mode, fullScreenDisplays: [1]
            )
            #expect(layout[1]?.isFullScreen == true)
        }
    }

    @Test func globalModeStillBlursAnotherAppsFullScreenSpace() {
        let windows = [
            WindowInfo(id: 10, pid: 50, frame: CGRect(x: 100, y: 100, width: 400, height: 300)),
            WindowInfo(id: 31, pid: 60, frame: CGRect(x: 1000, y: 33, width: 1000, height: 767)),
        ]
        let layout = FocusLayout.compute(
            windows: windows, screens: [left, right], frontPID: 50, sharpPIDs: [], mode: .global, fullScreenDisplays: [2]
        )
        #expect(layout[2] == ScreenLayout(anchor: nil, holes: []))
    }

    @Test func fullSizeWindowBehindAnotherAppIsNotFullScreen() {
        let windows = [
            WindowInfo(id: 10, pid: 50, frame: CGRect(x: 100, y: 100, width: 400, height: 300)),
            WindowInfo(id: 31, pid: 60, frame: CGRect(x: 0, y: 0, width: 1000, height: 800)),
        ]
        let layout = FocusLayout.compute(windows: windows, screens: [left], frontPID: 50, sharpPIDs: [], mode: .perScreen)
        #expect(layout[1] == ScreenLayout(anchor: 10, holes: []))
    }

    @Test func sharpWindowsBelowAnchorBecomeHolesMinusOccluders() {
        let windows = [
            WindowInfo(id: 10, pid: 50, frame: CGRect(x: 0, y: 0, width: 100, height: 100)), // anchor
            WindowInfo(id: 11, pid: 60, frame: CGRect(x: 300, y: 300, width: 100, height: 100)), // blurred, covers part of 12
            WindowInfo(id: 12, pid: 50, frame: CGRect(x: 250, y: 250, width: 100, height: 100)), // same app, sharp
        ]
        let layout = FocusLayout.compute(windows: windows, screens: [left], frontPID: 50, sharpPIDs: [50], mode: .global)
        let holes = layout[1]?.holes ?? []
        #expect(totalArea(holes) == 7500)
        #expect(holes.allSatisfy { $0.intersection(CGRect(x: 300, y: 300, width: 100, height: 100)).area == 0 })
    }

    @Test func holesAreClippedToTheirScreen() {
        let windows = [
            WindowInfo(id: 10, pid: 50, frame: CGRect(x: 0, y: 0, width: 100, height: 100)),
            WindowInfo(id: 12, pid: 80, frame: CGRect(x: 900, y: 0, width: 200, height: 100)), // spans both displays
        ]
        let layout = FocusLayout.compute(windows: windows, screens: [left, right], frontPID: 50, sharpPIDs: [80], mode: .global)
        #expect(layout[1]?.holes == [CGRect(x: 900, y: 0, width: 100, height: 100)])
        #expect(layout[2]?.holes == [CGRect(x: 1000, y: 0, width: 100, height: 100)])
    }
}

@Suite struct ShakeDetectorTests {
    /// Moves back and forth `strokes` times, `width` points per stroke, over `duration` seconds.
    func shake(_ detector: inout ShakeDetector, strokes: Int, width: Double, duration: Double, start: Double = 0) -> Bool {
        let stepsPerStroke = 10
        let dt = duration / Double(strokes * stepsPerStroke)
        var t = start
        var x = 500.0
        var fired = false
        _ = detector.add(x: x, time: t)
        for stroke in 0..<strokes {
            let dir = stroke.isMultiple(of: 2) ? 1.0 : -1.0
            for _ in 0..<stepsPerStroke {
                t += dt
                x += dir * width / Double(stepsPerStroke)
                fired = detector.add(x: x, time: t) || fired
            }
        }
        return fired
    }

    @Test func vigorousShakeTriggers() {
        var detector = ShakeDetector(sensitivity: 0.5)
        #expect(shake(&detector, strokes: 6, width: 200, duration: 0.6))
    }

    @Test func slowSweepsDoNotTrigger() {
        var detector = ShakeDetector(sensitivity: 0.5)
        #expect(!shake(&detector, strokes: 6, width: 200, duration: 6))
    }

    @Test func smallWigglesDoNotTriggerAtLowSensitivity() {
        var detector = ShakeDetector(sensitivity: 0)
        #expect(!shake(&detector, strokes: 8, width: 60, duration: 0.6))
    }

    @Test func cooldownPreventsDoubleTrigger() {
        var detector = ShakeDetector(sensitivity: 1)
        #expect(shake(&detector, strokes: 4, width: 200, duration: 0.3))
        #expect(!shake(&detector, strokes: 4, width: 200, duration: 0.3, start: 0.35))
    }
}

@Suite struct DisplayToggleStateTests {
    let screens: [UInt32] = [1, 2]

    @Test func toggleAllFlipsEverything() {
        var state = DisplayToggleState()
        state.toggleAll(screens: screens)
        #expect(state.isEnabled(1) && state.isEnabled(2) && state.isEnabled(99))
        state.toggleAll(screens: screens)
        #expect(!state.isAnyEnabled(among: screens))
    }

    @Test func togglingOneDisplayLeavesOthers() {
        var state = DisplayToggleState(allDisplays: true)
        state.toggle(2, screens: screens)
        #expect(state.isEnabled(1))
        #expect(!state.isEnabled(2))
        state.toggle(2, screens: screens)
        #expect(state.allDisplays)
    }

    @Test func toggleAllWithOneDisplayOnTurnsItOff() {
        var state = DisplayToggleState()
        state.toggle(1, screens: screens)
        state.toggleAll(screens: screens)
        #expect(!state.isAnyEnabled(among: screens))
    }
}

@Suite struct AppSettingsTests {
    @Test func roundTrips() throws {
        var settings = AppSettings()
        settings.blurRadius = 42
        settings.hotKeys.ignoreFrontApp = nil
        settings.peekCorners = [.topLeft]
        settings.appGroups = [AppGroup(name: "Dev", bundleIDs: ["a", "b"])]
        let data = try JSONEncoder().encode(settings)
        #expect(try JSONDecoder().decode(AppSettings.self, from: data) == settings)
    }

    @Test func missingKeysFallBackToDefaults() throws {
        let decoded = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"blurRadius": 10, "hotKeys": {"toggleFocus": null}}"#.utf8))
        #expect(decoded.blurRadius == 10)
        #expect(decoded.ignoredApps == ["com.apple.finder"])
        #expect(decoded.hotKeys.toggleFocus == nil) // explicitly removed
        #expect(decoded.hotKeys.openSettings == HotKeyBindings.defaults.openSettings) // missing -> default
    }

    @Test func plainShakeTogglesAllAndModifierShakeTogglesOneDisplay() {
        let settings = AppSettings()
        #expect(settings.shakeOutcome(for: .none, focusOn: true) == .toggleAll)
        #expect(settings.shakeOutcome(for: .option, focusOn: true) == .toggleDisplay)
        #expect(settings.shakeOutcome(for: .option, focusOn: false) == .toggleDisplay)
        #expect(settings.shakeOutcome(for: .shift, focusOn: true) == .peek)
        #expect(settings.shakeOutcome(for: .shift, focusOn: false) == nil)
        #expect(settings.shakeOutcome(for: .command, focusOn: true) == nil)
        #expect(settings.conflictingShakeModifiers.isEmpty)
    }

    @Test func disabledShakeActionsAreSkippedAndConflictsReported() {
        var settings = AppSettings()
        settings.shakeToggleDisplay.enabled = false
        #expect(settings.shakeOutcome(for: .option, focusOn: true) == nil)
        settings.shakeToggleDisplay.enabled = true
        settings.shakeToggleDisplay.modifier = .shift
        #expect(settings.conflictingShakeModifiers == [.shift])
        #expect(settings.shakeOutcome(for: .shift, focusOn: false) == .toggleDisplay)
    }

    @Test func olderSettingsGetPerDisplayShakeDefault() throws {
        let decoded = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"shakeToggle": {"enabled": true, "modifier": "none"}}"#.utf8))
        #expect(decoded.shakeToggleDisplay == ShakeAction(enabled: true, modifier: .option))
    }

    @Test func groupMatesIncludeEveryAppInSharedGroups() {
        var settings = AppSettings()
        settings.appGroups = [
            AppGroup(name: "Code", bundleIDs: ["xcode", "claude"]),
            AppGroup(name: "Docs", bundleIDs: ["claude", "notes"]),
        ]
        #expect(settings.groupMates(of: "claude") == ["xcode", "claude", "notes"])
        #expect(settings.groupMates(of: "safari").isEmpty)
    }
}

@Suite struct UpdateTests {
    @Test func versionsCompareNumerically() {
        #expect(AppVersion("0.10.0")! > AppVersion("0.9.3")!)
        #expect(AppVersion("v1.2")! == AppVersion("1.2.0")!)
        #expect(AppVersion("1.2.0-beta")! == AppVersion("1.2.0")!)
        #expect(AppVersion("0.1.0")! < AppVersion("0.1.1")!)
        #expect(AppVersion("latest") == nil)
        #expect(AppVersion("v0.2.0")?.description == "0.2.0")
    }

    private func json(tag: String, assets: [(String, Int)]) -> Data {
        let list = assets.map {
            #"{"name": "\#($0.0)", "size": \#($0.1), "browser_download_url": "https://github.com/o/r/releases/download/\#(tag)/\#($0.0)"}"#
        }.joined(separator: ",")
        return Data(#"""
        {"tag_name": "\#(tag)", "name": "", "body": "Fixes", "html_url": "https://github.com/o/r/releases/tag/\#(tag)",
         "assets": [\#(list)]}
        """#.utf8)
    }

    @Test func parsesLatestReleaseAndPicksAppArchive() throws {
        let release = try Release.fromGitHubJSON(json(tag: "v0.2.0", assets: [("notes.txt", 10), ("Tochka-0.2.0.zip", 2048)]))
        #expect(release.version == AppVersion("0.2.0")!)
        #expect(release.title == "Tochka 0.2.0")
        #expect(release.notes == "Fixes")
        #expect(release.archiveURL.lastPathComponent == "Tochka-0.2.0.zip")
        #expect(release.archiveSize == 2048)
    }

    @Test func releaseWithoutArchiveIsRejected() {
        #expect(throws: Release.DecodeError.noAppArchive("v0.2.0")) {
            try Release.fromGitHubJSON(json(tag: "v0.2.0", assets: [("Source.tar.gz", 10)]))
        }
    }

    @Test func dailyScheduleIsDueAfterADay() {
        let now = Date()
        #expect(UpdateSchedule.isDue(lastCheck: nil, now: now))
        #expect(!UpdateSchedule.isDue(lastCheck: now.addingTimeInterval(-3600), now: now))
        #expect(UpdateSchedule.isDue(lastCheck: now.addingTimeInterval(-25 * 3600), now: now))
    }

    @Test func autoUpdateIsOffByDefaultAndForOlderSettings() throws {
        #expect(AppSettings().autoUpdate == false)
        let decoded = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"startEnabled": true}"#.utf8))
        #expect(decoded.autoUpdate == false)
    }
}

@Suite struct MenuBarTests {
    @Test func stripIsTheAreaAboveTheVisibleFrame() {
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let strip = MenuBarLayout.strip(screenFrame: screen, visibleFrame: CGRect(x: 0, y: 0, width: 1512, height: 949))
        #expect(strip == CGRect(x: 0, y: 949, width: 1512, height: 33))
        // Menu bar hidden automatically: nothing to blur.
        #expect(MenuBarLayout.strip(screenFrame: screen, visibleFrame: screen) == nil)
    }

    @Test func pointerAtTheTopEdgeRevealsIt() {
        let strip = CGRect(x: 0, y: 949, width: 1512, height: 33)
        #expect(MenuBarLayout.isPointer(CGPoint(x: 700, y: 982), over: strip))
        #expect(MenuBarLayout.isPointer(CGPoint(x: 700, y: 960), over: strip))
        #expect(!MenuBarLayout.isPointer(CGPoint(x: 700, y: 900), over: strip))
        #expect(!MenuBarLayout.isPointer(CGPoint(x: 1600, y: 960), over: strip))
    }

    @Test func featherSkipsSharpWindows() {
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let zone = MenuBarLayout.featherZone(screen: screen, menuBarHeight: 33)
        #expect(zone == CGRect(x: 0, y: 33, width: 1512, height: MenuBarLayout.featherDepth))

        let focused = CGRect(x: 100, y: 33, width: 800, height: 600)   // right under the menu bar
        let lower = CGRect(x: 900, y: 300, width: 400, height: 300)    // nowhere near it
        let menuBar = CGRect(x: 0, y: 0, width: 1512, height: 33)      // only touches the zone
        let holes = MenuBarLayout.featherHoles(sharpWindows: [focused, lower, menuBar], zone: zone)
        #expect(holes == [CGRect(x: 100, y: 33, width: 800, height: MenuBarLayout.featherDepth)])
    }

    @Test func openMenusAreRecognised() {
        #expect(MenuBarLayout.isMenu(layer: 101, frame: CGRect(x: 0, y: 33, width: 200, height: 300)))
        #expect(!MenuBarLayout.isMenu(layer: 24, frame: CGRect(x: 0, y: 0, width: 1512, height: 33)))
        #expect(!MenuBarLayout.isMenu(layer: 0, frame: CGRect(x: 0, y: 33, width: 800, height: 600)))
        #expect(!MenuBarLayout.isMenu(layer: 1000, frame: CGRect(x: 0, y: 981, width: 1, height: 1)))
        #expect(!MenuBarLayout.isMenu(layer: 101, frame: CGRect(x: 0, y: 33, width: 200, height: 300), alpha: 0))
    }

    @Test func menuBarIconsAreNotMenus() {
        let bar = CGRect(x: 0, y: 0, width: 1512, height: 33)
        // Control Center's Wi-Fi icon, drawn as its own status-level window inside the menu bar.
        #expect(!MenuBarLayout.isMenu(layer: 25, frame: CGRect(x: 1300, y: 0, width: 38, height: 33), menuBars: [bar]))
        // Control Center's panel, hanging below the menu bar, is a menu.
        #expect(MenuBarLayout.isMenu(layer: 25, frame: CGRect(x: 1100, y: 37, width: 340, height: 500), menuBars: [bar]))
        // A menu that starts at the menu bar and drops below it.
        #expect(MenuBarLayout.isMenu(layer: 101, frame: CGRect(x: 40, y: 24, width: 220, height: 300), menuBars: [bar]))
        // On a second display, an icon inside that display's menu bar.
        let secondBar = CGRect(x: 1512, y: -200, width: 1920, height: 25)
        #expect(!MenuBarLayout.isMenu(layer: 25, frame: CGRect(x: 3000, y: -200, width: 30, height: 25), menuBars: [bar, secondBar]))
    }

    @Test func blurStateNamesWhatsPreventingIt() {
        #expect(MenuBarBlurState.blurring.isBlurring)
        #expect(!MenuBarBlurState.noMenuBar.isBlurring)
        #expect(MenuBarBlurState.menuOpen(apps: ["Bartender"]).title == "Kept sharp by Bartender")
        #expect(MenuBarBlurState.menuOpen(apps: ["Ice", "Raycast", "Zoom"]).title == "Kept sharp by Ice, Raycast and Zoom")
        #expect(MenuBarBlurState.menuOpen(apps: ["Ice"]).detail?.contains("Ice has a window") == true)
        let described = MenuBarBlurState.menuOpen(apps: ["Control Centre"], windows: ["Control Centre 40×300 at 1200,37, level 25"])
        #expect(described.detail?.hasSuffix("Window: Control Centre 40×300 at 1200,37, level 25.") == true)
        #expect(MenuBarBlurState.paused(appName: "Finder").title.contains("Finder"))
    }

    @Test func menuBarBlurIsOffByDefault() throws {
        #expect(AppSettings().blurMenuBar == false)
        let decoded = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"startEnabled": true}"#.utf8))
        #expect(decoded.blurMenuBar == false)
    }
}

@Suite struct MissionControlTests {
    @Test func hoveredThumbnailIsTheSmallestUnderThePointer() {
        let big = CGRect(x: 0, y: 0, width: 400, height: 300)
        let small = CGRect(x: 50, y: 50, width: 100, height: 80)
        #expect(MissionControlLayout.hoveredThumbnail(at: CGPoint(x: 60, y: 60), in: [big, small]) == small)
        #expect(MissionControlLayout.hoveredThumbnail(at: CGPoint(x: 300, y: 200), in: [big, small]) == big)
        #expect(MissionControlLayout.hoveredThumbnail(at: CGPoint(x: 900, y: 900), in: [big, small]) == nil)
    }

    @Test func sharpRectsAreClippedToTheirScreen() {
        let screen = CGRect(x: 0, y: 0, width: 1000, height: 800)
        let rects = MissionControlLayout.sharpRects(
            hovered: CGRect(x: 900, y: 100, width: 200, height: 100),
            alwaysSharp: [CGRect(x: 2000, y: 0, width: 100, height: 100)],
            on: screen
        )
        #expect(rects == [CGRect(x: 900, y: 100, width: 100, height: 100)])
    }

    @Test func focusedWindowsThumbnailStaysSharpWithoutHover() {
        let screen = CGRect(x: 0, y: 0, width: 1000, height: 800)
        let editor = CGRect(x: 100, y: 100, width: 300, height: 200)
        let browser = CGRect(x: 500, y: 100, width: 300, height: 200)
        let thumbnails: [UInt32: CGRect] = [10: editor, 20: browser]

        let idle = MissionControlLayout.sharpRects(
            hovered: nil, thumbnails: thumbnails, focusedWindows: [20], alwaysSharp: [], on: screen
        )
        #expect(idle == [browser])

        // Hovering the focused thumbnail doesn't add it twice (which would cancel out).
        let hoveringFocused = MissionControlLayout.sharpRects(
            hovered: browser, thumbnails: thumbnails, focusedWindows: [20], alwaysSharp: [], on: screen
        )
        #expect(hoveringFocused == [browser])

        // Windows that aren't in Mission Control are ignored.
        let missing = MissionControlLayout.sharpRects(
            hovered: editor, thumbnails: thumbnails, focusedWindows: [99], alwaysSharp: [], on: screen
        )
        #expect(missing == [editor])
    }

    @Test func thumbnailsFromOtherSpacesAreIgnored() {
        #expect(MissionControlLayout.spaceID(fromThumbnailIdentifier: "com.apple.mail.space.1") == 1)
        #expect(MissionControlLayout.spaceID(fromThumbnailIdentifier: "com.microsoft.rdc.macos.space.235") == 235)
        #expect(MissionControlLayout.spaceID(fromThumbnailIdentifier: "com.apple.mail") == nil)

        // A fullscreen Remote Desktop session on Space 235 is listed but not shown.
        #expect(MissionControlLayout.isVisibleThumbnail(identifier: "com.apple.mail.space.1", currentSpaces: [1]))
        #expect(!MissionControlLayout.isVisibleThumbnail(identifier: "com.microsoft.rdc.macos.space.235", currentSpaces: [1]))
        // Two displays, each on its own Space.
        #expect(MissionControlLayout.isVisibleThumbnail(identifier: "app.zen.space.7", currentSpaces: [1, 7]))
        // Unknown Spaces or identifiers: keep the thumbnail.
        #expect(MissionControlLayout.isVisibleThumbnail(identifier: "com.microsoft.rdc.macos.space.235", currentSpaces: []))
        #expect(MissionControlLayout.isVisibleThumbnail(identifier: "", currentSpaces: [1]))
    }

    @Test func missionControlHoverIsOffByDefault() throws {
        #expect(AppSettings().missionControlHover == false)
        let decoded = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"startEnabled": true}"#.utf8))
        #expect(decoded.missionControlHover == false)
    }
}
