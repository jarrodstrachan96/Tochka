import AppKit
import Combine
import TochkaCore

/// Checks GitHub Releases for a newer Tochka and installs it in one step: download the
/// zipped app, verify it, swap it in for the running copy, and relaunch.
///
/// Tochka only goes online here: when the user checks, or once a day when automatic
/// updates are on (off by default).
@MainActor
final class Updater: ObservableObject {
    enum State: Equatable {
        case idle
        case checking
        case upToDate
        case available(Release)
        case downloading(Release, progress: Double)
        case installing(Release)
        case failed(String)
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var lastChecked: Date? {
        didSet { UserDefaults.standard.set(lastChecked, forKey: Self.lastCheckedKey) }
    }

    private let prefs: Preferences
    private var timer: Timer?
    private var cancellables: Set<AnyCancellable> = []
    /// Called just before relaunching, to save state the new copy should restore.
    var willRelaunch: (() -> Void)?

    private static let lastCheckedKey = "updates.lastChecked"

    /// "owner/repo" whose releases are checked, from Info.plist (TochkaReleasesRepository).
    static let repository = Bundle.main.object(forInfoDictionaryKey: "TochkaReleasesRepository") as? String
        ?? "jarrodstrachan96/Tochka"

    static var currentVersion: AppVersion {
        let string = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        return AppVersion(string) ?? AppVersion("0")!
    }

    init(prefs: Preferences) {
        self.prefs = prefs
        lastChecked = UserDefaults.standard.object(forKey: Self.lastCheckedKey) as? Date
    }

