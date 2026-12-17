-- Synthetic Phase 1 upgrade fixture based on DatabaseManager.createTables().

PRAGMA foreign_keys = ON;

BEGIN;

CREATE TABLE session (
    id TEXT PRIMARY KEY,
    startTime DATETIME NOT NULL,
    endTime DATETIME,
    status TEXT NOT NULL DEFAULT 'active',
    totalDistanceMetres DOUBLE NOT NULL DEFAULT 0,
    averageSpeedKmh DOUBLE NOT NULL DEFAULT 0,
    topSpeedKmh DOUBLE NOT NULL DEFAULT 0,
    totalFileSizeBytes INTEGER NOT NULL DEFAULT 0
);

CREATE TABLE locationPoint (
    id TEXT PRIMARY KEY,
    sessionId TEXT NOT NULL REFERENCES session(id) ON DELETE CASCADE,
    latitude DOUBLE NOT NULL,
    longitude DOUBLE NOT NULL,
    altitudeMetres DOUBLE,
    speedKmh DOUBLE NOT NULL,
    accuracyMetres DOUBLE NOT NULL,
    timestamp DATETIME NOT NULL,
    isEstimated BOOLEAN NOT NULL DEFAULT 0
);

CREATE TABLE videoChunk (
    id TEXT PRIMARY KEY,
    sessionId TEXT NOT NULL REFERENCES session(id) ON DELETE CASCADE,
    filePath TEXT NOT NULL,
    startTime DATETIME NOT NULL,
    endTime DATETIME NOT NULL,
    fileSizeBytes INTEGER NOT NULL,
    codec TEXT NOT NULL,
    resolution TEXT NOT NULL
);

CREATE TABLE editedClip (
    id TEXT PRIMARY KEY,
    sourceSessionIds TEXT NOT NULL,
    sourceChunkIds TEXT NOT NULL,
    filePath TEXT NOT NULL,
    clipType TEXT NOT NULL,
    startTime DATETIME NOT NULL,
    endTime DATETIME NOT NULL,
    durationSeconds DOUBLE NOT NULL,
    fileSizeBytes INTEGER NOT NULL,
    codec TEXT NOT NULL,
    resolution TEXT NOT NULL,
    createdAt DATETIME NOT NULL,
    mergeParts TEXT
);

INSERT INTO session VALUES
    ('drive-completed', '2026-01-01 10:00:00.000', '2026-01-01 10:02:00.000', 'completed', 2400, 72, 80, 1024),
    ('drive-interrupted', '2026-01-01 11:00:00.000', NULL, 'active', 0, 0, 0, 0);

INSERT INTO locationPoint VALUES
    ('fix-1', 'drive-completed', 5.600123, -0.200456, 30, 64, 5, '2026-01-01 10:00:00.000', 0),
    ('fix-2', 'drive-completed', 5.610123, -0.200456, NULL, 72, 7, '2026-01-01 10:01:00.000', 0),
    ('fix-3', 'drive-completed', 5.620123, -0.200456, 32, 80, 9, '2026-01-01 10:02:00.000', 1),
    ('fix-4', 'drive-interrupted', 5.630123, -0.210456, NULL, 25, 9, '2026-01-01 11:01:00.000', 0);

INSERT INTO videoChunk VALUES
    ('chunk-1', 'drive-completed', '/legacy/Documents/BlackBox/sessions/drive-completed/chunks/chunk-1.mp4',
     '2026-01-01 10:00:00.000', '2026-01-01 10:02:00.000', 1024, 'h264', '1280x720');

INSERT INTO editedClip VALUES
    ('clip-1', '["drive-completed"]', '["chunk-1"]', '/legacy/Documents/BlackBox/clips/clip-1.mp4',
     'trimmed', '2026-01-01 10:00:10.000', '2026-01-01 10:00:15.000', 5, 512, 'h264', '1280x720',
     '2026-01-01 10:03:00.000', NULL);

COMMIT;
