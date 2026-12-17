import SwiftUI

struct RecordedRouteFixDetails: View {
    let fix: RecordedRoute.Fix
    let speed: String
    let onPrevious: (() -> Void)?
    let onNext: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s6) {
            HStack {
                Text(fix.timestamp, format: .dateTime.month().day().hour().minute().second())
                    .textStyle(.bodyStrong)
                Spacer()
                Button {
                    onPrevious?()
                } label: {
                    Label("Previous GPS fix", systemImage: "chevron.left")
                        .labelStyle(.iconOnly)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(.rect)
                }
                .disabled(onPrevious == nil)
                Button {
                    onNext?()
                } label: {
                    Label("Next GPS fix", systemImage: "chevron.right")
                        .labelStyle(.iconOnly)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(.rect)
                }
                .disabled(onNext == nil)
            }

            let format = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(5))
            Text("Latitude \(fix.latitude.formatted(format)), longitude \(fix.longitude.formatted(format))")
                .textStyle(.caption)
            Text(speed)
                .textStyle(.caption)
                .foregroundStyle(Palette.inkMuted)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Selected GPS fix")
    }
}
