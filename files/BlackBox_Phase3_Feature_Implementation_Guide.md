# BlackBox iOS Phase 3 Feature Implementation Guides

Start with the [Phase 3 PRD](BlackBox_PRD_Phase3.md) for requirements and the [implementation plan](BlackBox_Phase3_Implementation_Plan.md) for milestones, dependency and release expectations. The guides use `develop/main` at `cba8f70` as the current Swift baseline. Names, storage and API strategies for new components are proposals unless they are confirmed by the PRD.

| Requirement | Feature guide | Implement with |
| --- | --- | --- |
| DUAL-01 | [Simultaneous front and rear recording](phase3/DUAL-01_Dual_Camera_Recording.md) | Shared trip/media contract, media review, map playback and clip export |
| MEDIA-01 | [Trip Only media capture](phase3/MEDIA-01_Trip_Only_Media.md) | GPS-only lifecycle, default clip audio, interrupted drafts and encrypted placement |
| REVIEW-01 | [Trip media review and management](phase3/REVIEW-01_Trip_Media_Review.md) | Summary/History, media availability, stop visits, lifecycle and sharing |
| EVENT-01 | [Manual bookmarks](phase3/EVENT-01_Manual_Bookmarks.md) | Shared trip time, media review, playback and clip creation |
| PLAY-01 | [Map-synced playback](phase3/PLAY-01_Map_Synced_Playback.md) | Camera roles, per-role coverage and recorded route fixes |
| CLIP-01 | [Save and protect a bookmarked clip](phase3/CLIP-01_Protected_Clips.md) | Trim/export provenance, storage accounting and cleanup |
| STOPS-01 | [Intermediate stops, visits and dwell](phase3/STOPS-01_Intermediate_Stops.md) | Five intermediate stops, ordered OSRM routing, dwell and the active trip lifecycle |
| SCHED-01 | [Scheduled trip starts](phase3/SCHED-01_Scheduled_Trip_Starts.md) | Multiple schedules, early and late arrival, missed starts, notifications and the shared trip claim |
| PLAN-01 | [Saved trip templates](phase3/PLAN-01_Trip_Templates.md) | Stops, independent schedules, Phase 2 planned-trip flow and History reuse |
| EXPORT-01 | [GPS-only trip exports](phase3/EXPORT-01_GPS_Trip_Exports.md) | Recorded route image, speed metrics, GPX sections and the existing file share flow |
| SUGGEST-01 | [Suggested incident bookmarks](phase3/SUGGEST-01_Incident_Suggestions.md) | Manual bookmarks and an evidence-gated road-testing pilot |

For changes that span guides, use the plan’s [integration contracts](BlackBox_Phase3_Implementation_Plan.md#3-integration-contracts). In particular, camera roles and map playback share one trip timeline, stop visits use itinerary state without changing video recording, scheduled starts reuse the current durable trip claim, and any new coordinates use existing at-rest location protection. Keep suggestions disabled for release pending the approved road test.
