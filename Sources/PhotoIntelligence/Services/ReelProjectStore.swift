import CryptoKit
import Foundation

struct ReelProjectState: Codable {
    let idea: ContentIdea
    let draft: DraftCopy
    let locks: [String]
    let scope: FootageScope

    func changes(since previous: Self) -> [String] {
        let old = previous.idea.shots.map(\.id)
        let new = idea.shots.map(\.id)
        var notes: [String] = []
        if Set(old) != Set(new) { notes.append("Shot selection changed") }
        if Set(old) == Set(new) && old != new { notes.append("Shot order changed") }
        let before = Dictionary(previous.idea.shots.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        if idea.shots.contains(where: { shot in
            before[shot.id].map { $0.asset.id != shot.asset.id } == true
        }) { notes.append("Shot source changed") }
        if idea.shots.contains(where: {
            guard let older = before[$0.id] else { return false }
            return older.timeRange != $0.timeRange || older.holdSeconds != $0.holdSeconds || older.crop != $0.crop
        }) { notes.append("Trim, timing, or crop changed") }
        if draft.hook != previous.draft.hook || draft.caption != previous.draft.caption { notes.append("Hook or caption changed") }
        if locks != previous.locks || draft.pinHook != previous.draft.pinHook || draft.pinCaption != previous.draft.pinCaption {
            notes.append("Locks or copy pins changed")
        }
        if idea.title != previous.idea.title { notes.append("Project name changed") }
        if draft.targetSeconds != previous.draft.targetSeconds { notes.append("Target duration changed") }
        if draft.reelCaptions != previous.draft.reelCaptions || draft.titleCopy != previous.draft.titleCopy
            || draft.titlePlacement != previous.draft.titlePlacement { notes.append("On-screen text changed") }
        if draft.reelMix != previous.draft.reelMix { notes.append("Soundtrack or audio mix changed") }
        if draft.exportPreset != previous.draft.exportPreset { notes.append("Export preset changed") }
        return notes
    }
}

struct ReelProject: Codable, Identifiable {
    struct Revision: Codable, Identifiable {
        var id = UUID()
        let date: Date
        let note: String
        let state: ReelProjectState
    }

    let id: String
    let updated: Date
    let state: ReelProjectState
    let history: [Revision]
}

struct ReelProjectStore {
    private let folder: URL
    private let files = FileManager.default

    init(library: URL, directory: URL? = nil) {
        let support = files.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let root = directory ?? support.appendingPathComponent("Photo Intelligence/Reel Projects", isDirectory: true)
        let path = library.standardizedFileURL.resolvingSymlinksInPath().path
        let key = SHA256.hash(data: Data(path.utf8)).map { String(format: "%02x", $0) }.joined()
        folder = root.appendingPathComponent(key, isDirectory: true)
    }

    func load() throws -> [ReelProject] {
        guard files.fileExists(atPath: folder.path) else { return [] }
        let paths = try files.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isRegularFileKey],
                                                   options: .skipsHiddenFiles)
        return paths.filter { $0.pathExtension == "json" }.compactMap {
            try? JSONDecoder().decode(ReelProject.self, from: Data(contentsOf: $0))
        }.sorted { $0.updated > $1.updated }
    }

    func save(_ state: ReelProjectState, note: String) throws -> ReelProject {
        let directory = folder.resolvingSymlinksInPath()
        guard !directory.pathComponents.contains(where: { $0.lowercased().hasSuffix(".photoslibrary") }),
              UUID(uuidString: state.idea.id) != nil else { throw ReelError.protectedDestination }
        try files.createDirectory(at: directory, withIntermediateDirectories: true,
                                  attributes: [.posixPermissions: 0o700])
        let file = directory.appendingPathComponent(state.idea.id + ".json")
        let values = try? file.resourceValues(forKeys: [.isSymbolicLinkKey])
        guard values?.isSymbolicLink != true else { throw ReelError.protectedDestination }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        var history: [ReelProject.Revision] = []
        if files.fileExists(atPath: file.path) {
            let previous = try JSONDecoder().decode(ReelProject.self, from: Data(contentsOf: file))
            if try encoder.encode(previous.state) == encoder.encode(state) { return previous }
            history = previous.history
            history.insert(.init(date: previous.updated, note: note, state: previous.state), at: 0)
        }
        let document = ReelProject(id: state.idea.id, updated: Date(), state: state, history: history)
        try encoder.encode(document).write(to: file, options: .atomic)
        return document
    }
}
