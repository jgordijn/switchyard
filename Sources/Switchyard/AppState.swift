import AppKit
import Observation
import SwitchyardCore

@MainActor @Observable
final class AppState {
    let store = ConfigStore.standard
    let catalog = AppCatalog()
    private(set) var config: Config
    /// Newest first.
    private(set) var history: [HistoryEntry] = []
    /// Set when config.json can't be read or written; routing keeps using the last good config.
    private(set) var configError: String?

    @ObservationIgnored private let log: HistoryLog
    @ObservationIgnored private var watcher: FileWatcher?

    init() {
        log = HistoryLog(fileURL: store.historyURL)
        config = Config(defaultTarget: Target(app: "com.apple.Safari"))
        loadConfig()
        history = log.load().reversed()
        watcher = FileWatcher(url: store.configURL) { [weak self] in self?.loadConfig() }
    }

    // MARK: Routing

    func handle(_ url: URL, opener: NSRunningApplication?) {
        // Re-read so edits made by hand or by scripts apply immediately.
        loadConfig()
        let decision = Router.route(url.absoluteString, opener: opener?.bundleIdentifier, config: config)
        let fallbacks = [config.defaultTarget, Target(app: "com.apple.Safari")]
        var entry = HistoryEntry(
            date: .now,
            url: decision.subject,
            openedURL: decision.url == decision.subject ? nil : decision.url,
            opener: opener?.bundleIdentifier,
            openerName: opener?.localizedName,
            target: decision.target,
            rule: decision.rule
        )
        Task {
            var errors: [String] = []
            for target in uniqued([decision.target] + fallbacks) {
                let link = target == decision.target ? decision.url : url.absoluteString
                do {
                    try await Launcher.open(URL(string: link) ?? url, in: target)
                    entry.target = target
                    break
                } catch {
                    errors.append("\(catalog.describe(target)): \(error.localizedDescription)")
                }
            }
            entry.error = errors.isEmpty ? nil : errors.joined(separator: "; ")
            record(entry)
        }
    }

    func reopen(_ entry: HistoryEntry) {
        guard let url = URL(string: entry.url) else { return }
        handle(url, opener: nil)
    }

    func decision(for url: String) -> Decision {
        Router.route(url, opener: nil, config: config)
    }

    private func record(_ entry: HistoryEntry) {
        guard config.logHistory else { return }
        history.insert(entry, at: 0)
        if history.count > log.maxEntries { history.removeLast(history.count - log.maxEntries) }
        try? log.append(entry)
    }

    // MARK: Config

    func loadConfig() {
        do {
            if let loaded = try store.load() {
                if loaded != config { config = loaded }
            } else {
                config = Config(defaultTarget: catalog.currentDefaultBrowser())
                try store.save(config)
            }
            configError = nil
        } catch {
            configError = "\(store.configURL.path) could not be read: \(error.localizedDescription)"
        }
    }

    private func update(_ change: (inout Config) -> Void) {
        change(&config)
        do {
            try store.save(config)
            configError = nil
        } catch {
            configError = "Could not save \(store.configURL.path): \(error.localizedDescription)"
        }
    }

    func setDefaultTarget(_ target: Target) {
        update { $0.defaultTarget = target }
    }

    /// New rules go on top so they win over broader existing rules.
    func save(rule: Rule) {
        update { config in
            if let index = config.rules.firstIndex(where: { $0.id == rule.id }) {
                config.rules[index] = rule
            } else {
                config.rules.insert(rule, at: 0)
            }
        }
    }

    func setEnabled(_ enabled: Bool, rule id: Rule.ID) {
        update { config in
            if let index = config.rules.firstIndex(where: { $0.id == id }) { config.rules[index].enabled = enabled }
        }
    }

    func deleteRule(_ id: Rule.ID) {
        update { $0.rules.removeAll { $0.id == id } }
    }

    func moveRules(from source: IndexSet, to destination: Int) {
        update { $0.rules.move(fromOffsets: source, toOffset: destination) }
    }

    func setLogHistory(_ enabled: Bool) {
        update { $0.logHistory = enabled }
    }

    func clearHistory() {
        try? log.clear()
        history = []
    }

    // MARK: Default browser

    var isDefaultBrowser: Bool {
        catalog.currentDefaultBrowserID()?.caseInsensitiveCompare(Bundle.main.bundleIdentifier ?? "") == .orderedSame
    }

    func makeDefaultBrowser() async {
        // Remember the browser we're replacing, unless the user already picked a fallback.
        let previous = catalog.currentDefaultBrowser()
        if config.defaultTarget.app == "com.apple.Safari", previous.app != "com.apple.Safari" {
            setDefaultTarget(previous)
        }
        for scheme in ["http", "https"] {
            try? await NSWorkspace.shared.setDefaultApplication(at: Bundle.main.bundleURL, toOpenURLsWithScheme: scheme)
        }
    }

    // MARK: Helpers for the UI

    /// Apps that have sent links, for the "only when opened from" picker.
    var knownOpeners: [(id: String, name: String)] {
        var names: [String: String] = [:]
        for entry in history {
            if let id = entry.opener, names[id] == nil { names[id] = entry.openerName ?? catalog.name(for: id) }
        }
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            if let id = app.bundleIdentifier, names[id] == nil { names[id] = app.localizedName ?? id }
        }
        names[Bundle.main.bundleIdentifier ?? ""] = nil
        return names.map { (id: $0.key, name: $0.value) }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Browsers plus any other app the config already sends links to.
    var targetApps: [AppInfo] {
        var apps = catalog.browsers
        let used = [config.defaultTarget.app] + config.rules.map(\.target.app)
        for id in used where !apps.contains(where: { $0.id.caseInsensitiveCompare(id) == .orderedSame }) {
            apps.append(catalog.info(for: id) ?? AppInfo(id: id, name: id, url: nil))
        }
        return apps
    }

    /// A sensible target for a new rule: the first browser that isn't the default.
    var alternativeTarget: Target {
        let app = catalog.browsers.first { $0.id != config.defaultTarget.app }?.id ?? config.defaultTarget.app
        return Target(app: app)
    }
}

private func uniqued(_ targets: [Target]) -> [Target] {
    var seen: Set<Target> = []
    return targets.filter { seen.insert($0).inserted }
}
