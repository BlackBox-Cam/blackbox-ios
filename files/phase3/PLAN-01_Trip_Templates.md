# PLAN-01 — Saved trip templates

[Phase 3 PRD](../BlackBox_PRD_Phase3.md) · [Implementation plan](../BlackBox_Phase3_Implementation_Plan.md) · [Guide index](../BlackBox_Phase3_Feature_Implementation_Guide.md)

**Start here** — [PlannedTripViewModel](../../BlackBox/Features/Planning/PlannedTripViewModel.swift), [PlanPreviewView](../../BlackBox/Features/Planning/PlanPreviewView.swift), [SessionDetailViewModel](../../BlackBox/Features/History/SessionDetailViewModel.swift), [EncryptedPlannedTrips](../../BlackBox/Services/EncryptedPlannedTrips.swift), [DatabaseManager](../../BlackBox/Services/DatabaseManager.swift).

## Build sequence

1. Add a template identity that owns a name and a protected plan payload with start, ordered intermediate stops, destination, requested recording mode and automatic start/stop preference. Reuse existing encrypted plan payload handling and keep dual-camera preference compatible with the tested device matrix. Store data independently from the recorded trips and the single armed plan.
2. Offer **Save as template** on a confirmed plan and **Use this route again** on a drive with a recoverable original plan. Pre-fill a distinct editable draft. Keep opening and editing separate from arming and starting. Revise or remove templates without mutating previous trip snapshots. Preserve stored waypoint order.
3. On reuse, normalize obsolete or missing options with visible validation, keep confirmed points when offline and refresh the preview when connected. Resolve updated waypoint controls through [STOPS-01](STOPS-01_Intermediate_Stops.md) and hardware availability through [DUAL-01](DUAL-01_Dual_Camera_Recording.md).
4. Reusing a template or History route creates a plan without an inherited schedule. For a new schedule, confirm the reused origin or edit it using the usual picker, then choose a time under [SCHED-01](SCHED-01_Scheduled_Trip_Starts.md). Existing arming, foreground start, locked GPS-only start and final arrival rules apply to the new plan.

## Verification

- Create, rename, edit, delete and reopen a saved template with stops. Replace a stop after pre-fill and confirm the template and originating History entry are unchanged unless separately edited.
- Reuse a Phase 2 two-point plan and a Phase 3 multi-stop drive from History. Verify offline confirmed plans, preview races, explicit arming, repeated scheduling against the saved origin with independent state, and rejected unsupported media choices.
