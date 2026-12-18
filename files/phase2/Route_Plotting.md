# MAP-01 — Recorded route plotting

[Phase 2 guide index](../BlackBox_Phase2_Feature_Implementation_Guide.md) · [PRD](../BlackBox_PRD_Phase2.md) · [Implementation plan](../BlackBox_Phase2_Implementation_Plan.md)

**Existing entry points** — Session Summary and History detail view models and views. **Proposed renderer** — SwiftUI MapKit using `MapPolyline` and markers for trusted fixes. Keep rendering points and the distance calculation’s input in the shared presentation contract. [MapKit MapPolyline](https://developer.apple.com/documentation/mapkit/mappolyline)

1. Build an async route loader by trip ID that decrypts and decodes off the UI thread, then returns the selected trace revision and per-section coverage. Cancel or ignore outdated loads following trip deletion or screen navigation. Use a shared view model or value representation so the two screens present the same route result.
2. Draw separate polylines for recorded sections. Show the first and last trusted captured fixes and use a single marker when there is one fix. Fit to the map once per selected trip or on explicit recenter. For long trips simplify only the render copy and preserve section ends, meaningful bends, and access to original accepted points. Return the original timestamp, coordinates, speed and any applicable place label for a selected point.
3. Give an optional planned route a distinct visual treatment. For corrected sections, display the geometry used for distance and keep underlying fixes inspectable. Use a lower-detail state with old checkpoint-only trips. On basemap failure or missing evidence keep metrics available and make coverage clear. A remote basemap and locally available trip geometry have separate availability states.

**Verify** — First and last markers, one and zero fixes, zoom and pan, route gaps, long traces, older sessions, detours against the planned preview, and Summary/History consistency after a matched revision arrives. Check accessibility labels and empty/error states on-device.

## Related guides

- [Dense GPS trace, encrypted storage and compatibility](GPS_Trace_and_Encryption.md)
- [DIST-01 — Driven distance and OSRM Match](Driven_Distance.md)
- [ROUTE-01 — Planned endpoints, directions and triggers](Planned_Trips.md)
- [Implementation checks across features](Verification.md)
