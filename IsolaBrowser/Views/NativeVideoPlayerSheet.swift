import AVKit
import SwiftUI

struct DetectedVideoStream: Identifiable, Equatable {
    let id = UUID()
    let url: URL
    let referer: String?
    let userAgent: String?
    let cookieHeader: String?
}

/// Hardware-accelerated native iOS AVPlayerViewController.
/// Plays HLS (`.m3u8`) and MP4 streams directly via AVFoundation, bypassing
/// website JS overlays, fake buffering traps, and slow in-page JS players.
struct NativeVideoPlayerSheet: UIViewControllerRepresentable {
    let stream: DetectedVideoStream

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.allowsPictureInPicturePlayback = true
        controller.entersFullScreenWhenPlaybackBegins = false
        controller.exitsFullScreenWhenPlaybackEnds = false

        var headers: [String: String] = [:]
        if let referer = stream.referer, !referer.isEmpty {
            headers["Referer"] = referer
        }
        if let ua = stream.userAgent, !ua.isEmpty {
            headers["User-Agent"] = ua
        }
        if let cookie = stream.cookieHeader, !cookie.isEmpty {
            headers["Cookie"] = cookie
        }

        let asset: AVURLAsset
        if headers.isEmpty {
            asset = AVURLAsset(url: stream.url)
        } else {
            asset = AVURLAsset(url: stream.url, options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
        }

        let item = AVPlayerItem(asset: asset)
        // Prefer slightly larger forward buffer for smoother playback on unstable connections.
        item.preferredForwardBufferDuration = 12.0

        let player = AVPlayer(playerItem: item)
        player.automaticallyWaitsToMinimizeStalling = true
        controller.player = player
        player.play()
        return controller
    }

    func updateUIViewController(_ uiViewController: AVPlayerViewController, context: Context) {}

    static func dismantleUIViewController(_ uiViewController: AVPlayerViewController, coordinator: ()) {
        uiViewController.player?.pause()
        uiViewController.player = nil
    }
}
