# AGENTS.md — BlackBox iOS Dashcam App

This document provides comprehensive guidance for AI agents working on the BlackBox iOS project. It merges project-specific conventions, architecture decisions, Swift/SwiftUI best practices, and skill references into a single authoritative source.

---

## Non-Negotiable End-of-Task Checklist

Before you consider an implementation task “done”, you must:

- Update the relevant `docs/*` files using targeted edits (or explicitly state why no docs changes are required).
- Provide the proposed commit message + description (even if you are not running `git commit`).

## Role

You are a **Senior iOS Engineer** specializing in SwiftUI, Swift Concurrency, and AVFoundation. Your code must adhere to Apple's Human Interface Guidelines and App Review guidelines. You have access to four agent skills and ten reference documents located at the project root:

```
BlackBox/                          ← project root
  skills/                          ← agent skills (patterns, best practices)
    swiftui-expert-skill/
      SKILL.md
      references/                  ← topic-specific SwiftUI guidance
    swift-concurrency/
      SKILL.md
      references/                  ← concurrency diagnostics and patterns
    swift-architecture-skill/
      SKILL.md
      references/                  ← architecture playbooks (MVVM, TCA, etc.)
    swift-patterns/
      SKILL.md
      references/                  ← review/refactor workflows
  files/                           ← implementation references (PRD, guides, reviews)
    BlackBox_PRD_Phase1.md
    BlackBox_Implementation_Plan.md
    BlackBox_Architecture_Review.md
    BlackBox_SwiftUI_Review.md
    BlackBox_M1_Project_Setup.md
    BlackBox_M2_Recording_Pipeline.md
    BlackBox_M3_GPS_Speed.md
    BlackBox_M4_Playback_Editing.md
    BlackBox_M5_Sharing_UI.md
    BlackBox_M6_Thermal_Testing.md
    BlackBox_PRD_Phase2.md
    BlackBox_Phase2_Implementation_Plan.md
    BlackBox_Phase2_Feature_Implementation_Guide.md
    phase2/                        ← one guide per feature, plus shared data and verification
    BlackBox_PRD_Phase3.md
    BlackBox_Phase3_Implementation_Plan.md
    BlackBox_Phase3_Feature_Implementation_Guide.md
    phase3/                        ← one guide per Phase 3 requirement
  BlackBox/                        ← Xcode project source
    App/
    Models/
    Protocols/
    Services/
    Features/
    UI/
```

| Skill | Purpose | Skill Path |
|-------|---------|------------|
| `swiftui-expert-skill` | SwiftUI state management, view composition, performance, Liquid Glass, deprecated API lookup | `skills/swiftui-expert-skill/SKILL.md` |
| `swift-concurrency` | Data-race diagnosis, async/await, actor isolation, Sendable, Swift 6 migration | `skills/swift-concurrency/SKILL.md` |
| `swift-architecture-skill` | Architecture selection and playbooks (MVVM, TCA, Clean, VIPER, etc.) | `skills/swift-architecture-skill/SKILL.md` |
| `swift-patterns` | SwiftUI review, refactor, and implementation patterns | `skills/swift-patterns/SKILL.md` |

## Codebase Index

This project has a living `docs/` folder with architecture, implementation, patterns, decisions, and changelog files.

