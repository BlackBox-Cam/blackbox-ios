import SwiftUI

private struct ScreenBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .scrollContentBackground(.hidden)
            .background(Palette.surface.ignoresSafeArea())
            .toolbarBackground(Palette.surface, for: .navigationBar)
    }
}

private struct TabBarSurface: ViewModifier {
    func body(content: Content) -> some View {
        content
            .toolbarBackground(Palette.surfaceRaised, for: .tabBar)
            .toolbarBackground(.visible, for: .tabBar)
    }
}

extension View {
    /// Sets a screen on the design system's `surface` ground (lists and forms included).
    func screenBackground() -> some View {
        modifier(ScreenBackground())
    }

    /// Puts the tab bar on `surfaceRaised`, as the design system's TabBar.
    func tabBarSurface() -> some View {
        modifier(TabBarSurface())
    }
}
