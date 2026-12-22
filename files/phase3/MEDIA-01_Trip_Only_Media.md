# MEDIA-01 — Trip Only media capture

[Phase 3 PRD](../BlackBox_PRD_Phase3.md) · [Implementation plan](../BlackBox_Phase3_Implementation_Plan.md) · [Guide index](../BlackBox_Phase3_Feature_Implementation_Guide.md)

**Start here** — [TrackingTripView](../../BlackBox/Features/Recording/TrackingTripView.swift), [TrackingTripController](../../BlackBox/Services/TrackingTripController.swift), [LocationService](../../BlackBox/Services/LocationService.swift), [StorageService](../../BlackBox/Services/StorageService.swift), [LocationPayloadCipher](../../BlackBox/Services/LocationPayloadCipher.swift). GPS-only tracking currently owns its state independently of camera capture.

## Build sequence

1. Add **Capture moment** to the foreground active Trip Only screen. Keep the GPS controller active behind the capture presentation. Create a short-lived capture session only in response to a photo or video request. Camera denial returns the driver to tracking with an explanation. Default short-video audio to on. Show a mute control before capture and request microphone access when recording starts with audio enabled. A muted, denied or unavailable microphone yields a visibly silent capture option. Photo capture uses camera access only.
2. Bind a draft to the active trip ID before capturing. Save the shutter timestamp or the first accepted video timestamp on the common trip clock. Select the location valid at that time from reliable fixes. Persist unplaced status if the fix is unavailable, then let review attach an original recorded point with manual placement provenance. Keep the capture timestamp independent from any later placement.
3. Support preview, Save and Discard. Show an elapsed timer and stop control and enforce the 30-second capture cap in the recorder. If arrival or manual Stop ends the trip mid-capture, close the GPS trip at its normal end time and finalize any recoverable portion as a draft for the same trip ID. Offer **Save** and **Discard** on return, including after relaunch. Route Stop and the capture cap through the same finalization so simultaneous events cannot create two drafts.
4. Persist saved bytes and metadata using stable attachment identity and a recoverable temporary path. Check storage for stills, clips and thumbnails. Back out or reconcile partial writes without losing other attachments, the recorded trace or session. On foreground loss, interruption or cancellation, tear down temporary capture resources, including any audio session, while GPS uses its normal lifecycle.
5. Expose the saved item to [trip review](REVIEW-01_Trip_Media_Review.md) and the shared moments list. Keep the session mode Trip Only. Deleting or manually placing an unplaced item affects only that attachment. Limit new media to in-app capture during the trip.

## Verification

- Take a photo and a short clip at distinct fixes. Confirm the route and elapsed time continue during capture/preview and that each file reopens from its own pin.
- Verify default audio, mute, the 30-second cap, photo capture without a microphone request, and silent clips after microphone denial. Test camera denial, stale GPS, manual placement, lock before and during capture, low space and cancellation. Trigger manual and automatic trip end during capture, including near the cap, and verify the trip end timestamp and one recoverable draft with working Save and Discard.
- Verify the app does not access the camera for ordinary GPS-only or locked automatic starts. Reopen after an interrupted save. Confirm one saved item per capture and deletion leaves route statistics intact.
