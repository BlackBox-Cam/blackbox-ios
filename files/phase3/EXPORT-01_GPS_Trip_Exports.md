# EXPORT-01 — GPS-only trip exports

[Phase 3 PRD](../BlackBox_PRD_Phase3.md) · [Implementation plan](../BlackBox_Phase3_Implementation_Plan.md) · [Guide index](../BlackBox_Phase3_Feature_Implementation_Guide.md)

**Start here** — [RecordedRouteLoader](../../BlackBox/Services/RecordedRouteLoader.swift), [RecordedRoute](../../BlackBox/Models/RecordedRoute.swift), [SessionSummaryView](../../BlackBox/Features/SessionSummary/SessionSummaryView.swift), [SessionDetailView](../../BlackBox/Features/History/SessionDetailView.swift), [ShareService](../../BlackBox/Services/ShareService.swift), [ShareConfirmationView](../../BlackBox/UI/ShareConfirmationView.swift).

## Build sequence

1. Add **Trip summary image** and **GPX route** to Trip Only Summary and History detail. Build both from saved trip data. Use the actual recorded trace sections from the existing route loader. Keep the OSRM preview and any display line that bridges missing data out of both exports.
2. Use the same metrics and selected units as Trip Summary. Render trip date, start and end times, duration, distance, recording mode, GPS coverage, duration of each visited stop, highest speed attained and average speed. Reuse the same persisted or shared calculations for both screens and the image. Keep unavailable statistics explicit where trace quality is insufficient. Test a saved trip with a stop, a GPS gap and a known speed profile to catch incompatible averaging or unit conversion.
3. Compose a shareable image with a legible layout. PNG is the starting implementation format. Draw each contiguous route section independently. Use a plain background when a basemap is unavailable and show the coverage state when there are too few fixes to draw a route. Set the framing from available recorded fixes. Keep raw coordinates, attachment media, geotags and location-bearing filenames out of the output. Use the share confirmation to disclose that the image reveals the recorded route and places along it.
4. Serialize the GPX as a chronological track with recorded fix times and one segment per usable contiguous section at pauses or known GPS gaps. Validate coordinate ranges, escape XML text, and exclude planned waypoints and attachments. Tell the driver that GPX includes precise locations and timestamps before sharing. [GPX 1.1 schema](https://www.topografix.com/GPX/1/1/)
5. Reuse the existing share flow. Associate each attempt with temporary output that can be removed when sharing completes, fails or is canceled. Keep source trip data and attachments unchanged. Retry without creating a trip media row. Attachment sharing stays in the media view.

## Verification

- Verify the summary image and Summary screen agree on trip times, stop durations, distance, maximum and average speed, and units. Check readable labels and full route framing. Exercise an offline basemap failure, known gaps, sparse legacy checkpoints, empty GPS, and unavailable speed data.
- Inspect the exported image and metadata for the intended route, no embedded raw coordinates or geotags, and no attachment imagery. Open the file outside BlackBox to verify the share result.
- Export a trace with a pause and a known GPS gap. Validate against GPX 1.1 and open in an independent importer. Check segment boundaries, fix timestamps and recorded-only coordinates.
- Exercise share cancellation, repeated export, low storage, source deletion while exporting and temporary file cleanup.
