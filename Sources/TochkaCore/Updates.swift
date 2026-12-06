import Foundation

/// A dotted version number such as "0.2.0" (a leading "v", as in Git tags, is ignored).
public struct AppVersion: Comparable, CustomStringConvertible, Sendable {
    public let components: [Int]

    public init?(_ string: String) {
        var text = string.trimmingCharacters(in: .whitespaces)
        if text.first == "v" || text.first == "V" { text.removeFirst() }
        // Stop at a pre-release or build suffix ("1.2.0-beta", "1.2.0+5").
        let core = text.prefix { $0.isNumber || $0 == "." }
        let parts = core.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        guard !parts.isEmpty, parts.allSatisfy({ $0 != nil }) else { return nil }
        components = parts.compactMap { $0 }
    }

    public var description: String { components.map(String.init).joined(separator: ".") }

    public static func < (lhs: AppVersion, rhs: AppVersion) -> Bool {
        let count = max(lhs.components.count, rhs.components.count)
        for index in 0..<count {
            let l = index < lhs.components.count ? lhs.components[index] : 0
            let r = index < rhs.components.count ? rhs.components[index] : 0
            if l != r { return l < r }
        }
        return false
    }

    public static func == (lhs: AppVersion, rhs: AppVersion) -> Bool {
        !(lhs < rhs) && !(rhs < lhs)
    }
}

/// A published release, read from GitHub's "latest release" API.
public struct Release: Equatable, Sendable {
    public var version: AppVersion
    public var tag: String
    public var title: String
    public var notes: String
    public var pageURL: URL
    /// The zipped Tochka.app attached to the release.
    public var archiveURL: URL
    public var archiveSize: Int

    public enum DecodeError: Error, Equatable {
        case unreadableVersion(String)
        case noAppArchive(String)
    }

    private struct Payload: Decodable {
        struct Asset: Decodable {
            let name: String
            let size: Int
            let browser_download_url: URL
        }

        let tag_name: String
        let name: String?
        let body: String?
        let html_url: URL
        let assets: [Asset]
    }

    /// Parses `GET /repos/{owner}/{repo}/releases/latest`. The app archive is the asset
    /// named like "Tochka-0.2.0.zip" (any .zip whose name starts with "Tochka").
    public static func fromGitHubJSON(_ data: Data) throws -> Release {
        let payload = try JSONDecoder().decode(Payload.self, from: data)
        guard let version = AppVersion(payload.tag_name) else {
            throw DecodeError.unreadableVersion(payload.tag_name)
        }
        guard let asset = payload.assets.first(where: {
            let name = $0.name.lowercased()
            return name.hasPrefix("tochka") && name.hasSuffix(".zip")
        }) else {
            throw DecodeError.noAppArchive(payload.tag_name)
        }
        let title = payload.name.flatMap { $0.isEmpty ? nil : $0 } ?? "Tochka \(version)"
        return Release(
            version: version, tag: payload.tag_name, title: title, notes: payload.body ?? "",
            pageURL: payload.html_url, archiveURL: asset.browser_download_url, archiveSize: asset.size
        )
    }
}

public enum UpdateSchedule {
    /// How often automatic updates check.
    public static let interval: TimeInterval = 24 * 60 * 60

    public static func isDue(lastCheck: Date?, now: Date = Date()) -> Bool {
        guard let lastCheck else { return true }
        return now.timeIntervalSince(lastCheck) >= interval || lastCheck > now
    }
}
