# BlackBox — SwiftUI Expert Skill Review

## Review Summary

This review applies the SwiftUI Expert Skill to the BlackBox dashcam project (M1–M6), following the AGENTS.md guidelines: SwiftUI-specific findings only, correctness issues flagged as hard rules, and performance/accessibility improvements presented as suggestions. No architectural mandates, no formatting rules, no tool instructions.

---

## 1. Correctness Issues (Hard Rules)

These are bugs or violations that should always be fixed.

### 1.1 Extract `@Bindable` Outside `body` (M1, M5)

In `HomeTab` and the History tab, `@Bindable var coordinator` is declared inside `body`. While this works, it is recreated on every view evaluation. Declare it at the view level or use `@Bindable` as a stored property.

**M1 — MainTabView.swift (HomeTab)**

```swift
// Current — @Bindable redeclared on every body evaluation
struct HomeTab: View {
    @State private var coordinator = RecordingCoordinator()
    let container: DependencyContainer

    var body: some View {
        @Bindable var coordinator = coordinator  // ← inside body

        NavigationStack(path: $coordinator.path) {
            // ...
        }
    }
}

// Corrected — use $coordinator.path directly since @State
// already provides bindings for @Observable objects
struct HomeTab: View {
    @State private var coordinator = RecordingCoordinator()
    let container: DependencyContainer

    var body: some View {
        NavigationStack(path: $coordinator.path) {
            HomeView(onStartRecording: { coordinator.startSession() })
                .navigationDestination(for: RecordingDestination.self) { dest in
                    // ...
                }
        }
    }
}
```

**Why:** When the view *owns* an `@Observable` object via `@State`, you get bindings directly through `$stateProperty.observableProperty`. `@Bindable` is only needed when the observable is *injected* (not owned). The same fix applies to `historyCoordinator` in the History tab (M5).

### 1.2 Missing `@ObservationIgnored` for `@AppStorage` in `@Observable` Classes

If any `@Observable` ViewModel uses `@AppStorage` internally (e.g., reading `storageCapGB` or `appearance`), the property wrapper conflicts with the `@Observable` macro and causes a compiler error.

**If `@AppStorage` is used inside any `@Observable` class**, always add `@ObservationIgnored`:

```swift
@MainActor
@Observable
final class SomeViewModel {
    // WRONG — compiler error: property wrapper conflicts with @Observable
    // @AppStorage("storageCapGB") var storageCap = 10

    // CORRECT
    @ObservationIgnored @AppStorage("storageCapGB") var storageCap = 10
}
```

The current BlackBox code reads `UserDefaults.standard.integer(forKey:)` directly in ViewModels (e.g., `HomeViewModel.storageCapGB`), which avoids this issue. But if you refactor to use `@AppStorage` for reactivity, remember this rule.

### 1.3 `Loadable<AVPlayer>` Requires `AVPlayer` to be `Equatable` (M4)

`Loadable<Value>` requires `Value: Equatable`. `AVPlayer` does not conform to `Equatable`. This will cause a compiler error.

**M4 — VideoPlayerViewModel.swift**

```swift
// Current — won't compile
private(set) var playerState: Loadable<AVPlayer> = .idle

// Fix Option A — use Loadable<AVPlayerItem> and create player separately
private(set) var playerItemState: Loadable<AVPlayerItem> = .idle
private(set) var player: AVPlayer?

// Fix Option B — make a thin Equatable wrapper
struct PlayerHandle: Equatable {
    let player: AVPlayer
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.player === rhs.player
    }
}
private(set) var playerState: Loadable<PlayerHandle> = .idle

// Fix Option C — relax the Equatable constraint on Loadable
// Change `enum Loadable<Value: Equatable>` to `enum Loadable<Value>`
// and add Equatable conformance conditionally:
enum Loadable<Value> {
    case idle, loading, loaded(Value), failed(String)
}
extension Loadable: Equatable where Value: Equatable {}
```

Option C is the most flexible — it lets you use `Loadable` with any type while preserving `Equatable` where available.

### 1.4 `ActiveSessionView` — Camera Double-Tap Uses Correct API

The double-tap gesture on the camera preview correctly uses `.onTapGesture(count: 2)`, which is appropriate here because you need the tap count. Per the latest APIs reference: "Use `onTapGesture` only when you need location or count." This is correct as-is.

---

## 2. Deprecated API Check

The project targets iOS 18+ and already uses modern APIs throughout. No deprecated SwiftUI APIs were found:

