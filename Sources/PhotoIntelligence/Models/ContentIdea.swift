import Foundation

enum PostFormat: String, CaseIterable, Identifiable, Codable {
    case automatic, shortVideo, carousel, singlePhoto

    static var choices: [Self] { [.automatic, .shortVideo, .carousel] }

    var id: Self { self }

    var title: String {
        switch self {
        case .automatic: "Any format"
        case .shortVideo: "Short video"
        case .carousel: "Photo carousel"
        case .singlePhoto: "Single photo"
        }
    }

    var icon: String {
        switch self {
        case .automatic: "sparkles"
        case .shortVideo: "film"
        case .carousel: "rectangle.on.rectangle"
        case .singlePhoto: "photo"
        }
    }
}

struct ContentIdea: Codable, Identifiable {
    var id: String
    let format: PostFormat
    var title: String
    let hook: String
    let caption: String
    let direction: String
    let reelTemplate: String?
    var shots: [Shot]
    var manual: Bool?
    var templateID: String? = nil
    var brief: String? = nil
    var beats: [String: String]? = nil
    var warnings: [String]? = nil
    var storyContext: [String]? = nil

    mutating func replaceShot(_ shotID: PhotoAsset.ID, with moment: FootageMoment,
                              preview: PreviewSources, locked: Set<PhotoAsset.ID>) -> Bool {
        guard !locked.contains(shotID),
              let slot = shots.firstIndex(where: { $0.id == shotID }),
              !shots.enumerated().contains(where: {
                  $0.offset != slot && ($0.element.momentID == moment.id
                      || ($0.element.momentID == nil && $0.element.asset.id == moment.asset.id))
              })
        else { return false }

        if format == .carousel || format == .singlePhoto {
            guard moment.asset.kind == .photo else { return false }
        } else if format == .shortVideo && shots.count == 1 && manual != true {
            guard moment.asset.kind == .video else { return false }
        }
        let previous = shots[slot]
        let duration = previous.timeRange?.duration ?? previous.holdSeconds
        let timeRange = moment.rangeToFit(duration)
        if moment.asset.kind == .video {
            guard preview.video != nil, timeRange != nil else { return false }
        } else {
            guard !preview.images.isEmpty else { return false }
        }
        shots[slot] = Shot(asset: moment.asset, role: previous.role,
                           reason: moment.description.isEmpty ? "Selected from the moment index." : moment.description,
                           availability: preview.availability ?? .localFile, timeRange: timeRange,
                           holdSeconds: moment.asset.kind == .photo ? duration : nil,
                           momentID: moment.id, storySlot: previous.storySlot, subject: moment.facets?["subject"],
                           visibleAction: moment.annotation?.effective.visibleAction,
                           visibleOutcome: nil, editID: previous.editID, crop: previous.crop)
        storyContext = nil
        return true
    }

    struct Shot: Codable, Identifiable {
        var asset: PhotoAsset
        let role: String
        let reason: String
        var availability: MediaAvailability
        var timeRange: ShotTimeRange?
        var holdSeconds: Double?
        var momentID: String?
        var storySlot: String? = nil
        var subject: String? = nil
        var visibleAction: String? = nil
        var visibleOutcome: String? = nil
        var editID: String? = nil
        var crop: ReelCrop? = nil

        var id: String { editID ?? momentID ?? asset.id }
        var pacingSeconds: Double { timeRange?.duration ?? holdSeconds ?? (asset.kind == .photo ? 2 : 4) }
    }
}

struct ShotTimeRange: Codable, Hashable, Sendable {
    let start: Double
    let duration: Double
    let moment: Double

    var label: String {
        "Found at \(Self.clock(moment)) · uses \(Self.clock(start))–\(Self.clock(start + duration))"
    }

    private static func clock(_ seconds: Double) -> String {
        let value = Int(max(0, seconds).rounded(.down))
        return String(format: "%d:%02d", value / 60, value % 60)
    }
}

struct DraftCopy: Codable, Equatable {
    var hook: String
    var caption: String
    var beats: [String: String] = [:]
    var pinHook: Bool? = nil
    var pinCaption: Bool? = nil
    var targetSeconds: Double? = nil
    var reelCaptions: [ReelCaption]? = nil
    var titleCopy: ReelTitleCopy? = nil
    var titlePlacement: ReelTextPlacement? = nil
    var reelMix: ReelMix? = nil
    var exportPreset: ReelExportPreset? = nil
}
