import Foundation
import Testing
@testable import SwitchyardCore

private let vivaldi = Target(app: "com.vivaldi.Vivaldi")
private let chromeWork = Target(app: "com.google.Chrome", profile: "Profile 1")

@Suite struct RouterTests {
    @Test func usesDefaultWhenNothingMatches() {
        let config = Config(defaultTarget: vivaldi, rules: [Rule(name: "jira", patterns: ["atlassian\\.net"], target: chromeWork)])
        let decision = Router.route("https://example.com", opener: nil, config: config)
        #expect(decision.target == vivaldi)
        #expect(decision.rule == nil)
    }

    @Test func firstMatchingRuleWins() {
        let config = Config(defaultTarget: vivaldi, rules: [
            Rule(name: "disabled", enabled: false, patterns: ["atlassian"], target: vivaldi),
            Rule(name: "jira", patterns: ["^https://ahold\\.atlassian\\.net/"], target: chromeWork),
            Rule(name: "any atlassian", patterns: ["atlassian"], target: vivaldi),
        ])
        let decision = Router.route("https://AHOLD.atlassian.net/browse/X-1", opener: nil, config: config)
        #expect(decision.rule == "jira")
        #expect(decision.target == chromeWork)
    }

    @Test func openerConditionMustHold() {
        let rule = Rule(name: "slack", patterns: ["github\\.com"], openers: ["com.tinyspeck.slackmacgap"], target: chromeWork)
        #expect(Router.matches(rule, url: "https://github.com/x", opener: "com.tinyspeck.slackmacgap"))
        #expect(!Router.matches(rule, url: "https://github.com/x", opener: "com.apple.mail"))
        #expect(!Router.matches(rule, url: "https://github.com/x", opener: nil))
    }

    @Test func openerOnlyRuleMatchesEveryLinkFromThatApp() {
        let rule = Rule(name: "teams", patterns: [], openers: ["com.microsoft.teams2"], target: chromeWork)
        #expect(Router.matches(rule, url: "https://anything.example", opener: "com.microsoft.teams2"))
        #expect(!Router.matches(Rule(name: "empty", patterns: [""], target: chromeWork), url: "https://x", opener: nil))
    }

    @Test func invalidPatternNeverMatches() {
        #expect(Router.validationError("([") != nil)
        #expect(Router.validationError("^https?://") == nil)
        #expect(!Router.matches(Rule(name: "bad", patterns: ["(["], target: vivaldi), url: "https://x", opener: nil))
    }

    @Test func rewriteReplacesMatchedPart() {
        let rule = Rule(
            name: "zoom",
            patterns: [#"^https://([a-z0-9-]+\.)?zoom\.us/j/(\d+)\??"#],
            rewrite: "zoommtg://zoom.us/join?confno=$2&",
            target: Target(app: "us.zoom.xos")
        )
        let decision = Router.route("https://ah.zoom.us/j/123456?pwd=abc", opener: nil, config: Config(defaultTarget: vivaldi, rules: [rule]))
        #expect(decision.url == "zoommtg://zoom.us/join?confno=123456&pwd=abc")
    }

    @Test func safeLinksAreUnwrappedForMatchingButOpenedAsIs() {
        let wrapped = "https://eur01.safelinks.protection.outlook.com/?url=https%3A%2F%2Fgithub.com%2Forg%2Frepo&data=x"
        let config = Config(defaultTarget: vivaldi, rules: [Rule(name: "gh", patterns: ["^https://github\\.com/"], target: chromeWork)])
        let decision = Router.route(wrapped, opener: nil, config: config)
        #expect(decision.subject == "https://github.com/org/repo")
        #expect(decision.url == wrapped)
        #expect(decision.rule == "gh")
    }
}

@Suite struct PatternSuggesterTests {
    let url = URL(string: "https://ahold.atlassian.net/browse/ABC-1?x=1")!

    @Test func domainScopeMatchesSubdomainsButNotLookalikes() {
        let pattern = PatternSuggester.pattern(for: url, scope: .domain)
        let rule = Rule(name: "", patterns: [pattern], target: vivaldi)
        #expect(Router.matches(rule, url: "https://atlassian.net/", opener: nil))
        #expect(Router.matches(rule, url: "http://other.atlassian.net:8080/x", opener: nil))
        #expect(!Router.matches(rule, url: "https://evilatlassian.net/", opener: nil))
        #expect(!Router.matches(rule, url: "https://atlassian.net.evil.com/", opener: nil))
    }

    @Test func hostAndPathScopes() {
        let host = Rule(name: "", patterns: [PatternSuggester.pattern(for: url, scope: .host)], target: vivaldi)
        #expect(Router.matches(host, url: "https://ahold.atlassian.net", opener: nil))
        #expect(!Router.matches(host, url: "https://other.atlassian.net/", opener: nil))

        let path = Rule(name: "", patterns: [PatternSuggester.pattern(for: url, scope: .path)], target: vivaldi)
        #expect(Router.matches(path, url: "https://ahold.atlassian.net/browse/OTHER-2", opener: nil))
        #expect(!Router.matches(path, url: "https://ahold.atlassian.net/browser", opener: nil))
        #expect(!Router.matches(path, url: "https://ahold.atlassian.net/wiki", opener: nil))
    }

    @Test func exactScope() {
        let rule = Rule(name: "", patterns: [PatternSuggester.pattern(for: url, scope: .exact)], target: vivaldi)
        #expect(Router.matches(rule, url: url.absoluteString, opener: nil))
        #expect(!Router.matches(rule, url: url.absoluteString + "&y=2", opener: nil))
    }

    @Test func registrableDomain() {
        #expect(PatternSuggester.registrableDomain("a.b.example.com") == "example.com")
        #expect(PatternSuggester.registrableDomain("www.bbc.co.uk") == "bbc.co.uk")
        #expect(PatternSuggester.registrableDomain("localhost") == "localhost")
        #expect(PatternSuggester.registrableDomain("10.0.0.1") == "10.0.0.1")
    }
}

@Suite struct PersistenceTests {
    @Test func configRoundTripsAndToleratesMinimalJSON() throws {
        let json = #"{"defaultTarget":{"app":"com.vivaldi.Vivaldi"},"rules":[{"patterns":["x"],"target":{"app":"com.google.Chrome"}}]}"#
        let config = try JSONDecoder().decode(Config.self, from: Data(json.utf8))
        #expect(config.rules.first?.enabled == true)
        #expect(config.logHistory)
        let again = try JSONDecoder().decode(Config.self, from: ConfigStore.encode(config))
        #expect(again == config)
    }

    @Test func historyAppendsAndTrims() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let log = HistoryLog(fileURL: dir.appending(path: "history.jsonl"), maxEntries: 3)
        for i in 1...5 {
            try log.append(HistoryEntry(date: Date(), url: "https://example.com/\(i)", target: vivaldi))
        }
        #expect(log.load().map(\.url) == (3...5).map { "https://example.com/\($0)" })
        #expect(HistoryLog(fileURL: log.fileURL, maxEntries: 100).load().count == 3)
    }
}