| Pattern Used | Status |
|---|---|
| `Tab("...", systemImage:)` (iOS 18+) | ✅ Correct |
| `NavigationStack` with value-based links | ✅ Correct |
| `.navigationTitle(_:)` | ✅ Correct |
| `.foregroundStyle(_:)` | ✅ Correct |
| `.clipShape(.rect(cornerRadius:))` and `.clipShape(Circle())` | ✅ Correct |
| `.alert(_:isPresented:actions:)` | ✅ Correct |
| `.confirmationDialog` (not `.actionSheet`) | ✅ Correct |
| `@Observable` + `@State` (not `ObservableObject`) | ✅ Correct |
| `ContentUnavailableView` | ✅ Correct |
| `toolbar { ToolbarItem }` (not `navigationBarItems`) | ✅ Correct |

---

## 3. View Composition Improvements

### 3.1 Extract Subviews from `ActiveSessionView` (M2)

`ActiveSessionView` has a large `body` with `topHUD` and `bottomControls` as computed properties. These re-execute on every state change (e.g., `showStopConfirmation` toggling re-evaluates all computed properties). Consider extracting them into separate structs so SwiftUI can skip their `body` when their inputs haven't changed.

```swift
// Current — computed properties re-evaluate on every parent state change
private var topHUD: some View {
    HStack {
        // ...reads viewModel.sessionState, viewModel.formattedElapsedTime, viewModel.isMuted
    }
}

// Suggested — separate struct enables skipping when inputs unchanged
struct RecordingTopHUD: View {
    let sessionState: ActiveSessionViewModel.SessionState
    let formattedTime: String
    let isMuted: Bool

    var body: some View {
        HStack {
            HStack(spacing: 8) {
                Circle()
                    .fill(sessionState == .paused ? .gray : .red)
                    .frame(width: 12, height: 12)
                Text(formattedTime)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(.white)
            }
            Spacer()
            if isMuted {
                Image(systemName: "mic.slash.fill")
                    .foregroundStyle(.yellow)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 60)
        .padding(.bottom, 12)
        .background(.black.opacity(0.4))
    }
}
```

```swift
struct RecordingBottomControls: View {
    let isMuted: Bool
    let sessionState: ActiveSessionViewModel.SessionState
    let onToggleMute: () -> Void
    let onTogglePause: () -> Void
    let onStop: () -> Void

    var body: some View {
        HStack(spacing: 40) {
            Button { onToggleMute() } label: {
                Image(systemName: isMuted ? "mic.slash.fill" : "mic.fill")
                    .font(.system(size: 24))
                    .foregroundStyle(isMuted ? .yellow : .white)
                    .frame(width: 56, height: 56)
                    .background(isMuted ? .yellow.opacity(0.2) : Color(.systemGray5))
                    .clipShape(Circle())
            }

            Button { onTogglePause() } label: {
                Image(systemName: sessionState == .paused
                    ? "play.circle.fill" : "pause.circle.fill")
                    .font(.system(size: 36))
                    .foregroundStyle(sessionState == .paused ? .blue : .white)
                    .frame(width: 72, height: 72)
            }

            Button { onStop() } label: {
                Image(systemName: "stop.fill")
                    .font(.system(size: 24))
                    .foregroundStyle(.white)
                    .frame(width: 56, height: 56)
                    .background(.red)
                    .clipShape(Circle())
            }
        }
        .padding(.bottom, 48)
        .padding(.top, 20)
        .frame(maxWidth: .infinity)
        .background(.black.opacity(0.4))
    }
}
```

This passes only the specific values each subview needs (narrow dependency), making updates more efficient. `RecordingTopHUD` is a POD view (no property wrappers) so it uses fast `memcmp` diffing.

### 3.2 Extract `metricCard` as a Struct (M3)

The `metricCard` function in `SessionSummaryView` returns a view inline. Consider extracting it into a reusable struct, especially since it's repeated 6 times in a grid:

```swift
struct MetricCard: View {
    let title: String
    let value: String
    let icon: String

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title3.bold())
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding()
        .background(.ultraThinMaterial)
        .clipShape(.rect(cornerRadius: 12))
    }
}
```

This is a POD view (only `let` properties, no wrappers) so SwiftUI uses the fastest diffing path.

### 3.3 Consider `ViewModifier` for Repeated Card Styling

The `.padding().background(.ultraThinMaterial).clipShape(.rect(cornerRadius: 12))` pattern appears in multiple places across the app (metric cards, warning banners). Consider extracting it:

