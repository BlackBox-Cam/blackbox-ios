import Testing
@testable import BlackBox

struct RecordingStorageCapacityTests {
    private let gb = RecordingStorageCapacity.bytesPerGB

    @Test func reducesAnOversizedCapAndKeepsValidSelections() {
        let capacity = RecordingStorageCapacity(availableBytes: 18 * gb + gb / 2)

        #expect(capacity.maximumCapGB == 13)
        #expect(capacity.adjustedCapGB(20) == 13)
        #expect(capacity.adjustedCapGB(10) == 10)
        #expect(capacity.adjustedCapGB(0) == 0)
        #expect(capacity.remainingBytes(capGB: 13, usedBytes: 4 * gb) == 9 * gb)
    }

    @Test(arguments: [0, 4, 5])
    func reserveExhaustionLeavesNoRecordingSpace(availableGB: Int) {
        let capacity = RecordingStorageCapacity(availableBytes: Int64(availableGB) * gb)

        #expect(!capacity.hasRecordingSpace)
        #expect(capacity.remainingBytes(capGB: 0, usedBytes: 0) == 0)
        #expect(capacity.remainingBytes(capGB: 20, usedBytes: 0) == 0)
        #expect(capacity.adjustedCapGB(20) == 20)
    }

    @Test func noLimitStillKeepsTheDeviceReserve() {
        let capacity = RecordingStorageCapacity(availableBytes: 6 * gb)

        #expect(capacity.hasRecordingSpace)
        #expect(capacity.remainingBytes(capGB: 0, usedBytes: 20 * gb) == gb)
    }
}
