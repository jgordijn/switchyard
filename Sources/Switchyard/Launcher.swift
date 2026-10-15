import AppKit
import SwitchyardCore

enum LaunchError: LocalizedError {
    case appNotFound(String)
    case wouldLoop

    var errorDescription: String? {
        switch self {
        case .appNotFound(let id): "No app installed with bundle identifier \(id)"
        case .wouldLoop: "Switchyard can't open links in itself"
        }
    }
}

@MainActor
enum Launcher {
    static func open(_ url: URL, in target: Target) async throws {
        guard target.app.caseInsensitiveCompare(Bundle.main.bundleIdentifier ?? "") != .orderedSame else {
            throw LaunchError.wouldLoop
        }
        guard let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: target.app) else {
            throw LaunchError.appNotFound(target.app)
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        if let profile = target.profile, !profile.isEmpty {
            // Chromium only reads --profile-directory at process start. A fresh instance hands the
            // URL and profile to the browser that's already running and exits.
            configuration.createsNewApplicationInstance = true
            configuration.arguments = ["--profile-directory=\(profile)", url.absoluteString]
            _ = try await NSWorkspace.shared.openApplication(at: appURL, configuration: configuration)
        } else {
            _ = try await NSWorkspace.shared.open([url], withApplicationAt: appURL, configuration: configuration)
        }
    }
}
