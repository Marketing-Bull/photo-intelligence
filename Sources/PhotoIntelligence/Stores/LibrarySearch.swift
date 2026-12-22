import Foundation
import Observation

@MainActor
@Observable
final class LibrarySearch {
    enum Phase: Equatable {
        case reading, indexing, ready(Int), failed(String)
    }

    static let defaultLibrary = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Pictures/Photos Library.photoslibrary", isDirectory: true)

    private(set) var library = defaultLibrary
    var tab = WorkspaceTab.search {
        didSet { persistPreferences() }
    }
    private(set) var phase: Phase = .reading
    private(set) var submittedQuery: String?
    private(set) var results: [PhotoAsset] = []
    private(set) var total = 0
    private(set) var searchError: String?
    var selection: PhotoAsset.ID?
    private(set) var previewAssetID: PhotoAsset.ID?
    private(set) var preview: PreviewSources?
    private(set) var previewError: String?
    private(set) var ideas: [ContentIdea] = []
    private(set) var ideaError: String?
    private(set) var ideaMatchCount: Int?
    private(set) var isGeneratingIdeas = false
    private(set) var ideaProgress: String?
    var ideaSelection: ContentIdea.ID? {
        didSet {
            if oldValue != ideaSelection { shotSelection = selectedIdea?.shots.first?.id }
        }
    }
    var shotSelection: PhotoAsset.ID?
    var drafts: [ContentIdea.ID: DraftCopy] = [:]
    var footageScope = FootageScope() {
        didSet { saveLibraryPreferences() }
    }
    var footageQuery = "" {
        didSet { saveLibraryPreferences() }
    }
    private(set) var savedScopes: [SavedFootageScope] = []
    private(set) var focusedAsset: PhotoAsset?
    private(set) var coverage: IndexCoverage?
    private(set) var analysisPlan: AnalysisPlan?
    private(set) var isPlanningAnalysis = false
    private(set) var isStoppingJob = false
    private(set) var footageEmptyMessage: String?
    private(set) var pickedShots: [ContentIdea.Shot] = []
    var momentSelection: FootageMoment.ID?
    private(set) var albums: [FootageAlbum] = []
    private(set) var people: [String] = []
    private(set) var peopleDetails: [LocalPerson] = []
    private(set) var categoryDetails: [LocalCategory] = []
    private(set) var collections: [SavedShotCollection] = []
    private(set) var searchIntent: [SearchChip] = []
    private(set) var correctionStatus: String?
    private(set) var correctionPreview: LocalCorrectionPreview?
    private(set) var isSavingCorrection = false
    private(set) var isSummarizingPhotos = false
    private(set) var footage: [FootageMoment] = []
    private(set) var footageTotal = 0
    private(set) var footageError: String?
    private(set) var footageStatus: String?
    private(set) var indexProgress: String?
    private(set) var isIndexingFootage = false
    private(set) var isAnalyzingShots = false
    private(set) var shotAnalysisProgress: String?
    private(set) var isSavingShotReview = false
    private(set) var isSearchingFootage = false
    private(set) var lockedShots: [ContentIdea.ID: Set<PhotoAsset.ID>] = [:]
    private(set) var changedShotLists: Set<ContentIdea.ID> = []
    private(set) var savedProjects: [ReelProject] = []
    private(set) var projectStatus: String?
    private(set) var reelTemplates = ReelTemplate.choices
    private(set) var templateFit: [ReelTemplateFit] = []
    private(set) var templateMetrics: [ReelTemplateMetrics] = []
    private(set) var templateFitError: String?
    private(set) var isCheckingTemplateFit = false

    @ObservationIgnored private var worker: SearchWorker?
    @ObservationIgnored private var reader: Task<Void, Never>?
    @ObservationIgnored private var previewID: UUID?
    @ObservationIgnored private var ideasID: UUID?
    @ObservationIgnored private var templateFitID: UUID?
    @ObservationIgnored private var refreshingIdea: ContentIdea.ID?
    @ObservationIgnored private var refreshPositions: [Int] = []
    @ObservationIgnored private var draftSaves: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var ideaScopes: [ContentIdea.ID: FootageScope] = [:]
    @ObservationIgnored private var requestedIdeaScope = FootageScope()
    @ObservationIgnored private var queuedIdeas: (query: String, format: PostFormat, template: String, scope: FootageScope)?
    @ObservationIgnored private var reelRequests: [UUID: CheckedContinuation<[ReelSource], Error>] = [:]
    @ObservationIgnored private var requestID: UUID? {
        didSet { isSearching = requestID != nil }
    }
    private(set) var isSearching = false
    @ObservationIgnored private var footageID: UUID?
    @ObservationIgnored private var indexID: UUID?
    @ObservationIgnored private var tagsID: UUID?
    @ObservationIgnored private var analysisID: UUID?
    @ObservationIgnored private var reviewID: UUID?
    @ObservationIgnored private var analysisPlanID: UUID?
    @ObservationIgnored private var correctionID: UUID?
    @ObservationIgnored private var advanceReviewTo: FootageMoment.ID?
    @ObservationIgnored private var advancingReview = false
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let workerConfiguration: SearchWorker.Configuration?
    @ObservationIgnored private var preferences: WorkspacePreferences
    @ObservationIgnored private var restoringPreferences = false
    @ObservationIgnored private var lastFootageQuery: (
        text: String, scope: FootageScope, excluding: [PhotoAsset.ID], reference: PhotoAsset.ID?,
        onlyAsset: PhotoAsset.ID?, reviewOnly: Bool, groupSimilar: Bool, options: FootageSearchOptions
    )?

    private static let preferencesKey = "photoIntelligence.workspace.v1"

