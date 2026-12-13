import AppKit
import ApplicationServices
import os
import TochkaCore

let mcLog = Logger(subsystem: "app.tochka.Tochka", category: "MissionControl")

/// Watches for Mission Control and App Exposé, and reports where the window thumbnails
/// are and which one is under the pointer. Mission Control is drawn by another process
/// (WindowManager on macOS 26, the Dock before that), and its thumbnails are only
/// visible through Accessibility, so this needs Accessibility access. Only positions
/// are read, never window contents.
@MainActor
final class MissionControlMonitor {
    struct Snapshot: Equatable {
        /// The thumbnail under the pointer, in global CoreGraphics coordinates.
        var hovered: CGRect?
        /// Every thumbnail, by the window ID it shows.
        var thumbnails: [UInt32: CGRect]
        /// Areas that always stay sharp, such as the Spaces bar.
        var alwaysSharp: [CGRect]
    }

    /// Called with a snapshot while Mission Control is open, and nil when it closes.
    var onChange: ((Snapshot?) -> Void)?

    private(set) var isActive = false
    /// The processes that may draw Mission Control, newest macOS first.
    private var hosts: [(pid: pid_t, element: AXUIElement)] = []
    private var observers: [AXObserver] = []
    private var detectTimer: Timer?
    private var trackTimer: Timer?
    private var thumbnails: [UInt32: CGRect] = [:]
    private var unidentifiedThumbnails: [CGRect] = []
    /// Mission Control's identifier for each thumbnail, for diagnostics.
    private var labels: [UInt32: String] = [:]
    private var alwaysSharp: [CGRect] = []
    private var lastScan: Date = .distantPast
    private var lastSnapshot: Snapshot?
    private var launchObserver: NSObjectProtocol?

    private static let hostBundleIDs = ["com.apple.WindowManager", "com.apple.dock"]
    private static let showNotifications = ["AXExposeShowAllWindows", "AXExposeShowFrontWindows"]
    private static let hideNotifications = ["AXExposeShowDesktop", "AXExposeExit"]

