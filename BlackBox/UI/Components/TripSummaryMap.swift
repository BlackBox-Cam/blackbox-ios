import MapKit
import UIKit
import SwiftUI

/// The map in the summary picture: a dark, muted Apple Maps snapshot framed on the recorded
/// route, with each recorded section drawn separately on top and the trip's stops as numbered
/// markers, as the Stops list draws them. `nil` when there's no line to
/// draw or the map can't be fetched (offline, or slower than eight seconds); the picture then
/// draws the route on a plain background.
enum TripSummaryMap {
    nonisolated static let size = CGSize(width: 464, height: 160)

    static func image(for route: RecordedRoute, stops: [TripStopPin] = []) async -> UIImage? {
        guard route.coverage != .checkpoints else { return nil }
        let lines = route.sections.map(\.coordinates).filter { $0.count > 1 }
        guard !lines.isEmpty else { return nil }
        let marks = stops.map { pin in
            let state: StopMark.State = switch pin.state {
            case .planned: .planned
            case .reached: .reached
            case .skipped: .skipped
            }
            return StopMark(latitude: pin.latitude, longitude: pin.longitude, number: pin.number, state: state)
        }

        let options = MKMapSnapshotter.Options()
        options.mapRect = fittedRect(lines + [marks.map(\.coordinate)])
        options.size = size
        options.traitCollection = UITraitCollection { traits in
            traits.userInterfaceStyle = .dark
            traits.displayScale = 2
        }
        let configuration = MKStandardMapConfiguration(emphasisStyle: .muted)
        configuration.pointOfInterestFilter = .excludingAll
        options.preferredConfiguration = configuration

        let colors = RouteColors(
            line: UIColor(Palette.accent), casing: UIColor(red: 0x12 / 255, green: 0x14 / 255, blue: 0x16 / 255, alpha: 1),
            onLine: UIColor(Palette.onAccent), planned: UIColor(Palette.part2), skipped: UIColor(white: 0.6, alpha: 1)
        )
        let snapshotter = MKMapSnapshotter(options: options)
        let once = ResumeOnce<UIImage?>()
        let image = await withCheckedContinuation { continuation in
            once.set(continuation)
            snapshotter.start(with: .global(qos: .userInitiated)) { snapshot, _ in
                once.resume(snapshot.map { draw(lines, stops: marks, on: $0, colors: colors) })
            }
            Task {
                try? await Task.sleep(for: .seconds(8))
                once.resume(nil)
            }
        }
        // Keep the snapshotter alive until it has answered or timed out.
        withExtendedLifetime(snapshotter) {}
        return image
    }

    /// The route's bounds, at least 500 m across, padded and widened to the picture's shape.
    nonisolated private static func fittedRect(_ lines: [[CLLocationCoordinate2D]]) -> MKMapRect {
        var rect = MKMapRect.null
        for coordinate in lines.joined() {
            let point = MKMapPoint(coordinate)
            rect = rect.union(MKMapRect(x: point.x, y: point.y, width: 0, height: 0))
        }
        let centre = MKMapPoint(x: rect.midX, y: rect.midY)
        let minimum = MKMapPointsPerMeterAtLatitude(centre.coordinate.latitude) * 500
        var width = max(rect.width, minimum) * 1.25
        var height = max(rect.height, minimum) * 1.25
        let aspect = size.width / size.height
        if width / height < aspect { width = height * aspect } else { height = width / aspect }
        return MKMapRect(x: centre.x - width / 2, y: centre.y - height / 2, width: width, height: height)
    }

    nonisolated private static func draw(
        _ lines: [[CLLocationCoordinate2D]], stops: [StopMark], on snapshot: MKMapSnapshotter.Snapshot, colors: RouteColors
    ) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = snapshot.image.scale
        return UIGraphicsImageRenderer(size: snapshot.image.size, format: format).image { context in
            snapshot.image.draw(at: .zero)
            let cg = context.cgContext
            cg.setLineCap(.round)
            cg.setLineJoin(.round)
            for (width, color) in [(CGFloat(8), colors.casing), (CGFloat(4.5), colors.line)] {
                cg.setLineWidth(width)
                cg.setStrokeColor(color.cgColor)
                for line in lines {
                    cg.beginPath()
                    cg.addLines(between: line.map { snapshot.point(for: $0) })
                    cg.strokePath()
                }
            }
            if let first = lines.first?.first {
                dot(at: snapshot.point(for: first), fill: colors.line, ring: colors.casing, in: cg)
            }
            if let last = lines.last?.last {
                dot(at: snapshot.point(for: last), fill: .white, ring: colors.casing, in: cg)
            }
            for stop in stops {
                marker(stop, at: snapshot.point(for: stop.coordinate), colors: colors, in: cg)
            }
        }
    }

    /// A numbered stop: filled once reached, ringed while ahead, grey if skipped.
    nonisolated private static func marker(_ stop: StopMark, at point: CGPoint, colors: RouteColors, in cg: CGContext) {
        let radius: CGFloat = 10
        let circle = CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2)
        cg.setFillColor(colors.casing.cgColor)
        cg.fillEllipse(in: circle.insetBy(dx: -2, dy: -2))
        let text: UIColor
        switch stop.state {
        case .reached:
            cg.setFillColor(colors.line.cgColor)
            cg.fillEllipse(in: circle)
            text = colors.onLine
        case .planned, .skipped:
            let ring = stop.state == .planned ? colors.planned : colors.skipped
            cg.setStrokeColor(ring.cgColor)
            cg.setLineWidth(2.5)
            cg.strokeEllipse(in: circle.insetBy(dx: 1.25, dy: 1.25))
            text = ring
        }
        let label = NSAttributedString(string: "\(stop.number)", attributes: [
            .font: UIFont.monospacedDigitSystemFont(ofSize: 11, weight: .bold),
            .foregroundColor: text
        ])
        let size = label.size()
        label.draw(at: CGPoint(x: point.x - size.width / 2, y: point.y - size.height / 2))
    }

    nonisolated private static func dot(at point: CGPoint, fill: UIColor, ring: UIColor, in cg: CGContext) {
        cg.setFillColor(ring.cgColor)
        cg.fillEllipse(in: CGRect(x: point.x - 8, y: point.y - 8, width: 16, height: 16))
        cg.setFillColor(fill.cgColor)
        cg.fillEllipse(in: CGRect(x: point.x - 5.5, y: point.y - 5.5, width: 11, height: 11))
    }
}

nonisolated private struct RouteColors: Sendable {
    let line: UIColor
    let casing: UIColor
    let onLine: UIColor
    let planned: UIColor
    let skipped: UIColor
}

nonisolated private struct StopMark: Sendable {
    enum State: Sendable { case planned, reached, skipped }

    let latitude: Double
    let longitude: Double
    let number: Int
    let state: State

    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
}

/// Resumes a continuation once, whichever of the snapshot and the timeout finishes first.
nonisolated private final class ResumeOnce<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Value, Never>?

    func set(_ continuation: CheckedContinuation<Value, Never>) {
        lock.withLock { self.continuation = continuation }
    }

    func resume(_ value: Value) {
        let continuation = lock.withLock { () -> CheckedContinuation<Value, Never>? in
            defer { self.continuation = nil }
            return self.continuation
        }
        continuation?.resume(returning: value)
    }
}