    init(defaults: UserDefaults = .standard, workerConfiguration: SearchWorker.Configuration? = nil) {
        self.defaults = defaults
        self.workerConfiguration = workerConfiguration
        preferences = defaults.data(forKey: Self.preferencesKey)
            .flatMap { try? JSONDecoder().decode(WorkspacePreferences.self, from: $0) } ?? WorkspacePreferences()
        library = preferences.library ?? Self.defaultLibrary
        restoringPreferences = true
        tab = preferences.tab
        restoreLibraryPreferences()
    }

    private var libraryKey: String { library.standardizedFileURL.resolvingSymlinksInPath().path }

    private func restoreLibraryPreferences() {
        restoringPreferences = true
        let state = preferences.libraries[libraryKey] ?? LibraryPreferences()
        submittedQuery = state.search.isEmpty ? nil : state.search
        footageScope = state.scope
        footageQuery = state.shotSearch
        savedScopes = state.presets
        restoringPreferences = false
    }

    private func persistPreferences() {
        guard !restoringPreferences else { return }
        preferences.library = library
        preferences.tab = tab
        if let data = try? JSONEncoder().encode(preferences) {
            defaults.set(data, forKey: Self.preferencesKey)
        }
    }

    private func saveLibraryPreferences() {
        guard !restoringPreferences else { return }
        preferences.libraries[libraryKey] = LibraryPreferences(search: submittedQuery ?? "", shotSearch: footageQuery,
                                                                 scope: footageScope, presets: savedScopes)
        persistPreferences()
    }

    func saveScope(named name: String, scope: FootageScope) {
        let title = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(64))
        guard !title.isEmpty else { return }
        if let index = savedScopes.firstIndex(where: { $0.name.caseInsensitiveCompare(title) == .orderedSame }) {
            savedScopes[index].scope = scope
        } else {
            savedScopes.append(SavedFootageScope(name: title, scope: scope))
            savedScopes.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
        saveLibraryPreferences()
    }

    func removeScope(_ id: UUID) {
        savedScopes.removeAll { $0.id == id }
        saveLibraryPreferences()
    }

    var selectedAsset: PhotoAsset? {
        results.first { $0.id == selection }
    }

    var selectedIdea: ContentIdea? {
        ideas.first { $0.id == ideaSelection }
    }

    var selectedIdeaShot: ContentIdea.Shot? {
        selectedIdea?.shots.first { $0.id == shotSelection }
    }

    var selectedMoment: FootageMoment? {
        footage.first { $0.id == momentSelection }
    }

    func open(_ url: URL) {
        stop()
        let changingLibrary = url != library
        library = url
        if changingLibrary { restoreLibraryPreferences() }
        persistPreferences()
        phase = .reading
        results = []
        total = 0
        selection = nil
        searchError = nil
        ideas = []
        ideaSelection = nil
        shotSelection = nil
        ideaError = nil
        ideaMatchCount = nil
        drafts = [:]
        lockedShots = [:]
        changedShotLists = []
        reelTemplates = ReelTemplate.choices
        templateFit = []
        templateFitError = nil
        templateMetrics = []
        ideaScopes = [:]
        albums = []
        people = []
        peopleDetails = []
        categoryDetails = []
        collections = []
        searchIntent = []
        correctionStatus = nil
        correctionPreview = nil
        footage = []
        footageTotal = 0
        momentSelection = nil
        footageError = nil
        footageStatus = nil
        footageEmptyMessage = nil
        focusedAsset = nil
        coverage = nil
        pickedShots = []
        lastFootageQuery = nil
        loadProjects()
        do {
            let connection = try SearchWorker(library: url, configuration: workerConfiguration)
            worker = connection
            reader = Task { [weak self] in
                let decoder = JSONDecoder()
                do {
                    for try await line in connection.responses.bytes.lines {
                        try Task.checkCancellation()
                        let message = try decoder.decode(WorkerEvent.self, from: Data(line.utf8))
                        self?.receive(message)
                    }
                    if !Task.isCancelled {
                        self?.workerEnded("The local search worker closed. Reload the library to reconnect.")
                    }
                } catch {
                    if !Task.isCancelled {
                        self?.workerEnded("The local search worker stopped responding. Reload the library to reconnect.")
                    }
                }
            }
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    func submit(_ text: String) {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            requestID = nil
            submittedQuery = nil
            results = []
            total = 0
            selection = nil
            searchError = nil
            saveLibraryPreferences()
            return
        }
        submittedQuery = query
        saveLibraryPreferences()
        searchError = nil
        guard case .ready = phase else { return }
        let id = UUID()
        do {
            requestID = id
            try worker?.search(query, id: id)
        } catch {
            workerEnded("Could not send the search to the local worker. Reload the library to reconnect.")
        }
    }

    func stop() {
        for id in Array(draftSaves.keys) { saveProject(id, note: "Updated draft copy") }
        for id in Array(reelRequests.keys) { completeReelRequest(id, .failure(CancellationError())) }
        reader?.cancel()
        reader = nil
        worker?.stop()
        worker = nil
        requestID = nil
        previewID = nil
        previewAssetID = nil
        preview = nil
        previewError = nil
        ideasID = nil
        templateFitID = nil
        isCheckingTemplateFit = false
        refreshingIdea = nil
        refreshPositions = []
        queuedIdeas = nil
        isGeneratingIdeas = false
        ideaProgress = nil
        footageID = nil
        indexID = nil
        tagsID = nil
        analysisID = nil
        reviewID = nil
        analysisPlanID = nil
        correctionID = nil
        isSavingCorrection = false
        isSummarizingPhotos = false
        analysisPlan = nil
        isPlanningAnalysis = false
        isStoppingJob = false
        advancingReview = false
        advanceReviewTo = nil
        shotAnalysisProgress = nil
        isAnalyzingShots = false
        isSavingShotReview = false
        indexProgress = nil
        isIndexingFootage = false
        isSearchingFootage = false
    }

    func resolveReel(_ shots: [ContentIdea.Shot], draft: DraftCopy? = nil) async throws -> [ReelInput] {
        let ids = shots.map(\.asset.id)
        let sources = try await loadReelSources(ids)
        return try zip(shots, sources).map { shot, source in
            guard Self.canUse(source.sources, for: shot.asset.kind) else {
                throw ReelError.unavailableShot(shot.asset.displayTitle)
            }
            return ReelInput(name: shot.asset.displayTitle, isVideo: shot.asset.kind == .video,
                             sources: source.sources, timeRange: shot.timeRange, holdSeconds: shot.holdSeconds,
                             crop: shot.crop, captions: (draft?.reelCaptions ?? []).filter {
                                 $0.shotID == shot.id && $0.assetID == shot.asset.id
                             })
        }
    }

    func loadReelSources(_ ids: [PhotoAsset.ID]) async throws -> [ReelSource] {
        guard let worker else { throw ReelError.libraryUnavailable }
        if ids.isEmpty { return [] }
        let id = UUID()
        let sources: [ReelSource] = try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await withCheckedThrowingContinuation { reply in
                reelRequests[id] = reply
                do {
                    try worker.reelSources(ids, id: id)
                } catch {
                    completeReelRequest(id, .failure(error))
                }
            }
        } onCancel: {
            Task { @MainActor in
                self.completeReelRequest(id, .failure(CancellationError()))
            }
        }
        guard sources.map(\.assetID) == ids else { throw ReelError.libraryUnavailable }
        return sources
    }