    func start() {
        guard detectTimer == nil else { return }
        mcLog.notice("start, trusted=\(AXIsProcessTrusted())")
        attachToHosts()
        // Polling is what reliably notices Mission Control opening: macOS 26 sends no
        // notification for it. Reading one process's top-level children is cheap.
        detectTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.detect() }
        }
        launchObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard let id = app?.bundleIdentifier, Self.hostBundleIDs.contains(id) else { return }
            MainActor.assumeIsolated { self?.attachToHosts() }
        }
    }

    func stop() {
        detectTimer?.invalidate()
        detectTimer = nil
        if let launchObserver { NSWorkspace.shared.notificationCenter.removeObserver(launchObserver) }
        launchObserver = nil
        detachObservers()
        deactivate()
        hosts = []
    }

    // MARK: - Host processes

    private func attachToHosts() {
        detachObservers()
        hosts = Self.hostBundleIDs.compactMap { id in
            NSRunningApplication.runningApplications(withBundleIdentifier: id).first.map {
                ($0.processIdentifier, AXUIElementCreateApplication($0.processIdentifier))
            }
        }
        for host in hosts { observe(host.pid, host.element) }
    }

    private func observe(_ pid: pid_t, _ element: AXUIElement) {
        var created: AXObserver?
        let callback: AXObserverCallback = { _, _, notification, refcon in
            guard let refcon else { return }
            let monitor = Unmanaged<MissionControlMonitor>.fromOpaque(refcon).takeUnretainedValue()
            let name = notification as String
            MainActor.assumeIsolated { monitor.handle(name) }
        }
        let createResult = AXObserverCreate(pid, callback, &created)
        guard createResult == .success, let created else {
            mcLog.error("AXObserverCreate failed: \(createResult.rawValue)")
            return
        }
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        for name in Self.showNotifications + Self.hideNotifications {
            AXObserverAddNotification(created, element, name as CFString, refcon)
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(created), .defaultMode)
        observers.append(created)
    }

    private func detachObservers() {
        for observer in observers {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
        }
        observers = []
    }

    private func handle(_ notification: String) {
        if Self.showNotifications.contains(notification) {
            activate()
        } else if Self.hideNotifications.contains(notification) {
            deactivate()
        }
    }

    /// The Mission Control elements added while it's open: "mc.display" groups (one per
    /// display) under WindowManager on macOS 26, or an "mc" group under the Dock before.
    private func missionControlRoots() -> [AXUIElement] {
        for host in hosts {
            let roots = AX.children(host.element).filter { AX.identifier($0)?.hasPrefix("mc") == true }
            if !roots.isEmpty { return roots }
        }
        return []
    }

    private func detect() {
        let open = !missionControlRoots().isEmpty
        if open, !isActive { activate() }
        if !open, isActive { deactivate() }
    }

    // MARK: - Tracking

    private func activate() {
        guard !isActive else { return }
        isActive = true
        lastScan = .distantPast
        thumbnails = [:]
        unidentifiedThumbnails = []
        alwaysSharp = []
        trackTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.track() }
        }
        track()
        if UserDefaults.standard.bool(forKey: "debug.dumpMissionControl") {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(700)) // let the opening animation finish
                self?.dumpTree()
            }
        }
    }

    private func deactivate() {
        trackTimer?.invalidate()
        trackTimer = nil
        guard isActive else { return }
        isActive = false
        lastSnapshot = nil
        onChange?(nil)
    }

    private func track() {
        // Thumbnails move while Mission Control animates open, so rescan often.
        if Date().timeIntervalSince(lastScan) > 0.12 {
            lastScan = Date()
            let roots = missionControlRoots()
            guard !roots.isEmpty else {
                deactivate()
                return
            }
            var found: [UInt32: CGRect] = [:]
            var foundLabels: [UInt32: String] = [:]
            var unidentified: [CGRect] = []
            var sharp: [CGRect] = []
            let currentSpaces = Set(WindowServer.spaces(NSScreen.screens)?.current.values.map(\.id) ?? [])
            for root in roots {
                Self.scan(root, depth: 0, currentSpaces: currentSpaces, thumbnails: &found,
                          labels: &foundLabels, unidentified: &unidentified, alwaysSharp: &sharp)
            }
            labels = foundLabels
            if found.count != thumbnails.count || unidentified.count != unidentifiedThumbnails.count {
                mcLog.notice("Mission Control: \(found.count) thumbnails (+\(unidentified.count) without IDs), \(sharp.count) sharp areas")
            }
            thumbnails = found
            unidentifiedThumbnails = unidentified
            alwaysSharp = sharp
        }
        let mouse = NSEvent.mouseLocation
        let point = CGPoint(x: mouse.x, y: NSScreen.primaryHeight - mouse.y)
        let snapshot = Snapshot(
            hovered: MissionControlLayout.hoveredThumbnail(at: point, in: Array(thumbnails.values) + unidentifiedThumbnails),
            thumbnails: thumbnails,
            alwaysSharp: alwaysSharp
        )
        if snapshot != lastSnapshot {
            if let hovered = snapshot.hovered, hovered != lastSnapshot?.hovered { logIfCovering(hovered) }
            lastSnapshot = snapshot
            onChange?(snapshot)
        }
    }

    /// Window thumbnails are buttons inside Mission Control; the Spaces bar ("mc.spaces")
    /// stays sharp, and its desktop previews aren't treated as thumbnails.
    private static func scan(
        _ element: AXUIElement, depth: Int, currentSpaces: Set<UInt64>,
        thumbnails: inout [UInt32: CGRect], labels: inout [UInt32: String], unidentified: inout [CGRect], alwaysSharp: inout [CGRect]
    ) {
        let identifier = AX.identifier(element) ?? ""
        if identifier.hasPrefix("mc.spaces") {
            if let frame = AX.frame(element), frame.width > 0 { alwaysSharp.append(frame) }
            return
        }
        if AX.role(element) == kAXButtonRole as String, let frame = AX.frame(element), frame.width >= 40, frame.height >= 30 {
            guard MissionControlLayout.isVisibleThumbnail(identifier: identifier, currentSpaces: currentSpaces) else { return }
            // macOS 26 tags each thumbnail with its window's ID ("wid").
            if let id = (AX.attribute(element, "wid") as? NSNumber)?.uint32Value {
                thumbnails[id] = frame
                labels[id] = identifier
            } else {
                unidentified.append(frame)
            }
            return
        }
        guard depth < 8 else { return }
        for child in AX.children(element) {
            scan(child, depth: depth + 1, currentSpaces: currentSpaces,
                 thumbnails: &thumbnails, labels: &labels, unidentified: &unidentified, alwaysSharp: &alwaysSharp)
        }
    }

    /// Logs a hovered thumbnail that covers other thumbnails, which means Mission Control
    /// listed a window you can't see. Read with:
    /// `log show --last 1h --predicate 'subsystem == "app.tochka.Tochka"'`
    private func logIfCovering(_ hovered: CGRect) {
        let covered = thumbnails.values.filter { $0 != hovered && hovered.contains(CGPoint(x: $0.midX, y: $0.midY)) }
        guard !covered.isEmpty else { return }
        let id = thumbnails.first { $0.value == hovered }?.key
        let label = id.flatMap { labels[$0] } ?? "unidentified"
        mcLog.notice("Hovered thumbnail \(label, privacy: .public) (window \(id ?? 0, privacy: .public), \(Int(hovered.width))x\(Int(hovered.height))) covers \(covered.count) others")
    }

    /// Writes Mission Control's accessibility tree to ~/Library/Logs/Tochka, for
    /// diagnosing thumbnail detection on new macOS versions. Enable with
    /// `defaults write app.tochka.Tochka debug.dumpMissionControl -bool true`.
    private func dumpTree() {
        let roots = missionControlRoots()
        guard !roots.isEmpty else { return }
        var lines: [String] = []
        func walk(_ element: AXUIElement, _ depth: Int) {
            let frame = AX.frame(element).map { "\(Int($0.minX)),\(Int($0.minY)) \(Int($0.width))x\(Int($0.height))" } ?? "-"
            let parts = [AX.role(element) ?? "?", AX.subrole(element) ?? "", AX.identifier(element).map { "id=\($0)" } ?? "",
                         AX.title(element).map { "title=\"\($0)\"" } ?? "", frame]
            lines.append(String(repeating: "  ", count: depth) + parts.filter { !$0.isEmpty }.joined(separator: " "))
            if depth < 10 { AX.children(element).forEach { walk($0, depth + 1) } }
        }
        roots.forEach { walk($0, 0) }
        let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Tochka")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? lines.joined(separator: "\n").write(to: folder.appendingPathComponent("mission-control-ax.txt"), atomically: true, encoding: .utf8)
    }
}

