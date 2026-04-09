# IMPLEMENTATION GUIDE

**BlackBox** — M6: Thermal Testing and Bug Fixes

Weeks 17–18 • 10 Tasks • ~14 Hours

## Before You Start

This milestone validates the app under real-world thermal stress and resolves all critical bugs. It also verifies the concurrency model via Thread Sanitiser and confirms no memory leaks via Instruments.

**Prerequisites:** M5 complete — all 7 screens functional, app feature-complete.

---

## Week 17: Thermal Management

### Task 6.1 — Create ThermalMonitor

`@MainActor @Observable` using `NotificationCenter.notifications` AsyncSequence — the modern replacement for `addObserver`.

```swift
// Services/ThermalMonitor.swift
import Foundation

@MainActor
@Observable
final class ThermalMonitor {
    private(set) var thermalState: ProcessInfo.ThermalState = .nominal
    var shouldThrottle: Bool { thermalState == .serious || thermalState == .critical }
    var shouldWarn: Bool { thermalState == .critical }

    private var observerTask: Task<Void, Never>?

    func startMonitoring() {
        thermalState = ProcessInfo.processInfo.thermalState
        observerTask?.cancel()
        observerTask = Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(
                named: ProcessInfo.thermalStateDidChangeNotification
            ) {
                guard let self else { return }
                self.thermalState = ProcessInfo.processInfo.thermalState
            }
        }
    }

    func stopMonitoring() {
        observerTask?.cancel()
    }

    deinit {
        observerTask?.cancel()
    }
}
```

Add to `DependencyContainer`:

```swift
let thermalMonitor = ThermalMonitor()
```

### Task 6.2 — Wire Throttling to CaptureEngine

When `shouldThrottle` becomes true, the capture session must switch to the fixed thermal fallback for this project: the `Compact` preset (`720p / 24fps`). These changes happen on `CaptureEngine`'s serial session queue. When the thermal state drops back below `.serious`, restore the exact pre-throttle device format and frame duration if that data is still available; otherwise restore the prior preset semantics. Every transition is logged for debugging.

Add a throttle method to `CaptureEngine`:

```swift
// In Services/CaptureEngine.swift, add:

/// Reduces capture resolution and frame rate to ease thermal pressure.
/// Must be dispatched to the session queue — AVCaptureSession configuration
/// is only safe on the queue that owns it.
func applyThermalThrottle(enable: Bool) {
    sessionQueue.async { [self] in
        captureSession.beginConfiguration()

        guard let device = videoInput?.device else {
            captureSession.commitConfiguration()
            return
        }

        do {
            try device.lockForConfiguration()

            if enable {
                // Switch to the Compact fallback: 720p @ 24fps.
                let throttledFormat = device.formats.first { format in
                    let desc = format.formatDescription
                    let dims = CMVideoFormatDescriptionGetDimensions(desc)
                    let hasTargetFPS = format.videoSupportedFrameRateRanges.contains {
                        $0.maxFrameRate >= 24
                    }
                    return dims.width == 1280 && dims.height == 720 && hasTargetFPS
                }

                if let format = throttledFormat {
                    device.activeFormat = format
                    device.activeVideoMinFrameDuration = CMTime(value: 1, timescale: 24)
                    device.activeVideoMaxFrameDuration = CMTime(value: 1, timescale: 24)
                    print("[CaptureEngine] Thermal throttle ON: 720p @ 24fps")
                }
            } else {
                // Restore the exact pre-throttle capture format and frame
                // duration if they were captured before enabling throttle.
                // If the exact format can no longer be found, fall back to
                // re-applying the previous recording preset instead.
                let restoredFormat = device.formats.first { format in
                    let desc = format.formatDescription
                    let dims = CMVideoFormatDescriptionGetDimensions(desc)
                    let hasTargetFPS = format.videoSupportedFrameRateRanges.contains {
                        $0.maxFrameRate >= previousFrameRate
                    }
                    return dims.width == previousDimensions.width
                        && dims.height == previousDimensions.height
                        && hasTargetFPS
                }

                if let format = restoredFormat {
                    device.activeFormat = format
                    device.activeVideoMinFrameDuration = CMTime(
                        value: 1,
                        timescale: CMTimeScale(previousFrameRate)
                    )
                    device.activeVideoMaxFrameDuration = CMTime(
                        value: 1,
                        timescale: CMTimeScale(previousFrameRate)
                    )
                    print("[CaptureEngine] Thermal throttle OFF: restored pre-throttle preset")
                }
            }

            device.unlockForConfiguration()
        } catch {
            print("[CaptureEngine] Failed to configure device: \(error)")
        }

        captureSession.commitConfiguration()
    }
}
```

