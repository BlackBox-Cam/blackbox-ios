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

## M6 Match replay

Run the offline evaluator with the supplied synthetic fixture:

```sh
python3 files/phase2/evaluate_match.py files/phase2/fixtures/osrm-match-evaluation.json \
  --minimum-confidence 0.8 --maximum-distance-ratio 1.5
```

For field evidence, supply a JSON object with `name`, `synthetic: false`, and a `sections` array. Give each accepted contiguous section a unique `id`, `fixCount`, and the distance calculated by BlackBox in `gpsDistanceMetres`. Attach the original OSRM Match JSON for that same ordered section as `match`, or use null when unavailable. Record independently measured distance in `referenceDistanceMetres`, and independently reviewed road correctness in `gpsOnDrivenRoad` and `matchOnDrivenRoad`. Use null for unknown measurements. Split at pauses and outages before collecting responses. Keep trace coordinates and captured response files out of the repository.

The evaluator rejects rejected, ambiguous, or disconnected match results and uses the original GPS distance for those sections. The confidence and distance-ratio values are screening parameters for the experiment. The report tracks paired distance errors and independently reviewed road regressions. The synthetic example deliberately contains a wrong road with better distance error, so it cannot justify enabling Match.
