import SwiftUI

struct MainTabView: View {
    let container: DependencyContainer

    var body: some View {
        TabView {
            Tab("Home", systemImage: "house.fill") {
                HomeTabView(container: container)
            }

            Tab("History", systemImage: "clock.fill") {
                HistoryTabView(container: container)
            }

            Tab("Clips", systemImage: "film.stack.fill") {
                ClipsTabView(container: container)
            }

            Tab("Settings", systemImage: "gearshape.fill") {
                SettingsTabView()
            }
        }
        .tint(AppTheme.accentColor)
        .background {
            SharePresenterView(shareService: container.shareService)
        }
        .task(id: container.appSettings.revision) {
            container.applySettings()
        }
    }
}
