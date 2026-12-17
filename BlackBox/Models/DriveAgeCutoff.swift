import Foundation

/// The ages "Delete drives older than…" offers.
enum DriveAgeCutoff: CaseIterable, Identifiable {
    case oneWeek
    case oneMonth
    case threeMonths
    case sixMonths
    case oneYear

    var id: Self { self }

    var title: String {
        switch self {
        case .oneWeek: "1 week"
        case .oneMonth: "1 month"
        case .threeMonths: "3 months"
        case .sixMonths: "6 months"
        case .oneYear: "1 year"
        }
    }

    /// Drives that started before this moment count as older.
    func cutoffDate(from now: Date, calendar: Calendar = .current) -> Date {
        let components: DateComponents = switch self {
        case .oneWeek: DateComponents(day: -7)
        case .oneMonth: DateComponents(month: -1)
        case .threeMonths: DateComponents(month: -3)
        case .sixMonths: DateComponents(month: -6)
        case .oneYear: DateComponents(year: -1)
        }
        return calendar.date(byAdding: components, to: now) ?? now
    }
}

/// What a "Delete drives older than…" choice would remove, shown before confirming.
struct OldDrivesDeletion: Equatable {
    let cutoff: DriveAgeCutoff
    let sessionIDs: [String]
    let totalBytes: Int64
}