```swift
private struct CardStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding()
            .background(.ultraThinMaterial)
            .clipShape(.rect(cornerRadius: 12))
    }
}

extension View {
    func cardStyle() -> some View {
        modifier(CardStyle())
    }
}

// Usage
VStack(spacing: 8) { /* ... */ }
    .frame(maxWidth: .infinity)
    .cardStyle()
```

---

## 4. Accessibility Improvements

### 4.1 Recording Controls Need Labels (M2)

The bottom control buttons in `ActiveSessionView` use only SF Symbol images with no accessibility labels. VoiceOver users won't know what each button does.

```swift
// Current — no accessibility labels
Button { viewModel.toggleMute() } label: {
    Image(systemName: viewModel.isMuted ? "mic.slash.fill" : "mic.fill")
        // ...
}

// Improved — explicit labels
Button { viewModel.toggleMute() } label: {
    Image(systemName: viewModel.isMuted ? "mic.slash.fill" : "mic.fill")
        // ...
}
.accessibilityLabel(viewModel.isMuted ? "Unmute audio" : "Mute audio")

Button { viewModel.togglePause() } label: {
    Image(systemName: viewModel.sessionState == .paused
        ? "play.circle.fill" : "pause.circle.fill")
        // ...
}
.accessibilityLabel(viewModel.sessionState == .paused
    ? "Resume recording" : "Pause recording")

Button { showStopConfirmation = true } label: {
    Image(systemName: "stop.fill")
        // ...
}
.accessibilityLabel("End session")
```

### 4.2 Recording Status HUD Should Be Grouped (M2)

The top HUD contains a recording indicator dot, elapsed time, and mute icon. These are semantically related and should be grouped for VoiceOver:

```swift
HStack {
    HStack(spacing: 8) {
        Circle()
            .fill(sessionState == .paused ? .gray : .red)
            .frame(width: 12, height: 12)
        Text(formattedTime)
            .font(.system(size: 20, weight: .semibold))
            .foregroundStyle(.white)
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(
        sessionState == .paused
            ? "Recording paused, \(formattedTime)"
            : "Recording, \(formattedTime)"
    )

    Spacer()

    if isMuted {
        Image(systemName: "mic.slash.fill")
            .foregroundStyle(.yellow)
            .accessibilityLabel("Audio muted")
    }
}
```

### 4.3 Speed Display Needs Accessibility Label (M2)

The large speed readout in `ActiveSessionView` should describe what the number represents:

```swift
VStack(spacing: 4) {
    Text(viewModel.currentSpeed)
        .font(.system(size: 56, weight: .bold))
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.6), radius: 8)
    Text("km/h")
        .font(.subheadline)
        .foregroundStyle(.secondary)
}
.accessibilityElement(children: .ignore)
.accessibilityLabel("Current speed: \(viewModel.currentSpeed) kilometers per hour")
.offset(y: -80)
```

### 4.4 Decorative Images Should Be Hidden (M3, M5)

In `SessionSummaryView` and `ShareConfirmationView`, some SF Symbol images are purely decorative (the meaning is conveyed by adjacent text). Hide them from VoiceOver:

```swift
// ShareConfirmationView — the film icon is decorative
Image(systemName: "film")
    .font(.system(size: 48))
    .foregroundStyle(.secondary)
    .accessibilityHidden(true)
```

---

## 5. Sensory Feedback (iOS 17+)

Consider adding declarative haptic feedback to recording control state changes. This is optional but improves the tactile experience during driving when the user can't look at the screen:

```swift
// In RecordingBottomControls or ActiveSessionView:
Button { onToggleMute() } label: { /* ... */ }
    .sensoryFeedback(.selection, trigger: isMuted)

Button { onTogglePause() } label: { /* ... */ }
    .sensoryFeedback(.impact, trigger: sessionState)

Button { onStop() } label: { /* ... */ }
    .sensoryFeedback(.warning, trigger: showStopConfirmation) { _, new in new }
```

---

## 6. Performance Suggestions

### 6.1 Avoid Recreating Formatters in View Body (M3)

`SessionSummaryView` has `formatDuration`, `formatDistance`, and `formatBytes` functions called inside `body`. These use `String(format:)` which is lightweight, but if they ever move to `DateFormatter` or `MeasurementFormatter`, cache them as `static let`. The current implementation is fine.

### 6.2 SessionHistoryView — Consider LazyVStack for Long Lists (M5)

If the session history grows to hundreds of entries, ensure the list is lazy. SwiftUI's `List` is already lazy by default, so `List(sessions) { ... }` is correct. Avoid replacing it with `ScrollView { ForEach }` without a `LazyVStack`.

