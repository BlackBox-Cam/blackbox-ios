# DIST-01 — Driven distance and OSRM Match

[Phase 2 guide index](../BlackBox_Phase2_Feature_Implementation_Guide.md) · [PRD](../BlackBox_PRD_Phase2.md) · [Implementation plan](../BlackBox_Phase2_Implementation_Plan.md)

**Existing entry points** — `ActiveSessionViewModel` currently derives live distance from more frequent accepted fixes and final distance from persisted checkpoints. `SessionSummaryViewModel` and `SessionDetailViewModel` consume saved session values.

1. Use one local algorithm for live distance and final tally from the accepted trace. Sum geodesic distances between consecutive accepted fixes within the same recorded section. Apply the same acceptance decisions during live recording, Stop and recovery. Break sections for recorded pause or an unresolved outage. Store availability separately from distance. A supported stationary trip can be zero, sparse or missing evidence can be unavailable, and a trip with unresolved sections can show a partial value.
2. At Stop, commit the final local trace/result and return the summary without waiting for routing. History reads the persisted result. Keep planned distance in its own field. Use the full accepted geometry or section distances for calculation, then simplify rendering geometry only for presentation.
3. Integrate OSRM Match only against a representative GPS baseline. Send ordered coordinates and timestamps per eligible contiguous section, with accuracy adapted to the matcher’s radius semantics. Bound requests by the deployed service configuration. If long traces need overlaps, assign a primary interval per request, give it context from neighbors, and commit only the uniquely owned interval. Reject results with ambiguous parallel roads, unmatched points, implausible transitions or unsupported gaps. Avoid using a directions route to bridge an unexplained outage. [OSRM Match and Route](https://project-osrm.org/docs/v5.24.0/api/)
4. Build a proposed match from an immutable trip/trace revision. Compare the returned geometry and trace evidence together with confidence. Use GPS for rejected sections and retain gaps with no evidence. Apply distance and the geometry it represents in one transaction against the current trace revision. A late result for a deleted or superseded trip is discarded. The saved GPS result stays available if a request fails or never runs.

**Verify** — Golden traces for a straight drive, sharp bend, round trip, parallel roads, detour, stationary drift, pause, missing GPS and invalid jumps. Compare live vs final and fresh vs recovered results. Check equivalent results if an input is split into batches. Score measured distance and correct road selection independently against paired field observations.

## Related guides

- [Dense GPS trace, encrypted storage and compatibility](GPS_Trace_and_Encryption.md)
- [MAP-01 — Recorded route plotting](Route_Plotting.md)
- [Implementation checks across features](Verification.md)
