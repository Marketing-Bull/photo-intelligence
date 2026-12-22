import AVFoundation
import Foundation
import ImageIO

enum LocalMedia {
    static func videoDuration(_ path: String?) async -> Double? {
        guard let path, let url = availableURL(path),
              let track = try? await AVURLAsset(url: url).loadTracks(withMediaType: .video).first,
              let range = try? await track.load(.timeRange)
        else { return nil }
        let length = range.duration.seconds
        return length.isFinite && length > 0 ? length : nil
    }

    static func thumbnail(_ sources: PreviewSources, seconds: Double?) async -> CGImage? {
        if let path = sources.video, let url = availableURL(path) {
            let asset = AVURLAsset(url: url)
            let generator = AVAssetImageGenerator(asset: asset)
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 520, height: 520)
            generator.requestedTimeToleranceBefore = .zero
            generator.requestedTimeToleranceAfter = .zero
            let time = CMTime(seconds: max(0, seconds ?? 0), preferredTimescale: 600)
            if let frame = try? await generator.image(at: time) { return frame.image }
        }
        return decodeImage(sources.images, maxPixelSize: 520)
    }
    static func availableURL(_ path: String) -> URL? {
        let url = URL(fileURLWithPath: path)
        guard let resource = try? url.resourceValues(
            forKeys: [.isRegularFileKey, .isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey]
        ), resource.isRegularFile == true else { return nil }
        if resource.isUbiquitousItem == true {
            let status = resource.ubiquitousItemDownloadingStatus
            guard status == .current || status == .downloaded else { return nil }
        }
        return url
    }

    static func decodeImage(_ paths: [String], maxPixelSize: Int) -> CGImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        for path in paths {
            guard let url = availableURL(path),
                  let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
            else { continue }
            return image
        }
        return nil
    }
}
