import AppKit
import TochkaCore

/// Reads the on-screen window list. This only uses window geometry and owner PIDs,
/// which need no Screen Recording or Accessibility permission.
enum WindowServer {
    /// On-screen windows, front to back.
    static func windows() -> [WindowInfo] {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return []
        }
        return list.compactMap { entry in
            guard
                let number = (entry[kCGWindowNumber as String] as? NSNumber)?.uint32Value,
                let pid = (entry[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
                let layer = (entry[kCGWindowLayer as String] as? NSNumber)?.intValue,
                let boundsDict = entry[kCGWindowBounds as String] as? NSDictionary,
                let bounds = CGRect(dictionaryRepresentation: boundsDict)
            else { return nil }
            let alpha = (entry[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1
            return WindowInfo(id: number, pid: pid, layer: layer, frame: bounds, alpha: alpha)
        }
    }
}

extension WindowServer {
    private typealias MainConnectionFn = @convention(c) () -> Int32
    private typealias CopySpacesFn = @convention(c) (Int32) -> Unmanaged<CFArray>?

    static var canReadSpaces: Bool { spacesAPI != nil }

    private static let spacesAPI: (connection: MainConnectionFn, copySpaces: CopySpacesFn)? = {
        let handle = dlopen(nil, RTLD_NOW)
        guard let connection = dlsym(handle, "CGSMainConnectionID"),
              let copySpaces = dlsym(handle, "CGSCopyManagedDisplaySpaces") else { return nil }
        return (unsafeBitCast(connection, to: MainConnectionFn.self), unsafeBitCast(copySpaces, to: CopySpacesFn.self))
    }()

    struct SpaceState {
        /// The Space each display is showing, and whether it's a fullscreen Space.
        var current: [UInt32: (id: UInt64, isFullScreen: Bool)] = [:]
        /// Every Space that exists, for discarding overlays of removed Spaces.
        var all: Set<UInt64> = []

        var fullScreenDisplays: Set<UInt32> {
            Set(current.filter { $0.value.isFullScreen }.keys)
        }
    }

    /// The Spaces on each display, using the private SkyLight call Mission Control's
    /// Space list comes from. Nil if it's unavailable.
    static func spaces(_ screens: [NSScreen]) -> SpaceState? {
        guard let api = spacesAPI,
              let displays = api.copySpaces(api.connection())?.takeRetainedValue() as? [[String: Any]] else {
            return nil
        }
        let fullScreenType = 4
        var state = SpaceState()
        for display in displays {
            for space in display["Spaces"] as? [[String: Any]] ?? [] {
                if let id = (space["ManagedSpaceID"] as? NSNumber)?.uint64Value { state.all.insert(id) }
            }
            guard let current = display["Current Space"] as? [String: Any],
                  let id = (current["ManagedSpaceID"] as? NSNumber)?.uint64Value,
                  let identifier = display["Display Identifier"] as? String else { continue }
            let isFullScreen = (current["type"] as? NSNumber)?.intValue == fullScreenType
            // "Main" means displays share Spaces (the "Displays have separate Spaces" setting is off).
            for screen in screens where identifier == "Main" || screen.displayUUID == identifier {
                state.current[screen.displayID] = (id, isFullScreen)
            }
        }
        return state
    }
}

extension NSScreen {
    var displayUUID: String? {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, uuid) as String?
    }

    var displayID: UInt32 {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }

    /// Height of the primary display, which anchors both coordinate systems.
    static var primaryHeight: CGFloat {
        screens.first?.frame.height ?? 0
    }

    /// This screen's frame in global CoreGraphics coordinates (top-left origin, y down).
    var cgFrame: CGRect {
        CGRect(x: frame.minX, y: NSScreen.primaryHeight - frame.maxY, width: frame.width, height: frame.height)
    }

    var screenInfo: ScreenInfo {
        ScreenInfo(id: displayID, frame: cgFrame)
    }

    /// The screen under the mouse pointer.
    static var underPointer: NSScreen? {
        let point = NSEvent.mouseLocation
        return screens.first { NSMouseInRect(point, $0.frame, false) } ?? main
    }
}
