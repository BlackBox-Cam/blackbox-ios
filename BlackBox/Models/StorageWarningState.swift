import Foundation

enum StorageWarningState: Sendable, Equatable {
    case ok
    case warning(remainingBytes: Int64)
    case critical(remainingBytes: Int64)

    static let warningThresholdBytes: Int64 = 500 * 1_048_576
    static let criticalThresholdBytes: Int64 = 100 * 1_048_576

    var remainingBytes: Int64? {
        switch self {
        case .ok:
            return nil
        case .warning(let remainingBytes), .critical(let remainingBytes):
            return remainingBytes
        }
    }

    var isWarning: Bool {
        switch self {
        case .warning, .critical:
            return true
        case .ok:
            return false
        }
    }
}
