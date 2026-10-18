import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @Environment(AppState.self) private var state
    @State private var isDefault = false
    @State private var openAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?
    @State private var confirmClear = false

    var body: some View {
        Form {
            Section("Default browser") {
                if isDefault {
                    Label("Switchyard is your default browser", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                } else {
                    HStack {
                        Text("Links only pass through Switchyard when it is the default browser.")
                        Spacer()
                        Button("Make Default…") {
                            Task {
                                await state.makeDefaultBrowser()
                                isDefault = state.isDefaultBrowser
                            }
                        }
                    }
                }
            }

            Section("General") {
                Toggle("Open at login", isOn: $openAtLogin)
                    .onChange(of: openAtLogin) { setOpenAtLogin(openAtLogin) }
                if let loginError {
                    Text(loginError).foregroundStyle(.red)
                }
                Toggle("Keep a history of opened links", isOn: Binding(get: { state.config.logHistory }, set: { state.setLogHistory($0) }))
            }

            Section("Files") {
                FileRow(title: "Rules", url: state.store.configURL)
                FileRow(title: "History", url: state.store.historyURL)
                Button("Clear History…", role: .destructive) { confirmClear = true }
            }
        }
        .formStyle(.grouped)
        .onAppear { isDefault = state.isDefaultBrowser }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            isDefault = state.isDefaultBrowser
        }
        .confirmationDialog("Clear the link history?", isPresented: $confirmClear) {
            Button("Clear History", role: .destructive) { state.clearHistory() }
        }
    }

    private func setOpenAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            loginError = error.localizedDescription
        }
        openAtLogin = SMAppService.mainApp.status == .enabled
    }
}

private struct FileRow: View {
    let title: String
    let url: URL

    var body: some View {
        LabeledContent(title) {
            HStack {
                Text(url.path(percentEncoded: false).replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                    .textSelection(.enabled)
                    .font(.body.monospaced())
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            }
        }
    }
}
