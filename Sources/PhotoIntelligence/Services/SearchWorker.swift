import Foundation

struct WorkerEvent: Decodable {
    enum Kind: String, Decodable {
        case indexing, ready, results, preview, ideasProgress, ideas, reelSources, failure
        case moments, momentProgress, indexFinished, tagsSaved
        case shotAnalysisProgress, shotAnalysisFinished, shotReviewed
        case analysisPlan
        case correctionsSaved, correctionPreview
        case templateFit
    }

    let event: Kind
    let id: UUID?
    let assets: Int?
    let matches: [PhotoAsset]?
    let total: Int?
    let message: String?
    let preview: PreviewSources?
    let ideas: [ContentIdea]?
    let reelSources: [ReelSource]?
    let albums: [FootageAlbum]?
    let people: [String]?
    let moments: [FootageMoment]?
    let tags: [String]?
    let assetID: PhotoAsset.ID?
    let coverage: IndexCoverage?
    let pending: Int?
    let peopleDetails: [LocalPerson]?
    let categoryDetails: [LocalCategory]?
    let token: String?
    let examples: [String]?
    let intent: [SearchChip]?
    let collections: [SavedShotCollection]?
    let templates: [ReelTemplate]?
    let templateMetrics: [ReelTemplateMetrics]?
    let templateFit: [ReelTemplateFit]?
}

struct PreviewSources: Decodable, Hashable, Sendable {
    let video: String?
    let images: [String]
    let availability: MediaAvailability?

    var usable: Bool { availability?.usable ?? (video != nil || !images.isEmpty) }
}

enum MediaAvailability: String, Codable, Sendable {
    case localFile, localEdit, localVideoPreview, localPhotoPreview, posterOnly, unavailable

    var usable: Bool { self != .posterOnly && self != .unavailable }

    var title: String {
        switch self {
        case .localFile: "Original available locally"
        case .localEdit: "Edited version available locally"
        case .localVideoPreview: "Local Photos video preview"
        case .localPhotoPreview: "Local Photos photo preview"
        case .posterOnly: "Still preview only · video unavailable"
        case .unavailable: "No local media · check whether this item needs downloading in Photos"
        }
    }
}

struct ReelSource: Decodable {
    let assetID: PhotoAsset.ID
    let sources: PreviewSources
    let asset: PhotoAsset?
}

@MainActor
final class SearchWorker {
    private struct Request: Encodable {
        let id: UUID
        let action: String
        var query: String? = nil
        var assetID: PhotoAsset.ID? = nil
        var format: PostFormat? = nil
        var template: String? = nil
        var assetIDs: [PhotoAsset.ID]? = nil
        var scope: FootageScope? = nil
        var tick: Int? = nil
        var tags: [String]? = nil
        var annotation: ShotLabels? = nil
        var onlyAsset: PhotoAsset.ID? = nil
        var reviewOnly: Bool? = nil
        var groupSimilar: Bool? = nil
        var limit: Int? = nil
        var jobID: UUID? = nil
        var correction: CorrectionCommand? = nil
        var ignoredIntent: [String]? = nil
        var includedIDs: [String]? = nil
        var referenceTick: Int? = nil
        var exactOnly: Bool? = nil
        var slot: SlotSearch? = nil
        var storyOptions: StoryOptions? = nil
    }

    private let process = Process()
    private let input = Pipe()
    private let output = Pipe()

    var responses: FileHandle { output.fileHandleForReading }

    struct Configuration {
        let python: URL
        let script: URL
        var indexDirectory: URL? = nil
    }

    init(library: URL, configuration: Configuration? = nil) throws {
        let project = Bundle.main.bundleURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let python = configuration?.python ?? project.appendingPathComponent(".venv/bin/python")
        guard FileManager.default.isExecutableFile(atPath: python.path) else {
            throw CocoaError(.fileNoSuchFile, userInfo: [
                NSLocalizedDescriptionKey: "The project’s Python environment is missing. Set it up using the README."
            ])
        }
        guard let script = configuration?.script ?? Bundle.main.url(forResource: "photo_intelligence", withExtension: "py") else {
            throw CocoaError(.fileNoSuchFile, userInfo: [
                NSLocalizedDescriptionKey: "The search worker is missing. Rebuild Photo Intelligence."
            ])
        }

        process.executableURL = python
        var arguments = ["-E", "-s", "-B", script.path, "--library", library.path]
        if let directory = configuration?.indexDirectory {
            arguments += ["--index-directory", directory.path]
        }
        process.arguments = arguments + ["serve"]
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
    }

