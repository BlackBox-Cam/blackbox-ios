# Implementation checks across features

[Phase 2 guide index](../BlackBox_Phase2_Feature_Implementation_Guide.md) · [PRD](../BlackBox_PRD_Phase2.md) · [Implementation plan](../BlackBox_Phase2_Implementation_Plan.md)

- Keep UI state main-actor isolated. Use existing service protocols and queue ownership. Location crypto and GRDB writes, route matching, map preparation and place lookup each have independent cancellation and failure handling. Keep network or DB work off the sample-buffer path.
- Reuse stable data for unit and integration tests. Inject a clock, location stream, trip store, protected-data state, route/match responses and media spy. Use programmatic replay for deterministic conditions and real iPhones for camera, region monitoring, lock, reboot and energy behavior.
- Inspect available schemes with `xcodebuild -list -project BlackBox.xcodeproj` on macOS. The reviewed project file declares the app target. If there is no shared test target in the implementation checkout, add the smallest XCTest target needed for lifecycle, migration and telemetry regressions. Record build and test destination in the PR. Run the iOS 18 and current device checks required by the plan before distribution.
- Before each implementation handoff, update the relevant living architecture and implementation notes. Add the changelog entry and record any new architecture decision. Propose a commit title and body that describe the behavior and verification.

## Related guides

- [REC-01 — Shared trip lifecycle and recording without media](Recording_Without_Media.md)
- [Dense GPS trace, encrypted storage and compatibility](GPS_Trace_and_Encryption.md)
- [DIST-01 — Driven distance and OSRM Match](Driven_Distance.md)
- [MAP-01 — Recorded route plotting](Route_Plotting.md)
- [ROUTE-01 — Planned endpoints, directions and triggers](Planned_Trips.md)
- [VID-01 — Burned-in location](Video_Location_Overlay.md)