    private func completeReelRequest(_ id: UUID, _ result: Result<[ReelSource], Error>) {
        let reply = reelRequests.removeValue(forKey: id)
        reply?.resume(with: result)
    }

    static func canUse(_ source: PreviewSources, for kind: PhotoAsset.Kind) -> Bool {
        kind == .video ? source.video.map { LocalMedia.availableURL($0) != nil } == true
            : source.images.contains { LocalMedia.availableURL($0) != nil }
    }

    func generateIdeas(_ text: String, format: PostFormat, template: String, scope: FootageScope? = nil) {
        guard !isIndexingFootage, !isAnalyzingShots, !isGeneratingIdeas else { return }
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let scope = scope ?? footageScope
        requestedIdeaScope = scope
        refreshingIdea = nil
        ideaError = nil
        isGeneratingIdeas = true
        ideaProgress = "Preparing local visual analysis…"
        guard case .ready = phase else {
            queuedIdeas = (query, format, template, scope)
            return
        }
        guard let worker else {
            isGeneratingIdeas = false
            ideaError = "The local library is unavailable."
            return
        }
        let id = UUID()
        do {
            try worker.ideas(query, format: format, template: template, scope: scope, id: id)
            ideasID = id
        } catch {
            isGeneratingIdeas = false
            ideaError = "Could not start the local content planner."
        }
    }

    func checkTemplateFit(_ query: String, template: String) {
        guard let worker else { return }
        let id = UUID()
        templateFitID = id
        templateFit = []
        templateFitError = nil
        isCheckingTemplateFit = true
        do {
            try worker.templateFit(query, template: template, scope: footageScope, id: id)
        } catch {
            templateFitID = nil
            isCheckingTemplateFit = false
            templateFitError = "Could not check the template against this source."
        }
    }

    func refreshStory(_ idea: ContentIdea) {
        guard let worker, let template = idea.templateID, !isGeneratingIdeas, !isIndexingFootage, !isAnalyzingShots
        else { return }
        let locks = lockedShots[idea.id] ?? []
        let templatePositions = idea.shots.indices.filter { idea.shots[$0].storySlot != nil }
        let positions = templatePositions.isEmpty ? Array(idea.shots.indices) : templatePositions
        let templateShots = positions.map { idea.shots[$0] }
        let pinned = templateShots.enumerated().compactMap { position, shot -> StoryOptions.Pinned? in
            guard locks.contains(shot.id) else { return nil }
            return StoryOptions.Pinned(position: position, assetID: shot.asset.id, moment: shot.timeRange?.moment ?? 0,
                                       visible: shot.reason, subject: shot.subject ?? "",
                                       action: shot.visibleAction ?? "", outcome: shot.visibleOutcome ?? "")
        }
        guard positions.count <= 4, pinned.count < positions.count else {
            ideaError = "Unlock a template shot before refreshing this story."
            return
        }
        let id = UUID()
        let editableBeats = drafts[idea.id]?.beats ?? idea.beats ?? [:]
        let options = StoryOptions(beats: editableBeats, pinned: pinned, size: positions.count,
                                   previous: templateShots.filter { !locks.contains($0.id) }.map(\.asset.id))
        do {
            try worker.ideas(idea.brief ?? "", format: .shortVideo, template: template,
                            scope: ideaScopes[idea.id] ?? footageScope, storyOptions: options, id: id)
            refreshingIdea = idea.id
            refreshPositions = positions
            ideasID = id
            isGeneratingIdeas = true
            ideaError = nil
            ideaProgress = "Looking for alternatives for unlocked shots…"
        } catch {
            ideaError = "Could not refresh the unlocked shots."
        }
    }

    func recordTemplateFit(_ idea: ContentIdea, rating: Int? = nil, complete: Bool = false) {
        guard let template = idea.templateID else { return }
        correct(CorrectionCommand(operation: "storyRating", key: idea.id, name: template, rating: rating,
                                  diversity: Set(idea.shots.map(\.id)).count, complete: complete))
    }

    func openInShotBrowser(_ asset: PhotoAsset) {
        focusedAsset = asset
        footage = []
        footageTotal = 0
        momentSelection = nil
        tab = .footage
        findFootage("", scope: FootageScope(), onlyAsset: asset.id)
    }

    func clearFocusedAsset() {
        focusedAsset = nil
    }

