internal import AVFoundation
import CoreLocation
import SwiftUI

struct HomeTabView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var coordinator = RecordingCoordinator()
    @State private var shareErrorMessage: String?
    @State private var confirmsVideoLocation = false
    @State private var videoPlanToStart: PlannedTrip?
    @State private var videoStartUsesDualCamera = false
    @State private var noticeHeight: CGFloat = 520
    @State private var showsLocationPrimer = false
    @State private var primerPlan: PlannedTrip?
    @State private var accessOff: AccessOffDialog.Kind?
    @AppStorage("hasAcknowledgedVideoLocation") private var hasAcknowledgedVideoLocation = false
    @State private var planner: PlannedTripViewModel
    @Binding private var routeToReuse: PlannedTrip?
    @Binding private var opensSavedRoutes: Bool
    let container: DependencyContainer

    init(container: DependencyContainer, routeToReuse: Binding<PlannedTrip?>, opensSavedRoutes: Binding<Bool> = .constant(false)) {
        _routeToReuse = routeToReuse
        _opensSavedRoutes = opensSavedRoutes
        self.container = container
        _planner = State(initialValue: PlannedTripViewModel(
            database: container.database,
            automation: container.plannedAutomation,
            location: container.locationService
        ))
    }

    var body: some View {
        NavigationStack(path: $coordinator.path) {
            HomeView(
                viewModel: container.makeHomeViewModel(),
                settings: container.appSettings,
                sessionLibraryRefreshController: container.sessionLibraryRefreshController,
                onStartRecording: { requestVideoStart(dualCamera: $0) },
                onTrackDrive: { startTripOnly() },
                onPlanDrive: {
                    // Always a fresh plan, so an armed or scheduled trip is never changed by it.
                    planner.planAnother()
                    coordinator.showPlanner()
                },
                tracking: container.trackingTrip,
                planner: planner,
                onStartPlan: startPlan,
                onEditPlan: { plan in
                    if planner.beginEditing(plan) { coordinator.showPlanner() }
                },
                onEditSchedule: { schedule in
                    planner.editSchedule(schedule)
                    coordinator.showPlanner()
                },
                onOpenLastSession: { sessionId in
                    coordinator.showSessionDetail(sessionId: sessionId)
                }
            )
                .task(id: coordinator.path.isEmpty && !container.trackingTrip.ownsDrive) {
                    if coordinator.path.isEmpty, !container.trackingTrip.ownsDrive { await planner.load() }
                }
                .task(id: container.plannedAutomation.pendingVideoPlan?.id) {
                    if let plan = await container.plannedAutomation.takeVideoRequest() {
                        coordinator.startPlannedTrip(plan, reason: .automatic)
                    }
                }
                .navigationDestination(for: RecordingDestination.self) { destination in
                    switch destination {
                    case .activeSession(let planID, let reason, let dualCamera):
                        ActiveSessionView(
                            viewModel: container.makeActiveSessionViewModel(dualCamera: dualCamera),
                            planID: planID,
                            startReason: reason,
                            onStopSession: { sessionId in
                                container.sessionLibraryRefreshController.invalidate()
                                coordinator.showSummary(sessionId: sessionId)
                            }
                        )
                    case .trackingTrip(let planID):
                        TrackingTripView(
                            controller: container.trackingTrip, planID: planID,
                            attachmentStore: TripAttachmentStore(database: container.database, storage: container.storageService)
                        ) { sessionId in
                            container.sessionLibraryRefreshController.invalidate()
                            coordinator.showSummary(sessionId: sessionId)
                        }
                    case .plannedTrip:
                        PlannedTripView(viewModel: planner, onStart: startPlan)
                    case .sessionDetail(let sessionId):
                        SessionDetailView(
                            viewModel: container.makeSessionDetailViewModel(sessionId: sessionId),
                            onPlay: { id in
                                coordinator.showPlayer(sessionId: id)
                            },
                            onPlayView: { role in
                                coordinator.showPlayer(sessionId: sessionId, role: role)
                            },
                            onBookmark: { time in
                                coordinator.showPlayer(sessionId: sessionId, bookmarkTime: time)
                            },
                            onSaveClip: { bookmark, role in
                                coordinator.showTrim(sessionId: sessionId, role: role, bookmarkTime: bookmark.timestamp)
                            },
                            onPlayFrom: { time, role in
                                coordinator.showPlayer(sessionId: sessionId, bookmarkTime: time, role: role)
                            },
                            onShare: { item in
                                coordinator.sheet = .shareConfirmation(item)
                            },
                            onMerge: { id in
                                coordinator.showMerge(sessionId: id)
                            },
                            onDelete: {
                                coordinator.popToRoot()
                            },
                            onReuse: openReusedRoute
                        )
                    case .sessionSummary(let sessionId):
                        SessionSummaryView(
                            viewModel: container.makeSessionSummaryViewModel(sessionId: sessionId),
                            onPlay: {
                                coordinator.showPlayer(sessionId: sessionId)
                            },
                            onPlayView: { role in
                                coordinator.showPlayer(sessionId: sessionId, role: role)
                            },
                            onSaveClip: { bookmark, role in
                                coordinator.showTrim(sessionId: sessionId, role: role, bookmarkTime: bookmark.timestamp)
                            },
                            onBookmark: { time in
                                coordinator.showPlayer(sessionId: sessionId, bookmarkTime: time)
                            },
                            onShare: { item in
                                coordinator.sheet = .shareConfirmation(item)
                            },
                            onDismiss: {
                                container.sessionLibraryRefreshController.invalidate()
                                coordinator.popToRoot()
                            }
                        )
                    case .videoPlayer(let sessionId, let bookmarkTime, let role):
                        VideoPlayerView(
                            viewModel: container.makeVideoPlayerViewModel(sessionId: sessionId, bookmarkTime: bookmarkTime, role: role),
                            onTrimCamera: { role, bookmarkTime in
                                coordinator.showTrim(sessionId: sessionId, role: role, bookmarkTime: bookmarkTime)
                            },
                            onMerge: {
                                coordinator.showMerge(sessionId: sessionId)
                            },
                            onShare: { item in
                                coordinator.sheet = .shareConfirmation(item)
                            }
                        )
                    case .clipPlayer(let clipId, let mergeSummary, let justSaved):
                        VideoPlayerView(
                            viewModel: container.makeVideoPlayerViewModel(clipId: clipId),
                            onTrim: {
                                coordinator.showTrim(clipId: clipId)
                            },
                            onShare: { item in
                                coordinator.sheet = .shareConfirmation(item)
                            },
                            mergeSummary: mergeSummary,
                            justSaved: justSaved,
                            onDeleted: {
                                coordinator.closeDeletedClip()
                            }
                        )
                    }
                }
        }
        .task(id: scenePhase) {
            guard scenePhase == .active, let recovered = container.recoveredVideoTrip else { return }
            coordinator.startSession(dualCamera: recovered.session.usesDualCamera == true)
        }
        .task(id: opensSavedRoutes) {
            guard opensSavedRoutes else { return }
            opensSavedRoutes = false
            guard !container.trackingTrip.ownsDrive else { return }
            planner.requestsSavedRoutes = true
            if !coordinator.path.contains(.plannedTrip) { coordinator.showPlanner() }
        }
        .task(id: routeToReuse?.id) {
            guard let plan = routeToReuse else { return }
            openReusedRoute(plan)
            routeToReuse = nil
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
        .overlay {
            if let accessOff {
                ZStack {
                    Palette.scrim
                        .ignoresSafeArea()
                        .onTapGesture { self.accessOff = nil }
                        .accessibilityHidden(true)
                    AccessOffDialog(
                        kind: accessOff,
                        onRecordTripOnly: {
                            self.accessOff = nil
                            startTripOnly()
                        },
                        onDismiss: { self.accessOff = nil }
                    )
                }
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: accessOff)
        .sheet(item: $coordinator.sheet) { sheet in
            switch sheet {
            case .trim(let sessionId, let role, let bookmarkTime):
                TrimView(
                    viewModel: container.makeTrimViewModel(sessionId: sessionId, role: role, bookmarkTime: bookmarkTime),
                    onSavedBookmark: { coordinator.showSavedBookmarkClip(id: $0) }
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
                            do {
                                try await container.shareService.exportToFiles(
                                    item: item,
                                    database: container.database,
                                    videoEditorService: container.videoEditorService
                                )
                            } catch {
                                shareErrorMessage = error.localizedDescription
                            }
                        }
                    },
                    onCancel: {
                        coordinator.dismissSheet()
                    }
                )
            }
        }
        .sheet(isPresented: $confirmsVideoLocation, onDismiss: { videoPlanToStart = nil }) {
            LocationOnVideoNotice(
                onStartRecording: {
                    hasAcknowledgedVideoLocation = true
                    let plan = videoPlanToStart
                    confirmsVideoLocation = false
                    requestVideoStart(plan, dualCamera: videoStartUsesDualCamera)
                },
                onRecordTripOnly: {
                    hasAcknowledgedVideoLocation = true
                    confirmsVideoLocation = false
                    startTripOnly()
                }
            )
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { noticeHeight = $0 }
            .presentationDetents([.height(noticeHeight)])
            .presentationDragIndicator(.visible)
            .presentationCornerRadius(Radius.xxl)
            .presentationBackground(Palette.surfaceRaised)
        }
        .fullScreenCover(isPresented: $showsLocationPrimer, onDismiss: { primerPlan = nil }) {
            LocationPermissionPrimer(
                onContinue: {
                    let plan = primerPlan
                    showsLocationPrimer = false
                    container.locationService.requestPermission()
                    beginTrip(plan, afterPrimer: true)
                },
                onNotNow: { showsLocationPrimer = false }
            )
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
    func openReusedRoute(_ plan: PlannedTrip) {
        planner.reuse(plan)
        coordinator.showPlanner()
    }

    func startPlan(_ plan: PlannedTrip) {
        container.trackingTrip.prepareNewDrive()
        if plan.requestedMode == .video {
            requestVideoStart(plan)
        } else {
            beginTrip(plan)
        }
    }

    func startTripOnly() {
        if container.trackingTrip.ownsDrive {
            coordinator.showTrackingTrip()
        } else {
            beginTrip(nil)
        }
    }

    /// Every way into a trip without video. With location off it can't record anything, so say
    /// so first; if location was never asked for, explain it before iOS asks.
    func beginTrip(_ plan: PlannedTrip?, afterPrimer: Bool = false) {
        guard !locationIsOff else {
            accessOff = .location
            return
        }
        guard afterPrimer || container.locationService.authorizationStatus != .notDetermined else {
            primerPlan = plan
            showsLocationPrimer = true
            return
        }
        container.trackingTrip.prepareNewDrive()
        if let plan {
            coordinator.startPlannedTrip(plan)
        } else {
            coordinator.showTrackingTrip()
        }
    }

    func requestVideoStart(_ plan: PlannedTrip? = nil, dualCamera: Bool = false) {
        guard !cameraIsOff else {
            accessOff = .camera
            return
        }
        guard hasAcknowledgedVideoLocation || !container.appSettings.showsLocationOnVideo else {
            videoPlanToStart = plan
            videoStartUsesDualCamera = dualCamera
            confirmsVideoLocation = true
            return
        }
        if let plan {
            coordinator.startPlannedTrip(plan)
        } else {
            coordinator.startSession(dualCamera: dualCamera)
        }
    }

    /// Denied or restricted: only Settings can change it. Not yet asked counts as on, so the system can ask.
    var cameraIsOff: Bool {
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        return status == .denied || status == .restricted
    }

    var locationIsOff: Bool {
        let status = container.locationService.authorizationStatus
        return status == .denied || status == .restricted
    }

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
