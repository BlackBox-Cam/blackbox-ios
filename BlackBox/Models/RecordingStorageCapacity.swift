import Foundation

nonisolated struct RecordingStorageCapacity: Sendable {
    static let bytesPerGB: Int64 = 1_073_741_824
    static let reserveBytes = 5 * bytesPerGB
    static let unavailableMessage = "BlackBox needs more than 5 GB of available device storage to record. Free up space and try again."

    let availableBytes: Int64

    var recordableBytes: Int64 {
        max(0, availableBytes - Self.reserveBytes)
    }

    var maximumCapGB: Int {
        Int(recordableBytes / Self.bytesPerGB)
    }

    var hasRecordingSpace: Bool {
        recordableBytes > 0
    }

    func adjustedCapGB(_ selected: Int) -> Int {
        // Zero is the persisted No limit option. Keep the selection if no whole-GB cap fits.
        guard selected > 0, maximumCapGB > 0 else { return selected }
        return min(selected, maximumCapGB)
    }

    func remainingBytes(capGB: Int, usedBytes: Int64) -> Int64 {
        guard capGB > 0 else { return recordableBytes }
        let limit = min(Int64(capGB) * Self.bytesPerGB, recordableBytes)
        return max(0, limit - usedBytes)
    }
}
