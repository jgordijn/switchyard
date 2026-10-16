import SwiftUI
import SwitchyardCore

struct HistoryView: View {
    enum Mode: String, CaseIterable, Identifiable {
        case domains = "By domain"
        case links = "All links"
        var id: String { rawValue }
    }

    @Environment(AppState.self) private var state
    @State private var mode = Mode.domains
    @State private var search = ""
    @State private var onlyUnmatched = false
    @State private var draft: RuleDraft?

    var body: some View {
        VStack(alignment: .leading) {
            HStack {
                Picker("View", selection: $mode) {
                    ForEach(Mode.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                Toggle("Only links no rule matched", isOn: $onlyUnmatched)
                Spacer()
                TextField("Filter", text: $search)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 240)
            }
            if state.history.isEmpty {
                ContentUnavailableView(
                    "No links yet",
                    systemImage: "link",
                    description: Text("Once Switchyard is your default browser, every link you open shows up here.")
                )
            } else if mode == .domains {
                DomainTable(entries: filtered, onCreateRule: createRule, onShowLinks: { domain in
                    search = domain
                    mode = .links
                })
            } else {
                LinkTable(entries: filtered, onCreateRule: createRule)
            }
            Text("Double-click a row to create a rule for it.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .sheet(item: $draft) { RuleEditor(draft: $0).environment(state) }
    }

    private var filtered: [HistoryEntry] {
        state.history.filter { entry in
            (!onlyUnmatched || entry.rule == nil)
                && (search.isEmpty
                    || entry.url.localizedCaseInsensitiveContains(search)
                    || (entry.openerName ?? "").localizedCaseInsensitiveContains(search))
        }
    }

    private func createRule(from entry: HistoryEntry, scope: MatchScope) {
        draft = RuleDraft(from: entry, scope: scope, target: state.alternativeTarget)
    }
}

private struct DomainSummary: Identifiable {
    let id: String
    var count: Int
    var latest: HistoryEntry
    var openers: [String]
    var openedIn = ""
    var latestDate: Date { latest.date }
    var from: String { openers.joined(separator: ", ") }
}

private struct DomainTable: View {
    @Environment(AppState.self) private var state
    let entries: [HistoryEntry]
    let onCreateRule: (HistoryEntry, MatchScope) -> Void
    let onShowLinks: (String) -> Void
    @State private var selection: Set<String> = []
    @State private var sortOrder = [KeyPathComparator(\DomainSummary.count, order: .reverse)]

    var body: some View {
        let catalog = state.catalog
        let summaries = summarize(entries, catalog: catalog)
            .sorted(using: sortOrder + [KeyPathComparator(\.latestDate, order: .reverse)])
        Table(summaries, selection: $selection, sortOrder: $sortOrder) {
            TableColumn("Domain", value: \.id)
            TableColumn("Links", value: \.count) { Text("\($0.count)").monospacedDigit() }
                .width(50)
            TableColumn("Last", value: \.latestDate) { Text($0.latest.date, style: .relative) }
                .width(110)
            TableColumn("From", value: \.from)
            TableColumn("Opened in", value: \.openedIn) { OpenedIn(entry: $0.latest, catalog: catalog) }
        }
        .contextMenu(forSelectionType: String.self) { ids in
            if let summary = summaries.first(where: { ids.contains($0.id) }) {
                Button("Create Rule for \(summary.id)…") { onCreateRule(summary.latest, .domain) }
                Button("Show Links") { onShowLinks(summary.id) }
            }
        } primaryAction: { ids in
            if let summary = summaries.first(where: { ids.contains($0.id) }) { onCreateRule(summary.latest, .domain) }
        }
    }

    private func summarize(_ entries: [HistoryEntry], catalog: AppCatalog) -> [DomainSummary] {
        var byDomain: [String: DomainSummary] = [:]
        for entry in entries {
            let opener = entry.openerName ?? entry.opener ?? "unknown"
            if var summary = byDomain[entry.domain] {
                summary.count += 1
                if !summary.openers.contains(opener) { summary.openers.append(opener) }
                byDomain[entry.domain] = summary
            } else {
                byDomain[entry.domain] = DomainSummary(
                    id: entry.domain, count: 1, latest: entry, openers: [opener], openedIn: catalog.describe(entry.target)
                )
            }
        }
        return Array(byDomain.values)
    }
}

/// A history entry with the display values its columns sort on.
private struct LinkRow: Identifiable {
    let entry: HistoryEntry
    let openedIn: String
    var id: HistoryEntry.ID { entry.id }
    var date: Date { entry.date }
    var from: String { entry.openerName ?? entry.opener ?? "unknown" }
    var url: String { entry.url }
}

private struct LinkTable: View {
    @Environment(AppState.self) private var state
    let entries: [HistoryEntry]
    let onCreateRule: (HistoryEntry, MatchScope) -> Void
    @State private var selection: Set<HistoryEntry.ID> = []
    @State private var sortOrder = [KeyPathComparator(\LinkRow.date, order: .reverse)]

    var body: some View {
        let catalog = state.catalog
        let rows = entries.map { LinkRow(entry: $0, openedIn: catalog.describe($0.target)) }.sorted(using: sortOrder)
        Table(rows, selection: $selection, sortOrder: $sortOrder) {
            TableColumn("Time", value: \.date) { Text($0.date, format: .dateTime.day().month().hour().minute()) }
                .width(110)
            TableColumn("From", value: \.from)
                .width(110)
            TableColumn("URL", value: \.url) { row in
                Text(row.url)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(row.url)
            }
            TableColumn("Opened in", value: \.openedIn) { OpenedIn(entry: $0.entry, catalog: catalog) }
        }
        .contextMenu(forSelectionType: HistoryEntry.ID.self) { ids in
            if let entry = entries.first(where: { ids.contains($0.id) }) {
                Button("Create Rule…") { onCreateRule(entry, .host) }
                Button("Open Again") { state.reopen(entry) }
                Button("Copy URL") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(entry.url, forType: .string)
                }
            }
        } primaryAction: { ids in
            if let entry = entries.first(where: { ids.contains($0.id) }) { onCreateRule(entry, .host) }
        }
    }
}

/// Takes the catalog directly: table cells are measured before the environment reaches them.
private struct OpenedIn: View {
    let entry: HistoryEntry
    let catalog: AppCatalog

    var body: some View {
        HStack(spacing: 4) {
            Image(nsImage: catalog.icon(for: entry.target.app))
            Text(catalog.describe(entry.target))
            if let rule = entry.rule {
                Text("· \(rule)").foregroundStyle(.secondary)
            }
            if let error = entry.error {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .help(error)
            }
        }
        .lineLimit(1)
    }
}