In `ActiveSessionViewModel`, observe the thermal monitor and dispatch throttle commands. The recording flow should also surface an escalated warning if capture is interrupted due to system pressure.

```swift
// In ActiveSessionViewModel, add:
private var thermalObserverTask: Task<Void, Never>?
private var isThrottled = false

func startThermalObserving() {
    thermalMonitor.startMonitoring()

    thermalObserverTask?.cancel()
    thermalObserverTask = Task { [weak self] in
        var previousThrottle = false
        while let self, !Task.isCancelled {
            let shouldThrottle = self.thermalMonitor.shouldThrottle

            if shouldThrottle != previousThrottle {
                self.cameraService.engine.applyThermalThrottle(enable: shouldThrottle)
                self.isThrottled = shouldThrottle
                previousThrottle = shouldThrottle
            }

            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { break }
        }
    }
}

// Cancel in stopSession():
// thermalObserverTask?.cancel()
// thermalMonitor.stopMonitoring()

// Cancel in deinit:
deinit {
    timerTask?.cancel()
    locationLogTask?.cancel()
    thermalObserverTask?.cancel()
}
```

### Task 6.3 — User Alerts

When `shouldWarn` becomes true (thermal state `.critical`), show a prominent SwiftUI alert recommending the user end the session or reposition the phone. Do **not** auto-stop — let the user decide. If the user acknowledges the alert, it can be shown again after the device cools and later enters a new critical episode.

```swift
// In ActiveSessionView, add a published property and alert:

// The ViewModel exposes the thermal state:
var showThermalWarning: Bool {
    thermalMonitor.shouldWarn && sessionState == .recording
}

// In ActiveSessionView, add state for proper alert dismissal:
@State private var showThermalAlert = false
@State private var hasAcknowledgedThermalWarning = false

// Observe the ViewModel's thermal state and present the alert once:
.onChange(of: viewModel.showThermalWarning) {
    if viewModel.showThermalWarning && !hasAcknowledgedThermalWarning {
        showThermalAlert = true
    }
}

// The alert uses a proper @State binding so SwiftUI can dismiss it correctly:
.alert("Phone is Overheating", isPresented: $showThermalAlert) {
    Button("Continue Recording") {
        // User acknowledges — keep recording at reduced quality
        hasAcknowledgedThermalWarning = true
    }
    Button("End Session", role: .destructive) {
        Task {
            if let id = await viewModel.stopSession() {
                onSessionEnded(id)
            }
        }
    }
} message: {
    Text("Your phone is getting very hot. Recording quality has been reduced. Consider ending the session or moving the phone out of direct sunlight.")
}

// Also show a persistent banner when throttled (not just the one-time alert):
// Add to the ZStack, above the bottom controls. This banner is only shown
// while actively recording.
if viewModel.isThrottled {
    VStack {
        Spacer()
        HStack(spacing: 8) {
            Image(systemName: "thermometer.sun.fill")
                .foregroundStyle(.orange)
                .accessibilityHidden(true)
            Text("Recording at reduced quality due to heat")
                .font(.caption)
                .foregroundStyle(.white)
        }
        .accessibilityElement(children: .combine)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.orange.opacity(0.3))
        .clipShape(.capsule)
        .padding(.bottom, 120) // Above the control bar
    }
}
```

Outside the recording flow, use the same shared thermal warning state to present dismissible banners on Home, History, and Settings while the device remains thermally elevated or capture has reported a system-pressure interruption. Those banners should be user-dismissible per episode and reappear only for a later, new elevated state.

