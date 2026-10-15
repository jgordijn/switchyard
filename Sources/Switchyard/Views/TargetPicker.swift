import SwiftUI
import UniformTypeIdentifiers
import SwitchyardCore

/// Picks an app and, for Chromium browsers, a profile.
struct TargetPicker: View {
    private static let otherApp = "__other__"

    @Environment(AppState.self) private var state
    @Binding var target: Target

    var body: some View {
        Picker("App", selection: appBinding) {
            ForEach(state.targetApps) { app in
                Label { Text(app.name) } icon: { Image(nsImage: state.catalog.icon(for: app.id)) }
                    .tag(app.id)
            }
            Divider()
            Text("Other App…").tag(Self.otherApp)
        }
        let profiles = state.catalog.profiles(for: target.app)
        if !profiles.isEmpty {
            Picker("Profile", selection: profileBinding) {
                Text("Last used").tag("")
                ForEach(profiles) { Text($0.name).tag($0.id) }
            }
        }
    }

    private var appBinding: Binding<String> {
        Binding(
            get: { target.app },
            set: { id in
                if id == Self.otherApp {
                    chooseOtherApp()
                } else if id != target.app {
                    target = Target(app: id)
                }
            }
        )
    }

    private var profileBinding: Binding<String> {
        Binding(get: { target.profile ?? "" }, set: { target.profile = $0.isEmpty ? nil : $0 })
    }

    private func chooseOtherApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(filePath: "/Applications")
        panel.prompt = "Choose"
        guard panel.runModal() == .OK, let url = panel.url, let info = AppCatalog.info(at: url) else { return }
        target = Target(app: info.id)
    }
}
