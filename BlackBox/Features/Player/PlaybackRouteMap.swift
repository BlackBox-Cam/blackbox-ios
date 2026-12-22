import MapKit
import SwiftUI

struct PlaybackRouteMap: View {
    let player: VideoPlayerViewModel
    let route: RecordedRoute

    @State private var selectedFixID: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s8) {
            MapReader { proxy in
                Map(initialPosition: .region(route.region)) {
                    ForEach(route.sections) { section in
                        MapPolyline(coordinates: section.coordinates).stroke(.tint, lineWidth: 3)
                    }
                    if let coordinate = player.playbackCoordinate {
                        Marker("Playback position", systemImage: "play.fill", coordinate: coordinate)
                            .tint(Palette.accent)
                    }
                    ForEach(player.bookmarks) { bookmark in
                        if let position = bookmark.position {
                            Annotation("Marked moment", coordinate: .init(latitude: position.latitude, longitude: position.longitude)) {
                                Button("Seek to marked moment", systemImage: "bookmark.fill") {
                                    player.selectBookmark(bookmark)
                                }
                                .labelStyle(.iconOnly)
                                .frame(width: Metrics.touch, height: Metrics.touch)
                                .background(.regularMaterial, in: .circle)
                            }
                        }
                    }
                }
                .onTapGesture { point in
                    guard let coordinate = proxy.convert(point, from: .local) else { return }
                    selectedFixID = nil
                    player.seek(from: coordinate)
                }
            }
            .frame(height: 180)
            .clipShape(.rect(cornerRadius: Radius.md))

            HStack {
                Button("Previous recorded point", systemImage: "chevron.left") { step(-1) }
                    .labelStyle(.iconOnly)
                    .frame(width: Metrics.touch, height: Metrics.touch)
                Spacer()
                Text(route.coverage == .checkpoints
                     ? "Sparse GPS checkpoints"
                     : (player.playbackCoordinate == nil ? "No GPS position at the playhead" : "Recorded route"))
                    .font(.caption)
                Spacer()
                Button("Next recorded point", systemImage: "chevron.right") { step(1) }
                    .labelStyle(.iconOnly)
                    .frame(width: Metrics.touch, height: Metrics.touch)
            }
        }
    }

    private func step(_ amount: Int) {
        guard !route.fixes.isEmpty else { return }
        let index = route.fixes.firstIndex { $0.id == selectedFixID }
            ?? player.recordedDate.flatMap { time in route.fixes.lastIndex { $0.timestamp <= time } }
            ?? (amount > 0 ? -1 : route.fixes.count)
        let fix = route.fixes[min(max(index + amount, 0), route.fixes.count - 1)]
        selectedFixID = fix.id
        player.seek(toRecordedTime: fix.timestamp)
    }
}
