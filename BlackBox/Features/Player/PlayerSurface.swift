internal import AVFoundation
import SwiftUI
import UIKit

/// Draws a player's video with no controls of its own; BlackBox draws the controls.
struct PlayerSurface: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> PlayerLayerView {
        let view = PlayerLayerView()
        view.backgroundColor = .clear
        view.playerLayer.videoGravity = .resizeAspect
        view.playerLayer.player = player
        return view
    }

    func updateUIView(_ view: PlayerLayerView, context: Context) {
        if view.playerLayer.player !== player {
            view.playerLayer.player = player
        }
    }
}

/// A view whose own layer is an `AVPlayerLayer`, so the video resizes with the view.
final class PlayerLayerView: UIView {
    override static var layerClass: AnyClass {
        AVPlayerLayer.self
    }

    var playerLayer: AVPlayerLayer {
        // Safe: `layerClass` makes this view's layer an AVPlayerLayer.
        layer as! AVPlayerLayer
    }
}
