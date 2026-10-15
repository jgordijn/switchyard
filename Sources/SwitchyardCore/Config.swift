import Foundation

/// Where a link gets opened: an app by bundle identifier and, for Chromium browsers, a profile directory.
public struct Target: Codable, Hashable, Sendable {
    public var app: String
    public var profile: String?

    public init(app: String, profile: String? = nil) {
        self.app = app
        self.profile = profile
    }
}

public struct Rule: Codable, Hashable, Identifiable, Sendable {
    /// Session-only identity for the UI; it is not stored in the config file.
    public var id = UUID()
    public var name: String
    public var enabled: Bool
    /// Regular expressions matched case-insensitively against the full URL. Any match is enough.
    public var patterns: [String]
    /// Bundle identifiers of apps the link must come from. Empty means any app.
    public var openers: [String]
    /// Optional replacement template for the part of the URL the pattern matched (`$1` etc. for groups).
    public var rewrite: String?
    public var target: Target

    public init(
        name: String,
        enabled: Bool = true,
        patterns: [String],
        openers: [String] = [],
        rewrite: String? = nil,
        target: Target
    ) {
        self.name = name
        self.enabled = enabled
        self.patterns = patterns
        self.openers = openers
        self.rewrite = rewrite
        self.target = target
    }

    enum CodingKeys: String, CodingKey {
        case name, enabled, patterns, openers, rewrite, target
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        patterns = try c.decodeIfPresent([String].self, forKey: .patterns) ?? []
        openers = try c.decodeIfPresent([String].self, forKey: .openers) ?? []
        rewrite = try c.decodeIfPresent(String.self, forKey: .rewrite)
        target = try c.decode(Target.self, forKey: .target)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(name, forKey: .name)
        try c.encode(enabled, forKey: .enabled)
        try c.encode(patterns, forKey: .patterns)
        if !openers.isEmpty { try c.encode(openers, forKey: .openers) }
        if let rewrite, !rewrite.isEmpty { try c.encode(rewrite, forKey: .rewrite) }
        try c.encode(target, forKey: .target)
    }

    // Equality ignores `id`, so reloading an unchanged file is a no-op.
    public static func == (a: Rule, b: Rule) -> Bool {
        a.name == b.name && a.enabled == b.enabled && a.patterns == b.patterns
            && a.openers == b.openers && a.rewrite == b.rewrite && a.target == b.target
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(name)
        hasher.combine(patterns)
        hasher.combine(openers)
        hasher.combine(target)
    }
}

public struct Config: Codable, Equatable, Sendable {
    public var defaultTarget: Target
    public var rules: [Rule]
    public var logHistory: Bool

    public init(defaultTarget: Target, rules: [Rule] = [], logHistory: Bool = true) {
        self.defaultTarget = defaultTarget
        self.rules = rules
        self.logHistory = logHistory
    }

    enum CodingKeys: String, CodingKey {
        case defaultTarget, rules, logHistory
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        defaultTarget = try c.decode(Target.self, forKey: .defaultTarget)
        rules = try c.decodeIfPresent([Rule].self, forKey: .rules) ?? []
        logHistory = try c.decodeIfPresent(Bool.self, forKey: .logHistory) ?? true
    }
}

/// Location of the config and history files. Defaults to `~/.config/switchyard`, overridable with `SWITCHYARD_HOME`.
public struct ConfigStore: Sendable {
    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    public static var standard: ConfigStore {
        if let home = ProcessInfo.processInfo.environment["SWITCHYARD_HOME"], !home.isEmpty {
            return ConfigStore(directory: URL(filePath: home, directoryHint: .isDirectory))
        }
        let home = FileManager.default.homeDirectoryForCurrentUser
        return ConfigStore(directory: home.appending(path: ".config/switchyard", directoryHint: .isDirectory))
    }

    public var configURL: URL { directory.appending(path: "config.json") }
    public var historyURL: URL { directory.appending(path: "history.jsonl") }

    /// Returns nil when no config file exists yet.
    public func load() throws -> Config? {
        guard FileManager.default.fileExists(atPath: configURL.path) else { return nil }
        return try JSONDecoder().decode(Config.self, from: Data(contentsOf: configURL))
    }

    public func save(_ config: Config) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Self.encode(config).write(to: configURL, options: .atomic)
    }

    public static func encode(_ config: Config) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(config) + Data("\n".utf8)
    }
}
