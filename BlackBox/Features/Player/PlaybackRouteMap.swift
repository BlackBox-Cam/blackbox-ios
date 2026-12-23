import MapKit
import SwiftUI

/// "Where you were" under the player: the route with a dot that follows the video and the
/// moments, then the time and speed at the frame on screen. Tapping the map opens Play from a
/// place.
struct PlaybackRouteMap: View {
    let player: VideoPlayerViewModel
    let route: RecordedRoute
    let onOpen: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Button(action: onOpen) {
                Map(initialPosition: .region(route.region), interactionModes: []) {
                    ForEach(route.sections) { section in
                        if section.coordinates.count > 1 {
                            MapPolyline(coordinates: section.coordinates)
                                .stroke(Palette.accent, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                        }
                    }
                    ForEach(player.bookmarks) { bookmark in
                        if let position = bookmark.position {
                            Annotation("Moment", coordinate: .init(latitude: position.latitude, longitude: position.longitude)) {
                                Image(systemName: Icon.moment.systemName)
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(Palette.onHud)
                                    .frame(width: 20, height: 20)
                                    .background(Palette.hud, in: .circle)
                            }
                        }
                    }
                    if let coordinate = player.playbackCoordinate {
                        Annotation("Playback position", coordinate: coordinate) {
                            Circle()
                                .fill(.white)
                                .frame(width: 16, height: 16)
                                .overlay { Circle().fill(Palette.accent).padding(3) }
                                .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
                        }
                    }
                }
                .mapStyle(.standard(emphasis: .muted, pointsOfInterest: .excludingAll))
                .mapControlVisibility(.hidden)
                .allowsHitTesting(false)
                .frame(height: 136)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Open the route to play from a place")

            VStack(alignment: .leading, spacing: 2) {
                Text(placeLine)
                    .font(.custom(FontName.numericSemiBold, size: 14, relativeTo: .subheadline).monospacedDigit())
                    .foregroundStyle(Palette.ink)
                    .contentTransition(.numericText())
                Text(player.playbackCoordinate == nil
                     ? "No GPS position at this moment. Tap the route to jump."
                     : "The dot follows the video. Tap the route to jump.")
                    .textStyle(.label)
                    .foregroundStyle(Palette.inkMuted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, Spacing.s10)
            .padding(.horizontal, Spacing.s14)
        }
        .background(Palette.surfaceRaised)
        .clipShape(.rect(cornerRadius: Radius.xl))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Where you were")
    }

    /// "08:31:18 · 46 km/h · 12.4 km so far".
    private var placeLine: String {
        guard let date = player.recordedDate else { return "—" }
        var parts = [DisplayFormatting.timeWithSeconds(date)]
        if let reading = player.currentReading {
            parts.append("\(player.formattedSpeedValue(reading.speedKmh)) \(player.speedUnitLabel)")
            parts.append("\(DisplayFormatting.distance(reading.distanceMetres)) so far")
        }
        return parts.joined(separator: " · ")
    }
}
