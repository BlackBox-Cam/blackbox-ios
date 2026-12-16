import SwiftUI

struct MainTabView: View {
    let container: DependencyContainer

    var body: some View {
        TabView {
            Tab("Home", systemImage: Icon.home.systemName) {
                HomeTabView(container: container)
                    .tabBarSurface()
            }

            Tab("History", systemImage: Icon.history.systemName) {
                HistoryTabView(container: container)
                    .tabBarSurface()
            }

            Tab("Clips", systemImage: Icon.clips.systemName) {
                ClipsTabView(container: container)
                    .tabBarSurface()
            }

            Tab("Settings", systemImage: Icon.settings.systemName) {
                SettingsTabView(container: container)
                    .tabBarSurface()
            }
        }
        .tint(Palette.accent)
        .background {
            SharePresenterView(shareService: container.shareService)
        }
        .task(id: container.appSettings.revision) {
            container.applySettings()
        }
    }
}
