# STOPS-01 — Intermediate stops, visits and dwell

[Phase 3 PRD](../BlackBox_PRD_Phase3.md) · [Implementation plan](../BlackBox_Phase3_Implementation_Plan.md) · [Guide index](../BlackBox_Phase3_Feature_Implementation_Guide.md)

**Start here** — [PlannedTripViewModel](../../BlackBox/Features/Planning/PlannedTripViewModel.swift), [PlanEndpointsView](../../BlackBox/Features/Planning/PlanEndpointsView.swift), [OSRMRouteClient](../../BlackBox/Services/OSRMRouteClient.swift), [EncryptedPlannedTrips](../../BlackBox/Services/EncryptedPlannedTrips.swift), [PlannedTripAutomation](../../BlackBox/Services/PlannedTripAutomation.swift), [PlannedTripDwell](../../BlackBox/Services/PlannedTripDwell.swift), [TrackingTripController](../../BlackBox/Services/TrackingTripController.swift), [ActiveSessionViewModel](../../BlackBox/Features/Recording/ActiveSessionViewModel.swift).

## Planner and routing

1. Add ordered intermediate waypoints with stable IDs and a backwards-compatible empty list. Extend the existing search, pin and current-location picker so an edit applies to the right waypoint even after reordering. Show numbered stops and immutable origin and destination roles. Copy waypoint IDs/data into the confirmed itinerary snapshot used for the trip.
2. Generalize the HTTPS OSRM Route client from two points to the ordered list. Keep existing URL/response limits, preview identity checks and failure states. Cancel or discard earlier requests after edits. The configured limit counts start and destination. Coordinate the client cap with the real deployment and verify the complete ordered route, geometry, distance and estimated time before release. Confirmed itineraries remain usable offline. [OSRM Route API](https://project-osrm.org/docs/v5.24.0/api/#route-service)

## Visit state and recording behavior

Use accepted locations from the active trip for visits. Keep visit state separate from recorder controls and final-destination completion. Reuse existing accuracy and stationary/dwell patterns where appropriate; confirm the automatic stop area and confirmation period on real drives. Store visit state by trip and planned stop so callbacks, clock ticks and recovery converge.

| State or action | Evidence | Durable result |
| --- | --- | --- |
| Planned → At stop automatically | Reliable fix near the stop plus a confirmed stationary period | Save arrival time and observed location, start one stop timer and show **Resume trip**. |
| Planned → At stop manually | Driver selects an unvisited stop and confirms **I’ve arrived** within **1 km** of its planned coordinate, in any direction | Save the actual check-in location as the arrival anchor and start one timer. |
| At stop → Departed, awaiting Resume | First reliable fix **at least 500 m** from the observed arrival location | Record detected departure and close dwell. The itinerary still waits. |
| At stop or departed → Resumed manually | **Resume trip** | Use tap time as departure if none exists. Preserve a previously detected departure and advance once. |
| Departed → Resumed automatically | Reliable fix **at least 1.5 km** from the observed arrival location | Advance once. Preserve detected departure and dwell. |
| Visit → Trip ended | Existing trip-end path | End an open timer at the trip end and label it accordingly if no departure was recorded. |

Use straight-line distance from the observed arrival fix for both departure thresholds. For a GPS gap covering both thresholds, the first usable fix beyond both records departure and resume once with the evidence available. Do not infer an earlier time from a missing fix. Stationary confirmation applies to automatic arrival; manual arrival uses the 1 km eligibility rule. A forward advance must avoid reopening a completed visit from duplicate events.

GPS and any running camera footage continue during the visit and while waiting for Resume. Resume advances the itinerary, leaves the recording mode in place and does not open a new trip or resume a separately paused video. Only the final destination can automatically end the trip, with Manual Stop available. Keep skipped stops and the recorded route separate from the planned itinerary. Encrypt observed and planned coordinates. Show arrival, departure or trip end, duration and visited state in Summary and History. Route export still uses the recorded trace.

## Verification

- Add/edit/reorder/remove stops and race two previews. Try a two-point legacy trip, a network failure, a full-cap route, a skipped stop and final arrival.
- Simulate passing traffic and stationary arrival. Manually check in from several directions, just inside and outside 1 km, including far enough from the planned pin to prove it is not the departure anchor.
- Test manual Resume before and after 500 m, automatic transition at 1.5 km, repeated/missing fixes, a pause and reopening. Verify video/trace continuity, one durable visit, correct timer and review, and trip finalization at a stop.