    func findFootage(_ text: String, scope: FootageScope, excluding: [PhotoAsset.ID] = [],
                     reference: PhotoAsset.ID? = nil, onlyAsset: PhotoAsset.ID? = nil, reviewOnly: Bool = false,
                     groupSimilar: Bool = false, options: FootageSearchOptions = .init(), clearError: Bool = true) {
        guard case .ready = phase, let worker else { return }
        if clearError { footageError = nil }
        lastFootageQuery = (text, scope, excluding, reference, onlyAsset, reviewOnly, groupSimilar, options)
        let id = UUID()
        do {
            try worker.findMoments(text, scope: scope, excluding: excluding, reference: reference,
                                   onlyAsset: onlyAsset, reviewOnly: reviewOnly, groupSimilar: groupSimilar,
                                   options: options, id: id)
            footageID = id
            isSearchingFootage = true
        } catch {
            footageError = "Could not start the footage search."
        }
    }

    func indexFootage(scope: FootageScope, onlyAsset: PhotoAsset.ID? = nil) {
        guard !isIndexingFootage, !isAnalyzingShots, !isGeneratingIdeas,
              case .ready = phase, let worker else { return }
        let id = UUID()
        footageError = nil
        footageStatus = nil
        do {
            try worker.indexMoments(scope: scope, onlyAsset: onlyAsset, id: id)
            indexID = id
            isIndexingFootage = true
        } catch {
            footageError = "Could not start the moment index."
        }
    }

    func stopIndexingFootage() {
        if let indexID { cancelJob(indexID) }
    }

    func planAnalysis(query: String, scope: FootageScope, onlyAsset: PhotoAsset.ID?, photos: Bool = false) {
        guard let worker else { return }
        let id = UUID()
        analysisPlan = nil
        analysisPlanID = id
        isPlanningAnalysis = true
        footageError = nil
        do {
            if photos {
                try worker.planPhotoSummaries(scope: scope, onlyAsset: onlyAsset, id: id)
            } else {
                try worker.planAnalysis(query, scope: scope, onlyAsset: onlyAsset, id: id)
            }
        } catch {
            isPlanningAnalysis = false
            analysisPlanID = nil
            footageError = "Could not count eligible shots. Check the filters and retry."
        }
    }

    func summarizePhotos(scope: FootageScope, onlyAsset: PhotoAsset.ID?, limit: Int?) {
        guard !isIndexingFootage, !isAnalyzingShots, !isGeneratingIdeas, let worker else { return }
        let id = UUID()
        footageError = nil
        footageStatus = nil
        do {
            try worker.summarizePhotos(scope: scope, onlyAsset: onlyAsset, limit: limit, id: id)
            analysisID = id
            isAnalyzingShots = true
            isSummarizingPhotos = true
        } catch {
            footageError = "Could not start the photo summary job."
        }
    }

    func correct(_ command: CorrectionCommand, moment: FootageMoment? = nil, scope: FootageScope? = nil,
                 query: String? = nil, onlyAsset: PhotoAsset.ID? = nil) {
        guard let worker, correctionID == nil else { return }
        let id = UUID()
        correctionStatus = nil
        if command.operation != "applyBulk" { correctionPreview = nil }
        do {
            try worker.correct(command, moment: moment, scope: scope, query: query, onlyAsset: onlyAsset, id: id)
            correctionID = id
            isSavingCorrection = true
        } catch {
            correctionStatus = "Could not send the local correction."
        }
    }

    private func refreshLocalCatalog() {
        guard let worker, correctionID == nil else { return }
        let id = UUID()
        do {
            try worker.refreshCorrections(id: id)
            correctionID = id
        } catch {
            footageError = "The summaries were saved. Reload the library to see the latest results."
        }
    }

    func analyzeShots(query: String = "", scope: FootageScope = FootageScope(), moment: FootageMoment? = nil,
                      onlyAsset: PhotoAsset.ID? = nil, limit: Int = 25) {
        guard !isAnalyzingShots, !isIndexingFootage, !isGeneratingIdeas, !isSavingShotReview,
              moment?.indexed != false, case .ready = phase, let worker else { return }
        let id = UUID()
        footageError = nil
        footageStatus = nil
        do {
            try worker.analyzeShots(query, scope: scope, moment: moment, onlyAsset: onlyAsset, limit: limit, id: id)
            analysisID = id
            isAnalyzingShots = true
        } catch {
            footageError = "Could not start Apple Intelligence shot analysis."
        }
    }

    func stopShotAnalysis() {
        if let analysisID { cancelJob(analysisID) }
    }

    private func cancelJob(_ id: UUID) {
        guard let worker, !isStoppingJob else { return }
        do {
            try worker.cancelJob(id)
            isStoppingJob = true
        } catch {
            footageError = "Could not stop the job. Completed items are saved."
        }
    }

    func reviewShot(_ labels: ShotLabels, moment: FootageMoment, advance: Bool = false) {
        guard !isSavingShotReview, !isSearchingFootage, moment.indexed, let worker else { return }
        let id = UUID()
        footageError = nil
        footageStatus = nil
        do {
            try worker.reviewShot(labels, moment: moment, id: id)
            reviewID = id
            isSavingShotReview = true
            advancingReview = advance
            advanceReviewTo = advance ? nextReviewID(after: moment.id) : nil
        } catch {
            footageError = "Could not save the shot review."
        }
    }

    private func nextReviewID(after id: FootageMoment.ID) -> FootageMoment.ID? {
        guard let index = footage.firstIndex(where: { $0.id == id }) else { return footage.first?.id }
        return footage.dropFirst(index + 1).first?.id ?? footage.first(where: { $0.id != id })?.id
    }

    func skipReview() {
        if let momentSelection, let next = nextReviewID(after: momentSelection) { self.momentSelection = next }
    }

