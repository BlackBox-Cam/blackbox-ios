# SCHED-01 — Scheduled trip starts

[Phase 3 PRD](../BlackBox_PRD_Phase3.md) · [Implementation plan](../BlackBox_Phase3_Implementation_Plan.md) · [Guide index](../BlackBox_Phase3_Feature_Implementation_Guide.md)

**Start here** — [PlannedTripViewModel](../../BlackBox/Features/Planning/PlannedTripViewModel.swift), [PlannedEndpointPicker](../../BlackBox/Features/Planning/PlannedEndpointPicker.swift), [EncryptedPlannedTrips](../../BlackBox/Services/EncryptedPlannedTrips.swift), [PlannedTripAutomation](../../BlackBox/Services/PlannedTripAutomation.swift), [TripController](../../BlackBox/Services/TripController.swift), [AppLauncher](../../BlackBox/App/AppLauncher.swift).

## Planner and persistence

1. Offer **Schedule start** on a confirmed itinerary with any valid origin, including a search result, pin, current fix, template or route reused from History. Allow multiple confirmed one-time trips on the same day. Show the origin, scheduled date and time, time zone, requested mode, status and missed-start reason for each plan.
2. Extend the encrypted planned-trip store to retain a collection of schedule snapshots. Each has a stable schedule ID, revision, scheduled instant and display time zone, confirmation order, origin, requested mode and itinerary, plus lifecycle state and any linked recording ID. Keep the actual start time separate. Persist enough arrival state to distinguish a driver already at the origin on confirmation from a later entrance. Legacy plans decode without a schedule. Templates and History reuse create independent plans.
3. On edit, reschedule or cancel, save the latest plan revision before reconciling location triggers and pending reminders. Reject callbacks for superseded revisions during evaluation and again under the final start claim. Apply the saved origin, date and time to the same revision. Time-zone changes update presentation without moving the agreed instant.

## Start evaluation

Evaluate in the foreground, on an eligible location update or wake, after an active trip ends, and on app restoration. Reuse the Phase 2 start-area and fix-freshness rules. A timer or reminder can prompt evaluation when the app is already able to run. Treat delayed or absent runtime as an input and reconcile from reliable location and trip events when the app next runs. Record actual start at successful recording activation. Use available evidence of trip ownership at the scheduled instant for conflict classification, including a paused trip or a trip at an intermediate stop.

| Situation | Expected outcome |
| --- | --- |
| Driver confirms a schedule while already inside the start area | Wait until due. **Start now** can consume the schedule, and a verified exit followed by re-entry can trigger an early start. An initial inside fix alone does not establish an arrival. |
| Driver reaches the origin before the scheduled time | Start immediately when presence and arrival are verified and the trip owner is free. If another trip is active, retain the plan. A later verified arrival before the scheduled time can still start it. Otherwise evaluate it when due. |
| Scheduled time arrives and another trip is ongoing | Show **Missed start · Another trip was active**. Offer **Start now** after the active trip ends or **Reschedule**. Keep this reason even if the driver later reaches the origin. |
| Scheduled time arrives with no active trip and a fresh eligible fix inside the origin area | Start through the shared claim. |
| Scheduled time arrives and the driver is away or presence cannot be verified | Show **Missed start · Waiting for arrival**. Keep the plan armed until start, cancel or reschedule. |
| A plan waiting for arrival verifies a late arrival | Start if the trip owner is free. If another trip is active, keep the plan waiting and recheck on trip end. Start only with a fresh eligible fix still inside the area. |
| Several plans are eligible at once | Offer the claim to the earliest scheduled instant, then confirmation order. Reevaluate the others against the resulting active state. |

Use one durable trip claim for this flow, ordinary armed starts and **Start now**. Bind the schedule to the resulting trip so replay or recovery finds the same start. Mark it consumed only once and recover a failed start attempt without leaving a duplicate trip or a false started status. Use the requested mode for an eligible foreground start. Use Trip Only for an eligible locked or background start and retain the original stops and final-destination completion rules. Validate which plans can be evaluated under real device wake conditions. Expose waiting or missed status when runtime or location evidence is unavailable. [Apple background task scheduling](https://developer.apple.com/documentation/backgroundtasks/bgtaskrequest/earliestbegindate)

## Notifications

- Request notification authorization when scheduling if the decision is pending. Schedule a local reminder 10 minutes before the agreed instant or issue it on confirmation when the instant is at most 10 minutes away. Key pending reminder requests to the schedule, reconcile them to its latest revision after edits or recovery, and cancel them after cancellation, a missed start or an actual start. Keep reminder copy about the scheduled time.
- Enqueue the automatic start or end notification from the corresponding durable trip transition, with a stable event identity for retry and deduplication. Use successful recording start and confirmed trip end as the notification triggers. Keep origin and destination out of Lock Screen status copy. Manual actions do not produce an automatic start or end notification. Notification denial leaves scheduling and tracking usable. [Apple local notification scheduling](https://developer.apple.com/documentation/usernotifications/scheduling-a-notification-locally-from-your-app)

## Verification

- Confirm multiple schedules on one day from current, searched, pinned and reused origins. Test origin and time edits, cancellation, permission denial, time-zone changes, stale callbacks and reopening. Verify each event uses the same latest revision as its reminder.
- Replay early arrival, saving at the origin, exit/re-entry, due-time presence, late arrival and overlap at the scheduled instant. Include an overlap with a paused or stopped-at-waypoint trip, several plans becoming eligible together, and a manual start racing an automatic start. Verify one start, stable missed reason, correct priority and actual start time.
- Test a late-arrival plan that reaches the origin during another trip. Finish the active trip once while still at the origin and once after leaving it. Replay delayed wake with recorded evidence of an ongoing trip at the scheduled time and without a fresh fix.
- Test on physical iPhones in foreground, locked and background states, including when the app receives no eligible wake. Verify GPS-only background start, stop visit continuity and normal automatic end at the final destination. Verify one automatic start and end notification per corresponding event, reminder updates and cancellation, and denial of notification permission.
