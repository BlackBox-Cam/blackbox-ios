import SwiftUI

/// A drive figure on the Summary and Session detail screens: a design-system `StatTile` that
/// takes an already formatted measurement ("28.4 km", "41 km/h", "176 MB") and mutes its unit.
struct SessionSummaryMetricCard: View {
    let title: String
    let value: String
    /// The drive pages' three-across tiles use `.regular` (20pt), as the design sizes them.
    var size: StatTile.Size = .large

    var body: some View {
        let parts = Self.split(value)
        StatTile(label: title, value: parts.value, unit: parts.unit, size: size)
    }

    /// Splits a trailing unit off a formatted measurement. A value with no unit,
    /// such as a duration or a count, is returned whole.
    static func split(_ formatted: String) -> (value: String, unit: String?) {
        guard let separator = formatted.lastIndex(where: { $0.isWhitespace }) else {
            return (formatted, nil)
        }

        let unit = String(formatted[formatted.index(after: separator)...])
        guard !unit.isEmpty, !unit.contains(where: \.isNumber) else {
            return (formatted, nil)
        }

        return (String(formatted[..<separator]), unit)
    }
}