    func toggleReelPick(_ moment: FootageMoment) {
        if pickedShots.contains(where: { $0.id == moment.id }) {
            pickedShots.removeAll { $0.id == moment.id }
            return
        }
        guard pickedShots.count < 5, previewAssetID == moment.asset.id, let preview, preview.usable else { return }
        if moment.asset.kind == .video && moment.timeRange == nil { return }
        pickedShots.append(ContentIdea.Shot(
            asset: moment.asset, role: moment.annotation?.effective.roles.first?.title ?? "Shot",
            reason: moment.description.isEmpty ? "Selected in Shot Browser." : moment.description,
            availability: preview.availability ?? .localFile, timeRange: moment.timeRange,
            holdSeconds: nil, momentID: moment.id
        ))
    }

    func createFromPicks() {
        guard !pickedShots.isEmpty else { return }
        let id = UUID().uuidString
        let idea = ContentIdea(id: id, format: .shortVideo, title: "Selected Shots Reel", hook: "", caption: "",
                               direction: "The reel follows the order you picked in Shot Browser.",
                               reelTemplate: nil, shots: pickedShots, manual: true)
        ideas.insert(idea, at: 0)
        drafts[id] = DraftCopy(hook: "", caption: "")
        ideaSelection = id
        pickedShots = []
        tab = .ideas
    }

    func saveTags(_ text: String, moment: FootageMoment, wholeItem: Bool) {
        guard let worker, tagsID == nil else { return }
        let tags = text.split(separator: ",").map(String.init)
        let id = UUID()
        footageError = nil
        footageStatus = nil
        do {
            try worker.setTags(tags, assetID: moment.asset.id, tick: wholeItem ? -1 : moment.tick, id: id)
            tagsID = id
        } catch {
            footageError = "Could not save the tags."
        }
    }

    func isLocked(ideaID: ContentIdea.ID, shotID: PhotoAsset.ID) -> Bool {
        lockedShots[ideaID]?.contains(shotID) == true
    }

    func toggleShotLock(ideaID: ContentIdea.ID, shotID: PhotoAsset.ID) {
        if isLocked(ideaID: ideaID, shotID: shotID) {
            lockedShots[ideaID]?.remove(shotID)
        } else {
            lockedShots[ideaID, default: []].insert(shotID)
        }
        updateSavedProject(ideaID, note: "Changed a shot lock")
    }

    func replaceShot(_ target: ShotReplacement, with moment: FootageMoment) -> Bool {
        guard let index = ideas.firstIndex(where: { $0.id == target.ideaID }),
              let position = ideas[index].shots.firstIndex(where: { $0.id == target.shotID }),
              previewAssetID == moment.asset.id, let preview
        else { return false }

        let locked = lockedShots[target.ideaID] ?? []
        guard ideas[index].replaceShot(target.shotID, with: moment, preview: preview, locked: locked) else {
            return false
        }
        changedShotLists.insert(target.ideaID)
        shotSelection = ideas[index].shots[position].id
        updateSavedProject(target.ideaID, note: "Replaced a shot")
        return true
    }

    private func refreshFootage(clearError: Bool = true) {
        if let last = lastFootageQuery {
            findFootage(last.text, scope: last.scope, excluding: last.excluding, reference: last.reference,
                        onlyAsset: last.onlyAsset, reviewOnly: last.reviewOnly, groupSimilar: last.groupSimilar,
                        options: last.options, clearError: clearError)
        }
    }

