import AppKit
import SwitchyardCore

struct AppInfo: Identifiable, Hashable {
    let id: String
    let name: String
    let url: URL?
}

struct BrowserProfile: Identifiable, Hashable {
    /// Profile directory, as passed to `--profile-directory`.
    let id: String
    let name: String
}

/// Installed browsers, app names and icons, and Chromium profiles.
@MainActor
final class AppCatalog {
    private(set) var browsers: [AppInfo] = []
    private var infoCache: [String: AppInfo?] = [:]
    private var iconCache: [String: NSImage] = [:]
    private var profileCache: [String: [BrowserProfile]] = [:]

    /// Chromium browsers and their data directory under ~/Library/Application Support.
    private static let chromiumDataDirectories: [String: String] = [
        "com.google.chrome": "Google/Chrome",
        "com.google.chrome.beta": "Google/Chrome Beta",
        "com.google.chrome.canary": "Google/Chrome Canary",
        "com.microsoft.edgemac": "Microsoft Edge",
        "com.brave.browser": "BraveSoftware/Brave-Browser",
        "com.vivaldi.vivaldi": "Vivaldi",
        "org.chromium.chromium": "Chromium",
    ]

    init() {
        refresh()
    }

    func refresh() {
        infoCache = [:]
        profileCache = [:]
        let own = Bundle.main.bundleIdentifier?.lowercased()
        var seen: Set<String> = []
        browsers = NSWorkspace.shared.urlsForApplications(toOpen: URL(string: "https://example.com")!)
            .compactMap(Self.info(at:))
            .filter { $0.id.lowercased() != own && seen.insert($0.id.lowercased()).inserted }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    func info(for bundleID: String) -> AppInfo? {
        if let cached = infoCache[bundleID] { return cached }
        let info = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID).flatMap(Self.info(at:))
        infoCache[bundleID] = info
        return info
    }

    static func info(at url: URL) -> AppInfo? {
        guard let id = Bundle(url: url)?.bundleIdentifier else { return nil }
        return AppInfo(id: id, name: url.deletingPathExtension().lastPathComponent, url: url)
    }

    func name(for bundleID: String) -> String {
        info(for: bundleID)?.name ?? bundleID
    }

    func icon(for bundleID: String) -> NSImage {
        if let cached = iconCache[bundleID] { return cached }
        let icon = info(for: bundleID)?.url.map { NSWorkspace.shared.icon(forFile: $0.path) }
            ?? NSImage(systemSymbolName: "questionmark.app", accessibilityDescription: nil)!
        icon.size = NSSize(width: 16, height: 16)
        iconCache[bundleID] = icon
        return icon
    }

    func supportsProfiles(_ bundleID: String) -> Bool {
        Self.chromiumDataDirectories[bundleID.lowercased()] != nil
    }

    /// Profiles from the browser's `Local State`. Empty for non-Chromium apps, and when the list can't be read.
    func profiles(for bundleID: String) -> [BrowserProfile] {
        if let cached = profileCache[bundleID] { return cached }
        var profiles: [BrowserProfile] = []
        if let file = localStateFile(for: bundleID),
           let data = try? Data(contentsOf: file),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let cache = (json["profile"] as? [String: Any])?["info_cache"] as? [String: [String: Any]] {
            profiles = cache.map { BrowserProfile(id: $0.key, name: $0.value["name"] as? String ?? $0.key) }
                .sorted { $0.id == "Default" || ($1.id != "Default" && $0.id.localizedStandardCompare($1.id) == .orderedAscending) }
        }
        profileCache[bundleID] = profiles
        return profiles
    }

    /// macOS protects some browsers' data (Chrome, Edge) behind the "access data from other apps" permission.
    func profilesBlocked(for bundleID: String) -> Bool {
        guard let file = localStateFile(for: bundleID) else { return false }
        do {
            _ = try FileHandle(forReadingFrom: file).close()
            return false
        } catch {
            // FileHandle reports a denied read as fileWriteNoPermission.
            return [.fileReadNoPermission, .fileWriteNoPermission].contains((error as? CocoaError)?.code)
        }
    }

    func reloadProfiles(for bundleID: String) {
        profileCache[bundleID] = nil
    }

    private func localStateFile(for bundleID: String) -> URL? {
        Self.chromiumDataDirectories[bundleID.lowercased()].map {
            FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Application Support/\($0)/Local State")
        }
    }

    func describe(_ target: Target) -> String {
        let name = name(for: target.app)
        guard let profile = target.profile, !profile.isEmpty else { return name }
        let profileName = profiles(for: target.app).first { $0.id == profile }?.name ?? profile
        return "\(name) · \(profileName)"
    }

    func currentDefaultBrowserID() -> String? {
        NSWorkspace.shared.urlForApplication(toOpen: URL(string: "https://example.com")!)
            .flatMap { Bundle(url: $0)?.bundleIdentifier }
    }

    /// The system's https handler, or Safari if that's us.
    func currentDefaultBrowser() -> Target {
        let id = currentDefaultBrowserID()
        guard let id, id.caseInsensitiveCompare(Bundle.main.bundleIdentifier ?? "") != .orderedSame else {
            return Target(app: "com.apple.Safari")
        }
        return Target(app: id)
    }
}
