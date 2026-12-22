# MEDIA-01 — Trip Only media capture

[Phase 3 PRD](../BlackBox_PRD_Phase3.md) · [Implementation plan](../BlackBox_Phase3_Implementation_Plan.md) · [Guide index](../BlackBox_Phase3_Feature_Implementation_Guide.md)

**Start here** — [TrackingTripView](../../BlackBox/Features/Recording/TrackingTripView.swift), [TrackingTripController](../../BlackBox/Services/TrackingTripController.swift), [LocationService](../../BlackBox/Services/LocationService.swift), [StorageService](../../BlackBox/Services/StorageService.swift), [LocationPayloadCipher](../../BlackBox/Services/LocationPayloadCipher.swift). GPS-only tracking currently owns its state independently of camera capture.

## Build sequence

1. Add **Capture moment** to the foreground active Trip Only screen. Keep the GPS controller active behind the capture presentation. Create a short-lived capture session only in response to a photo or video request. Camera denial returns the driver to tracking with an explanation. A microphone request is tied to enabling clip audio; silent video remains usable.
2. Bind a draft to the active trip ID before capturing. Save the shutter timestamp or the first accepted video timestamp on the common trip clock. Select the location valid at that time from reliable fixes. Persist unplaced status if the fix is unavailable, then let review attach an original recorded point with manual placement provenance. Keep the capture timestamp independent from any later placement.
3. Support preview, Save and Discard. Use a bounded clip timer and visible stop control. The PRD proposes 30 seconds for device testing. Keep the cap, audio default and draft behavior configurable until approved. If arrival or manual Stop ends the trip while capturing, the proposed behavior is to close the capture using the confirmed trip owner and retain a recoverable draft where possible.
4. Persist saved bytes and metadata using stable attachment identity and a recoverable temporary path. Check storage for stills, clips and thumbnails. Back out or reconcile partial writes without losing other attachments, the recorded trace or session. On foreground loss, interruption or cancellation, tear down temporary capture resources, including any audio session, while GPS uses its normal lifecycle.
5. Expose the saved item to [trip review](REVIEW-01_Trip_Media_Review.md) and the shared moments list. Keep the session mode Trip Only. Deleting or editing placement affects the individual attachment.

## Verification

- Take a photo and a short clip at distinct fixes. Confirm the route and elapsed time continue during capture/preview and that each file reopens from its own pin.
- Test denied permissions, silent clips, discard, stale GPS, manual placement, lock before and during capture, low space, cancellation, and normal or automatic trip end while the capture is in progress.
- Verify the app does not access the camera for ordinary GPS-only or locked automatic starts. Reopen after an interrupted save. Confirm one saved item per capture and deletion leaves route statistics intact.
