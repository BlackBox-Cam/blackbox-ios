# SCHED-01 — Scheduled trip starts

[Phase 3 PRD](../BlackBox_PRD_Phase3.md) · [Implementation plan](../BlackBox_Phase3_Implementation_Plan.md) · [Guide index](../BlackBox_Phase3_Feature_Implementation_Guide.md)

**Start here** — [PlannedTripViewModel](../../BlackBox/Features/Planning/PlannedTripViewModel.swift), [PlannedEndpointPicker](../../BlackBox/Features/Planning/PlannedEndpointPicker.swift), [EncryptedPlannedTrips](../../BlackBox/Services/EncryptedPlannedTrips.swift), [PlannedTripAutomation](../../BlackBox/Services/PlannedTripAutomation.swift), [TripController](../../BlackBox/Services/TripController.swift), [AppLauncher](../../BlackBox/App/AppLauncher.swift).

## Build sequence

1. Preserve how the driver selected the origin. Show **Schedule start** only when they explicitly choose **Use current location** for the start and get a reliable fix. Save the verified coordinate and timestamp as an origin snapshot. Search, pins, templates, copied trips and use of current location at other waypoints are ineligible. If the origin changes, clear the schedule or require reconfirmation after a new current-location fix, as specified in the PRD.
2. Store the chosen future instant, time zone for display, window, plan revision and schedule state as one protected plan snapshot. Provide edit, cancellation, waiting and missed states. Re-evaluate after time-zone changes so displayed details remain intelligible and the agreed instant does not drift. Legacy plans decode without a schedule. Copying or reusing a template omits schedule state.
3. Add a common evaluation gate used by foreground time evaluation, eligible location wake and app restoration. Check newest plan revision, time at or after the chosen instant but within its window, a fresh fix near the saved origin, required authorization and absence of an active trip. Use the existing durable trip claim to serialize simultaneous attempts. Manual **Start now** wins through the same authority and consumes the schedule. Expose the actual start time separately from the scheduled time. In foreground use the requested mode. In eligible locked or background starts use GPS only.
4. Give scheduled plans the same stops and final destination policy as unscheduled plans. Reject old evaluations after edit or cancel. If the app receives runtime outside the window, mark the schedule missed and keep manual start/reschedule available. Evaluate the optional reminder separately and label it as a prompt. A timer, notification or earliest background task date provides no exact wake guarantee. Verify which triggers execute with real device states before making UX promises. [Apple earliest background start](https://developer.apple.com/documentation/backgroundtasks/bgtaskrequest/earliestbegindate)

## Verification

- Test current-location origin vs search/pin/copied origin, weak GPS, origin change, schedule edit and cancel, past time, time-zone presentation, active trip and foreground timing.
- Test outside origin, eligible locked GPS-only, denied location, absent runtime, missed start, manual Start now racing with an automatic evaluation, relaunch and encrypted plan restoration.
- Test a scheduled trip with intermediate stops. Verify schedule consumption does not duplicate trip state or change stop or final-arrival behavior.