    private func receive(_ message: WorkerEvent) {
        switch message.event {
        case .indexing:
            phase = .indexing
        case .ready:
            phase = .ready(message.assets ?? 0)
            coverage = message.coverage
            albums = message.albums ?? []
            people = message.people ?? []
            peopleDetails = message.peopleDetails ?? []
            categoryDetails = message.categoryDetails ?? []
            collections = message.collections ?? []
            if let templates = message.templates { reelTemplates = [.automatic] + templates }
            templateMetrics = message.templateMetrics ?? []
            if let submittedQuery { submit(submittedQuery) }
            if let queuedIdeas {
                self.queuedIdeas = nil
                isGeneratingIdeas = false
                generateIdeas(queuedIdeas.query, format: queuedIdeas.format, template: queuedIdeas.template,
                              scope: queuedIdeas.scope)
            }
        case .results:
            guard message.id == requestID, requestID != nil else { return }
            requestID = nil
            results = message.matches ?? []
            total = message.total ?? 0
            selection = results.first?.id
        case .preview:
            guard message.id == previewID, previewID != nil else { return }
            previewID = nil
            preview = message.preview
            if preview?.video == nil, preview?.images.isEmpty != false {
                previewError = "No preview file is available on this Mac."
            }
        case .ideasProgress:
            guard message.id == ideasID, ideasID != nil else { return }
            ideaProgress = message.message
        case .templateFit:
            guard let templateFitID, message.id == templateFitID else { return }
            self.templateFitID = nil
            isCheckingTemplateFit = false
            templateFit = message.templateFit ?? []
        case .ideas:
            guard message.id == ideasID, ideasID != nil else { return }
            ideasID = nil
            isGeneratingIdeas = false
            ideaProgress = nil
            ideaMatchCount = message.total
            if let refreshingIdea {
                self.refreshingIdea = nil
                applyRefreshedStory(refreshingIdea, candidate: message.ideas?.first)
                return
            }
            let retained = ideas.filter { idea in
                idea.manual == true || lockedShots[idea.id]?.isEmpty == false || savedProjects.contains { $0.id == idea.id }
            }
            let fresh = (message.ideas ?? []).map { idea in
                var copy = idea
                copy.id = UUID().uuidString
                return copy
            }
            let retainedIDs = Set(retained.map(\.id))
            if !retainedIDs.contains(ideaSelection ?? "") { ideaSelection = nil }
            lockedShots = lockedShots.filter { retainedIDs.contains($0.key) }
            changedShotLists.formIntersection(retainedIDs)
            drafts = drafts.filter { retainedIDs.contains($0.key) }
            ideaScopes = ideaScopes.filter { retainedIDs.contains($0.key) }
            for idea in fresh { ideaScopes[idea.id] = requestedIdeaScope }
            drafts.merge(Dictionary(uniqueKeysWithValues: fresh.map {
                ($0.id, DraftCopy(hook: $0.hook, caption: $0.caption, beats: $0.beats ?? [:]))
            }), uniquingKeysWith: { kept, _ in kept })
            ideas = retained + fresh
            if ideaSelection == nil { ideaSelection = fresh.first?.id ?? retained.first?.id }
        case .moments:
            guard message.id == footageID, footageID != nil else { return }
            footageID = nil
            isSearchingFootage = false
            footage = message.moments ?? []
            searchIntent = message.intent ?? []
            footageTotal = message.total ?? 0
            footageEmptyMessage = message.message
            if advancingReview {
                momentSelection = footage.first { $0.id == advanceReviewTo }?.id ?? footage.first?.id
                advancingReview = false
                advanceReviewTo = nil
            }
            if !footage.contains(where: { $0.id == momentSelection }) { momentSelection = footage.first?.id }
        case .momentProgress:
            guard message.id == indexID, indexID != nil else { return }
            indexProgress = message.message
        case .indexFinished:
            guard message.id == indexID, indexID != nil else { return }
            indexID = nil
            indexProgress = nil
            isIndexingFootage = false
            isStoppingJob = false
            coverage = message.coverage ?? coverage
            footageStatus = message.message
            requestPreview(for: previewAssetID, force: true)
            refreshFootage()
        case .tagsSaved:
            guard message.id == tagsID, tagsID != nil else { return }
            tagsID = nil
            footageStatus = "Tags saved in Photo Intelligence."
            refreshFootage()
        case .shotAnalysisProgress:
            guard let analysisID, message.id == analysisID else { return }
            shotAnalysisProgress = message.message
        case .analysisPlan:
            guard let analysisPlanID, message.id == analysisPlanID else { return }
            self.analysisPlanID = nil
            isPlanningAnalysis = false
            analysisPlan = AnalysisPlan(matches: message.total ?? 0, pending: message.pending ?? 0)
        case .shotAnalysisFinished:
            guard let analysisID, message.id == analysisID else { return }
            self.analysisID = nil
            shotAnalysisProgress = nil
            isAnalyzingShots = false
            let finishedSummaries = isSummarizingPhotos
            isSummarizingPhotos = false
            isStoppingJob = false
            coverage = message.coverage ?? coverage
            footageStatus = message.message
            if finishedSummaries { refreshLocalCatalog() } else { refreshFootage() }
        case .correctionPreview:
            guard let correctionID, message.id == correctionID else { return }
            self.correctionID = nil
            isSavingCorrection = false
            if let token = message.token {
                correctionPreview = LocalCorrectionPreview(token: token, count: message.total ?? 0,
                                                           examples: message.examples ?? [])
            }
        case .correctionsSaved:
            guard let correctionID, message.id == correctionID else { return }
            self.correctionID = nil
            isSavingCorrection = false
            correctionStatus = message.message
            correctionPreview = nil
            peopleDetails = message.peopleDetails ?? []
            people = Array(Set(peopleDetails.map(\.name))).sorted()
            categoryDetails = message.categoryDetails ?? []
            collections = message.collections ?? []
            if let templates = message.templates { reelTemplates = [.automatic] + templates }
            templateMetrics = message.templateMetrics ?? []
            if let submittedQuery { submit(submittedQuery) }
            refreshFootage()
        case .shotReviewed:
            guard let reviewID, message.id == reviewID else { return }
            self.reviewID = nil
            isSavingShotReview = false
            footageStatus = "Shot review saved on this Mac."
            coverage = message.coverage ?? coverage
            refreshFootage()
        case .reelSources:
            if let id = message.id { completeReelRequest(id, .success(message.reelSources ?? [])) }
        case .failure:
            let reason = message.message ?? "The local search could not be completed."
            if message.id == nil {
                workerEnded(reason)
            } else if message.id == requestID {
                requestID = nil
                searchError = reason
            } else if message.id == previewID {
                previewID = nil
                previewError = reason
            } else if message.id == ideasID {
                ideasID = nil
                isGeneratingIdeas = false
                refreshingIdea = nil
                ideaError = reason
            } else if message.id == templateFitID {
                templateFitID = nil
                isCheckingTemplateFit = false
                templateFitError = reason
            } else if message.id == footageID {
                footageID = nil
                isSearchingFootage = false
                footageError = reason
            } else if message.id == indexID {
                indexID = nil
                indexProgress = nil
                isIndexingFootage = false
                isStoppingJob = false
                footageError = reason
                refreshFootage(clearError: false)
            } else if message.id == tagsID {
                tagsID = nil
                footageError = reason
            } else if message.id == analysisID {
                analysisID = nil
                shotAnalysisProgress = nil
                isAnalyzingShots = false
                let failedSummaries = isSummarizingPhotos
                isSummarizingPhotos = false
                isStoppingJob = false
                footageError = reason
                if failedSummaries { refreshLocalCatalog() } else { refreshFootage(clearError: false) }
            } else if message.id == reviewID {
                reviewID = nil
                isSavingShotReview = false
                advancingReview = false
                advanceReviewTo = nil
                footageError = reason
            } else if message.id == analysisPlanID {
                analysisPlanID = nil
                isPlanningAnalysis = false
                footageError = reason
            } else if message.id == correctionID {
                correctionID = nil
                isSavingCorrection = false
                correctionStatus = reason
            } else if let id = message.id, reelRequests[id] != nil {
                completeReelRequest(id, .failure(ReelError.sourceLookup(reason)))
            }
        }
    }

    private func workerEnded(_ message: String) {
        if case .failed = phase { return }
        stop()
        phase = .failed(message)
    }

