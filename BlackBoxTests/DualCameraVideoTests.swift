internal import AVFoundation
import Foundation
import Testing
@testable import BlackBox

@MainActor
struct DualCameraVideoTests {
    @Test func coverageKeepsCameraLossAndSkipsThePause() {
        let start = Date(timeIntervalSinceReferenceDate: 780_000_000)
        let chunks = [
            chunk(.rear, from: 0, to: 4, start: start),
            chunk(.front, from: 1, to: 3, start: start),
            chunk(.front, from: 7, to: 8, start: start)
        ]
        let sections = CombinedVideoCoverage(chunks: chunks).sections
        #expect(sections.map { $0.range.lowerBound.timeIntervalSince(start) } == [0, 1, 3, 7])
        #expect(sections.map { $0.rear != nil } == [true, true, true, false])
        #expect(sections.map { $0.front != nil } == [false, true, false, true])
        let timeline = PlaybackTimeline(ranges: sections.map(\.range))
        #expect(timeline.playbackSeconds(atRecordedDate: start.addingTimeInterval(6), playbackDuration: 5) == nil)
        #expect(timeline.recordedDate(atPlaybackSeconds: 4, playbackDuration: 5) == start.addingTimeInterval(7))
    }

    @Test func exportsBothCamerasAndAnIntervalWithOnlyOneFeed() async throws {
        let fixture = try #require(Bundle.main.url(forResource: "synthetic-playback", withExtension: "mp4"))
        let directory = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let rear = directory.appending(path: "rear.mp4")
        let front = directory.appending(path: "front.mp4")
        try FileManager.default.copyItem(at: fixture, to: rear)
        try FileManager.default.copyItem(at: fixture, to: front)
        let start = Date(timeIntervalSinceReferenceDate: 780_000_000)
        let chunks = [
            chunk(.rear, from: 0, to: 5, start: start, url: rear),
            chunk(.front, from: 0, to: 3, start: start, url: front)
        ]
        let output = directory.appending(path: "combined.mp4")
        let spans: [TripVideoOutput.RecordedSpan]
        do {
            spans = try await CombinedVideoRenderer.export(chunks: chunks, to: output)
        } catch {
            let control = try #require(AVAssetExportSession(asset: AVURLAsset(url: rear), presetName: AVAssetExportPreset1280x720))
            do {
                try await control.export(to: directory.appending(path: "control.mp4"), as: .mp4)
            } catch let controlError {
                Issue.record("The single-file encoding control also failed: \(controlError)")
            }
            throw error
        }
        #expect(spans.map(\.chunkIDs) == [["rear-0", "front-0"], ["rear-0"]])
        let asset = AVURLAsset(url: output)
        let videos = try await asset.loadTracks(withMediaType: .video)
        let audios = try await asset.loadTracks(withMediaType: .audio)
        let duration = try await asset.load(.duration)
        #expect(videos.count == 1)
        #expect(audios.count == 1)
        #expect(abs(duration.seconds - 5) < 0.1)
    }

    private func chunk(
        _ role: TripVideoRole, from lower: TimeInterval, to upper: TimeInterval,
        start: Date, url: URL = URL(fileURLWithPath: "/synthetic.mp4")
    ) -> VideoChunk {
        VideoChunk(
            id: "\(role.rawValue)-\(Int(lower))", sessionId: "dual-fixture",
            filePath: url.path, startTime: start.addingTimeInterval(lower),
            endTime: start.addingTimeInterval(upper), fileSizeBytes: 51_404, codec: "h264",
            storedRole: role, resolution: "1280x720"
        )
    }
}
