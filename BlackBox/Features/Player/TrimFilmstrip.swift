import SwiftUI
import UIKit

/// Eight frames across the drive under the trim handles; `cameraSky` until they load.
struct TrimFilmstrip: View {
    let frames: [UIImage]

    var body: some View {
        ZStack {
            Palette.cameraSky

            HStack(spacing: 0) {
                ForEach(frames, id: \.self) { frame in
                    Image(uiImage: frame)
                        .resizable()
                        .scaledToFill()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .clipped()
                }
            }
        }
    }
}
