# Phase 2 M0 baseline

Baseline checkout `179c59e` on `develop/phase-2`, checked 2026-12-17. Xcode built the Phase 1 app successfully before changes to the baseline materials.

## Database and GPS replay

[Phase 1 upgrade SQL](../files/phase2/fixtures/phase1-upgrade.sql) recreates the Phase 1 table layout with synthetic records. It includes a completed drive, an interrupted drive, four legacy checkpoints with nullable altitude and an estimated fix, one chunk path, and a trimmed clip with linked provenance. Paths and media sizes in the SQL are fixture metadata.

Create a fresh destination in a temporary directory:

```sh
fixture_dir=$(mktemp -d)
sqlite3 "$fixture_dir/blackbox.sqlite" < files/phase2/fixtures/phase1-upgrade.sql
sqlite3 "$fixture_dir/blackbox.sqlite" 'PRAGMA integrity_check;' 'PRAGMA foreign_key_check;'
```

Integrity returned `ok`, the foreign-key check returned zero rows, and the four tables contained 2 sessions, 4 fixes, 1 chunk, and 1 clip. M1 can use the fixture to check migration, legacy checkpoint parity, recovery, and clip provenance.

[GPS replay data](../files/phase2/fixtures/gps-replay.json) contains nine synthetic cases. Add the degree offsets to the origin, use the seconds field relative to any fixed start timestamp, and interleave lifecycle events with fixes by seconds. Use the expectations when implementing acceptance, section boundaries, and distance. The JSON passed structure, coordinate range, and ordering checks.

## Media baseline

[Synthetic playback fixture](../files/phase2/fixtures/synthetic-playback.mp4) is a five-second 1280×720 H.264 video at 24 fps with an AAC tone. FFprobe reported 51,404 bytes. It can exercise playback or serve as the media file for the five-second trimmed clip record after copying it to the clip's resolved path. Its size is specific to synthetic content.

## Pause behavior

Manual Pause in `ActiveSessionViewModel.togglePause()` stops the elapsed timer, clears the distance anchor, and persists paused status. Critical storage uses the same transition. The transition leaves the capture engine's attached writer enabled. Both writer append methods continue to admit samples while the writer is active. Consequently the media timeline can include time omitted by the elapsed timer. For M1, use the same paused interval to verify both the elapsed time and which samples survive finalization.

A macOS probe compiled the existing writer and submitted synthetic frames. The writer failed to finalize after the host reported a virtualization capability error, so the Pause finding comes from source inspection. No writer output established a measured pause-duration discrepancy.

## OSRM Route coverage

Public FOSSGIS OSRM driving smoke check with city-center coordinates. All three requests returned `Ok`. The distances are the service's route lengths and the snap distances describe how far the provider moved each input onto its graph.

| Corridor | Input coordinates (longitude, latitude) | Route length | Endpoint snaps |
| --- | --- | --- | --- |
| Accra–Tema | `-0.1870,5.6037` → `0.0003,5.6698` | 25.9 km | 13.7 m, 63.1 m |
| Accra–Kumasi | `-0.1870,5.6037` → `-1.6244,6.6885` | 247.9 km | 13.7 m, 4.2 m |
| Cape Coast–Takoradi | `-1.2466,5.1053` → `-1.7554,4.8845` | 80.6 km | 42.7 m, 36.3 m |

Use `https://routing.openstreetmap.de/routed-car/route/v1/driving/{start};{end}?overview=false` to repeat these probes. The BlackBox deployment, its graph version, route quality against driven roads, and OSRM Match accuracy remain for their respective milestones.

## Device checks

Physical-device checks were excluded from this M0 pass. The release plan still tracks actual iPhone capture and storage measurements, battery, OS region delivery, locked tracking, Keychain and protected database access, and interruption behavior.