    private func applyRefreshedStory(_ id: ContentIdea.ID, candidate: ContentIdea?) {
        let positions = refreshPositions
        refreshPositions = []
        guard let index = ideas.firstIndex(where: { $0.id == id }), var updated = candidate,
              updated.shots.count == positions.count, positions.allSatisfy(ideas[index].shots.indices.contains) else {
            ideaError = "No alternatives fit the story beats and locked shots. The draft is still available."
            return
        }
        let current = ideas[index]
        let locks = lockedShots[id] ?? []
        var assembled = current.shots
        for (candidateIndex, position) in positions.enumerated() {
            let old = current.shots[position]
            if !locks.contains(old.id) {
                var replacement = updated.shots[candidateIndex]
                replacement.editID = old.editID
                replacement.crop = old.crop
                assembled[position] = replacement
            } else if updated.shots[candidateIndex].asset.id != old.asset.id {
                ideaError = "The proposed edit did not preserve the locked positions. The draft is still available."
                return
            }
        }
        updated.shots = assembled
        updated.id = id
        if savedProjects.contains(where: { $0.id == id }) { updated.title = current.title }
        let prior = drafts[id]
        drafts[id] = DraftCopy(
            hook: prior?.pinHook != true && prior?.hook == current.hook ? updated.hook : prior?.hook ?? updated.hook,
            caption: prior?.pinCaption != true && prior?.caption == current.caption ? updated.caption : prior?.caption ?? updated.caption,
            beats: prior?.beats ?? updated.beats ?? [:], pinHook: prior?.pinHook, pinCaption: prior?.pinCaption,
            targetSeconds: prior?.targetSeconds, reelCaptions: prior?.reelCaptions,
            titleCopy: prior?.titleCopy, titlePlacement: prior?.titlePlacement,
            reelMix: prior?.reelMix, exportPreset: prior?.exportPreset
        )
        ideas[index] = updated
        if current.shots.map(\.id) != updated.shots.map(\.id) {
            changedShotLists.insert(id)
        } else {
            ideaError = "The same shots fit the revised beats best."
        }
        if !updated.shots.contains(where: { $0.id == shotSelection }) { shotSelection = updated.shots.first?.id }
        updateSavedProject(id, note: "Refreshed unlocked template shots")
    }

    func requestPreview(for assetID: PhotoAsset.ID?, force: Bool = false) {
        guard force || previewAssetID != assetID else { return }
        previewAssetID = assetID
        preview = nil
        previewError = nil
        previewID = nil
        guard let assetID, let worker else { return }
        let id = UUID()
        do {
            try worker.preview(assetID, id: id)
            previewID = id
        } catch {
            previewError = "Could not open the preview."
        }
    }
}

extension LibrarySearch {
    func reelTranscript(for shot: ContentIdea.Shot, source: URL, locale: Locale,
                        transcribe: (URL, Locale) async throws -> [SpeechQuote] = ReelAudioAnalysis.transcribe) async throws -> [SpeechQuote] {
        let speechIndex = ReelSpeechIndex(library: library,
                                         directory: workerConfiguration?.indexDirectory?.appendingPathComponent("Speech Index"))
        return try await speechIndex.quotes(assetID: shot.asset.id, source: source, locale: locale, transcribe: transcribe)
    }

    func saveShotCaptions(_ captions: [ReelCaption], ideaID: String, shot: ContentIdea.Shot, duration: Double) -> Bool {
        let ordered = captions.sorted { $0.start < $1.start }
        guard drafts[ideaID] != nil,
              ideas.first(where: { $0.id == ideaID })?.shots.contains(where: { $0.id == shot.id && $0.asset.id == shot.asset.id }) == true,
              ordered.allSatisfy({ $0.shotID == shot.id && $0.assetID == shot.asset.id && $0.start.isFinite && $0.end.isFinite
                  && $0.start >= 0 && $0.end <= duration && $0.end - $0.start >= 0.10
                  && !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.text.count <= 120 }),
              zip(ordered, ordered.dropFirst()).allSatisfy({ $0.end <= $1.start }) else { return false }
        updateDraft(ideaID) { draft in
            let remaining = (draft.reelCaptions ?? []).filter { $0.shotID != shot.id || $0.assetID != shot.asset.id }
            draft.reelCaptions = remaining + ordered
        }
        return true
    }

    private var projectStore: ReelProjectStore {
        ReelProjectStore(library: library,
                         directory: workerConfiguration?.indexDirectory?.appendingPathComponent("Reel Projects"))
    }

    private func loadProjects() {
        savedProjects = []
        projectStatus = nil
        do {
            savedProjects = try projectStore.load()
            for project in savedProjects { install(project.state) }
            ideaSelection = savedProjects.first?.id
        } catch {
            projectStatus = "Could not load the saved reel projects."
        }
    }

    private func install(_ state: ReelProjectState) {
        let id = state.idea.id
        if let index = ideas.firstIndex(where: { $0.id == id }) { ideas[index] = state.idea }
        else { ideas.append(state.idea) }
        drafts[id] = state.draft
        lockedShots[id] = Set(state.locks)
        ideaScopes[id] = state.scope
    }

    func saveProject(_ id: ContentIdea.ID, note: String = "Saved project") {
        draftSaves.removeValue(forKey: id)?.cancel()
        guard let idea = ideas.first(where: { $0.id == id }) else { return }
        let state = ReelProjectState(idea: idea, draft: drafts[id] ?? DraftCopy(hook: idea.hook, caption: idea.caption),
                                     locks: (lockedShots[id] ?? []).sorted(), scope: ideaScopes[id] ?? footageScope)
        do {
            let saved = try projectStore.save(state, note: note)
            savedProjects.removeAll { $0.id == id }
            savedProjects.append(saved)
            savedProjects.sort { $0.updated > $1.updated }
            projectStatus = "Project saved on this Mac."
        } catch {
            projectStatus = "Could not save the project. \(error.localizedDescription)"
        }
    }

    private func updateSavedProject(_ id: String, note: String) {
        if savedProjects.contains(where: { $0.id == id }) { saveProject(id, note: note) }
    }

