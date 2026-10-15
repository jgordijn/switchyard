import Foundation

/// How broad a rule created from an example URL should be.
public enum MatchScope: String, CaseIterable, Identifiable, Sendable {
    case domain, host, path, exact

    public var id: String { rawValue }
}

public enum PatternSuggester {
    private static let urlEnd = #"(:\d+)?([/?#]|$)"#

    public static func pattern(for url: URL, scope: MatchScope) -> String {
        guard let host = url.host()?.lowercased(), !host.isEmpty else {
            return "^" + escape(url.absoluteString) + "$"
        }
        let prefix = "^" + schemePattern(url) + "://"
        switch scope {
        case .domain:
            let domain = registrableDomain(host)
            return prefix + #"([^/?#@]+\.)?"# + escape(domain) + urlEnd
        case .host:
            return prefix + escape(host) + urlEnd
        case .path:
            guard let segment = firstPathSegment(url) else { return prefix + escape(host) + urlEnd }
            return prefix + escape(host) + #"(:\d+)?/"# + escape(segment) + #"([/?#]|$)"#
        case .exact:
            return "^" + escape(url.absoluteString) + "$"
        }
    }

    /// A short description of what a scope covers for this URL, for pickers.
    public static func describe(_ scope: MatchScope, for url: URL) -> String {
        let host = url.host()?.lowercased() ?? url.absoluteString
        switch scope {
        case .domain: return "\(registrableDomain(host)) and all its subdomains"
        case .host: return "Only \(host)"
        case .path:
            guard let segment = firstPathSegment(url) else { return "Only \(host)" }
            return "\(host)/\(segment)/…"
        case .exact: return "Only this exact URL"
        }
    }

    /// Best-effort "example.com" from "a.b.example.com" without a public-suffix list.
    public static func registrableDomain(_ host: String) -> String {
        let labels = host.lowercased().split(separator: ".").map(String.init)
        guard labels.count > 2, !labels.allSatisfy({ Int($0) != nil }) else { return host.lowercased() }
        let tld = labels[labels.count - 1]
        let second = labels[labels.count - 2]
        let secondLevelSuffixes: Set = ["co", "com", "org", "net", "ac", "gov", "edu", "ne", "or"]
        let keep = tld.count == 2 && secondLevelSuffixes.contains(second) ? 3 : 2
        return labels.suffix(keep).joined(separator: ".")
    }

    private static func schemePattern(_ url: URL) -> String {
        let scheme = url.scheme?.lowercased() ?? "https"
        return scheme == "http" || scheme == "https" ? "https?" : escape(scheme)
    }

    private static func firstPathSegment(_ url: URL) -> String? {
        url.pathComponents.first { $0 != "/" && !$0.isEmpty }
    }

    private static func escape(_ text: String) -> String {
        NSRegularExpression.escapedPattern(for: text)
    }
}
