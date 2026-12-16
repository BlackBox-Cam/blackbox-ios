import Foundation

enum DisplayFormatting {
    enum SessionDurationStyle {
        case paddedHours
        case adaptiveHistoryList
    }

    static func distance(_ metres: Double) -> String {
        if metres >= 1_000 {
            return "\((metres / 1_000).formatted(.number.precision(.fractionLength(1)))) km"
        }

        return "\(metres.formatted(.number.precision(.fractionLength(0)))) m"
    }

    static func sessionDuration(
        start: Date,
        end: Date?,
        style: SessionDurationStyle
    ) -> String {
        let duration = max(0, (end ?? .now).timeIntervalSince(start))

        switch style {
        case .paddedHours:
            return Duration.seconds(duration).formatted(
                .time(pattern: .hourMinuteSecond(padHourToLength: 2))
            )
        case .adaptiveHistoryList:
            if duration >= 3_600 {
                return Duration.seconds(duration).formatted(
                    .time(pattern: .hourMinuteSecond(padHourToLength: 1))
                )
            }

            return Duration.seconds(duration).formatted(
                .time(pattern: .minuteSecond(padMinuteToLength: 1))
            )
        }
    }
}