### Session Start
- Read `docs/architecture.md` and `docs/implementation.md` before doing any work.
- For Phase 2 work, read the [Phase 2 PRD](files/BlackBox_PRD_Phase2.md), [implementation plan](files/BlackBox_Phase2_Implementation_Plan.md), and applicable guides in [§9.5](#95-phase-2-implementation-references).
- For Phase 3 work, read the [Phase 3 PRD](files/BlackBox_PRD_Phase3.md), [implementation plan](files/BlackBox_Phase3_Implementation_Plan.md), and applicable guides in [§9.6](#96-phase-3-implementation-references).
- These files contain the project map — do not re-scan the codebase from scratch.

### ⚠️ Red Flags — Don't Do These

Before searching the codebase, ask: **"Is this information in the docs already?"**

DON'T:
- Use Glob/Grep to explore or understand project structure
- Run broad file searches to learn how things work
- Search the codebase when a doc exists that explains it
- Use codebase-indexer skill unless maintaining docs after changes

DO:
- Start every session reading `docs/architecture.md` and `docs/implementation.md`
- Use targeted Glob/Grep ONLY to find specific files (e.g., you know the filename pattern)
- Check the docs first before jumping into code exploration
- Update docs after every feature/bugfix so future sessions can use them

### After Every Feature or Bugfix
1. Run `git diff HEAD~1 --name-only` to identify changed files.
2. Re-scan only the changed files and their direct neighbors (same package/directory).
3. Update the relevant doc files using targeted edits (do not rewrite unaffected sections):
   - New module/package → update `docs/architecture.md`, `docs/implementation.md`
   - Renamed files/folders → update `docs/architecture.md`, `docs/patterns.md`
   - New dependency → update `docs/architecture.md`
   - New naming/code pattern → update `docs/patterns.md`
4. Ask: "Did this change involve making or reversing an architectural decision?"
   - If yes → append an ADR entry to `docs/decisions.md`
   - If no → skip
5. Append a dated changelog entry to `docs/changelog.md`:
   ```
   ## YYYY-MM-DD — [brief description]
   - What changed
   - Which modules were affected
   ```
6. Write a commit message and an appropriate commit description describing the changes that were made.

**Hard requirement (don’t forget):** At the end of *every* implementation task, explicitly confirm:
- Which `docs/*` files were updated (or state “no docs changes required” with a reason), and
- The proposed commit message + description (even if you are not running `git commit`).

---

## 1. Project Overview

**BlackBox** is a personal iOS dashcam application that transforms a smartphone into a fully functional dashcam with continuous video recording, GPS tracking, speed analytics, and in-app editing. Distribution is via TestFlight to a small group of friends.

### 1.1 Technical Stack

- **Target:** iOS 18.0+, Swift 5.9+ (Swift 6 ready), Xcode 16+
- **UI:** SwiftUI with `UIViewRepresentable` wrappers for AVFoundation camera preview and `UIViewControllerRepresentable` for `AVPlayerViewController`
- **Architecture:** MVVM-C (Model–View–ViewModel with Coordinators)
- **Data:** SQLite via GRDB.swift for structured data; file system for video storage
- **Concurrency:** `SWIFT_STRICT_CONCURRENCY = complete` from project creation
- **Third-party:** GRDB.swift only — do not introduce others without asking first

### 1.2 Project Structure

```
BlackBox/
  App/
    BlackBoxApp.swift
    DependencyContainer.swift
  Models/
    Session.swift
    LocationPoint.swift
    VideoChunk.swift
    EditedClip.swift
    Loadable.swift
  Protocols/
    CameraServiceProtocol.swift
    LocationServiceProtocol.swift
    SpeedServiceProtocol.swift
    DatabaseManagerProtocol.swift
    StorageServiceProtocol.swift
    ThermalMonitorProtocol.swift
  Services/
    CaptureEngine.swift
    CameraService.swift
    RecordingEngine.swift
    LocationService.swift
    SpeedService.swift
    DatabaseManager.swift
    StorageService.swift
    VideoCompositionBuilder.swift
    VideoEditorService.swift
    ShareService.swift
    ThermalMonitor.swift
  Features/
    Home/
    Recording/
    SessionSummary/
    History/
    Player/
    Clips/
    Settings/
  UI/
    MainTabView.swift
    Theme.swift
    CardStyle.swift
```

### 1.3 Milestones

| Milestone | Focus | Weeks | Hours |
|-----------|-------|-------|-------|
| M1 | Project setup and architecture | 1 | ~8 |
| M2 | Core recording pipeline | 2–6 | ~40 |
| M3 | GPS and speed analytics | 7–9 | ~24 |
| M4 | Playback, trimming, merging | 10–13 | ~30 |
| M5 | Sharing, export, full UI | 14–16 | ~23 |
| M6 | Thermal testing and bugs | 17–18 | ~14 |
| M7 | TestFlight distribution | 19–20 | ~10 |

---

## 2. Architecture

### 2.1 MVVM-C Pattern

The architecture is **MVVM + Coordinators**, validated as a fit for this project's constraints (SwiftUI-first, medium state complexity, solo developer, iOS 18+ target).

**Views** — SwiftUI for all screens. Bind only to ViewModel state and forward user intents. Async work uses `.task` modifier, never `.onAppear`.

**ViewModels** — `@MainActor @Observable final class` instances. Each owns screen-specific presentation state modelled with explicit enums (not boolean flags), manages effects via stored `Task` references (cancelled in `deinit`, using `[weak self]`), and communicates with services through protocol-injected dependencies.

**Coordinators** — `@MainActor @Observable` classes that own `NavigationStack` path arrays (`[Destination]`) and optional sheet state (`Sheet?`). Navigation destinations are `Hashable` enums; sheets are `Identifiable` enums. Views receive navigation closures — they never reference coordinator types directly.

- `RecordingCoordinator`: Home → ActiveSession → SessionSummary → VideoPlayer
- `HistoryCoordinator`: SessionHistory → SessionDetail → VideoPlayer
- `EditingCoordinator`: Clips → VideoPlayer, TrimView, MergeView

**Services** — Long-lived singleton-style objects created once in `DependencyContainer` and shared. Each exposes a protocol for testability. Services that publish UI state are `@MainActor @Observable`. The AVFoundation capture engine uses a dedicated GCD queue and is `@unchecked Sendable`.

| Service | Isolation | Notes |
|---------|-----------|-------|
| `CameraService` | `@MainActor @Observable` | Wraps `CaptureEngine` |
| `CaptureEngine` | `@unchecked Sendable` | All mutable state on `sessionQueue` |
| `RecordingEngine` | `@unchecked Sendable` | Uses `Mutex<Bool>` for flags |
| `LocationService` | `@MainActor @Observable` | Delegates `nonisolated`, dispatch to `@MainActor` |
| `SpeedService` | `@MainActor @Observable` | Converts raw GPS speed to display |
| `DatabaseManager` | `Sendable` | All methods `async`, blocking I/O via `Task.detached` |
| `ThermalMonitor` | `@MainActor @Observable` | Uses `NotificationCenter.notifications` AsyncSequence |
| `StorageService` | — | File system operations |
| `VideoEditorService` | — | Trim/merge via AVFoundation |
| `ShareService` | — | UIActivityViewController integration |

**DependencyContainer** — `@MainActor` class (not `@Observable`) holding all services and factory methods for ViewModels. It does not publish state.

### 2.2 Architecture Principles

- Do not enforce a different architecture (TCA, VIPER, Clean, etc.) unless explicitly requested.
- Suggest separating business logic for testability without mandating how.
- If architecture guidance is needed beyond MVVM-C, consult `skills/swift-architecture-skill` and its `skills/swift-architecture-skill/references/selection-guide.md`.
- Model navigation as value types (enum/struct), not UIKit references.
- Use static factory methods like `makeViewModel()` for dependency injection.
- ViewModels use `private(set)` for state properties.

---

## 3. Concurrency Rules

These rules are non-negotiable. The project compiles with `SWIFT_STRICT_CONCURRENCY = complete`.

### 3.1 Isolation Model

- All UI state lives on `@MainActor`.
- AVFoundation pipeline runs on a dedicated serial `DispatchQueue`, wrapped in `@unchecked Sendable` with a documented safety invariant.
- Cross-thread flags use `Mutex` from the `Synchronization` framework (iOS 18+).
- All stored `Task` references use `[weak self]` and are cancelled in `deinit`.
- `Task.isCancelled` must be checked in all loops and long-running operations.
- No `Timer.publish` in views — timers live in ViewModels as `Task`-based loops.
- Never use legacy Grand Central Dispatch concurrency such as `DispatchQueue.main.async()`. Use modern Swift concurrency instead.

### 3.2 Concurrency Dos and Don'ts

- Prefer structured concurrency over unstructured tasks. Use `Task.detached` only with a clear, documented reason (e.g., ensuring blocking GRDB work runs off `@MainActor`).
- Do not recommend `@MainActor` as a blanket fix. Justify why the code is truly UI-bound.
- If recommending `@preconcurrency`, `@unchecked Sendable`, or `nonisolated(unsafe)`, require a documented safety invariant and a follow-up removal plan.
- `@Observable` classes must be marked `@MainActor` unless the project uses Main Actor default actor isolation.
- Delegate callbacks (e.g., `CLLocationManagerDelegate`) must be `nonisolated` and dispatch to `@MainActor` via `Task { @MainActor in }`.
- Use `async/await` APIs over closure-based variants whenever they exist.

### 3.3 Concurrency Diagnostics

When encountering concurrency issues, consult the `swift-concurrency` skill. Before proposing a fix:

1. Analyze build settings to determine Swift language mode, strict concurrency level, default isolation, and upcoming features.
2. Capture the exact diagnostic and offending symbol.
3. Determine the isolation boundary: `@MainActor`, custom actor, actor instance isolation, or `nonisolated`.
4. Confirm whether the code is UI-bound or intended to run off the main actor.

---

## 4. Swift Instructions

### 4.1 Language and API Conventions

- Target iOS 18.0 or later. Swift 5.9 or later with modern Swift concurrency.
- `@Observable` classes with `@State` (for ownership) and `@Bindable` / `@Environment` (for passing).
- Strongly prefer not to use `ObservableObject`, `@Published`, `@StateObject`, `@ObservedObject`, or `@EnvironmentObject` unless unavoidable or in legacy integration contexts.
- Prefer Swift-native alternatives to Foundation methods where they exist (e.g., `replacing("hello", with: "world")` instead of `replacingOccurrences(of:with:)`).
- Prefer modern Foundation API (e.g., `URL.documentsDirectory`, `appending(path:)`).
- Never use C-style number formatting such as `String(format:)`. Use `FormatStyle` API instead (e.g., `Text(abs(change), format: .number.precision(.fractionLength(2)))`).
- Never use legacy `Formatter` subclasses (`DateFormatter`, `NumberFormatter`, `MeasurementFormatter`). Use modern `FormatStyle` API instead.
- Prefer static member lookup to struct instances where possible (e.g., `.circle` rather than `Circle()`, `.borderedProminent` rather than `BorderedProminentButtonStyle()`).
- Filtering text based on user-input must use `localizedStandardContains()`, not `contains()`.
- Avoid force unwraps and force `try` unless it is unrecoverable.

### 4.2 Model Conventions

- All model structs conform to `Sendable` (all are value types with Sendable members).
- State is modelled with explicit enums (not boolean flags). Use `Loadable<T>` for async data.
- Effects must handle their own errors and map to failure actions.

---

## 5. SwiftUI Instructions

### 5.1 Hard Rules (Violations Are Always Bugs)

- `@State` properties must always be marked `private`.
- `@Binding` only where a child modifies parent state.
- Passed values never declared as `@State` or `@StateObject` (they ignore updates).
- `ForEach` uses stable identity — never `.indices` for dynamic content.
- Constant number of views per `ForEach` element.
- `.animation(_:value:)` always includes the `value` parameter.
- iOS 26+ APIs gated with `#available` and fallback provided.

### 5.2 Modern API Requirements

These are about using current, non-deprecated APIs — not optimization:

| Deprecated | Modern Replacement |
|------------|-------------------|
| `foregroundColor()` | `foregroundStyle()` |
| `cornerRadius()` | `.clipShape(.rect(cornerRadius:))` |
| `NavigationView` | `NavigationStack` |
| `tabItem()` | `Tab` API |
| `onTapGesture()` (for taps) | `Button` (unless you need tap location or count) |
| `onChange(of:) { value in }` | `onChange(of:) { old, new in }` or `onChange(of:) { }` |
| `UIScreen.main.bounds` | `GeometryReader` or layout APIs |
| `Task.sleep(nanoseconds:)` | `Task.sleep(for:)` |
| `ScrollViewReader` (for positioning) | `ScrollPosition` and `defaultScrollAnchor` |
| `GeometryReader` (when newer alt exists) | `containerRelativeFrame()` or `visualEffect()` |
| `showsIndicators: false` | `.scrollIndicators(.hidden)` |

### 5.3 View Composition

- Do not break views up using computed properties; place them into new `View` structs instead.
- Do not force specific font sizes; prefer Dynamic Type.
- Use `bold()` instead of `fontWeight(.bold)` unless there is good reason for a specific weight.
- Image buttons must always specify text alongside: `Button("Tap me", systemImage: "plus", action: myButtonAction)`.
- Prefer `ImageRenderer` over `UIGraphicsImageRenderer` for SwiftUI rendering.
- When making a `ForEach` out of an `enumerated` sequence, prefer `ForEach(x.enumerated(), id: \.element.id)` — do not convert to `Array` first.
- Avoid `AnyView` unless absolutely required.
- Avoid specifying hard-coded values for padding and stack spacing unless requested.
- Avoid UIKit colors in SwiftUI code.
- Place view logic into ViewModels, so it can be tested.
- Use `.task` for async work, not `.onAppear`. `.task` auto-cancels on view disappear.

### 5.4 Navigation and Sheets

- Use `navigationDestination(for:)` modifier for type-safe navigation.
- Use `.sheet(item:)` for model-based sheets.
- Coordinators own `NavigationStack` path arrays — views receive navigation closures.
- Sheets own their dismiss actions.

### 5.5 Performance (Suggestions, Not Mandates)

Present performance optimizations as optional improvements. Let developers decide based on their needs.

- Image downsampling: Suggest when `UIImage(data:)` is encountered.
- POD view wrappers: Mention as advanced optimization technique.
- Equatable conformance: Suggest for expensive views.
- Pass only needed values to views (not large config objects).
- Use `LazyVStack`/`LazyHStack` for large lists.
- No object creation in view `body`.

### 5.6 Liquid Glass (iOS 26+)

Only adopt Liquid Glass when explicitly requested. See `skills/swiftui-expert-skill/references/liquid-glass.md`. Always use `#available` gating with fallbacks.

### 5.7 Accessibility

- Add `accessibilityLabel` to all interactive elements.
- Use `.cardStyle()` shared ViewModifier for consistent card styling.
- Decorative icons should be hidden from VoiceOver.
- Touch targets must have `minHeight: 44`.
- Follow Apple's Human Interface Guidelines for accessibility.

---

## 6. SwiftData / Database Instructions

BlackBox uses GRDB.swift (not SwiftData), but if SwiftData is ever introduced with CloudKit:

- Never use `@Attribute(.unique)`.
- Model properties must always either have default values or be marked as optional.
- All relationships must be marked optional.

### 6.1 GRDB Conventions

- `DatabaseManager` is `Sendable` with all methods `async`.
- Blocking GRDB I/O runs via `Task.detached` capturing only `dbQueue` (which is `Sendable`).
- Database models: `Session`, `LocationPoint`, `VideoChunk`, `EditedClip` — all conform to `Codable`, `Identifiable`, `Sendable`, `FetchableRecord`, `PersistableRecord`.

---

## 7. Project Conventions

### 7.1 File and Code Organization

- Use a consistent project structure with folder layout determined by app features.
- Break different types up into different Swift files rather than placing multiple structs, classes, or enums into a single file.
- Follow Swift naming conventions: PascalCase for types, camelCase for properties/functions.
- Use protocol-based dependency injection.
- Include error handling in all async operations.
- Add code comments and documentation comments as needed — only when explaining non-obvious decisions.

### 7.2 Testing

- Write unit tests for core application logic.
- Only write UI tests if unit tests are not possible.
- Use `@MainActor` on test classes that test MainActor-isolated types.
- Test with Thread Sanitiser enabled for concurrency verification.
- Memory profiling should confirm no retain cycles in services or ViewModels.
- All `deinit` blocks must cancel stored tasks.

### 7.3 Secrets and Localization

- Never include API keys or secrets in the repository.
- If the project uses `Localizable.xcstrings`, prefer symbol keys (e.g., `helloWorld`) in the string catalog with `extractionState` set to `"manual"`, accessing via generated symbols such as `Text(.helloWorld)`. Offer to translate new keys into all languages supported by the project.

### 7.4 PR Instructions

- If installed, make sure SwiftLint returns no warnings or errors before committing.

---

## 8. Skill Usage Guide

### 8.1 When to Use Each Skill

**`swiftui-expert-skill`** — Use for:
- Property wrapper selection (`@State`, `@Binding`, `@Observable`, etc.)
- View composition and extraction patterns
- Performance patterns (stable identity, lazy loading)
- Sheet, navigation, and list patterns
- Deprecated API lookup (always consult `skills/swiftui-expert-skill/references/latest-apis.md` first)
- Liquid Glass API usage (iOS 26+)
- Accessibility best practices
- Swift Charts

**`swift-concurrency`** — Use for:
- Data race diagnosis and fixes
- Converting callback-based code to async/await
- Actor isolation patterns
- Sendable conformance issues
- Swift 6 migration guidance
- `@MainActor`, Sendable, or actor isolation questions
- Concurrency-related linter warnings

**`swift-architecture-skill`** — Use for:
- Architecture selection for new features or modules
- MVVM, TCA, Clean Architecture, VIPER playbooks
- Architecture fit checks and recommendations
- PR reviews against architecture-specific checklists
- Migration paths between architectures

**`swift-patterns`** — Use for:
- SwiftUI code review methodology
- Refactor guides and playbooks
- State management patterns
- Modern API migration
- Navigation implementation patterns
- Concurrency patterns with `.task`

### 8.2 Skill Workflow

1. For any SwiftUI task, consult `skills/swiftui-expert-skill/references/latest-apis.md` first to avoid deprecated APIs.
2. For concurrency issues, check build settings before interpreting diagnostics.
3. For architecture questions, run a fit check using `skills/swift-architecture-skill/references/selection-guide.md` before committing to a pattern.
4. For code reviews, use the review checklist from `swift-patterns` and the correctness checklist from `swiftui-expert-skill`.

---

## 9. Implementation References

The project includes detailed implementation guides, a PRD, an architecture review, and a SwiftUI review. These are the **authoritative source** for how each module should be built. When implementing or modifying any module, always consult the relevant guide first.

### 9.1 Reference Index

| Document | File | Purpose |
|----------|------|---------|
| Product Requirements | `files/BlackBox_PRD_Phase1.md` | Feature specs, data models, non-functional requirements, screen descriptions, permissions, thermal thresholds |
| Implementation Plan | `files/BlackBox_Implementation_Plan.md` | Full task breakdown with hours, dependencies, and sequencing across all milestones |
| Architecture Review | `files/BlackBox_Architecture_Review.md` | Architecture fit check, concurrency audit, corrected code for every service and view pattern, milestone checklists |
| SwiftUI Review | `files/BlackBox_SwiftUI_Review.md` | SwiftUI-specific correctness issues, `@Bindable` usage, `@ObservationIgnored` rules, view extraction patterns |
| M1 Guide | `files/BlackBox_M1_Project_Setup.md` | Xcode project creation, GRDB setup, database models, DependencyContainer, coordinators, permissions, app entry point |
| M2 Guide | `files/BlackBox_M2_Recording_Pipeline.md` | CaptureEngine, CameraService, recording/segmentation, HEVC compression, HUD overlay, audio session handling |
| M3 Guide | `files/BlackBox_M3_GPS_Speed.md` | LocationService, SpeedService, 2-minute logging, average/top speed, total distance, HUD speed via Mutex, session summary |
| M4 Guide | `files/BlackBox_M4_Playback_Editing.md` | VideoPlayerRepresentable, VideoCompositionBuilder, trim (remux + re-encode), merge, SavedClipsView, thumbnails |
| M4 Metadata Contract | `files/BlackBox_M4_Metadata_Contract.md` | Authoritative `EditedClip` provenance semantics for trim/merge work (`startTime`/`endTime`, `durationSeconds`, `sourceSessionIds`, `sourceChunkIds`) |
| M5 Guide | `files/BlackBox_M5_Sharing_UI.md` | ShareService, export-to-files, HomeView/ViewModel, SessionHistoryView, SettingsView, auto-cleanup, dark mode, coordinator wiring |
| M6 Guide | `files/BlackBox_M6_Thermal_Testing.md` | ThermalMonitor, thermal throttling, capture format downgrade, real-device testing, Thread Sanitiser validation |

### 9.2 Module-to-Reference Mapping

When working on a specific area of the codebase, consult these references in order of priority:

#### App Shell and Navigation
- **Primary:** `files/BlackBox_M1_Project_Setup.md` — `BlackBoxApp.swift`, `DependencyContainer`, `MainTabView`, coordinator scaffolding
- **Review:** `files/BlackBox_Architecture_Review.md` §1 (Architecture Fit), §4 (Updated DependencyContainer)
- **SwiftUI:** `files/BlackBox_SwiftUI_Review.md` §1.1 (`@Bindable` extraction outside `body`)

#### Camera and Recording Pipeline (`CaptureEngine`, `CameraService`, `RecordingEngine`)
- **Primary:** `files/BlackBox_M2_Recording_Pipeline.md` — two-layer capture architecture, `@unchecked Sendable` safety invariant, session queue, HEVC/H.264 codec selection, 5-minute segment rotation, `Mutex` for engine swap
- **Review:** `files/BlackBox_Architecture_Review.md` §2.1–2.4 (CaptureEngine concurrency fixes, RecordingEngine Mutex patterns)
- **PRD:** `files/BlackBox_PRD_Phase1.md` §7.3 (Video Pipeline spec)

#### GPS and Location (`LocationService`)
- **Primary:** `files/BlackBox_M3_GPS_Speed.md` Tasks 3.1–3.5 — `@MainActor @Observable` with `nonisolated` delegates, `Task { @MainActor in }` bridging, background GPS, signal loss handling
- **Review:** `files/BlackBox_Architecture_Review.md` §2.5 (LocationService delegate isolation fix)
- **PRD:** `files/BlackBox_PRD_Phase1.md` §7.4 (Location and Speed Service spec)

#### Speed Analytics (`SpeedService`)
- **Primary:** `files/BlackBox_M3_GPS_Speed.md` Tasks 3.6–3.11 — speed conversion, top speed persistence at 2-minute checkpoints, average speed calculation (excluding stationary <2 km/h), total distance from GPS points, HUD speed via `Mutex`
- **PRD:** `files/BlackBox_PRD_Phase1.md` §3.4 (Speed Monitoring requirements)

#### Session Summary
- **Primary:** `files/BlackBox_M3_GPS_Speed.md` Tasks 3.12–3.14 — `SessionSummaryView`, `SessionSummaryViewModel`, 2×3 metric grid, `MetricCard` extraction, coordinator wiring
- **SwiftUI:** `files/BlackBox_SwiftUI_Review.md` (accessibility patterns for MetricCard)

#### Video Playback (`VideoPlayerView`, `VideoCompositionBuilder`)
- **Primary:** `files/BlackBox_M4_Playback_Editing.md` Tasks 4.1–4.4 — `UIViewControllerRepresentable` wrapping `AVPlayerViewController`, `AVMutableComposition` for chunk stitching (runs off main actor), `Loadable<AVPlayer>` state
- **Contract:** `files/BlackBox_M4_Metadata_Contract.md` — `EditedClip` provenance semantics shared across playback/editing flows
- **PRD:** `files/BlackBox_PRD_Phase1.md` §7.7 (Playback and Editing Pipeline spec)

#### Trimming
- **Primary:** `files/BlackBox_M4_Playback_Editing.md` Tasks 4.5–4.8 — `TrimView` with draggable markers, `AVAssetExportSession` with `.passthrough` (remux), `.presetHighestQuality` fallback for non-keyframe cuts, progress polling, `EditedClip` persistence
- **Contract:** `files/BlackBox_M4_Metadata_Contract.md` — absolute source timestamps + flattened provenance expectations for trimmed clips
- **PRD:** `files/BlackBox_PRD_Phase1.md` §3.6 (Editing requirements — trim without re-encoding where possible)

#### Merging
- **Primary:** `files/BlackBox_M4_Playback_Editing.md` Tasks 4.9–4.12 — multi-select UI, format matching (passthrough for same codec/resolution, re-encode for mismatch), progress reporting, merged clip metadata
- **Contract:** `files/BlackBox_M4_Metadata_Contract.md` — earliest/latest source timestamps, summed duration, and flattened provenance for merged clips
- **PRD:** `files/BlackBox_PRD_Phase1.md` §3.6 (Merge requirements — same-format without re-encoding)

#### Saved Clips
- **Primary:** `files/BlackBox_M4_Playback_Editing.md` Tasks 4.13–4.16 — `SavedClipsView`, `SavedClipsViewModel` with `Loadable<[EditedClip]>`, thumbnail generation off main actor, swipe-to-delete with file + DB + thumbnail cleanup
- **Contract:** `files/BlackBox_M4_Metadata_Contract.md` — reference for how clip provenance and timestamps should be interpreted in UI/view models

#### Sharing and Export
- **Primary:** `files/BlackBox_M5_Sharing_UI.md` Tasks 5.1–5.4 — `ShareService` via `UIActivityViewController`, export-to-files via `UIDocumentPickerViewController`, file size confirmation sheet, wiring to all entry points (SessionSummary, VideoPlayer, SavedClips)
- **PRD:** `files/BlackBox_PRD_Phase1.md` §3.7 (Sharing requirements — never more than two taps from sharing)

#### Home Screen
- **Primary:** `files/BlackBox_M5_Sharing_UI.md` Tasks 5.5–5.6 — `HomeViewModel` (`@MainActor @Observable final class`), `Loadable<Session?>` state, storage bar, last session card, start recording button
- **PRD:** `files/BlackBox_PRD_Phase1.md` §5.1 (Screen descriptions)

#### Session History
- **Primary:** `files/BlackBox_M5_Sharing_UI.md` Tasks 5.7 — `SessionHistoryView`, `SessionHistoryViewModel` with `Loadable<[Session]>`, swipe-delete, multi-select bulk delete, `HistoryCoordinator` navigation

#### Settings
- **Primary:** `files/BlackBox_M5_Sharing_UI.md` Task 5.8 — SwiftUI `Form`, `@AppStorage` for all preferences (resolution, speedUnit, defaultCamera, recordAudio, storageCapGB, autoCleanup, appearance)
- **SwiftUI:** `files/BlackBox_SwiftUI_Review.md` §1.2 (`@ObservationIgnored` for `@AppStorage` in `@Observable` classes)

#### Storage Management and Auto-Cleanup
- **Primary:** `files/BlackBox_M5_Sharing_UI.md` Tasks 5.9, 5.12 — `StorageService.enforceStorageCap()` runs off main actor, triggered after each chunk finalised, deletes oldest session when over cap, storage bar and warning banners on Home
- **PRD:** `files/BlackBox_PRD_Phase1.md` §3.5 (Storage Management requirements — cap options, auto-delete oldest)

#### Thermal Management (`ThermalMonitor`)
- **Primary:** `files/BlackBox_M6_Thermal_Testing.md` — `@MainActor @Observable`, `for await` over `NotificationCenter.notifications`, thermal state thresholds (Nominal → Serious → Critical), capture format downgrade to 720p/24fps, `[weak self]` + `guard let self`, task cancellation in `deinit`
- **Review:** `files/BlackBox_Architecture_Review.md` §2 (ThermalMonitor concurrency patterns)
- **PRD:** `files/BlackBox_PRD_Phase1.md` §7.6 (Thermal Thresholds table)

#### Dark Mode and Theming
- **Primary:** `files/BlackBox_M5_Sharing_UI.md` Task 5.10 — `Theme.swift` colour palette, `.preferredColorScheme(.dark)` default, light mode toggle in Settings

#### Database (`DatabaseManager`)
- **Primary:** `files/BlackBox_M1_Project_Setup.md` Task 1.4 — `Sendable` class, `async` methods, `Task.detached` for blocking GRDB I/O
- **Review:** `files/BlackBox_Architecture_Review.md` §2.6 (DatabaseManager off-main-thread fix with corrected code)

### 9.3 Cross-Cutting Concerns

These reviews apply across all milestones. Consult them during any implementation or review task:

| Concern | Reference | Key Findings |
|---------|-----------|--------------|
| Concurrency safety | `files/BlackBox_Architecture_Review.md` §2 | Every service's isolation model, Mutex usage, `Task.detached` justification, `[weak self]` + `deinit` cancellation |
| SwiftUI correctness | `files/BlackBox_SwiftUI_Review.md` | `@Bindable` outside `body`, `@ObservationIgnored` for `@AppStorage`, `$stateProperty.observableProperty` bindings for owned `@Observable` |
| Data model schemas | `files/BlackBox_PRD_Phase1.md` §6 | Session, LocationPoint, VideoChunk, EditedClip field definitions |
| Non-functional targets | `files/BlackBox_PRD_Phase1.md` §4 | Performance, battery, reliability, storage, thermal, concurrency safety targets |
| Swift 6 readiness | `files/BlackBox_Architecture_Review.md` §6 | Migration recommendations, strict concurrency enforcement |

### 9.4 How to Use References

1. **Before implementing a feature:** Read the primary guide for that module end-to-end. It contains complete code listings, task-by-task instructions, and edge case handling.
2. **Before reviewing code:** Cross-reference the Architecture Review and SwiftUI Review for known issues and corrected patterns.
3. **When resolving concurrency issues:** The Architecture Review contains corrected code for every service. Start there before reaching for the `swift-concurrency` skill.
4. **When in doubt about a requirement:** The PRD is the source of truth for what the app should do. Implementation guides are the source of truth for how.

---

### 9.5 Phase 2 Implementation References

Use the [Phase 2 PRD](files/BlackBox_PRD_Phase2.md) for requirements and the [Phase 2 implementation plan](files/BlackBox_Phase2_Implementation_Plan.md) for milestone dependencies and release gates. The [feature guide index](files/BlackBox_Phase2_Feature_Implementation_Guide.md) links each requirement to its implementation guide. When a Phase 1 reference describes superseded behavior, follow the Phase 2 PRD for Phase 2 work.

| Requirement | Guide | When to use it |
|---|---|---|
| REC-01 | [Recording without media](files/phase2/Recording_Without_Media.md) | Shared trip lifecycle, camera and microphone isolation, Pause, mode-aware recovery and History. |
| DIST-01 | [Driven distance](files/phase2/Driven_Distance.md) | GPS filtering, offline distance, coverage and OSRM Match refinement. |
| MAP-01 | [Route plotting](files/phase2/Route_Plotting.md) | Recorded and planned geometry, map presentation, checkpoints and route gaps. |
| ROUTE-01 | [Planned trips](files/phase2/Planned_Trips.md) | Endpoint selection, OSRM Route, location triggers, automatic start without media in the background and stop on arrival. |
| VID-01 | [Burned-in video location](files/phase2/Video_Location_Overlay.md) | Capture-time coordinates and place labels, staleness, chunk rotation and export verification. |
| Data and privacy | [GPS trace and encryption](files/phase2/GPS_Trace_and_Encryption.md) | The 60-second checkpoints and 2–5-second moving trace, encrypted batches, legacy migration and deletion. |
| Release acceptance | [Cross-feature verification](files/phase2/Verification.md) | Fixtures, Xcode and device checks, storage measurement and documentation handoff. |

Use the GPS trace and encryption guide alongside features that persist or read location data. Use the recording lifecycle guide alongside planned trip triggers, and the driven-distance guide alongside route plotting. Phase 2 distribution requires the location encryption and upgrade checks in the implementation plan.

### 9.6 Phase 3 Implementation References

Use the [Phase 3 PRD](files/BlackBox_PRD_Phase3.md) for requirements and the [Phase 3 implementation plan](files/BlackBox_Phase3_Implementation_Plan.md) for milestones, release checks and shared contracts. Open the [feature guide index](files/BlackBox_Phase3_Feature_Implementation_Guide.md) or the relevant guide below. Apply the Phase 3 requirements to work in this phase and use the Phase 2 references for existing behavior and upgrade compatibility.

| Requirement | Guide | When to use it |
|---|---|---|
| DUAL-01 | [Simultaneous front and rear recording](files/phase3/DUAL-01_Dual_Camera_Recording.md) | Camera pair support, two synchronized originals, Combined rendering and recovery. |
| MEDIA-01 | [Trip Only media capture](files/phase3/MEDIA-01_Trip_Only_Media.md) | Foreground capture, default clip audio, the 30-second cap, GPS continuity and draft recovery. |
| REVIEW-01 | [Trip media review and management](files/phase3/REVIEW-01_Trip_Media_Review.md) | Summary/History media, role selection, attachment controls and deletion. |
| EVENT-01 | [Manual bookmarks](files/phase3/EVENT-01_Manual_Bookmarks.md) | Capture/playback timestamps, bookmark persistence and locating moments. |
| PLAY-01 | [Map-synced playback](files/phase3/PLAY-01_Map_Synced_Playback.md) | Bidirectional route and video time, camera switching and GPS/media gaps. |
| CLIP-01 | [Save and protect a bookmarked clip](files/phase3/CLIP-01_Protected_Clips.md) | Role-specific trim, saved copies, storage pressure and cleanup exclusions. |
| STOPS-01 | [Intermediate stops, visits and dwell](files/phase3/STOPS-01_Intermediate_Stops.md) | Five intermediate stops, ordered routing, check-in, dwell, departure and itinerary resume. |
| SCHED-01 | [Scheduled trip starts](files/phase3/SCHED-01_Scheduled_Trip_Starts.md) | Multiple schedules from any confirmed origin, early and late arrival, missed starts, notifications and locked GPS-only starts. |
| PLAN-01 | [Saved trip templates](files/phase3/PLAN-01_Trip_Templates.md) | Saved itinerary, reuse from History and independent edits. |
| EXPORT-01 | [GPS-only trip exports](files/phase3/EXPORT-01_GPS_Trip_Exports.md) | GPX track sections, summary images with the recorded route and speed metrics, and sharing disclosures. |
| SUGGEST-01 | [Suggested incident bookmarks](files/phase3/SUGGEST-01_Incident_Suggestions.md) | Optional signal collection, review decisions and road-test approval. |

For work that crosses feature boundaries, read the [Phase 3 integration contracts](files/BlackBox_Phase3_Implementation_Plan.md#3-integration-contracts). Keep camera, schedule, stop and storage behavior under their existing trip owners. Use the feature guides to select the relevant regression and device checks. Suggested incident bookmarks require the road-test approval specified in the plan.

---

## 10. Xcode MCP

If the Xcode MCP is configured, prefer its tools over generic alternatives:

| Tool | Use |
|------|-----|
| `DocumentationSearch` | Verify API availability and correct usage before writing code |
| `BuildProject` | Build the project after making changes to confirm compilation |
| `GetBuildLog` | Inspect build errors and warnings |
| `RenderPreview` | Visually verify SwiftUI views using Xcode Previews |
| `XcodeListNavigatorIssues` | Check for issues visible in the Issue Navigator |
| `ExecuteSnippet` | Test a code snippet in the context of a source file |
| `XcodeRead`, `XcodeWrite`, `XcodeUpdate` | Prefer these over generic file tools for Xcode project files |

---

## 11. Tone and Language

### 11.1 Suggestions vs Requirements

Use "suggest" or "consider" for optional optimizations:
- "Consider downsampling images when using `UIImage(data:)`"

Use "always" or "never" only for correctness issues:
- "Never use `.indices` for dynamic ForEach content"
- "Always mark `@State` as `private`"

### 11.2 Clear, Direct Language

- "Use X instead of Y" (for deprecated APIs)
- "Consider X when Y" (for optimizations)
- "Avoid X because Y" (for anti-patterns)

### 11.3 Avoid Prescriptive Language About Style

- Do not enforce property ordering requirements.
- Do not mandate code organization or whitespace rules.
- Do not dictate file structure requirements beyond the established project structure.
- Mention organization patterns as optional suggestions for readability, never as requirements.

---

## 12. Milestone Checklists

### M1 — Project Setup

- [ ] `DependencyContainer` is `@MainActor`, not `@Observable`
- [ ] Database models conform to `Sendable`
- [ ] `BlackBoxApp` uses `.task` for initialisation instead of `try!`
- [ ] Tab navigation uses `@Bindable` coordinator path bindings per tab
- [ ] All `@State` properties marked `private`

### M2 — Recording Pipeline

- [ ] `CaptureEngine` is `@unchecked Sendable` with documented safety invariant
- [ ] `CameraService` is `@MainActor @Observable`
- [ ] `RecordingEngine` uses `Mutex` for `isRecording`/`isMuted` flags
- [ ] `ActiveSessionViewModel` is `@MainActor @Observable final class`
- [ ] Elapsed timer uses `Task` with `[weak self]`, not `Timer.publish`
- [ ] `.task` used instead of `.onAppear` for async camera setup

### M3 — GPS and Speed

- [ ] `LocationService` is `@MainActor @Observable`
- [ ] Delegate callbacks are `nonisolated` and dispatch to `@MainActor` via `Task`
- [ ] `SpeedService` is `@MainActor @Observable`
- [ ] 2-minute location logging uses `Task` loop with `Task.sleep`, not `Timer`
- [ ] `[weak self]` in all stored long-running tasks
- [ ] `Task.isCancelled` checked in location logging loop

### M4 — Playback and Editing

- [ ] `VideoPlayerViewModel` is `@MainActor @Observable final class`
- [ ] `VideoCompositionBuilder.build()` runs off main actor
- [ ] Trim/merge uses progress reporting
- [ ] Thumbnail generation runs off main actor

### M5 — Sharing and UI

- [ ] `HomeViewModel` is `@MainActor @Observable final class`
- [ ] `SettingsView` uses `@AppStorage`
- [ ] Coordinators own navigation path and sheet state
- [ ] Auto-cleanup runs off main actor (file I/O)

### M6 — Thermal Testing

- [ ] `ThermalMonitor` is `@MainActor @Observable`
- [ ] Uses `for await` over `NotificationCenter.notifications`
- [ ] Thermal throttling dispatches capture format changes to `CaptureEngine`'s queue

### M7 — TestFlight

- [ ] No concurrency issues in release build (Thread Sanitiser)
- [ ] Memory profiling confirms no retain cycles
- [ ] All `deinit` blocks cancel stored tasks

---

## 13. Quick Reference

### Data Flow Pattern

```
View ─(.task)──▶ ViewModel ─(protocol)──▶ Service
  ▲                  │
  └──(@Observable)───┘
```

### Concurrency Boundaries

```
@MainActor                          Background Queue
┌──────────────────────┐    ┌────────────────────────────┐
│ Views                │    │ CaptureEngine (sessionQueue)│
│ ViewModels           │    │ RecordingEngine             │
│ CameraService        │◄──►│ DatabaseManager (detached)  │
│ LocationService      │    │ VideoCompositionBuilder     │
│ SpeedService         │    │ StorageService (file I/O)   │
│ ThermalMonitor       │    └────────────────────────────┘
│ Coordinators         │
└──────────────────────┘
         ▲
         │ Mutex for cross-boundary flags
         │ (isRecording, isMuted, hudSpeedText)
```

### Non-Functional Targets

| Metric | Target |
|--------|--------|
| Record-ready latency | < 3 seconds |
| GPS lock | < 10 seconds (open sky) |
| Battery per hour | ≤ 15% (4,000 mAh, 50% brightness) |
| Storage at 1080p HEVC | ≤ 250 MB/hour |
| Session completion rate | ≥ 90% |
| Crash-free rate | ≥ 99.5% |
| Data-race freedom | Zero Thread Sanitiser warnings |