    func search(_ query: String, id: UUID) throws {
        try send(Request(id: id, action: "search", query: query))
    }

    func preview(_ assetID: PhotoAsset.ID, id: UUID) throws {
        try send(Request(id: id, action: "preview", assetID: assetID))
    }

    func ideas(_ query: String, format: PostFormat, template: String, scope: FootageScope,
               storyOptions: StoryOptions? = nil, id: UUID) throws {
        try send(Request(id: id, action: "ideas", query: query, format: format, template: template, scope: scope,
                         storyOptions: storyOptions))
    }

    func templateFit(_ query: String, template: String, scope: FootageScope, id: UUID) throws {
        try send(Request(id: id, action: "templateFit", query: query, template: template, scope: scope))
    }

    func reelSources(_ assetIDs: [PhotoAsset.ID], id: UUID) throws {
        try send(Request(id: id, action: "reelSources", assetIDs: assetIDs))
    }

    func findMoments(_ query: String, scope: FootageScope, excluding: [PhotoAsset.ID],
                     reference: PhotoAsset.ID?, onlyAsset: PhotoAsset.ID?, reviewOnly: Bool,
                     groupSimilar: Bool, options: FootageSearchOptions, id: UUID) throws {
        try send(Request(id: id, action: "findMoments", query: query, assetID: reference,
                         assetIDs: excluding, scope: scope, onlyAsset: onlyAsset, reviewOnly: reviewOnly,
                         groupSimilar: groupSimilar, ignoredIntent: options.ignoredIntent,
                         includedIDs: options.includedIDs, referenceTick: options.referenceTick,
                         exactOnly: options.exactOnly, slot: options.slot))
    }

    func indexMoments(scope: FootageScope, onlyAsset: PhotoAsset.ID?, id: UUID) throws {
        try send(Request(id: id, action: "indexMoments", scope: scope, onlyAsset: onlyAsset))
    }

    func cancelJob(_ jobID: UUID) throws {
        try send(Request(id: UUID(), action: "cancelJob", jobID: jobID))
    }

    func setTags(_ tags: [String], assetID: PhotoAsset.ID, tick: Int, id: UUID) throws {
        try send(Request(id: id, action: "setTags", assetID: assetID, tick: tick, tags: tags))
    }

    func planAnalysis(_ query: String, scope: FootageScope, onlyAsset: PhotoAsset.ID?, id: UUID) throws {
        try send(Request(id: id, action: "planAnalysis", query: query, scope: scope, onlyAsset: onlyAsset))
    }

    func analyzeShots(_ query: String, scope: FootageScope, moment: FootageMoment?, onlyAsset: PhotoAsset.ID?,
                      limit: Int, id: UUID) throws {
        try send(Request(id: id, action: "analyzeShots", query: query, assetID: moment?.asset.id,
                         scope: scope, tick: moment?.tick, onlyAsset: onlyAsset, limit: limit))
    }

    func reviewShot(_ labels: ShotLabels, moment: FootageMoment, id: UUID) throws {
        try send(Request(id: id, action: "reviewShot", assetID: moment.asset.id, tick: moment.tick,
                         annotation: labels))
    }

    func correct(_ command: CorrectionCommand, moment: FootageMoment?, scope: FootageScope?, query: String?,
                 onlyAsset: PhotoAsset.ID?, id: UUID) throws {
        try send(Request(id: id, action: "correction", query: query, assetID: moment?.asset.id, scope: scope,
                         tick: moment?.tick, onlyAsset: onlyAsset, correction: command))
    }

    func refreshCorrections(id: UUID) throws {
        try send(Request(id: id, action: "refreshCorrections"))
    }

    func planPhotoSummaries(scope: FootageScope, onlyAsset: PhotoAsset.ID?, id: UUID) throws {
        try send(Request(id: id, action: "planPhotoSummaries", scope: scope, onlyAsset: onlyAsset))
    }

    func summarizePhotos(scope: FootageScope, onlyAsset: PhotoAsset.ID?, limit: Int?, id: UUID) throws {
        try send(Request(id: id, action: "summarizePhotos", scope: scope, onlyAsset: onlyAsset, limit: limit))
    }

    private func send(_ request: Request) throws {
        var line = try JSONEncoder().encode(request)
        line.append(0x0a)
        try input.fileHandleForWriting.write(contentsOf: line)
    }

    func stop() {
        if process.isRunning {
            process.terminate()
        }
        try? input.fileHandleForWriting.close()
    }
}
