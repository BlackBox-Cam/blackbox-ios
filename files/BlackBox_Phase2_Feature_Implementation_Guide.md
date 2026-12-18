# BlackBox iOS Phase 2 Feature Implementation Guides

Start with the [Phase 2 PRD](BlackBox_PRD_Phase2.md) for confirmed requirements and the [implementation plan](BlackBox_Phase2_Implementation_Plan.md) for milestone sequencing and release gates. The guides below map each feature to the Swift code and the tests needed to verify it. The code baseline is `develop/main` at `896bc0b`, with iOS 18 as the minimum deployment target.

The Swift types named in each guide are existing entry points unless explicitly proposed. Choose names and paths using the repository conventions. Verify proposed permission, migration and accuracy parameters on devices before using them as release claims.

| Requirement | Guide | Implementation scope |
| --- | --- | --- |
| REC-01 | [Recording without media and shared trip lifecycle](phase2/Recording_Without_Media.md) | Trip state and ownership, media pause, mode selection, Summary/History and recovery. |
| DIST-01 | [Driven distance](phase2/Driven_Distance.md) | On-device distance, route gaps, legacy metrics and post-trip OSRM Match. |
| MAP-01 | [Route plotting](phase2/Route_Plotting.md) | MapKit rendering, original GPS points, coverage and planned/recorded geometry. |
| ROUTE-01 | [Planned trips](phase2/Planned_Trips.md) | Endpoint setup, OSRM Route, background starts without media and stop on arrival. |
| VID-01 | [Burned-in video location](phase2/Video_Location_Overlay.md) | Capture-time coordinates and place names, lookup fallbacks and media verification. |
| Data and privacy | [GPS trace and encryption](phase2/GPS_Trace_and_Encryption.md) | 60-second checkpoints, 2–5-second moving trace, batch persistence, migration and deletion. |
| Release acceptance | [Cross-feature verification](phase2/Verification.md) | Test doubles and fixtures, Xcode checks, device validation and implementation handoff. |

Start the trip lifecycle and encrypted persistence together. Build recorded distance and route review on the shared trace, then add the no-media entry point, planned-trip triggers and video overlay in the order set out in the implementation plan. Verify encryption before distribution.

## Repository references

- [Recording lifecycle](../BlackBox/Features/Recording/ActiveSessionViewModel.swift) · [GPS input](../BlackBox/Services/LocationService.swift)
- [Database](../BlackBox/Services/DatabaseManager.swift) · [Crash recovery](../BlackBox/Services/CrashRecoveryService.swift)
- [Capture engine](../BlackBox/Services/CaptureEngine.swift) · [HUD renderer](../BlackBox/Services/HUDOverlayRenderer.swift)
