import SwiftUI

/// A small label over footage or thumbnails (Trimmed, Merged, durations, burned-in timestamp).
/// Fixed dark glass so it reads over any frame, independent of the app theme.
struct FootageBadge: View {
    let text: String
    var isNumeric = false

    var body: some View {
        Text(text)
            .textStyle(isNumeric ? .timestamp : .tabLabel)
            .foregroundStyle(Palette.onFootage)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Palette.footageBadge, in: .rect(cornerRadius: Radius.xs))
    }
}
