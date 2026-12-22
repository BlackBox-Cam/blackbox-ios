import SwiftUI

struct TripBookmarkList: View {
    let bookmarks: [TripBookmark]
    var selectedID: UUID?
    let onSelect: (TripBookmark) -> Void
    let onDelete: (TripBookmark) -> Void

    var body: some View {
        if !bookmarks.isEmpty {
            VStack(alignment: .leading, spacing: Spacing.s4) {
                Text("Marked moments").font(.headline).accessibilityAddTraits(.isHeader)
                ForEach(bookmarks) { bookmark in
                    HStack {
                        Button {
                            onSelect(bookmark)
                        } label: {
                            Label(title(for: bookmark), systemImage: "bookmark")
                                .frame(maxWidth: .infinity, minHeight: Metrics.touch, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selectedID == bookmark.id ? .isSelected : [])
                        Button("Delete mark", systemImage: "trash", role: .destructive) { onDelete(bookmark) }
                            .labelStyle(.iconOnly)
                            .frame(width: Metrics.touch, height: Metrics.touch)
                    }
                }
            }
        }
    }

    private func title(for bookmark: TripBookmark) -> String {
        let time = bookmark.timestamp.formatted(date: .omitted, time: .standard)
        return bookmark.origin == .suggestion ? "\(time) · From suggestion" : time
    }
}
