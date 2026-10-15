import SwiftUI
import SwitchyardCore

struct RuleDraft: Identifiable {
    let id = UUID()
    var rule: Rule
    var isNew = false
    /// The history link this rule was started from; enables the scope picker.
    var example: URL?
    var scope = MatchScope.domain

    init(rule: Rule, isNew: Bool = false) {
        self.rule = rule
        self.isNew = isNew
    }

    init(from entry: HistoryEntry, scope: MatchScope, target: Target) {
        let url = URL(string: entry.url)
        let pattern = url.map { PatternSuggester.pattern(for: $0, scope: scope) } ?? ""
        let name = scope == .domain ? entry.domain : (entry.host ?? entry.domain)
        self.rule = Rule(name: name, patterns: [pattern], target: target)
        self.isNew = true
        self.example = url
        self.scope = scope
    }
}

private struct PatternRow: Identifiable {
    let id = UUID()
    var text: String
}

struct RuleEditor: View {
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss
    @State private var draft: RuleDraft
    @State private var patterns: [PatternRow]
    @State private var testURL: String

    init(draft: RuleDraft) {
        _draft = State(initialValue: draft)
        _patterns = State(initialValue: draft.rule.patterns.map { PatternRow(text: $0) })
        _testURL = State(initialValue: draft.example?.absoluteString ?? "")
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    TextField("Name", text: $draft.rule.name)
                    Toggle("Enabled", isOn: $draft.rule.enabled)
                }

                if let example = draft.example {
                    Section("Which links") {
                        Picker("Match", selection: $draft.scope) {
                            ForEach(MatchScope.allCases) { scope in
                                Text(PatternSuggester.describe(scope, for: example)).tag(scope)
                            }
                        }
                        .pickerStyle(.radioGroup)
                        .labelsHidden()
                        .onChange(of: draft.scope) {
                            patterns = [PatternRow(text: PatternSuggester.pattern(for: example, scope: draft.scope))]
                        }
                    }
                }

                Section {
                    ForEach($patterns) { $row in
                        HStack {
                            TextField("Regular expression", text: $row.text)
                                .font(.body.monospaced())
                                .labelsHidden()
                            if let error = Router.validationError(row.text) {
                                Image(systemName: "xmark.octagon.fill").foregroundStyle(.red).help(error)
                            }
                            Button("Remove", systemImage: "minus.circle") { patterns.removeAll { $0.id == row.id } }
                                .labelStyle(.iconOnly)
                                .buttonStyle(.borderless)
                        }
                    }
                    Button("Add Pattern", systemImage: "plus") { patterns.append(PatternRow(text: "")) }
                        .buttonStyle(.borderless)
                } header: {
                    Text("URL patterns")
                } footer: {
                    Text("Regular expressions, matched case-insensitively against the full URL. Any match is enough. Leave empty to match every link from the apps below.")
                }

                Section {
                    ForEach(draft.rule.openers, id: \.self) { id in
                        HStack {
                            Image(nsImage: state.catalog.icon(for: id))
                            Text(state.catalog.name(for: id))
                            Spacer()
                            Button("Remove", systemImage: "minus.circle") { draft.rule.openers.removeAll { $0 == id } }
                                .labelStyle(.iconOnly)
                                .buttonStyle(.borderless)
                        }
                    }
                    Menu("Add App") {
                        ForEach(state.knownOpeners.filter { !draft.rule.openers.contains($0.id) }, id: \.id) { app in
                            Button(app.name) { draft.rule.openers.append(app.id) }
                        }
                    }
                    .fixedSize()
                } header: {
                    Text("Only when clicked in")
                } footer: {
                    Text(draft.rule.openers.isEmpty ? "Any app." : "Only links clicked in one of these apps.")
                }

                Section("Open in") {
                    TargetPicker(target: $draft.rule.target)
                    TextField("Rewrite (optional)", text: rewriteBinding, prompt: Text("e.g. zoommtg://zoom.us/join?confno=$2"))
                        .font(.body.monospaced())
                }

                Section("Try it") {
                    TextField("URL", text: $testURL, prompt: Text("Paste a URL to check this rule"))
                    if !testURL.isEmpty {
                        let rule = currentRule
                        if Router.matches(rule, url: testURL, opener: rule.openers.first) {
                            Label("Matches" + (Router.rewrite(testURL, with: rule).map { " → \($0)" } ?? ""), systemImage: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                        } else {
                            Label("Doesn't match", systemImage: "xmark.circle").foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .formStyle(.grouped)

            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(draft.isNew ? "Add Rule" : "Save") {
                    state.save(rule: currentRule)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!isValid)
            }
            .padding()
        }
        .frame(width: 600, height: 680)
    }

    private var currentRule: Rule {
        var rule = draft.rule
        rule.patterns = patterns.map(\.text).filter { !$0.isEmpty }
        if rule.name.trimmingCharacters(in: .whitespaces).isEmpty {
            rule.name = rule.patterns.first ?? "Untitled"
        }
        return rule
    }

    private var isValid: Bool {
        let rule = currentRule
        return (!rule.patterns.isEmpty || !rule.openers.isEmpty)
            && rule.patterns.allSatisfy { Router.validationError($0) == nil }
    }

    private var rewriteBinding: Binding<String> {
        Binding(get: { draft.rule.rewrite ?? "" }, set: { draft.rule.rewrite = $0.isEmpty ? nil : $0 })
    }
}
