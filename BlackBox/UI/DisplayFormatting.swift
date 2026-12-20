import Foundation

enum DisplayFormatting {
    enum SessionDurationStyle {
        case paddedHours
        case adaptiveHistoryList
    }

    /// Distance split into number and unit, for layouts that mute the unit: ("28.4", "km").
    static func distanceParts(_ metres: Double) -> (value: String, unit: String) {
        if metres >= 1_000 {
            return ((metres / 1_000).formatted(.number.precision(.fractionLength(1))), "km")
        }

        return (metres.formatted(.number.precision(.fractionLength(0))), "m")
    }

    /// A rough driving time for a route preview: "about 24 min", "about 1 h 5 min".
    static func approximateDriveTime(seconds: Double) -> String {
        let minutes = max(1, Int((seconds / 60).rounded()))
        guard minutes >= 60 else { return "about \(minutes) min" }
        let remainder = minutes % 60
        return remainder == 0 ? "about \(minutes / 60) h" : "about \(minutes / 60) h \(remainder) min"
    }

    static func distance(_ metres: Double) -> String {
        if metres >= 1_000 {
            return "\((metres / 1_000).formatted(.number.precision(.fractionLength(1)))) km"
        }

        return "\(metres.formatted(.number.precision(.fractionLength(0)))) m"
    }

    static func distance(_ result: TripDistance) -> String {
        switch result.coverage {
        case .available: distance(result.metres)
        case .partial: "\(distance(result.metres)) (partial)"
        case .unavailable: "Unavailable"
        }
    }

    static func distance(for session: Session) -> String {
        guard let coverage = session.distanceCoverage else { return distance(session.totalDistanceMetres) }
        return distance(TripDistance(metres: session.totalDistanceMetres, coverage: coverage))
    }

    static func sessionDuration(
        seconds duration: TimeInterval,
        style: SessionDurationStyle
    ) -> String {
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

    /// The recording setup as a chip reads it: "1080p · 30 fps".
    static func qualitySummary(_ preset: RecordingQualityPreset) -> String {
        "\(resolutionLabel(preset)) · \(preset.frameRate.formatted(.number)) fps"
    }

    static func resolutionLabel(_ preset: RecordingQualityPreset) -> String {
        switch preset {
        case .high: "1080p"
        case .standard, .compact: "720p"
        }
    }

    /// Translates free space into what it means for the driver, using the preset's
    /// average bitrates: "About 55 hours of recording left".
    static func recordingTimeLeft(bytes: Int64, preset: RecordingQualityPreset) -> String {
        guard let seconds = recordingSeconds(bytes: bytes, preset: preset) else {
            return "No recording time left"
        }

        let hours = seconds / 3_600
        if hours >= 1 {
            let wholeHours = Int(hours.rounded(.down))
            return "About \(wholeHours.formatted(.number)) \(wholeHours == 1 ? "hour" : "hours") of recording left"
        }

        let minutes = max(1, Int((hours * 60).rounded(.down)))
        return "About \(minutes.formatted(.number)) min of recording left"
    }

    /// Compact recording time for banners: "1 h 40 min", "42 min" or "under 1 min".
    static func recordingDuration(bytes: Int64, preset: RecordingQualityPreset) -> String {
        guard let seconds = recordingSeconds(bytes: bytes, preset: preset) else {
            return "no time"
        }

        let minutes = Int(seconds / 60)
        guard minutes >= 1 else { return "under 1 min" }
        guard minutes >= 60 else { return "\(minutes.formatted(.number)) min" }

        let remainder = minutes % 60
        let paddedRemainder = remainder < 10 ? "0\(remainder)" : "\(remainder)"
        return "\((minutes / 60).formatted(.number)) h \(paddedRemainder) min"
    }

    /// Seconds of video `bytes` holds at the preset's average bitrates; `nil` when none.
    private static func recordingSeconds(bytes: Int64, preset: RecordingQualityPreset) -> Double? {
        let bytesPerSecond = Double(preset.averageVideoBitRate + preset.audioBitRate) / 8
        guard bytesPerSecond > 0, bytes > 0 else { return nil }
        return Double(bytes) / bytesPerSecond
    }

    /// Time of day for titles and ranges, in the user's locale ("08:12" or "8:12 AM").
    static func timeOfDay(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }

    /// Time of day with seconds, for a GPS point: "08:31:12" or "8:31:12 AM".
    static func timeWithSeconds(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .standard)
    }

    /// "5.63720° N, 0.16500° W": five decimals and a hemisphere, as the design writes coordinates.
    static func coordinate(latitude: Double, longitude: Double) -> String {
        let format = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(5))
        let northSouth = "\(abs(latitude).formatted(format))° \(latitude >= 0 ? "N" : "S")"
        let eastWest = "\(abs(longitude).formatted(format))° \(longitude >= 0 ? "E" : "W")"
        return "\(northSouth), \(eastWest)"
    }

    /// Day label for grouping and subtitles: "Today", "Yesterday" or "16 Dec".
    static func dayLabel(_ date: Date, calendar: Calendar = .current) -> String {
        if calendar.isDateInToday(date) {
            return "Today"
        }

        if calendar.isDateInYesterday(date) {
            return "Yesterday"
        }

        return date.formatted(.dateTime.day().month(.abbreviated))
    }

    /// "Today, 08:12": how a drive or clip is named, never by file name.
    static func dayAndTime(_ date: Date) -> String {
        "\(dayLabel(date)), \(timeOfDay(date))"
    }

    /// "Today · 08:12 – 08:54" (en dash for time ranges, middle dot between facts).
    static func driveTimeRange(start: Date, end: Date?) -> String {
        guard let end else {
            return "\(dayLabel(start)) · \(timeOfDay(start))"
        }

        return "\(dayLabel(start)) · \(timeOfDay(start)) – \(timeOfDay(end))"
    }

    /// Compact duration for row titles: "42 min" or "1 h 05 min".
    static func shortDuration(seconds: TimeInterval) -> String {
        let minutes = Int(seconds / 60)
        if minutes >= 60 {
            let remainder = minutes % 60
            let paddedRemainder = remainder < 10 ? "0\(remainder)" : "\(remainder)"
            return "\((minutes / 60).formatted(.number)) h \(paddedRemainder) min"
        }

        return "\(minutes.formatted(.number)) min"
    }

    static func fileSize(_ bytes: Int64) -> String {
        bytes.formatted(.byteCount(style: .file))
    }

    /// The date stamp over footage: "16 DEC 2026 · 08:36:51".
    static func footageTimestamp(_ date: Date) -> String {
        let day = date.formatted(.dateTime.day().month(.abbreviated).year()).uppercased()
        let time = date.formatted(.dateTime.hour().minute().second())
        return "\(day) · \(time)"
    }

    /// A playback position: "12:04", or "1:02:04" past an hour.
    static func playbackTime(_ seconds: Double) -> String {
        let totalSeconds = max(0, Int(seconds.isFinite ? seconds.rounded(.down) : 0))
        let pattern: Duration.TimeFormatStyle.Pattern = totalSeconds >= 3_600
            ? .hourMinuteSecond
            : .minuteSecond(padMinuteToLength: 1)
        return Duration.seconds(totalSeconds).formatted(.time(pattern: pattern))
    }
}
