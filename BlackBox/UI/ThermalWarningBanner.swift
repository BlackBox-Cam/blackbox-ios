import SwiftUI

/// Thermal warning shown at the top of tab screens: a design-system `NoticeBanner`
/// on a solid surface.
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
        NoticeBanner(
            icon: .thermometer,
            title: warningState.title,
            message: warningState.message,
            tone: warningState.kind == .thermalCritical ? .critical : .warning,
            dismissLabel: "Dismiss thermal warning",
            onDismiss: onDismiss
        )
        .padding(.horizontal, addsOuterHorizontalPadding ? Spacing.s20 : 0)
    }
}