### Task 6.4 — Real-World Thermal Test (Attempt 1)

Mount iPhone 13 Pro on the car windshield using a suction cup mount in direct Accra afternoon sunlight (typically 30–35°C ambient). For worst-case thermal stress, set the app to the `High` preset (`1080p / 30fps`) first, then record continuously for 60+ minutes.

**What to monitor and document:**

```
Test Log Template
=================
Date: ___________
Time: ___________
Ambient temperature: ___________
Phone: iPhone 13 Pro, battery health 68%
Starting battery level: ___________

Timeline:
  0:00  — Recording started. Thermal state: Nominal / Fair / Serious / Critical
  5:00  — Thermal state: _______. Quality: _______
  10:00 — Thermal state: _______. Quality: _______
  15:00 — Thermal state: _______. Quality: _______
  20:00 — Thermal state: _______. Quality: _______
  30:00 — Thermal state: _______. Quality: _______
  45:00 — Thermal state: _______. Quality: _______
  60:00 — Thermal state: _______. Quality: _______

Key events:
  - Time throttling activated (Compact fallback, 720p/24fps): _______
  - Time critical alert shown: _______
  - Did the phone shut down? YES / NO
  - If shutdown, at what time: _______

End of test:
  Final battery level: _______
  Battery consumed: _______% per hour
  Total chunks saved: _______
  Any playback issues in throttled chunks? YES / NO
  Thread Sanitiser violations: _______
```

**Run with Thread Sanitiser enabled** in the Xcode scheme diagnostics. This slows performance by ~2-5x but catches data races that would otherwise be silent.

### Task 6.5 — Thermal Test Analysis and Adjustments

Review the test log from Task 6.4 and make adjustments:

```swift
// If throttling triggers TOO LATE (phone shuts down before .serious):
// → Consider triggering throttle at .fair instead of .serious
//   Modify ThermalMonitor:
var shouldThrottle: Bool {
    thermalState == .fair || thermalState == .serious || thermalState == .critical
}

// If the 68% battery iPhone overheats much faster than expected:
// → Consider defaulting to the Compact preset on devices with degraded battery health
// Add to CameraService:
var shouldDefaultTo720p: Bool {
    // UIDevice doesn't expose battery health directly.
    // Use a UserDefaults flag set during first-run diagnostics,
    // or detect the device model and make a conservative assumption.
    // For now, use a manual setting in Settings:
    UserDefaults.standard.bool(forKey: "forceReducedResolution")
}

// If throttling triggers TOO EARLY (unnecessary quality loss in mild heat):
// → Keep the current .serious threshold (this is unlikely in Accra)

// If video quality after throttle is unacceptable:
// → Try 720p @ 30fps instead of 720p @ 24fps as the throttled format
// → Or try 1080p @ 24fps (lower frame rate, same resolution)
```

---

## Week 18: Bug Fixes and Profiling

### Task 6.6 — Fix Critical Bugs From Thermal Testing

Address any crashes, data corruption, or UI issues discovered during the thermal test drive. Triage by priority:

**P0 — Fix immediately (blocks further testing):**
- Recording stops unexpectedly mid-session
- Chunks not saved to disk (file missing or 0 bytes)
- Database inconsistencies (session marked "active" after stop)
- App crashes during segment rotation under thermal throttle

**P1 — Fix before next test:**
- UI freezes during chunk finalisation
- HUD overlay disappears after throttle
- Audio desync after resolution change
- Incorrect session summary metrics
- Home / History / Settings banners fail to dismiss or fail to reappear for a later thermal episode
- System-pressure interruptions do not trigger the escalated user-visible warning state

**P2 — Fix if time allows:**
- Minor visual glitches during throttle transition
- Timer display flicker
- Cosmetic issues in dark/light mode

For each bug, follow this pattern:

```swift
// 1. Reproduce the bug reliably
// 2. Add a unit test or manual test step that demonstrates the failure
// 3. Fix the root cause (not a workaround)
// 4. Verify the fix passes the test
// 5. Run Thread Sanitiser to confirm no new data races introduced
```

