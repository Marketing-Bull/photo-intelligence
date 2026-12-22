import AVKit
import SwiftUI

struct AssetPreviewView: View {
    let sources: PreviewSources?
    let error: String?
    let asset: PhotoAsset
    var timeRange: ShotTimeRange? = nil

    @State private var image: CGImage?
    @State private var player: AVPlayer?
    @State private var finished = false

    private struct PreviewKey: Equatable {
        let sources: PreviewSources?
        let timeRange: ShotTimeRange?
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Group {
                if let player {
                    LocalVideoPlayer(player: player)
                        .accessibilityLabel("Video preview")
                } else if let image {
                    Image(image, scale: 1, label: Text(asset.kind == .video ? "Video poster" : "Photo preview"))
                        .resizable()
                        .scaledToFit()
                } else if let error {
                    unavailable(error)
                } else if finished {
                    unavailable("The local file could not be displayed.")
                } else {
                    ProgressView("Loading preview")
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: image == nil && player == nil && (finished || error != nil) ? 90 : 270)
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
            .clipShape(.rect(cornerRadius: 10))

            if asset.kind == .video && image != nil && player == nil {
                Text("Still preview. The video is unavailable locally.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .task(id: PreviewKey(sources: sources, timeRange: timeRange)) { await load() }
        .onDisappear { player?.pause() }
    }

    private func unavailable(_ message: String) -> some View {
        Label(message, systemImage: "eye.slash")
            .foregroundStyle(.secondary)
            .padding()
    }

    private func load() async {
        player?.pause()
        player = nil
        image = nil
        finished = false
        guard let sources, error == nil else { return }

        if let path = sources.video, let url = LocalMedia.availableURL(path) {
            let video = AVURLAsset(url: url)
            if (try? await video.load(.isPlayable)) == true, !Task.isCancelled {
                let item = AVPlayerItem(asset: video)
                let previewPlayer = AVPlayer(playerItem: item)
                if let timeRange {
                    item.forwardPlaybackEndTime = CMTime(seconds: timeRange.start + timeRange.duration,
                                                            preferredTimescale: 600)
                    await previewPlayer.seek(to: CMTime(seconds: timeRange.start, preferredTimescale: 600),
                                             toleranceBefore: .zero, toleranceAfter: .zero)
                }
                guard !Task.isCancelled else { return }
                player = previewPlayer
                finished = true
                return
            }
        }

        let preview = await Task.detached(priority: .userInitiated) {
            LocalMedia.decodeImage(sources.images, maxPixelSize: 1_440)
        }.value
        guard !Task.isCancelled else { return }
        image = preview
        finished = true
    }

}

struct LocalVideoPlayer: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .inline
        view.player = player
        return view
    }

    func updateNSView(_ view: AVPlayerView, context: Context) {
        if view.player !== player {
            view.player?.pause()
            view.player = player
        }
    }

    static func dismantleNSView(_ view: AVPlayerView, coordinator: ()) {
        view.player?.pause()
        view.player = nil
    }
}
