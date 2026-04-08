import SwiftUI
import AVKit

struct VideoPlayerRepresentable: UIViewControllerRepresentable {
    let player: AVPlayer

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let viewController = AVPlayerViewController()
        viewController.player = player
        viewController.showsPlaybackControls = true
        viewController.allowsPictureInPicturePlayback = false
        return viewController
    }

    func updateUIViewController(_ viewController: AVPlayerViewController, context: Context) {
        if viewController.player !== player {
            viewController.player = player
        }
    }
}

#Preview {
    VideoPlayerRepresentable(player: AVPlayer())
}