### Task 6.7 — Memory Profiling

Run the app through **Instruments → Allocations and Leaks** during a 30-minute recording session. This validates that all concurrency patterns (especially `[weak self]` in stored Tasks) are working correctly.

**Step-by-step procedure:**

1. Open Xcode → Product → Profile (Cmd+I). Select the **Leaks** instrument template.

2. Start the app. Record a session for 5 minutes. Stop the session. Navigate to Session Summary. Tap Play. Go back. Navigate to History. Go back to Home.

3. **Check for leaks:** The Leaks instrument will flag any leaked objects. Common culprits:
   - `ActiveSessionViewModel` not deallocated after navigating away (strong self in Task)
   - `LocationService` retained by a Task that never completes
   - `RecordingEngine` retained after segment rotation

4. **Verify ViewModel deallocation.** Add temporary `deinit` logging to every ViewModel and any shared thermal-warning coordinator/state holder used by Home, History, and Settings:

```swift
// Add to every ViewModel temporarily:
deinit {
    print("✅ \(type(of: self)) deallocated")
    // Cancel all tasks
    loadTask?.cancel()
    timerTask?.cancel()
    locationLogTask?.cancel()
    thermalObserverTask?.cancel()
}
```

5. Navigate through the app: Home → Active Session → Stop → Summary → Done → Home. Watch the Xcode console. You should see:
   - `✅ ActiveSessionViewModel deallocated` when returning to Home
   - `✅ SessionSummaryViewModel deallocated` when dismissing the summary

6. If a ViewModel's `deinit` never fires, there's a retain cycle. Check:
   - Does any stored `Task` closure capture `self` without `[weak self]`?
   - Does any `for await` loop capture `self` strongly?
   - Is there a circular reference between the ViewModel and a service?

7. **Check steady-state memory during recording.** In the Allocations instrument, watch the live bytes graph during a 30-minute recording. Memory should be flat (not growing). If it grows:
   - Check for frame buffer accumulation in the HUD overlay renderer
   - Check for `CMSampleBuffer` not being released after processing
   - Check for location points being accumulated in memory instead of flushed to DB

### Task 6.8 — Battery Profiling

Use **Instruments → Energy Log** to measure battery consumption during a recording session. The target is ≤ 15% per hour on a 4,000 mAh equivalent device.

**Step-by-step procedure:**

1. Charge the iPhone 13 Pro to 100%. Unplug it.
2. Open Xcode → Product → Profile → select **Energy Log**.
3. Start a recording session. Drive for 30 minutes.
4. Stop the session. Note the battery level.
5. In Instruments, examine the energy impact breakdown:

```
Component           Target        If too high, try...
─────────────────────────────────────────────────────
GPS                 Low-Medium    Reduce desiredAccuracy to
                                  kCLLocationAccuracyNearestTenMeters
                                  (trade-off: speed accuracy drops)

Camera/Encoding     Medium        Already throttled by thermal system.
                                  720p uses less power than 1080p.

Screen              Medium        User controls this.
                                  50% brightness is the baseline.

CPU                 Low           Check HUD overlay efficiency.
                                  Pre-rendered overlay (1/sec) is
                                  much cheaper than per-frame compositing.

Networking          None          App doesn't use network during recording.
```

6. Calculate: `(startBattery - endBattery) / (recordingMinutes / 60) = %/hour`
7. If over 15%/hour, the biggest lever is usually GPS accuracy or HUD overlay frequency.

### Task 6.9 — Thread Sanitiser Validation Run

Run a full 30-minute recording session with **Thread Sanitiser enabled** in the Xcode scheme (Edit Scheme → Run → Diagnostics → Thread Sanitiser). This is the definitive test that the `@unchecked Sendable` safety invariants on `CaptureEngine` and `RecordingEngine` are correct.

**Step-by-step procedure:**

1. Enable Thread Sanitiser in the scheme.
2. Start the app. Start a recording session.
3. During the 30 minutes, exercise all code paths:
   - Switch cameras (double-tap) 5+ times
   - Mute/unmute audio 5+ times
   - Background the app for 2 minutes, then return
   - Let at least 6 segment rotations happen (or use a shorter test interval)
   - Receive a phone call if possible (or simulate with a notification)