/// Small wrappers over the Accessibility C API.
enum AX {
    static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value
    }

    static func children(_ element: AXUIElement) -> [AXUIElement] {
        (attribute(element, kAXChildrenAttribute) as? [AXUIElement]) ?? []
    }

    static func role(_ element: AXUIElement) -> String? { attribute(element, kAXRoleAttribute) as? String }
    static func subrole(_ element: AXUIElement) -> String? { attribute(element, kAXSubroleAttribute) as? String }
    static func identifier(_ element: AXUIElement) -> String? { attribute(element, "AXIdentifier") as? String }
    static func title(_ element: AXUIElement) -> String? { attribute(element, kAXTitleAttribute) as? String }

    /// Frame in global CoreGraphics coordinates (top-left origin).
    static func frame(_ element: AXUIElement) -> CGRect? {
        guard let positionValue = attribute(element, kAXPositionAttribute),
              let sizeValue = attribute(element, kAXSizeAttribute),
              CFGetTypeID(positionValue) == AXValueGetTypeID(), CFGetTypeID(sizeValue) == AXValueGetTypeID() else { return nil }
        var position = CGPoint.zero
        var size = CGSize.zero
        AXValueGetValue(positionValue as! AXValue, .cgPoint, &position)
        AXValueGetValue(sizeValue as! AXValue, .cgSize, &size)
        return CGRect(origin: position, size: size)
    }
}
