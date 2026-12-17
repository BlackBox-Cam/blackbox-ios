import SwiftUI
import UIKit

/// A video frame tile. Shows the frame when one has been generated; until then it shows the
/// design system's loading state: `cameraSky` with a muted film glyph.
struct VideoThumbnail: View {
    var image: UIImage?
    var cornerRadius: CGFloat = Radius.sm

    var body: some View {
        Rectangle()
            .fill(Palette.cameraSky)
            .overlay {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    Image(systemName: Icon.clips.systemName)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(Palette.onFootage.opacity(0.5))
                }
            }
            .clipShape(.rect(cornerRadius: cornerRadius))
            .accessibilityHidden(true)
    }
}
