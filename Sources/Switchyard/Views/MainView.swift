import SwiftUI

struct MainView: View {
    @Environment(AppState.self) private var state

    var body: some View {
        VStack(spacing: 0) {
            if let error = state.configError {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                    .background(.red)
            }
            TabView {
                HistoryView()
                    .tabItem { Label("History", systemImage: "clock") }
                RulesView()
                    .tabItem { Label("Rules", systemImage: "arrow.triangle.branch") }
                SettingsView()
                    .tabItem { Label("Settings", systemImage: "gearshape") }
            }
            .padding()
        }
        .frame(minWidth: 860, minHeight: 540)
    }
}
