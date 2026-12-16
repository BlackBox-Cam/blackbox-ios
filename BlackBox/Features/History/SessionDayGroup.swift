import Foundation

/// Drives that started on the same calendar day, for History's day labels.
struct SessionDayGroup: Identifiable, Equatable {
    /// Start of the day the drives began on.
    let day: Date
    let sessions: [Session]

    var id: Date { day }

    /// "Today", "Yesterday" or "16 Dec".
    var label: String {
        DisplayFormatting.dayLabel(day)
    }

    /// Groups sessions by start day, keeping the incoming order within and across days.
    static func grouping(_ sessions: [Session], calendar: Calendar = .current) -> [SessionDayGroup] {
        var groups: [SessionDayGroup] = []

        for session in sessions {
            let day = calendar.startOfDay(for: session.startTime)
            if let lastIndex = groups.indices.last, groups[lastIndex].day == day {
                groups[lastIndex] = SessionDayGroup(day: day, sessions: groups[lastIndex].sessions + [session])
            } else {
                groups.append(SessionDayGroup(day: day, sessions: [session]))
            }
        }

        return groups
    }
}
