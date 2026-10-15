import SwiftUI
import UniformTypeIdentifiers
import SwitchyardCore

/// Picks an app and, for Chromium browsers, a profile.
struct TargetPicker: View {
    private static let otherApp = "__other__"
    private static let typedProfile = "__typed__"

    @Environment(AppState.self) private var state
    @Binding var target: Target
    @State private var typingProfile = false
    @State private var profileReloads = 0

    var body: some View {
        Picker("App", selection: appBinding) {
            ForEach(state.targetApps) { app in
                Label { Text(app.name) } icon: { Image(nsImage: state.catalog.icon(for: app.id)) }
                    .tag(app.id)
            }
            Divider()
            Text("Other App…").tag(Self.otherApp)
        }
        if state.catalog.supportsProfiles(target.app) {
            profilePicker
        }
    }

    @ViewBuilder private var profilePicker: some View {
        let _ = profileReloads  // Re-read the catalog after "Try Again".
        let profiles = state.catalog.profiles(for: target.app)
        let typing = typingProfile || target.profile.map { id in !profiles.contains { $0.id == id } } ?? false
        Picker("Profile", selection: profileBinding(typing: typing)) {
            Text("Last used").tag("")
            ForEach(profiles) { Text($0.name).tag($0.id) }
            Divider()
            Text("Profile Folder…").tag(Self.typedProfile)
        }
        if typing {
            TextField("Profile folder", text: typedProfileBinding, prompt: Text("Profile 1"))
            Text("The folder name, e.g. Default or Profile 1. In the browser, open chrome://version and look at the end of Profile Path.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        if profiles.isEmpty, state.catalog.profilesBlocked(for: target.app) {
            HStack {
                Text("macOS doesn't let Switchyard read \(state.catalog.name(for: target.app))'s profile names. Allow it to access data from other apps, or type the folder.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button("Try Again") {
                    state.catalog.reloadProfiles(for: target.app)
                    profileReloads += 1
                }
                .controlSize(.small)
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
                    typingProfile = false
                    target = Target(app: id)
                }
            }
        )
    }

    private func profileBinding(typing: Bool) -> Binding<String> {
        Binding(
            get: { typing ? Self.typedProfile : target.profile ?? "" },
            set: { id in
                typingProfile = id == Self.typedProfile
                if !typingProfile { target.profile = id.isEmpty ? nil : id }
            }
        )
    }

    private var typedProfileBinding: Binding<String> {
        Binding(
            get: { target.profile ?? "" },
            set: {
                let folder = $0.trimmingCharacters(in: .whitespaces)
                target.profile = folder.isEmpty ? nil : folder
            }
        )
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