    /// Starts automatic checking (if enabled) and follows the setting.
    func start() {
        #if DEBUG
        // End-to-end testing: install whatever the feed offers straight away.
        if ProcessInfo.processInfo.environment["TOCHKA_UPDATE_TEST_INSTALL"] != nil {
            Task { await check(installAutomatically: true) }
        }
        #endif
        prefs.$settings
            .map(\.autoUpdate)
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] enabled in
                MainActor.assumeIsolated { self?.autoUpdateChanged(enabled) }
            }
            .store(in: &cancellables)
    }

    private func autoUpdateChanged(_ enabled: Bool) {
        timer?.invalidate()
        timer = nil
        guard enabled else { return }
        // Check hourly whether a day has passed, which also copes with sleep.
        timer = Timer.scheduledTimer(withTimeInterval: 60 * 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.automaticCheckIfDue() }
        }
        // Give launch a moment to settle first.
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(10))
            self?.automaticCheckIfDue()
        }
    }

    private func automaticCheckIfDue() {
        guard prefs.settings.autoUpdate, UpdateSchedule.isDue(lastCheck: lastChecked) else { return }
        Task { await check(installAutomatically: true) }
    }

    var isBusy: Bool {
        switch state {
        case .checking, .downloading, .installing: true
        default: false
        }
    }

    // MARK: - Checking

    /// Looks for a newer release. With `installAutomatically`, installs it straight away.
    func check(installAutomatically: Bool = false) async {
        guard !isBusy else { return }
        state = .checking
        do {
            let release = try await fetchLatestRelease()
            lastChecked = Date()
            if release.version > Self.currentVersion {
                state = .available(release)
                if installAutomatically { await install(release) }
            } else {
                state = .upToDate
            }
        } catch {
            // Automatic checks fail quietly; a manual check shows why.
            state = installAutomatically ? .idle : .failed(Self.describe(error))
        }
    }

    private var feedURL: URL {
        #if DEBUG
        // Testing: a local JSON file shaped like GitHub's response.
        if let feed = ProcessInfo.processInfo.environment["TOCHKA_UPDATE_FEED"] { return URL(string: feed)! }
        #endif
        return URL(string: "https://api.github.com/repos/\(Self.repository)/releases/latest")!
    }

    private func fetchLatestRelease() async throws -> Release {
        var request = URLRequest(url: feedURL)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Tochka/\(Self.currentVersion)", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 20
        let (data, response) = try await URLSession.shared.data(for: request)
        if let status = (response as? HTTPURLResponse)?.statusCode, status != 200 {
            throw UpdateError.badStatus(status)
        }
        return try Release.fromGitHubJSON(data)
    }

    // MARK: - Installing

    /// Downloads `release`, replaces the running app with it and relaunches.
    func install(_ release: Release) async {
        guard !isBusy else { return }
        state = .downloading(release, progress: 0)
        do {
            let current = Bundle.main.bundleURL
            // A scratch folder on the same volume as the app, so the swap is a rename.
            let workFolder = try FileManager.default.url(
                for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: current, create: true
            )
            defer { try? FileManager.default.removeItem(at: workFolder) }

            let archive = workFolder.appendingPathComponent("Tochka.zip")
            try await download(release.archiveURL, to: archive) { [weak self] fraction in
                self?.state = .downloading(release, progress: fraction)
            }

            state = .installing(release)
            let unpacked = workFolder.appendingPathComponent("unpacked")
            try await Self.run("/usr/bin/ditto", ["-x", "-k", archive.path, unpacked.path])
            let newApp = try Self.verifiedApp(in: unpacked, expecting: release.version)
            // Downloaded by Tochka itself, so it isn't quarantined, but make sure.
            try? await Self.run("/usr/bin/xattr", ["-dr", "com.apple.quarantine", newApp.path])

            do {
                _ = try FileManager.default.replaceItemAt(current, withItemAt: newApp)
            } catch {
                throw UpdateError.cannotReplace(current.deletingLastPathComponent().path)
            }
            relaunch(at: current)
        } catch {
            state = .failed(Self.describe(error))
        }
    }

    private func download(_ url: URL, to destination: URL, progress: @escaping @MainActor (Double) -> Void) async throws {
        let delegate = DownloadDelegate(destination: destination) { fraction in
            Task { @MainActor in progress(fraction) }
        }
        let session = URLSession(configuration: .ephemeral, delegate: delegate, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            delegate.continuation = continuation
            var request = URLRequest(url: url)
            request.setValue("Tochka/\(Self.currentVersion)", forHTTPHeaderField: "User-Agent")
            session.downloadTask(with: request).resume()
        }
    }

    /// The single Tochka.app in `folder`, checked to be this app at `version` with an intact signature.
    private static func verifiedApp(in folder: URL, expecting version: AppVersion) throws -> URL {
        let apps = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil))?
            .filter { $0.pathExtension == "app" } ?? []
        guard apps.count == 1, let app = apps.first, let bundle = Bundle(url: app) else {
            throw UpdateError.invalidArchive("it doesn't contain the app")
        }
        guard bundle.bundleIdentifier == Bundle.main.bundleIdentifier else {
            throw UpdateError.invalidArchive("it contains a different app")
        }
        let bundleVersion = (bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String).flatMap(AppVersion.init)
        guard bundleVersion == version else {
            throw UpdateError.invalidArchive("its version doesn't match the release")
        }
        let check = Process()
        check.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        check.arguments = ["--verify", "--deep", "--strict", app.path]
        try check.run()
        check.waitUntilExit()
        guard check.terminationStatus == 0 else {
            throw UpdateError.invalidArchive("its code signature is damaged")
        }
        return app
    }

    /// Quits, then opens the new copy once this process has exited.
    private func relaunch(at app: URL) {
        willRelaunch?()
        let pid = ProcessInfo.processInfo.processIdentifier
        let relauncher = Process()
        relauncher.executableURL = URL(fileURLWithPath: "/bin/sh")
        relauncher.arguments = [
            "-c", "while /bin/kill -0 \(pid) 2>/dev/null; do /bin/sleep 0.1; done; /usr/bin/open \"$0\"", app.path,
        ]
        do {
            try relauncher.run()
        } catch {
            state = .failed("Tochka was updated. Quit and reopen it to finish.")
            return
        }
        NSApp.terminate(nil)
    }

    private static func run(_ tool: String, _ arguments: [String]) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: tool)
            process.arguments = arguments
            process.terminationHandler = { finished in
                if finished.terminationStatus == 0 {
                    continuation.resume()
                } else {
                    continuation.resume(throwing: UpdateError.toolFailed((tool as NSString).lastPathComponent))
                }
            }
            do {
                try process.run()
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }

    // MARK: - Errors

    enum UpdateError: Error {
        case badStatus(Int)
        case invalidArchive(String)
        case toolFailed(String)
        case cannotReplace(String)
    }

    private static func describe(_ error: Error) -> String {
        switch error {
        case UpdateError.badStatus(404):
            return "No releases found at github.com/\(repository)."
        case UpdateError.badStatus(403), UpdateError.badStatus(429):
            return "GitHub is limiting requests right now. Try again in a little while."
        case UpdateError.badStatus(let status):
            return "GitHub returned an error (\(status))."
        case UpdateError.invalidArchive(let reason):
            return "The download couldn't be used: \(reason)."
        case UpdateError.toolFailed(let tool):
            return "Unpacking the update failed (\(tool))."
        case UpdateError.cannotReplace(let folder):
            return "Tochka couldn't replace itself in \(folder). Move it to your Applications folder and try again."
        case Release.DecodeError.noAppArchive(let tag):
            return "Release \(tag) doesn't include the app."
        case Release.DecodeError.unreadableVersion(let tag):
            return "The latest release (\(tag)) doesn't have a version number."
        case let error as URLError:
            return error.code == .notConnectedToInternet ? "You're offline." : error.localizedDescription
        default:
            return error.localizedDescription
        }
    }
}

/// Reports download progress and moves the finished file into place.
private final class DownloadDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    let destination: URL
    let onProgress: @Sendable (Double) -> Void
    var continuation: CheckedContinuation<Void, Error>?

    init(destination: URL, onProgress: @escaping @Sendable (Double) -> Void) {
        self.destination = destination
        self.onProgress = onProgress
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard totalBytesExpectedToWrite > 0 else { return }
        onProgress(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite))
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        if let status = (downloadTask.response as? HTTPURLResponse)?.statusCode, status != 200 {
            continuation?.resume(throwing: Updater.UpdateError.badStatus(status))
            continuation = nil
            return
        }
        do {
            try FileManager.default.moveItem(at: location, to: destination)
            continuation?.resume()
        } catch {
            continuation?.resume(throwing: error)
        }
        continuation = nil
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error {
            continuation?.resume(throwing: error)
            continuation = nil
        }
    }
}