4. Stop the session. Navigate to Session Summary → Play → Trim → Save → Clips.
5. Share a clip via the share sheet.
6. Delete a session from History.

**Target: zero Thread Sanitiser violations across the entire test.**

If violations are found:

```swift
// Common TSan violations and fixes:

// 1. "Data race on property X of CaptureEngine"
//    → The property is accessed outside the sessionQueue.
//    → Fix: ensure ALL reads and writes happen on sessionQueue.

// 2. "Data race on isRecording of RecordingEngine"
//    → The Mutex isn't being used consistently.
//    → Fix: ensure every access goes through _isRecording.withLock { }

// 3. "Data race on currentLocation of LocationService"
//    → The delegate callback wrote without dispatching to @MainActor.
//    → Fix: ensure the delegate is nonisolated and uses Task { @MainActor in }

// 4. "Data race on thermalState of ThermalMonitor"
//    → The notification observer isn't running on @MainActor.
//    → Fix: use for await (inherits @MainActor from the enclosing Task)
```

### Task 6.10 — Real-World Thermal Test (Attempt 2)

Repeat the 60-minute windshield test from Task 6.4 with all bug fixes, memory fixes, and battery optimisations applied. This is the final validation before TestFlight distribution.

**Test procedure — same as Task 6.4, but with stricter criteria:**

1. Mount iPhone 13 Pro on windshield. Direct afternoon sunlight.
2. Set Settings → Resolution to `High (1080p / 30 fps)` and record continuously for 60+ minutes.
3. Thread Sanitiser **not** enabled for this run (it adds too much overhead for a realistic thermal test). But all violations from Task 6.9 must already be resolved.
4. Document the same timeline log as Task 6.4.

**Pass criteria — ALL must be met:**

- [ ] Recording completes 60 minutes without forced shutdown
- [ ] Thermal throttle activates at `.serious` and reduces to the Compact fallback (`720p/24fps`)
- [ ] Thermal throttle restores the exact pre-throttle format/frame duration when available, or the prior preset semantics otherwise
- [ ] Warning alert shown at `.critical` state
- [ ] Home, History, and Settings show dismissible thermal/system-pressure banners sourced from shared state
- [ ] Capture interruptions caused by system pressure trigger an escalated user-visible warning
- [ ] All chunks saved to disk and playable
- [ ] Session summary metrics are correct
- [ ] Battery consumption ≤ 15%/hour (or documented reason if higher on 68% health battery)
- [ ] No memory growth over the 60-minute session (verified by Task 6.7)
- [ ] No crashes, freezes, or data corruption

If any criterion fails, fix the issue and repeat this test before proceeding to M7.

---

## Milestone 6 Checkpoint

- [ ] `ThermalMonitor` is `@MainActor @Observable` using `for await` notifications
- [ ] `CaptureEngine.applyThermalThrottle()` switches resolution/fps on the session queue
- [ ] `ActiveSessionViewModel` observes thermal state and dispatches throttle commands
- [ ] Thermal warning alert shown at `.critical` — does not auto-stop
- [ ] Thermal alert uses `@State` flag with `.onChange(of:)` — no custom `Binding` with no-op setter
- [ ] Persistent banner shown when recording at reduced quality
- [ ] Recording banner is only shown while actively recording
- [ ] Shared dismissible thermal/system-pressure banners are wired into Home, History, and Settings
- [ ] Thermal banner icon hidden from VoiceOver (decorative); banner grouped with `accessibilityElement(children: .combine)`
- [ ] No memory leaks — all ViewModels deallocate when navigated away
- [ ] All stored Tasks use `[weak self]` and are cancelled in `deinit`
- [ ] Steady-state memory flat during 30-minute recording
- [ ] Battery consumption ≤ 15%/hour
- [ ] **Zero Thread Sanitiser violations** in 30-minute comprehensive test
- [ ] 60+ minutes in direct Accra sunlight without forced shutdown
- [ ] All chunks saved and playable after thermal throttle transitions
