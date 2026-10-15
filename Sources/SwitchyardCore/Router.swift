import Foundation

public struct Decision: Equatable, Sendable {
    /// The URL rules were matched against (Safe Links unwrapped).
    public var subject: String
    /// The URL to hand to the target app.
    public var url: String
    public var target: Target
    /// Name of the matching rule; nil when the default target was used.
    public var rule: String?
}

public enum Router {
    public static func route(_ url: String, opener: String?, config: Config) -> Decision {
        let subject = SafeLinks.unwrap(url) ?? url
        for rule in config.rules where rule.enabled && matches(rule, url: subject, opener: opener) {
            return Decision(subject: subject, url: rewrite(subject, with: rule) ?? url, target: rule.target, rule: rule.name)
        }
        return Decision(subject: subject, url: url, target: config.defaultTarget, rule: nil)
    }

    public static func matches(_ rule: Rule, url: String, opener: String?) -> Bool {
        let patterns = rule.patterns.filter { !$0.isEmpty }
        if patterns.isEmpty && rule.openers.isEmpty { return false }
        if !rule.openers.isEmpty {
            guard let opener, rule.openers.contains(where: { $0.caseInsensitiveCompare(opener) == .orderedSame }) else {
                return false
            }
        }
        return patterns.isEmpty || patterns.contains { firstMatch(of: $0, in: url) != nil }
    }

    /// Replaces the part of `url` matched by the rule's first matching pattern with the rule's rewrite template.
    public static func rewrite(_ url: String, with rule: Rule) -> String? {
        guard let template = rule.rewrite, !template.isEmpty else { return nil }
        for pattern in rule.patterns where !pattern.isEmpty {
            guard let regex = compile(pattern), let match = firstMatch(of: regex, in: url) else { continue }
            let replacement = regex.replacementString(for: match, in: url, offset: 0, template: template)
            return (url as NSString).replacingCharacters(in: match.range, with: replacement)
        }
        return nil
    }

    public static func compile(_ pattern: String) -> NSRegularExpression? {
        try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
    }

    /// A human-readable reason the pattern is invalid, or nil when it compiles.
    public static func validationError(_ pattern: String) -> String? {
        do {
            _ = try NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
            return nil
        } catch {
            return "Not a valid regular expression"
        }
    }

    static func firstMatch(of pattern: String, in url: String) -> NSTextCheckingResult? {
        compile(pattern).flatMap { firstMatch(of: $0, in: url) }
    }

    static func firstMatch(of regex: NSRegularExpression, in url: String) -> NSTextCheckingResult? {
        regex.firstMatch(in: url, range: NSRange(url.startIndex..., in: url))
    }
}

/// Microsoft wraps links in Outlook and Teams; rules should see the real destination.
public enum SafeLinks {
    public static func unwrap(_ url: String) -> String? {
        guard let components = URLComponents(string: url), let host = components.host?.lowercased() else { return nil }
        let isSafeLink = host.hasSuffix("safelinks.protection.outlook.com")
            || components.path.lowercased().hasSuffix("/atp-safelinks.html")
        guard isSafeLink else { return nil }
        return components.queryItems?.first { $0.name.lowercased() == "url" }?.value
    }
}
