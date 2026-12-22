import SwiftUI
import UIKit

/// "Speed over time": the drive's saved GPS points as a speed line you can explore. Tap or drag
/// the chart, or use the slider and ‹ ›, to choose a point and see what it saved. Pinch or use
/// − / + to zoom to 2×, 4× or 8×, drag the bar under the times to pan, and Reset to go back.
struct SpeedChartCard: View {
    let data: SpeedChartData

    @State private var selectedIndex: Int?
    @State private var zoom = 1
    /// Seconds from the start at the middle of the window; `nil` means the middle of the drive.
    @State private var center: TimeInterval?
    @State private var pinchStartZoom: Int?
    @State private var copied = false

    private static let zoomLevels = [1, 2, 4, 8]
    private static let plotHeight: CGFloat = 136

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header

            plot
                .padding(.top, Spacing.s10)

            windowLabels
                .padding(.top, 4)
                .padding(.leading, SpeedChartPlot.gutter)

            panBar
                .padding(.top, 4)
                .padding(.leading, SpeedChartPlot.gutter)

            scrubber
                .padding(.top, Spacing.s6)

            Rectangle()
                .fill(Palette.line)
                .frame(height: 1)
                .padding(.vertical, Spacing.s12)

            SpeedChartPointDetails(data: data, selectedIndex: selectedIndex, copied: copied, onCopy: copySelectedCoordinates)
        }
        .padding(Spacing.s16)
        .background(Palette.surfaceRaised, in: .rect(cornerRadius: Radius.xl))
        .task(id: copied) {
            guard copied else { return }
            try? await Task.sleep(for: .seconds(1.6))
            copied = false
        }
        .onChange(of: selectedIndex) { copied = false }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: Spacing.s8) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Speed over time")
                    .textStyle(.bodyStrong, weight: .semibold)
                    .foregroundStyle(Palette.ink)
                    .accessibilityAddTraits(.isHeader)
                Text("\(data.unitLabel) · \(data.points.count) saved points")
                    .textStyle(.label)
                    .foregroundStyle(Palette.inkMuted)
            }
            .lineLimit(1)

            Spacer(minLength: 0)

            if zoom > 1 {
                Button("Reset") { setZoom(1, recenter: false) }
                    .textStyle(.label, weight: .semibold)
                    .foregroundStyle(Palette.accent)
                    .padding(.horizontal, Spacing.s10)
                    .frame(height: 32)
                    .background(Palette.accentSoft, in: .capsule)
                    .buttonStyle(.plain)
                    .frame(minHeight: Metrics.touch)
                    .contentShape(.rect)
                    .accessibilityLabel("Reset zoom")
            }

            HStack(spacing: 0) {
                zoomButton("Zoom out", systemImage: "minus", enabled: zoomPosition > 0) {
                    setZoom(Self.zoomLevels[zoomPosition - 1])
                }
                Text("\(zoom)×")
                    .font(.custom(FontName.numericSemiBold, size: 13, relativeTo: .footnote))
                    .foregroundStyle(Palette.ink)
                    .frame(minWidth: 30)
                    .accessibilityLabel("Zoom \(zoom) times")
                zoomButton("Zoom in", systemImage: "plus", enabled: zoomPosition < Self.zoomLevels.count - 1) {
                    setZoom(Self.zoomLevels[zoomPosition + 1])
                }
            }
            .background(Palette.surfaceControl, in: .capsule)
        }
        .frame(minHeight: Metrics.touch)
    }

    private func zoomButton(_ label: String, systemImage: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Palette.ink)
                .frame(width: Metrics.touch, height: Metrics.touch)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
        .accessibilityLabel(label)
    }

    // MARK: Chart

    private var plot: some View {
        SpeedChartPlot(data: data, window: window, zoom: zoom, selectedIndex: selectedIndex)
            .frame(height: Self.plotHeight)
            .contentShape(.rect)
            .overlay {
                GeometryReader { proxy in
                    Color.clear
                        .contentShape(.rect)
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { drag in
                                    selectPoint(atX: drag.location.x, width: proxy.size.width)
                                }
                        )
                        .simultaneousGesture(
                            MagnifyGesture()
                                .onChanged { pinch in
                                    let start = pinchStartZoom ?? zoom
                                    pinchStartZoom = start
                                    let level = Self.zoomLevels.min {
                                        abs(log2(Double($0)) - log2(Double(start) * pinch.magnification))
                                            < abs(log2(Double($1)) - log2(Double(start) * pinch.magnification))
                                    } ?? start
                                    if level != zoom { setZoom(level) }
                                }
                                .onEnded { _ in pinchStartZoom = nil }
                        )
                }
                .accessibilityHidden(true)
            }
    }

    private var windowLabels: some View {
        HStack {
            Text(DisplayFormatting.timeOfDay(data.start.addingTimeInterval(window.lowerBound)))
            Spacer(minLength: Spacing.s4)
            HStack(spacing: 5) {
                Path { path in
                    path.move(to: CGPoint(x: 0, y: 1))
                    path.addLine(to: CGPoint(x: 16, y: 1))
                }
                .stroke(Palette.inkMuted, style: StrokeStyle(lineWidth: 1.2, dash: [3, 3]))
                .frame(width: 16, height: 2)
                Text("avg \(data.averageSpeed.formatted(.number.precision(.fractionLength(0))))")
            }
            Spacer(minLength: Spacing.s4)
            Text(DisplayFormatting.timeOfDay(data.start.addingTimeInterval(window.upperBound)))
        }
        .font(.custom(FontName.numericMedium, size: 11, relativeTo: .caption2))
        .foregroundStyle(Palette.inkMuted)
        .frame(height: 14)
        .accessibilityHidden(true)
    }

    /// The whole drive as a track, with the zoomed window on it; drag to pan.
    private var panBar: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Palette.surfaceControl)
                    .frame(height: 4)
                Capsule()
                    .fill(Palette.accent)
                    .frame(width: width / CGFloat(zoom), height: 8)
                    .offset(x: window.lowerBound / data.duration * width)
                    .opacity(zoom > 1 ? 1 : 0)
            }
            .frame(maxHeight: .infinity)
            .contentShape(.rect)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        guard zoom > 1, width > 0 else { return }
                        center = min(max(0, drag.location.x / width), 1) * data.duration
                    }
            )
        }
        .frame(height: 20)
        .accessibilityHidden(true)
    }

    private var scrubber: some View {
        HStack(spacing: Spacing.s6) {
            stepButton("Previous saved point", systemImage: Icon.back.systemName, enabled: selectedIndex != 0) {
                select(selectedIndex.map { $0 - 1 } ?? 0)
            }

            Slider(
                value: Binding(
                    get: { Double(selectedIndex ?? 0) },
                    set: { select(Int($0.rounded())) }
                ),
                in: 0...Double(data.points.count - 1),
                step: 1
            )
            .tint(selectedIndex == nil ? Palette.inkMuted : Palette.accent)
            .accessibilityLabel("Scrub saved speed points")
            .accessibilityValue(sliderValue)

            stepButton("Next saved point", systemImage: "chevron.right", enabled: selectedIndex != data.points.count - 1) {
                select(selectedIndex.map { $0 + 1 } ?? 0)
            }
        }
    }

    private func stepButton(_ label: String, systemImage: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Palette.ink)
                .frame(width: Metrics.touch, height: Metrics.touch)
                .background(Palette.surfaceControl, in: .circle)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
        .accessibilityLabel(label)
    }

    // MARK: State

    private var zoomPosition: Int { Self.zoomLevels.firstIndex(of: zoom) ?? 0 }

    /// Seconds from the start shown left to right, kept inside the drive.
    private var window: ClosedRange<TimeInterval> {
        let length = data.duration / Double(zoom)
        let middle = center ?? data.duration / 2
        let lower = min(max(0, middle - length / 2), data.duration - length)
        return lower...(lower + length)
    }

    private var sliderValue: String {
        guard let selectedIndex else { return "No point selected" }
        let point = data.points[selectedIndex]
        return "Point \(selectedIndex + 1) of \(data.points.count), \(DisplayFormatting.timeWithSeconds(point.time)), "
            + "\(point.speed.formatted(.number.precision(.fractionLength(0)))) \(data.unitLabel)"
    }

    /// Chooses a point; if it's outside the window, the window moves to it.
    private func select(_ index: Int) {
        let index = min(max(0, index), data.points.count - 1)
        let offset = data.offset(of: data.points[index])
        if !window.contains(offset) { center = offset }
        selectedIndex = index
    }

    private func selectPoint(atX x: CGFloat, width: CGFloat) {
        let plotWidth = width - SpeedChartPlot.gutter
        guard plotWidth > 0 else { return }
        let fraction = min(max(0, (x - SpeedChartPlot.gutter) / plotWidth), 1)
        let offset = window.lowerBound + fraction * (window.upperBound - window.lowerBound)
        if let point = data.nearestPoint(to: offset, in: window), point.id != selectedIndex {
            selectedIndex = point.id
        }
    }

    /// Zooms around the chosen point, or the current middle if none is chosen.
    private func setZoom(_ level: Int, recenter: Bool = true) {
        if recenter, let selectedIndex {
            center = data.offset(of: data.points[selectedIndex])
        } else if !recenter {
            center = nil
        }
        zoom = level
    }

    private func copySelectedCoordinates() {
        guard let selectedIndex else { return }
        let point = data.points[selectedIndex]
        UIPasteboard.general.string = DisplayFormatting
            .coordinate(latitude: point.latitude, longitude: point.longitude)
            .replacingOccurrences(of: "° ", with: "°")
        copied = true
    }
}
