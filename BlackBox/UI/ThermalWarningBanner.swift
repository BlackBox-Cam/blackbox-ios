import SwiftUI

struct ThermalWarningBanner: View {
    let warningState: ThermalWarningState
    let addsOuterHorizontalPadding: Bool
    let onDismiss: () -> Void

    init(
        warningState: ThermalWarningState,
        addsOuterHorizontalPadding: Bool = true,
        onDismiss: @escaping () -> Void
    ) {
        self.warningState = warningState
        self.addsOuterHorizontalPadding = addsOuterHorizontalPadding
        self.onDismiss = onDismiss
    }

    var body: some View {
        content
            .modifier(HorizontalInsetIfNeeded(isEnabled: addsOuterHorizontalPadding))
    }
}

private extension ThermalWarningBanner {
    var content: some View {
        HStack(alignment: .top) {
            HStack(alignment: .top) {
                Image(systemName: "thermometer.sun.fill")
                    .foregroundStyle(AppTheme.warningColor)
                    .accessibilityHidden(true)

                VStack(alignment: .leading) {
                    Text(warningState.title)
                        .font(.headline)

                    Text(warningState.message)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)

            Spacer()

            Button("Dismiss", systemImage: "xmark", action: onDismiss)
                .labelStyle(.iconOnly)
                .accessibilityLabel("Dismiss thermal warning")
        }
        .padding()
        .background(AppTheme.warningColor.opacity(0.12))
        .clipShape(.rect(cornerRadius: 12))
    }
}

private struct HorizontalInsetIfNeeded: ViewModifier {
    let isEnabled: Bool

    func body(content: Content) -> some View {
        if isEnabled {
            content.padding(.horizontal)
        } else {
            content
        }
    }
}