### 6.3 Prefilter Instead of Inline Filter (M5)

If `SavedClipsView` or `SessionHistoryView` applies `.filter()` inside `ForEach`, precompute the filtered list:

```swift
// Avoid — inline filtering creates unstable identity
ForEach(clips.filter { $0.clipType == "trimmed" }) { clip in
    ClipRow(clip: clip)
}

// Prefer — prefilter and cache
@State private var filteredClips: [EditedClip] = []

ForEach(filteredClips) { clip in
    ClipRow(clip: clip)
}
.onChange(of: clips) { _, newClips in
    filteredClips = newClips.filter { $0.clipType == "trimmed" }
}
```

---

## 7. Sheet & Navigation Patterns

### 7.1 Consider Item-Driven Sheets for Share Confirmation

The `RecordingSheet` enum is already `Identifiable`, which is good. When presenting the share confirmation sheet, prefer `.sheet(item:)` over `.sheet(isPresented:)`:

```swift
// Preferred — item-driven sheet
.sheet(item: $coordinator.sheet) { sheetType in
    switch sheetType {
    case .shareConfirmation(let fileURL, let fileSize):
        ShareConfirmationView(/* ... */)
    case .trim(let sessionId):
        TrimView(viewModel: container.makeTrimViewModel(sessionId: sessionId))
    }
}
```

This is already the pattern the coordinators use via the `sheet` property — just confirming it's correct.

---

## 8. UIViewRepresentable Notes

### 8.1 CameraPreviewRepresentable Is Correctly Structured (M2)

The `CameraPreviewRepresentable` follows the correct pattern: lightweight init, work in `makeUIView`, and no-op in `updateUIView`. The `CameraPreviewUIView` class correctly overrides `layerClass` for efficient preview rendering.

### 8.2 VideoPlayerRepresentable — Guard Against Redundant Player Assignment (M4)

The `updateUIViewController` correctly checks `vc.player !== player` before reassigning. This prevents unnecessary player resets during view updates.

---

## 9. Thermal Alert Binding Pattern (M6)

The thermal warning alert uses a custom `Binding`:

```swift
.alert(
    "Phone is Overheating",
    isPresented: Binding(
        get: { viewModel.showThermalWarning },
        set: { _ in }
    )
)
```

The no-op setter means the alert can't be properly dismissed by SwiftUI. Consider using a dedicated `@State` flag that the ViewModel sets:

```swift
// In ActiveSessionView
@State private var hasAcknowledgedThermalWarning = false

.alert("Phone is Overheating", isPresented: $showThermalAlert) {
    Button("Continue Recording") { hasAcknowledgedThermalWarning = true }
    Button("End Session", role: .destructive) {
        Task {
            if let id = await viewModel.stopSession() {
                onSessionEnded(id)
            }
        }
    }
} message: {
    Text("Your phone is getting very hot. Recording quality has been reduced.")
}
.onChange(of: viewModel.showThermalWarning) {
    if viewModel.showThermalWarning && !hasAcknowledgedThermalWarning {
        showThermalAlert = true
    }
}
```

---

## 10. Checklist Summary

### Correctness (Always Fix)
- [ ] Remove `@Bindable var coordinator` from inside `body` — use `$coordinator.path` directly since `@State` already provides bindings for `@Observable`
- [ ] Fix `Loadable<AVPlayer>` — `AVPlayer` is not `Equatable`; relax the generic constraint or wrap
- [ ] Add `@ObservationIgnored` if `@AppStorage` is ever added to an `@Observable` class

### View Composition (Suggested)
- [ ] Extract `topHUD` and `bottomControls` from `ActiveSessionView` into separate structs
- [ ] Extract `metricCard` into a `MetricCard` struct
- [ ] Consider a shared `ViewModifier` for the card styling pattern

### Accessibility (Suggested)
- [ ] Add `accessibilityLabel` to all recording control buttons
- [ ] Group the recording status HUD for VoiceOver
- [ ] Add combined accessibility label to the speed display
- [ ] Hide decorative images from VoiceOver

### Performance (Suggested)
- [ ] Pass only needed values to extracted subviews (narrow dependencies)
- [ ] Avoid inline `.filter()` in `ForEach` — prefilter and cache
- [ ] Consider `sensoryFeedback` for recording controls

### Navigation (Confirmed Correct)
- [ ] `Tab` API usage — correct for iOS 18+
- [ ] `NavigationStack` with value-based links — correct
- [ ] Item-driven sheets via coordinator — correct pattern
