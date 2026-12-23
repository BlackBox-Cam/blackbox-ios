import SwiftUI

struct MainTabView: View {
    private enum Destination: Hashable { case home, history, clips, settings }

    @Environment(\.scenePhase) private var scenePhase
    @State private var destination: Destination = .home
    @State private var routeToReuse: PlannedTrip?
    @State private var opensSavedRoutes = false
    @State private var keptClipsRequest = 0
    let container: DependencyContainer

    var body: some View {
        TabView(selection: $destination) {
            Tab("Home", systemImage: Icon.home.systemName, value: .home) {
                HomeTabView(container: container, routeToReuse: $routeToReuse, opensSavedRoutes: $opensSavedRoutes)
                    .tabBarSurface()
            }

            Tab("History", systemImage: Icon.history.systemName, value: .history) {
                HistoryTabView(container: container, onReuse: { plan in
                    routeToReuse = plan
                    destination = .home
                }, onSavedRoutes: {
                    opensSavedRoutes = true
                    destination = .home
                })
                    .tabBarSurface()
            }

            Tab("Clips", systemImage: Icon.clips.systemName, value: .clips) {
                ClipsTabView(container: container, keptClipsRequest: keptClipsRequest)
                    .tabBarSurface()
            }

            Tab("Settings", systemImage: Icon.settings.systemName, value: .settings) {
                SettingsTabView(container: container) {
                    keptClipsRequest += 1
                    destination = .clips
                }
                    .tabBarSurface()
            }
        }
        .onChange(of: container.plannedAutomation.pendingVideoPlan?.id) { _, id in
            if id != nil { destination = .home }
        }
        .tint(Palette.accent)
        .background {
            SharePresenterView(shareService: container.shareService)
        }
        .environment(\.tripExportActions, TripExportActions(
            makeFile: { [container] request in
                try await TripExportService(database: container.database).file(for: request)
            },
            share: { [container] url in
                try await container.shareService.share(preparedFile: url)
            }
        ))
        .task(id: container.locationService.authorizationStatus) {
            await container.plannedAutomation.restore()
        }
        .task {
            await container.plannedAutomation.watchScheduleRegions()
        }
        .task(id: container.plannedAutomation.scheduleRevision) {
            await container.plannedAutomation.reconcileScheduleRegions()
        }
        .task(id: ScheduleWatchKey(
            revision: container.plannedAutomation.scheduleRevision,
            authorization: container.locationService.authorizationStatus.rawValue
        )) {
            await container.plannedAutomation.watchScheduleLocations()
        }
        .task(id: ScheduleTimeKey(revision: container.plannedAutomation.armRevision, phase: scenePhase)) {
            await container.plannedAutomation.watchArmedStart()
        }
        .task(id: ScheduleTimeKey(revision: container.plannedAutomation.scheduleRevision, phase: scenePhase)) {
            await container.plannedAutomation.watchScheduleTimes()
        }
        .task(id: container.appSettings.revision) {
            container.applySettings()
        }
    }
}


private struct ScheduleWatchKey: Hashable {
    let revision: Int
    let authorization: Int32
}

private struct ScheduleTimeKey: Hashable {
    let revision: Int
    let phase: ScenePhase
}
