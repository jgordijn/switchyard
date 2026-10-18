import SwiftUI
import SwitchyardCore

struct RulesView: View {
    @Environment(AppState.self) private var state
    @State private var draft: RuleDraft?
    @State private var testURL = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("When no rule matches, open in")
                TargetPicker(target: Binding(get: { state.config.defaultTarget }, set: { state.setDefaultTarget($0) }))
                    .labelsHidden()
                    .fixedSize()
                Spacer()
            }

            if state.config.rules.isEmpty {
                ContentUnavailableView(
                    "No rules yet",
                    systemImage: "arrow.triangle.branch",
                    description: Text("Add one here, or double-click a domain in History.")
                )
            } else {
                List {
                    ForEach(state.config.rules) { rule in
                        RuleRow(state: state, rule: rule, onEdit: { draft = RuleDraft(rule: rule) })
                            .contextMenu {
                                Button("Edit…") { draft = RuleDraft(rule: rule) }
                                Button("Duplicate") {
                                    var copy = rule
                                    copy.id = UUID()
                                    copy.name += " copy"
                                    draft = RuleDraft(rule: copy, isNew: true)
                                }
                                Divider()
                                Button("Delete", role: .destructive) { state.deleteRule(rule.id) }
                            }
                    }
                    .onMove(perform: state.moveRules)
                }
                .listStyle(.inset(alternatesRowBackgrounds: true))
            }

            HStack {
                Button("Add Rule", systemImage: "plus") {
                    draft = RuleDraft(rule: Rule(name: "", patterns: [""], target: state.alternativeTarget), isNew: true)
                }
                Text("Rules are checked top to bottom; the first match wins. Drag to reorder.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            GroupBox("Test a URL") {
                VStack(alignment: .leading) {
                    TextField("https://…", text: $testURL)
                        .textFieldStyle(.roundedBorder)
                    if !testURL.isEmpty {
                        let decision = state.decision(for: testURL)
                        Label {
                            Text(state.catalog.describe(decision.target))
                                + Text(decision.rule.map { " (rule “\($0)”)" } ?? " (no rule matched)").foregroundStyle(.secondary)
                        } icon: {
                            Image(nsImage: state.catalog.icon(for: decision.target.app))
                        }
                    }
                }
                .padding(4)
            }
        }
        .sheet(item: $draft) { RuleEditor(draft: $0).environment(state) }
    }
}

/// Takes the state directly: list rows are measured before the environment reaches them.
private struct RuleRow: View {
    let state: AppState
    let rule: Rule
    let onEdit: () -> Void

    var body: some View {
        HStack {
            Toggle("Enabled", isOn: Binding(get: { rule.enabled }, set: { state.setEnabled($0, rule: rule.id) }))
                .toggleStyle(.checkbox)
                .labelsHidden()
            VStack(alignment: .leading, spacing: 2) {
                Text(rule.name.isEmpty ? "Untitled" : rule.name)
                    .fontWeight(.medium)
                Text(summary)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .opacity(rule.enabled ? 1 : 0.5)
            Spacer()
            Image(nsImage: state.catalog.icon(for: rule.target.app))
            Text(state.catalog.describe(rule.target))
            Button("Edit", systemImage: "pencil", action: onEdit)
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .onTapGesture(count: 2, perform: onEdit)
    }

    private var summary: String {
        var parts = [rule.patterns.filter { !$0.isEmpty }.joined(separator: "  |  ")]
        if !rule.openers.isEmpty {
            parts.append("from " + rule.openers.map(state.catalog.name(for:)).joined(separator: ", "))
        }
        if let rewrite = rule.rewrite, !rewrite.isEmpty { parts.append("→ \(rewrite)") }
        return parts.filter { !$0.isEmpty }.joined(separator: "   ")
    }
}
