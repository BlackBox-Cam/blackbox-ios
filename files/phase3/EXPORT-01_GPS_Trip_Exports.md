# EXPORT-01 — GPS-only trip exports

[Phase 3 PRD](../BlackBox_PRD_Phase3.md) · [Implementation plan](../BlackBox_Phase3_Implementation_Plan.md) · [Guide index](../BlackBox_Phase3_Feature_Implementation_Guide.md)

**Start here** — [RecordedRouteLoader](../../BlackBox/Services/RecordedRouteLoader.swift), [RecordedRoute](../../BlackBox/Models/RecordedRoute.swift), [SessionSummaryView](../../BlackBox/Features/SessionSummary/SessionSummaryView.swift), [SessionDetailView](../../BlackBox/Features/History/SessionDetailView.swift), [ShareService](../../BlackBox/Services/ShareService.swift), [ShareConfirmationView](../../BlackBox/UI/ShareConfirmationView.swift).

## Build sequence

1. Add **GPX route** and **Trip summary** actions for GPS-only drives in Summary and History detail. Read the saved trip and trace through the existing repositories. Use actual recorded data rather than the OSRM preview or simplified map line. When coverage is too sparse for a route, disclose its availability and leave the summary action usable.
2. Serialize valid GPX 1.1 with WGS84 coordinates and recorded times. Use one track segment per usable contiguous trace section so an importer can see pauses and raw GPS gaps. Validate chronological ordering and coordinate ranges, escape XML text, and exclude planned-only waypoints and attachments as required by the PRD. The share confirmation explicitly identifies precise locations and capture times. [GPX 1.1 schema](https://www.topografix.com/GPX/1/1/)
3. Build the summary from an allowlist of metrics, mode and coverage status. Omit precise coordinates, route geometry, map images and location-bearing filenames or metadata. Confirm share format/layout in the design review. Add a generic file export path only where needed, preserving existing video share behavior. Use fenced temporary output tied to the export attempt and clean it up after the share lifecycle or safe failure handling.
4. Keep saved trip media, route, attachments and History read-only during export. Retrying after cancellation or failure creates a shareable temporary file without inserting a trip media row.

## Verification

- Export a trace with a pause, known gap and sparse legacy checkpoints. Validate against GPX 1.1 and inspect the output in an independent importer. Check segments, timestamps and absence of planned-only coordinates.
- Inspect the summary bytes and metadata against the no-location allowlist. Exercise sparse/empty route, cancellation, share extension handoff, low space, repeated export and source deletion while exporting.