    func updateDraft(_ id: String, change: (inout DraftCopy) -> Void) {
        guard var draft = drafts[id] else { return }
        change(&draft)
        drafts[id] = draft
        guard savedProjects.contains(where: { $0.id == id }) else { return }
        draftSaves.removeValue(forKey: id)?.cancel()
        draftSaves[id] = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(650)) }
            catch { return }
            self?.saveProject(id, note: "Updated draft copy or settings")
        }
    }

    func renameProject(_ id: String, title: String) {
        guard let index = ideas.firstIndex(where: { $0.id == id }) else { return }
        let name = String(title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(100))
        guard !name.isEmpty else { return }
        ideas[index].title = name
        updateSavedProject(id, note: "Renamed the project")
    }

    func restoreProject(_ id: String, revision: UUID) {
        guard let project = savedProjects.first(where: { $0.id == id }),
              let snapshot = project.history.first(where: { $0.id == revision }) else { return }
        install(snapshot.state)
        shotSelection = snapshot.state.idea.shots.first?.id
        saveProject(id, note: "Restored a previous edit")
    }

    func reorderShot(_ id: String, shot: String, before target: String?) -> Bool {
        guard let index = ideas.firstIndex(where: { $0.id == id }),
              let from = ideas[index].shots.firstIndex(where: { $0.id == shot }) else { return false }
        let current = ideas[index].shots
        let to = target.flatMap { id in current.firstIndex { $0.id == id } } ?? current.count
        guard from != to else { return false }
        var ordered = current
        ordered.insert(ordered.remove(at: from), at: to > from ? to - 1 : to)
        let locked = lockedShots[id] ?? []
        if current.indices.contains(where: { locked.contains(current[$0].id) && current[$0].id != ordered[$0].id }) {
            projectStatus = "Unlock the fixed slot before moving a shot across it."
            return false
        }
        guard ordered.map(\.id) != current.map(\.id) else { return false }
        ideas[index].shots = ordered
        updateSavedProject(id, note: "Reordered shots")
        return true
    }

    func duplicateShot(_ id: String, shot: String) -> String? {
        guard let index = ideas.firstIndex(where: { $0.id == id }),
              var copy = ideas[index].shots.first(where: { $0.id == shot }) else { return nil }
        copy.editID = UUID().uuidString
        copy.storySlot = nil
        ideas[index].shots.append(copy)
        shotSelection = copy.id
        updateSavedProject(id, note: "Duplicated a shot")
        return copy.id
    }

    func removeProjectShot(_ id: String, shot: String) {
        guard let index = ideas.firstIndex(where: { $0.id == id }), ideas[index].shots.count > 1,
              let position = ideas[index].shots.firstIndex(where: { $0.id == shot }) else { return }
        let affected = ideas[index].shots[position...]
        if affected.contains(where: { isLocked(ideaID: id, shotID: $0.id) }) {
            projectStatus = "Removing this shot would shift a locked slot."
            return
        }
        ideas[index].shots.remove(at: position)
        if shotSelection == shot { shotSelection = ideas[index].shots.first?.id }
        updateSavedProject(id, note: "Removed a shot")
    }

    func applyTimelineEdit(_ id: String, shot: String, start: Double, end: Double,
                           sourceDuration: Double?, crop: ReelCrop) -> Bool {
        guard let index = ideas.firstIndex(where: { $0.id == id }),
              let position = ideas[index].shots.firstIndex(where: { $0.id == shot }),
              !isLocked(ideaID: id, shotID: shot), start.isFinite, end.isFinite, start >= 0,
              end - start >= 0.099 else { return false }
        var edited = ideas[index].shots[position]
        if edited.asset.kind == .video {
            guard let sourceDuration, sourceDuration.isFinite, end <= sourceDuration + 0.001 else {
                projectStatus = "Choose in and out points within the local video."
                return false
            }
            let out = min(end, sourceDuration)
            let moment = min(out, max(start, edited.timeRange?.moment ?? start))
            edited.timeRange = ShotTimeRange(start: start, duration: out - start, moment: moment)
        } else {
            guard end >= 0.5 && end <= 60 else { return false }
            edited.holdSeconds = end
        }
        edited.crop = crop == ReelCrop() ? nil : crop
        ideas[index].shots[position] = edited
        updateSavedProject(id, note: "Adjusted trim, hold, or crop")
        return true
    }

    func relinkProjectShot(_ id: String, shot: String, photosID: String) async throws -> ReelSource {
        let assetID = photosID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !assetID.isEmpty, let source = try await loadReelSources([assetID]).first,
              let asset = source.asset, Self.canUse(source.sources, for: asset.kind)
        else { throw ReelError.sourceLookup("No playable local item matches that Photos ID.") }
        let length = asset.kind == .video ? await LocalMedia.videoDuration(source.sources.video) : nil
        guard let index = ideas.firstIndex(where: { $0.id == id }),
              let position = ideas[index].shots.firstIndex(where: { $0.id == shot }),
              !isLocked(ideaID: id, shotID: shot),
              ideas[index].shots[position].asset.kind == asset.kind
        else { throw ReelError.sourceLookup("Unlock the shot and choose a Photos item of the same media type.") }
        var item = ideas[index].shots[position]
        if asset.kind == .video {
            guard let length, length >= 0.1 else { throw ReelError.invalidShot(asset.displayTitle) }
            let duration = min(length, item.pacingSeconds)
            let start = min(item.timeRange?.start ?? 0, length - duration)
            item.timeRange = ShotTimeRange(start: start, duration: duration, moment: start + duration / 2)
        }
        item.editID = item.id
        item.asset = asset
        item.availability = source.sources.availability ?? .localFile
        item.momentID = nil
        ideas[index].shots[position] = item
        changedShotLists.insert(id)
        updateSavedProject(id, note: "Relinked a saved source through Photos")
        return source
    }
}
