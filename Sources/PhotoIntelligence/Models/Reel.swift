import Foundation

struct ReelCrop: Codable, Hashable, Sendable {
    var scale: Double = 1
    var x: Double = 0
    var y: Double = 0

    func rect(for media: CGSize, in canvas: CGSize) -> CGRect {
        guard media.width > 0, media.height > 0 else { return .zero }
        let zoom = min(4, max(1, scale.isFinite ? scale : 1))
        let fit = min(canvas.width / media.width, canvas.height / media.height)
        let width = media.width * fit * zoom
        let height = media.height * fit * zoom
        let dx = min(1, max(-1, x.isFinite ? x : 0)) * abs(canvas.width - width) / 2
        let dy = min(1, max(-1, y.isFinite ? y : 0)) * abs(canvas.height - height) / 2
        return CGRect(x: (canvas.width - width) / 2 + dx, y: (canvas.height - height) / 2 + dy,
                      width: width, height: height)
    }
}

struct ReelInput: Sendable {
    let name: String
    let isVideo: Bool
    let sources: PreviewSources
    var timeRange: ShotTimeRange? = nil
    var holdSeconds: Double? = nil
    var crop: ReelCrop? = nil
    var captions: [ReelCaption] = []
}

enum ReelExportPreset: String, CaseIterable, Codable, Identifiable, Sendable {
    case vertical, square, landscape

    var id: Self { self }
    var title: String { rawValue.capitalized }
    var frameRate: Int32 { 30 }
    var fileExtension: String { "mp4" }

    var size: CGSize {
        switch self {
        case .vertical: CGSize(width: 1_080, height: 1_920)
        case .square: CGSize(width: 1_080, height: 1_080)
        case .landscape: CGSize(width: 1_920, height: 1_080)
        }
    }

    var specification: String { "\(Int(size.width)) × \(Int(size.height)) · \(frameRate) fps · MP4" }

    func previewSize(inside limit: CGSize) -> CGSize {
        let scale = min(limit.width / size.width, limit.height / size.height)
        return CGSize(width: size.width * scale, height: size.height * scale)
    }
}

struct ReelMix: Codable, Equatable, Sendable {
    var clipVolume = 1.0
    var clipFade = 0.0
    var soundtrack: ReelSoundtrack?
}

struct ReelSoundtrack: Codable, Equatable, Sendable {
    let path: String
    let bookmark: Data?
    var offset = 0.0
    var start = 0.0
    var volume = 0.35
    var fadeIn = 0.25
    var fadeOut = 0.5
    var ducking = 0.6

    var name: String { URL(fileURLWithPath: path).lastPathComponent }
}

struct ReelRenderProgress: Sendable {
    let message: String
    let fraction: Double
}

struct RenderedReel: Sendable {
    let file: URL
    let shotDurations: [Double]
    let preset: ReelExportPreset

    var seconds: Double { shotDurations.reduce(0, +) }

    func removePreview() {
        try? FileManager.default.removeItem(at: file.deletingLastPathComponent())
    }
}

enum ReelError: LocalizedError {
    case libraryUnavailable
    case sourceLookup(String)
    case unavailableShot(String)
    case invalidShot(String)
    case invalidTrim(String)
    case unavailableSoundtrack(String)
    case soundtrackTiming
    case renderFailed
    case protectedDestination
    case destinationExists

    var errorDescription: String? {
        switch self {
        case .libraryUnavailable: "The local Photos library is unavailable."
        case .sourceLookup(let message): message
        case .unavailableShot(let name): "“\(name)” has no usable media file on this Mac."
        case .invalidShot(let name): "“\(name)” could not be read as a video."
        case .invalidTrim(let name): "“\(name)” is shorter than its saved trim. Open the timeline to adjust the source range."
        case .unavailableSoundtrack(let name): "“\(name)” has no playable audio on this Mac. Choose another soundtrack in the timeline."
        case .soundtrackTiming: "The soundtrack starts outside the reel or after the end of the audio file. Adjust its timing in the timeline."
        case .renderFailed: "The reel could not be rendered."
        case .protectedDestination: "Choose a folder outside your Photos library."
        case .destinationExists: "That file already exists. Choose a new name to save the reel."
        }
    }
}
