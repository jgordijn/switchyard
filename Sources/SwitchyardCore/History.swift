import Foundation

public struct HistoryEntry: Codable, Hashable, Identifiable, Sendable {
    /// Session-only identity for the UI; it is not stored in the history file.
    public var id = UUID()
    public var date: Date
    /// The link as rules saw it (Safe Links unwrapped).
    public var url: String
    /// What was actually opened, when it differs from `url`.
    public var openedURL: String?
    /// Bundle identifier of the app the link was clicked in.
    public var opener: String?
    public var openerName: String?
    public var target: Target
    public var rule: String?
    public var error: String?

    public init(
        date: Date,
        url: String,
        openedURL: String? = nil,
        opener: String? = nil,
        openerName: String? = nil,
        target: Target,
        rule: String? = nil,
        error: String? = nil
    ) {
        self.date = date
        self.url = url
        self.openedURL = openedURL
        self.opener = opener
        self.openerName = openerName
        self.target = target
        self.rule = rule
        self.error = error
    }

    enum CodingKeys: String, CodingKey {
        case date, url, openedURL, opener, openerName, target, rule, error
    }

    public var host: String? { URL(string: url)?.host()?.lowercased() }

    /// Grouping key for the history overview.
    public var domain: String { host.map(PatternSuggester.registrableDomain) ?? "(no host)" }
}

/// Append-only JSON Lines log of every link that passed through, newest last.
public struct HistoryLog: Sendable {
    public let fileURL: URL
    public let maxEntries: Int

    public init(fileURL: URL, maxEntries: Int = 5000) {
        self.fileURL = fileURL
        self.maxEntries = maxEntries
    }

    public func append(_ entry: HistoryEntry) throws {
        var line = try Self.encoder.encode(entry)
        line.append(UInt8(ascii: "\n"))
        let fm = FileManager.default
        if !fm.fileExists(atPath: fileURL.path) {
            try fm.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try line.write(to: fileURL)
            return
        }
        let handle = try FileHandle(forWritingTo: fileURL)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: line)
    }

    /// Loads entries oldest first, trimming the file to `maxEntries` when it has grown past it.
    public func load() -> [HistoryEntry] {
        guard let data = try? Data(contentsOf: fileURL) else { return [] }
        let lines = data.split(separator: UInt8(ascii: "\n"))
        let entries = lines.suffix(maxEntries).compactMap { try? Self.decoder.decode(HistoryEntry.self, from: Data($0)) }
        if lines.count > maxEntries {
            let kept = lines.suffix(maxEntries).map { Data($0) + Data("\n".utf8) }.reduce(Data(), +)
            try? kept.write(to: fileURL, options: .atomic)
        }
        return entries
    }

    public func clear() throws {
        if FileManager.default.fileExists(atPath: fileURL.path) {
            try FileManager.default.removeItem(at: fileURL)
        }
    }

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return encoder
    }()

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()
}
