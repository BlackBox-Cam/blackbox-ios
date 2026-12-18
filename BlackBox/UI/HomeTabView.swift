import SwiftUI

struct HomeTabView: View {
    @State private var coordinator = RecordingCoordinator()
    @State private var shareErrorMessage: String?
    let container: DependencyContainer

    var body: some View {
        NavigationStack(path: $coordinator.path) {
            HomeView(
                viewModel: container.makeHomeViewModel(),
                settings: container.appSettings,
                sessionLibraryRefreshController: container.sessionLibraryRefreshController,
                onStartRecording: { coordinator.startSession() },
                onTrackDrive: {
                    container.trackingTrip.prepareNewDrive()
                    coordinator.showTrackingTrip()
                },
                onPlanDrive: { coordinator.showPlanner() },
                hasActiveTrackingDrive: container.trackingTrip.ownsDrive,
                onOpenLastSession: { sessionId in
                    coordinator.showSessionDetail(sessionId: sessionId)
                }
            )
                .task(id: container.plannedAutomation.pendingVideoPlan?.id) {
                    if let plan = await container.plannedAutomation.takeVideoRequest() {
                        coordinator.startPlannedTrip(plan, reason: .automatic)
                    }
                }
                .navigationDestination(for: RecordingDestination.self) { destination in
                    switch destination {
                    case .activeSession(let planID, let reason):
                        ActiveSessionView(
                            viewModel: container.makeActiveSessionViewModel(),
                            planID: planID,
                            startReason: reason,
                            onStopSession: { sessionId in
                                container.sessionLibraryRefreshController.invalidate()
                                coordinator.showSummary(sessionId: sessionId)
                            }
                        )
                    case .trackingTrip(let planID):
                        TrackingTripView(controller: container.trackingTrip, planID: planID) { sessionId in
                            container.sessionLibraryRefreshController.invalidate()
                            coordinator.showSummary(sessionId: sessionId)
                        }
                    case .plannedTrip:
                        PlannedTripView(viewModel: PlannedTripViewModel(database: container.database, automation: container.plannedAutomation, location: container.locationService)) { plan in
                            container.trackingTrip.prepareNewDrive()
                            coordinator.startPlannedTrip(plan)
                        }
                    case .sessionDetail(let sessionId):
                        SessionDetailView(
                            viewModel: container.makeSessionDetailViewModel(sessionId: sessionId),
                            onPlay: { id in
                                coordinator.showPlayer(sessionId: id)
                            },
                            onShare: { item in
                                coordinator.sheet = .shareConfirmation(item)
                            },
                            onMerge: { id in
                                coordinator.showMerge(sessionId: id)
                            },
                            onDelete: {
                                coordinator.popToRoot()
                            }
                        )
                    case .sessionSummary(let sessionId):
                        SessionSummaryView(
                            viewModel: container.makeSessionSummaryViewModel(sessionId: sessionId),
                            onPlay: {
                                coordinator.showPlayer(sessionId: sessionId)
                            },
                            onShare: { item in
                                coordinator.sheet = .shareConfirmation(item)
                            },
                            onDismiss: {
                                container.sessionLibraryRefreshController.invalidate()
                                coordinator.popToRoot()
                            }
                        )
                    case .videoPlayer(let sessionId):
                        VideoPlayerView(
                            viewModel: container.makeVideoPlayerViewModel(sessionId: sessionId),
                            onTrim: {
                                coordinator.showTrim(sessionId: sessionId)
                            },
                            onMerge: {
                                coordinator.showMerge(sessionId: sessionId)
                            },
                            onShare: { item in
                                coordinator.sheet = .shareConfirmation(item)
                            }
                        )
                    case .clipPlayer(let clipId, let mergeSummary):
                        VideoPlayerView(
                            viewModel: container.makeVideoPlayerViewModel(clipId: clipId),
                            onTrim: {
                                coordinator.showTrim(clipId: clipId)
                            },
                            onShare: { item in
                                coordinator.sheet = .shareConfirmation(item)
                            },
                            mergeSummary: mergeSummary,
                            onDeleted: {
                                coordinator.closeDeletedClip()
                            }
                        )
                    }
                }
        }
        .fullScreenCover(item: $coordinator.mergeFlow) { request in
            MergeFlowView(
                viewModel: container.makeMergeFlowViewModel(preselectedSessionId: request.preselectedSessionId),
                onClose: { coordinator.mergeFlow = nil },
                onOpenClip: { clipId, summary in
                    coordinator.showMergedClip(clipId: clipId, summary: summary)
                }
            )
        }
        .sheet(item: $coordinator.sheet) { sheet in
            switch sheet {
            case .trim(let sessionId):
                TrimView(
                    viewModel: container.makeTrimViewModel(sessionId: sessionId)
                )
            case .trimClip(let clipId):
                TrimView(
                    viewModel: container.makeTrimViewModel(clipId: clipId)
                )
            case .shareConfirmation(let item):
                ShareConfirmationView(
                    item: item,
                    thumbnailStore: container.thumbnailStore,
                    onShare: {
                        coordinator.dismissSheet()
                        Task {
                            do {
                                try await container.shareService.share(
                                    item: item,
                                    database: container.database,
                                    videoEditorService: container.videoEditorService
                                )
                            } catch {
                                shareErrorMessage = error.localizedDescription
                            }
                        }
                    },
                    onExport: {
                        coordinator.dismissSheet()
                        Task {
                            try? await container.shareService.exportToFiles(
                                item: item,
                                database: container.database,
                                videoEditorService: container.videoEditorService
                            )
                        }
                    },
                    onCancel: {
                        coordinator.dismissSheet()
                    }
                )
            }
        }
        .alert("Share Failed", isPresented: shareErrorIsPresented) {
            Button("OK", role: .cancel) {
                shareErrorMessage = nil
            }
        } message: {
            Text(shareErrorMessage ?? "")
        }
    }
}

private extension HomeTabView {
    var shareErrorIsPresented: Binding<Bool> {
        Binding(
            get: { shareErrorMessage != nil },
            set: { isPresented in
                if !isPresented {
                    shareErrorMessage = nil
                }
            }
        )
    }
}
