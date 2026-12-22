import AVFoundation
import Foundation
import CoreGraphics

struct FlowFailure: Error, CustomStringConvertible {
    let description: String
}

@main
struct FirstCycleFlow {
    @MainActor
    static func wait(_ message: String, timeout: Double = 45, until condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            if Date() > deadline { throw FlowFailure(description: "Timed out: \(message)") }
            try await Task.sleep(for: .milliseconds(25))
        }
    }

    static func check(_ condition: @autoclosure () -> Bool, _ message: String) throws {
        if !condition() { throw FlowFailure(description: message) }
    }

    // A white composited movie still passes AVFoundation's track and duration checks.
    static func checkFrame(_ generator: AVAssetImageGenerator, at seconds: Double, titled: Bool) async throws {
        let (image, _) = try await generator.image(at: CMTime(seconds: seconds, preferredTimescale: 600))
        guard let ctx = CGContext(data: nil, width: 540, height: 960, bitsPerComponent: 8,
                                  bytesPerRow: 540 * 4, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue),
              let pixels = ctx.data?.assumingMemoryBound(to: UInt8.self)
        else { throw FlowFailure(description: "Decode fixture frame") }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: 540, height: 960))
        var color = 0, letters = 0
        for y in 0..<960 {
            for x in 40..<500 {
                let px = pixels.advanced(by: (y * 540 + x) * 4)
                let high = Int(max(px[0], px[1], px[2]))
                let low = Int(min(px[0], px[1], px[2]))
                if (370..<590).contains(y) && high - low > 45 { color += 1 }
                if (120..<225).contains(y) && low > 170 { letters += 1 }
            }
        }
        try check(color > 25_000, "Expected colored footage at \(seconds)s")
        try check(titled ? letters > 120 : letters < 20, "Unexpected title visibility at \(seconds)s")
    }

    @MainActor
    static func main() async {
        do {
            if CommandLine.arguments.contains("--export-matrix") {
                let root = URL(fileURLWithPath: CommandLine.arguments[3])
                try await reelExportMatrix(root: root, library: root.appendingPathComponent("Synthetic.photoslibrary"))
            } else { try await run() }
        } catch {
            FileHandle.standardError.write(Data("FAIL  \(error)\n".utf8))
            exit(1)
        }
    }

    @MainActor
    static func run() async throws {
        let args = CommandLine.arguments.dropFirst().map { URL(fileURLWithPath: $0) }
        let python = args[0], fixture = args[1], root = args[2]
        let library = root.appendingPathComponent("Synthetic.photoslibrary")
        let index = root.appendingPathComponent("index")
        let suite = "PhotoIntelligence.fixture.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suite) else { throw FlowFailure(description: "Test preferences") }
        defer { defaults.removePersistentDomain(forName: suite) }
        let config = SearchWorker.Configuration(python: python, script: fixture, indexDirectory: index)
        let model = LibrarySearch(defaults: defaults, workerConfiguration: config)
        defer { model.stop() }
        model.open(library)
        try await wait("source ready") { model.phase == .ready(6) }
        try check(model.coverage?.indexedItems == 0, "Fixture index should start empty")
        try check(model.people == ["Fixture Person"], "Named Photos person available")
        model.submit("first video")
        try await wait("Library Search") { !model.isSearching && model.selectedAsset?.id == "first" }
        let first = try required(model.selectedAsset, "First video")
        model.requestPreview(for: first.id)
        try await wait("video preview") { model.preview?.video != nil }
        let source = try required(model.preview?.video, "Playable original")
        let video = AVURLAsset(url: URL(fileURLWithPath: source))
        let tracks = try await video.loadTracks(withMediaType: .video)
        try check(!tracks.isEmpty && model.preview?.availability == .localFile, "Video preview and local original status")

        model.openInShotBrowser(first)
        try await wait("focus Search result in Shot Browser") { !model.isSearchingFootage && model.selectedMoment?.asset.id == "first" }
        try check(model.tab == .footage && model.selectedMoment?.indexed == false, "Unindexed item retains a selectable result")
        model.indexFootage(scope: FootageScope(), onlyAsset: first.id)
        try await wait("index selected item") { !model.isIndexingFootage && !model.isSearchingFootage && model.selectedMoment?.indexed == true }
        try check(model.coverage?.indexedItems == 1, "One completed item persisted")
        try check(model.selectedMoment?.timeRange != nil, "Video has a selectable time range")

        model.clearFocusedAsset()
        model.indexFootage(scope: FootageScope())
        try await wait("background job started") { model.indexProgress != nil }
        model.requestPreview(for: "preview")
        try await wait("preview during indexing") { model.preview?.availability == .localPhotoPreview }
        try check(model.isIndexingFootage, "Preview returned while background work was active")
        model.stopIndexingFootage()
        try await wait("stop the index") { !model.isIndexingFootage }
        try check(model.footageStatus?.contains("Stopped") == true, "Cancellation reports saved work")
        model.indexFootage(scope: FootageScope())
        try await wait("resume index") { !model.isIndexingFootage && model.coverage?.checked == 6 }
        try check(model.footageStatus?.contains("already saved") == true, "Resume skips committed items")
        try check(model.coverage?.indexedItems == 4 && model.coverage?.unavailable == 2
                    && model.coverage?.originalsUnavailable == 3, "Coverage distinguishes previews and unavailable items")
        model.requestPreview(for: "poster")
        try await wait("poster-only status") { model.preview?.availability == .posterOnly }
        try check(model.preview?.usable == false, "Poster is not playable video")

        var scope = FootageScope()
        scope.person = "Fixture Person"
        scope.album = "demo"
        model.footageScope = scope
        model.footageQuery = "rehearsal"
        model.saveScope(named: "Rehearsal picks", scope: scope)
        model.planAnalysis(query: "", scope: scope, onlyAsset: nil)
        try await wait("count analysis scope") { model.analysisPlan != nil }
        try check((model.analysisPlan?.pending ?? 0) > 2, "Analysis preflight counts remaining eligible shots")
        model.analyzeShots(scope: scope, limit: 2)
        try await wait("bounded analysis") { !model.isAnalyzingShots }
        try check(model.footageStatus?.contains("Saved 2 suggestions") == true, "Batch analyzes only the requested count")
        model.findFootage("", scope: scope, reviewOnly: true)
        try await wait("review queue") { !model.isSearchingFootage && model.footage.count == 2 }
        let initial = model.momentSelection
        model.skipReview()
        try check(model.momentSelection != initial, "Skip selects the next unreviewed shot")
        let reviewed = try required(model.selectedMoment, "Selected shot for review")
        var labels = try required(reviewed.annotation?.suggestion, "Local suggestion")
        labels.tags.append("verified in fixture")
        model.reviewShot(labels, moment: reviewed, advance: true)
        try await wait("save and advance review") {
            !model.isSavingShotReview && !model.isSearchingFootage && model.footage.count == 1
        }
        try check(model.selectedMoment?.id != reviewed.id, "Reviewed shot leaves the queue")
        model.findFootage("verified in fixture", scope: scope)
        try await wait("search reviewed tags") { !model.isSearchingFootage && model.selectedMoment?.id == reviewed.id }
        model.saveTags("fixture keep tag", moment: reviewed, wholeItem: false)
        try await wait("manual tags") { model.selectedMoment?.editableTags.contains("fixture keep tag") == true }

        model.openInShotBrowser(first)
        try await wait("video picks") { !model.isSearchingFootage && model.footage.first?.indexed == true }
        let firstMoments = model.footage
        let firstMoment = try required(firstMoments.first, "First reel moment")
        model.requestPreview(for: first.id)
        try await wait("first reel preview") { model.previewAssetID == "first" && model.preview?.video != nil }
        model.toggleReelPick(firstMoment)
        let secondMoment = try required(firstMoments.dropFirst().first, "Second moment from the same original")
        model.toggleReelPick(secondMoment)
        model.findFootage("", scope: scope, onlyAsset: "still")
        try await wait("find still photo") { !model.isSearchingFootage && model.selectedMoment?.asset.id == "still" }
        let still = try required(model.selectedMoment, "Still photo")
        model.requestPreview(for: "still")
        try await wait("still preview") { model.previewAssetID == "still" && model.preview?.images.isEmpty == false }
        model.toggleReelPick(still)
        model.createFromPicks()
        let idea = try required(model.selectedIdea, "Reel draft created from picks")
        try check(model.tab == .ideas && idea.shots.map(\.id) == [firstMoment.id, secondMoment.id, still.id],
                  "Both moments and the still reach Create Posts in the same order")
        model.toggleShotLock(ideaID: idea.id, shotID: firstMoment.id)
        model.findFootage("", scope: scope, reference: "first", onlyAsset: "second")
        try await wait("find replacement from another video") {
            !model.isSearchingFootage && model.selectedMoment?.asset.id == "second"
        }
        let replacement = try required(model.selectedMoment, "Replacement")
        model.requestPreview(for: replacement.asset.id)
        try await wait("replacement preview") { model.previewAssetID == "second" && model.preview?.video != nil }
        try check(!model.replaceShot(ShotReplacement(ideaID: idea.id, shotID: firstMoment.id), with: replacement),
                  "Locked shot cannot be swapped")
        try check(model.replaceShot(ShotReplacement(ideaID: idea.id, shotID: secondMoment.id), with: replacement),
                  "Unlocked shot can be swapped")
        let updated = try required(model.selectedIdea, "Updated shot list")
        try check(updated.shots.map(\.asset.id) == ["first", "second", "still"], "Swap keeps the locked shot in place")

        let inputs = try await model.resolveReel(updated.shots)
        let assembler = ReelAssembler()
        let rendered = try await assembler.render(inputs)
        defer { rendered.removePreview() }
        let player = AVPlayer(url: rendered.file)
        let previewTracks = try await player.currentItem?.asset.loadTracks(withMediaType: .video) ?? []
        try check(!previewTracks.isEmpty && rendered.shotDurations.count == 3, "Playable reel preview")
        let export = root.appendingPathComponent("Fixture Reel.mp4")
        try await assembler.save(rendered, to: export)
        do {
            try await assembler.save(rendered, to: export)
            throw FlowFailure(description: "Export overwrote an existing file")
        } catch ReelError.destinationExists {}
        do {
            try await assembler.save(rendered, to: library.appendingPathComponent("Forbidden.mp4"))
            throw FlowFailure(description: "Exported inside the source library")
        } catch ReelError.protectedDestination {}
        let exported = AVURLAsset(url: export)
        let outputTracks = try await exported.loadTracks(withMediaType: .video)
        let outputAudio = try await exported.loadTracks(withMediaType: .audio)
        let size = try await outputTracks.first?.load(.naturalSize)
        try check(size == CGSize(width: 1_080, height: 1_920) && !outputAudio.isEmpty,
                  "Export is a vertical playable MP4 with audio")

        let titled = try await assembler.render(inputs, openingHook: "Our day on the water")
        defer { titled.removePreview() }
        let titledFile = root.appendingPathComponent("With Hook.mp4")
        try await assembler.save(titled, to: titledFile)
        let movie = AVURLAsset(url: titledFile)
        let audio = try await movie.loadTracks(withMediaType: .audio)
        try check(!audio.isEmpty, "Title keeps clip audio")
        let frames = AVAssetImageGenerator(asset: movie)
        frames.requestedTimeToleranceBefore = .zero
        frames.requestedTimeToleranceAfter = .zero
        var start = 0.0
        for duration in titled.shotDurations {
            let sample = start + min(0.3, duration / 2)
            try await checkFrame(frames, at: sample, titled: sample < 2.5)
            start += duration
        }
        try await checkFrame(frames, at: start - 0.25, titled: false)
        print("PASS  Titled MP4 has visible shots, opening text, fade-out and audio")
        model.stop()
        let reopened = LibrarySearch(defaults: defaults, workerConfiguration: config)
        defer { reopened.stop() }
        try check(reopened.library == library && reopened.tab == .ideas && reopened.submittedQuery == "first video",
                  "Restart restores library, workspace, and last search")
        try check(reopened.footageScope == scope && reopened.footageQuery == "rehearsal"
                    && reopened.savedScopes.first?.scope == scope, "Restart restores filters and named scopes")
        reopened.open(reopened.library)
        try await wait("reopen saved index") { reopened.phase == .ready(6) && reopened.coverage?.indexedItems == 4 }
        reopened.findFootage("verified in fixture", scope: scope)
        try await wait("reopen saved tags and reviews") { reopened.selectedMoment?.annotation?.reviewed == true }
        try check(reopened.selectedMoment?.editableTags == ["fixture keep tag"], "Manual tags survive restart")
        let correctedMoment = firstMoment
        let catalogFile = try required(
            FileManager.default.contentsOfDirectory(at: index, includingPropertiesForKeys: nil)
                .first { $0.pathExtension == "sqlite3" },
            "Saved moment index"
        )
        let indexBefore = try Data(contentsOf: catalogFile)
        let imported = try required(reopened.peopleDetails.first, "Imported person")
        reopened.correct(CorrectionCommand(operation: "person", key: imported.id, name: "José Vega", aliases: ["Pepe"]))
        try await wait("rename imported person") { reopened.peopleDetails.first?.name == "José Vega" && !reopened.isSavingCorrection }
        reopened.submit("Pepe")
        try await wait("find renamed person by alias in Library Search") { !reopened.isSearching && !reopened.results.isEmpty }
        reopened.correct(CorrectionCommand(operation: "person", name: "Sam Example"))
        try await wait("create separate local person") { reopened.peopleDetails.contains { $0.name == "Sam Example" } }
        let newPerson = try required(reopened.peopleDetails.first { $0.name == "Sam Example" }, "Local person")
        reopened.correct(CorrectionCommand(operation: "target", field: "people", value: newPerson.id, mode: "add"),
                         moment: correctedMoment)
        try await wait("attach local person") { !reopened.isSavingCorrection && !reopened.isSearchingFootage }
        var personScope = FootageScope()
        personScope.person = "sam example"
        reopened.findFootage("", scope: personScope)
        try await wait("exact local person moment") { !reopened.isSearchingFootage && reopened.footageTotal == 1 }
        try check(reopened.selectedMoment?.peopleDetails?.contains { $0.id == newPerson.id && $0.source == "shot" } == true,
                  "Shot association is labeled and comes from local correction")

        reopened.correct(CorrectionCommand(operation: "category", name: "Test Rehearsal", parent: "art-and-performance"))
        try await wait("create custom category") { reopened.categoryDetails.contains { $0.name == "Test Rehearsal" } }
        let custom = try required(reopened.categoryDetails.first { $0.name == "Test Rehearsal" }, "Custom category")
        reopened.correct(CorrectionCommand(operation: "target", field: "category", value: custom.id, mode: "add"),
                         moment: correctedMoment)
        try await wait("attach category") { !reopened.isSavingCorrection && !reopened.isSearchingFootage }
        reopened.correct(CorrectionCommand(operation: "target", field: "setting", value: "Practice room", mode: "add"),
                         moment: correctedMoment)
        try await wait("save detail") { !reopened.isSavingCorrection && !reopened.isSearchingFootage }
        personScope.category = "art-and-performance"
        personScope.facets = ["setting": "practice room"]
        reopened.findFootage("", scope: personScope)
        try await wait("find category subgroup and detail") { !reopened.isSearchingFootage && reopened.footageTotal == 1 }
        reopened.correct(CorrectionCommand(operation: "previewBulk", field: "tag", value: "extra fixture tag", mode: "add"),
                         scope: personScope)
        try await wait("bulk preview") { reopened.correctionPreview?.count == 1 }
        let token = try required(reopened.correctionPreview?.token, "Preview token")
        reopened.correct(CorrectionCommand(operation: "applyBulk", key: token))
        try await wait("bulk applied") { reopened.selectedMoment?.tags.contains("extra fixture tag") == true }
        reopened.correct(CorrectionCommand(operation: "undo"))
        try await wait("undo returns prior state") { reopened.selectedMoment?.tags.contains("extra fixture tag") == false }
        reopened.findFootage("videos of Sam Example from June 2026 without tag blurred", scope: FootageScope())
        try await wait("natural search filters arrive in the app") {
            !reopened.isSearchingFootage && reopened.footageTotal == 1 && reopened.searchIntent.count == 4
        }
        try check(reopened.selectedMoment?.id == correctedMoment.id, "Natural phrase uses the person and source filters")
        reopened.findFootage("videos of Sam Example from June 2026 without tag blurred", scope: FootageScope(),
                             options: FootageSearchOptions(ignoredIntent: ["person"]))
        try await wait("removing a chip updates the results") {
            !reopened.isSearchingFootage && reopened.footageTotal > 1 && reopened.searchIntent.count == 3
        }
        reopened.correct(CorrectionCommand(operation: "collection", name: "Keepers"))
        try await wait("create a shot collection") { reopened.collections.count == 1 }
        let collection = try required(reopened.collections.first, "Collection")
        reopened.correct(CorrectionCommand(operation: "collectionItem", key: collection.id, mode: "add"),
                         moment: correctedMoment)
        try await wait("add a shot to the collection") { reopened.collections.first?.count == 1 && !reopened.isSearchingFootage }
        var collectionScope = FootageScope()
        collectionScope.collection = collection.id
        reopened.findFootage("", scope: collectionScope)
        try await wait("browse a collection") { !reopened.isSearchingFootage && reopened.footageTotal == 1 }
        try check(reopened.selectedMoment?.id == correctedMoment.id, "Collection stores a specific moment")
        reopened.findFootage("", scope: FootageScope(), reference: correctedMoment.asset.id,
                             options: FootageSearchOptions(referenceTick: correctedMoment.tick))
        try await wait("find visually similar moments") {
            !reopened.isSearchingFootage && !reopened.footage.isEmpty &&
                reopened.selectedMoment?.matchReasons?.contains { $0.source == "Visual similarity" } == true
        }
        try check(reopened.footage.allSatisfy { $0.id != correctedMoment.id }, "Visual comparison omits its example")
        reopened.findFootage("", scope: FootageScope(), onlyAsset: "second")
        try await wait("select a replacement candidate") { !reopened.isSearchingFootage && reopened.footage.count >= 2 }
        let alternate = try required(reopened.footage.last, "Alternate shot")
        reopened.reviewShot(ShotLabels(description: "A visible result.", roles: [.payoff]), moment: alternate)
        try await wait("save the alternate role") {
            !reopened.isSavingShotReview && !reopened.isSearchingFootage &&
                reopened.footage.contains { $0.id == alternate.id && $0.annotation?.effective.roles == [.payoff] }
        }
        let slot = SlotSearch(role: "payoff", length: 2.0, portrait: true, neighbors: [])
        reopened.findFootage("", scope: FootageScope(), onlyAsset: "second", options: FootageSearchOptions(slot: slot))
        try await wait("rank slot replacements") {
            !reopened.isSearchingFootage && reopened.footage.first?.id == alternate.id &&
                reopened.footage.first?.matchReasons?.contains { $0.source == "Slot fit" } == true
        }
        reopened.planAnalysis(query: "", scope: FootageScope(), onlyAsset: nil, photos: true)
        try await wait("count unsummarized photos") { reopened.analysisPlan?.pending == 2 }
        reopened.summarizePhotos(scope: FootageScope(), onlyAsset: nil, limit: 1)
        try await wait("first summary saved") { !reopened.isAnalyzingShots && reopened.footageStatus?.hasPrefix("1 photo") == true }
        reopened.planAnalysis(query: "", scope: FootageScope(), onlyAsset: nil, photos: true)
        try await wait("summaries resume") { reopened.analysisPlan?.pending == 1 }
        reopened.summarizePhotos(scope: FootageScope(), onlyAsset: nil, limit: nil)
        try await wait("remaining photo summarized") { !reopened.isAnalyzingShots && reopened.footageStatus?.hasPrefix("1 photo") == true }
        reopened.submit("strong color")
        try await wait("summaries are searchable in Library Search") {
            !reopened.isSearching && reopened.results.count == 2 && reopened.results.allSatisfy { $0.photoSummary != nil }
        }
        reopened.footageScope = FootageScope()
        reopened.checkTemplateFit("rehearsal", template: "favorites")
        try await wait("check reusable template slots") {
            !reopened.isCheckingTemplateFit && reopened.templateFit.first?.slots.count == 3
        }
        try check(reopened.templateFit.first?.slots.allSatisfy { $0.eligible > 0 } == true, "Playable indexed shots fill each favorite slot")
        reopened.generateIdeas("rehearsal", format: .shortVideo, template: "favorites")
        try await wait("generate storyboard in the app") {
            !reopened.isGeneratingIdeas && reopened.selectedIdea?.templateID == "favorites"
        }
        let story = try required(reopened.selectedIdea, "Generated reel")
        try check(story.shots.count == 3 && Set(story.shots.map(\.id)).count == 3,
                  "Story selection uses three distinct observations")
        try check(story.shots.allSatisfy { $0.storySlot != nil } &&
                    story.warnings?.contains { $0.contains("Alex Rivera") } == true,
                  "Reusable slots and unsupported claim warnings reach the app")
        let opener = try required(story.shots.first, "Generated opener")
        reopened.toggleShotLock(ideaID: story.id, shotID: opener.id)
        reopened.drafts[story.id]?.beats["action"] = "Use a different colored field"
        reopened.drafts[story.id]?.caption = "Keep this editor-written caption."
        reopened.drafts[story.id]?.pinHook = true
        reopened.refreshStory(story)
        try await wait("refresh unlocked shots") {
            !reopened.isGeneratingIdeas && reopened.selectedIdea?.beats?["action"] == "Use a different colored field"
        }
        try check(reopened.selectedIdea?.shots.first?.id == opener.id &&
                    reopened.selectedIdea?.shots.first?.timeRange == opener.timeRange &&
                    reopened.drafts[story.id]?.caption == "Keep this editor-written caption." &&
                    reopened.drafts[story.id]?.hook == story.hook,
                  "Refresh preserves locked source timing and edited copy")
        reopened.recordTemplateFit(story, rating: 4, complete: true)
        try await wait("user feedback stays local") {
            reopened.templateMetrics.contains { $0.id == "favorites" && $0.fit == 4 && $0.complete == 1 }
        }
        reopened.correct(CorrectionCommand(operation: "templateDuplicate", key: "favorites", name: "Draft Favorites"))
        try await wait("duplicate a built-in template") { reopened.reelTemplates.contains { $0.title == "Draft Favorites" } }
        let copy = try required(reopened.reelTemplates.first { $0.title == "Draft Favorites" }, "Copied template")
        reopened.correct(CorrectionCommand(operation: "templateRename", key: copy.id, name: "Local Favorites"))
        try await wait("rename a local template") { reopened.reelTemplates.contains { $0.id == copy.id && $0.title == "Local Favorites" } }
        let importedTemplate = #"{"title":"Imported test","source":"Fixture","effectiveDate":"2026-12-12","slots":[{"id":"start","role":"opener","seconds":1.2,"media":["video"]}]}"#
        reopened.correct(CorrectionCommand(operation: "templateImport", value: importedTemplate))
        try await wait("import a template JSON file") {
            reopened.reelTemplates.contains { $0.title == "Imported test" && $0.source == "Fixture" }
        }
        try await timelineRoundTrip(model: reopened, first: first, root: root, library: library,
                                    configuration: config, defaults: defaults)
        try await reelExportMatrix(root: root, library: library)
        let indexAfter = try Data(contentsOf: catalogFile)
        try check(indexBefore == indexAfter, "Local edits and summaries kept the saved index byte-for-byte")
        print("PASS  Local people, aliases, shot provenance, categories, facets, bulk undo and resumable photo summaries")
        print("PASS  Search intent and chips, example matching, saved collection and slot-fit ranking")
        print("PASS  Template fit, generated story, claim warnings, locked refresh, local feedback and custom templates")
        print("PASS  Saved project restart, reorder, duplicate, trim, crop, rollback, relink and decoded frame order")
        print("PASS  Library Search → preview → index/stop/resume → tag/review → pick/lock/swap → reel preview → MP4 → reopen")
    }

    static func required<T>(_ value: T?, _ message: String) throws -> T {
        guard let value else { throw FlowFailure(description: message) }
        return value
    }

    @MainActor
    static func timelineRoundTrip(model: LibrarySearch, first: PhotoAsset, root: URL, library: URL,
                                  configuration: SearchWorker.Configuration, defaults: UserDefaults) async throws {
        model.clearFocusedAsset()
        for assetID in [first.id, "second", "still"] {
            model.findFootage("", scope: FootageScope(), onlyAsset: assetID)
            try await wait("load timeline source \(assetID)") { !model.isSearchingFootage && model.selectedMoment?.asset.id == assetID }
            model.requestPreview(for: assetID, force: true)
            try await wait("preview timeline source \(assetID)") { model.previewAssetID == assetID && model.preview?.usable == true }
            model.toggleReelPick(try required(model.selectedMoment, "Timeline source"))
        }
        model.createFromPicks()
        let project = try required(model.selectedIdea, "New project")
        let red = project.shots[0].id, green = project.shots[1].id, orange = project.shots[2].id
        model.renameProject(project.id, title: "Timeline fixture")
        model.saveProject(project.id)
        try check(model.reorderShot(project.id, shot: green, before: red), "Reorder distinct shots")
        let repeatID = try required(model.duplicateShot(project.id, shot: red), "Duplicate shot has its own identity")
        try check(repeatID != red, "Repeated source uses a different timeline identity")
        let resolved = try await model.loadReelSources(["first", "second", "offline", "missing-photos-id"])
        let firstDuration = try required(await LocalMedia.videoDuration(resolved[0].sources.video), "Measured local video length")
        let secondDuration = try required(await LocalMedia.videoDuration(resolved[1].sources.video), "Measured second source length")
        try check(resolved[2].asset != nil && !resolved[2].sources.usable && resolved[3].asset == nil,
                  "Photos ID inspection distinguishes offline and missing sources")
        let thumbnail = await LocalMedia.thumbnail(resolved[0].sources, seconds: 0.6)
        try check(thumbnail != nil, "Playable video thumbnail loads")
        try check(!model.applyTimelineEdit(project.id, shot: red, start: 0, end: firstDuration + 1,
                                           sourceDuration: firstDuration, crop: ReelCrop()), "Out-of-bounds trims are blocked")
        try check(model.applyTimelineEdit(project.id, shot: green, start: 0.2, end: 1.0,
                                          sourceDuration: secondDuration, crop: ReelCrop()), "Trim green segment")
        try check(model.applyTimelineEdit(project.id, shot: red, start: 0.5, end: 1.4, sourceDuration: firstDuration,
                                          crop: ReelCrop(scale: 4, x: 0.15, y: -0.1)), "Trim and crop red segment")
        try check(model.applyTimelineEdit(project.id, shot: orange, start: 0, end: 1.1,
                                          sourceDuration: nil, crop: ReelCrop()), "Set still pacing")
        try check(model.applyTimelineEdit(project.id, shot: repeatID, start: 0.1, end: 4.3,
                                          sourceDuration: firstDuration, crop: ReelCrop()), "Video trims can exceed the old four-second cap")
        let (greenShot, redShot) = (project.shots[1], project.shots[0])
        let editedCaption = ReelCaption(shotID: green, assetID: greenShot.asset.id, text: "Edited cue", start: 0.42, end: 0.69)
        let secondCaption = ReelCaption(shotID: red, assetID: redShot.asset.id, text: "Second cue", start: 1.02, end: 1.33)
        try check(!model.saveShotCaptions([editedCaption, editedCaption], ideaID: project.id, shot: greenShot,
                                          duration: secondDuration), "Overlapping caption times are blocked")
        try check(model.saveShotCaptions([editedCaption], ideaID: project.id, shot: greenShot, duration: secondDuration)
                    && model.saveShotCaptions([secondCaption], ideaID: project.id, shot: redShot, duration: firstDuration),
                  "Edits to captions are saved by unique timeline shot and source")
        model.toggleShotLock(ideaID: project.id, shotID: green)
        try check(!model.reorderShot(project.id, shot: red, before: green), "Reordering cannot move a locked slot")
        let soundtrack = try await ReelAudioMixing.soundtrack(root.appendingPathComponent("export-fixtures/soundtrack.wav"))
        model.updateDraft(project.id) {
            $0.hook = "Pinned project title"
            $0.pinHook = true
            $0.targetSeconds = 7
            $0.titlePlacement = .lower
            $0.titleCopy = .projectTitle
            $0.exportPreset = .square
            $0.reelMix = ReelMix(clipVolume: 0.75, clipFade: 0.03, soundtrack: soundtrack)
        }
        model.saveProject(project.id, note: "Set target pacing")
        _ = try await model.relinkProjectShot(project.id, shot: repeatID, photosID: "second")
        let relinked = try required(model.savedProjects.first { $0.id == project.id }, "Relinked project")
        try check(relinked.state.idea.shots.last?.asset.id == "second", "Relinking respects the chosen Photos ID")
        let prior = try required(relinked.history.first, "Revision before relink")
        try check(relinked.state.changes(since: prior.state).contains("Shot source changed"),
                  "History identifies a changed source in the same timeline slot")
        model.restoreProject(project.id, revision: prior.id)
        model.stop()

        let fresh = LibrarySearch(defaults: defaults, workerConfiguration: configuration)
        defer { fresh.stop() }
        fresh.open(library)
        let restored = try required(fresh.ideas.first { $0.id == project.id }, "Persisted project after reopening")
        try await wait("reconnect to fixture library") {
            if case .failed = fresh.phase { return true }
            return fresh.phase == .ready(6)
        }
        try check(fresh.phase == .ready(6), "The fixture library reconnects. Phase: \(fresh.phase)")
        try check(restored.title == "Timeline fixture" && restored.shots.map(\.id) == [green, red, orange, repeatID],
                  "Reopen preserves the edited shot order and repeated source identity")
        try check(restored.shots.last?.asset.id == "first" && fresh.isLocked(ideaID: project.id, shotID: green),
                  "Undo relink restored the source and saved lock")
        try check(fresh.drafts[project.id]?.targetSeconds == 7 && fresh.drafts[project.id]?.pinHook == true,
                  "Target pacing and pinned copy survive reopening")
        let draft = try required(fresh.drafts[project.id], "Restored on-screen text settings")
        try check(draft.reelCaptions == [editedCaption, secondCaption] && draft.titlePlacement == .lower
                    && draft.titleCopy == .projectTitle, "Caption wording, cue times and title placement survive reopening")
        try check(draft.exportPreset == .square && draft.reelMix?.soundtrack == soundtrack
                    && draft.reelMix?.clipVolume == 0.75, "Export preset and local soundtrack reference survive reopening")
        try await sourceSpeech(model: fresh, root: root, shot: greenShot)
        let inputs = try await fresh.resolveReel(restored.shots, draft: draft)
        try check(inputs.map { $0.captions.count } == [1, 1, 0, 0], "Caption edits apply only to the associated shot")
        let assembler = ReelAssembler()
        let result = try await assembler.render(inputs, openingHook: draft.titleCopy?.text(hook: draft.hook, title: restored.title),
                                                titlePlacement: draft.titlePlacement ?? .upper)
        defer { result.removePreview() }
        let export = root.appendingPathComponent("Timeline Round Trip.mp4")
        try await assembler.save(result, to: export)
        let frames = AVAssetImageGenerator(asset: AVURLAsset(url: export))
        frames.requestedTimeToleranceBefore = .zero
        frames.requestedTimeToleranceAfter = .zero
        var progress = 0.0
        var colors: [String] = []
        for duration in result.shotDurations {
            colors.append(try await pixelColor(frames, time: progress + min(0.2, duration / 2)))
            progress += duration
        }
        try check(colors == ["green", "red", "orange", "red"], "Rendered MP4 follows the saved timeline. Colors: \(colors)")
        try check(abs((result.shotDurations.last ?? 0) - 4.2) < 0.04, "Export retains the longer video trim")
        let top = try await pixelColor(frames, time: result.shotDurations[0] + 0.2, y: 0.91)
        try check(top != "dark", "Saved zoom changes the rendered crop")
        let openingLetters = try await overlayLetters(frames, seconds: 0.08, placement: .lower)
        let inCaption = try await overlayLetters(frames, seconds: 0.33, placement: .captions)
        let gap = try await overlayLetters(frames, seconds: 0.66, placement: .captions)
        let anotherCaption = try await overlayLetters(frames, seconds: 1.47, placement: .captions)
        try check(openingLetters > 25 && inCaption > 25 && gap < 20 && anotherCaption > 25,
                  "Decoded opening text and captions are placed and timed correctly. Pixels: \([openingLetters, inCaption, gap, anotherCaption])")
        print("PASS  Audio levels, saved speech cues, caption timing and opening text through local MP4")
    }

    @MainActor
    static func sourceSpeech(model: LibrarySearch, root: URL, shot: ContentIdea.Shot) async throws {
        for (name, expected) in [("silent", "Silent"), ("quiet", "Quiet"), ("clipped", "Possible clipping")] {
            let level = try await ReelAudioAnalysis.level(root.appendingPathComponent(name + ".wav"), range: nil)
            try check(level?.label == expected, "Audio fixture \(name) reports \(expected)")
        }
        let source = root.appendingPathComponent("speech.mp4")
        guard FileManager.default.fileExists(atPath: source.path) else {
            print("SKIP  System speech synthesis fixture is unavailable")
            return
        }
        let locale = Locale(identifier: "en_US")
        let quotes: [SpeechQuote]
        do {
            quotes = try await model.reelTranscript(for: shot, source: source, locale: locale)
        } catch ReelAudioAnalysis.AnalysisError.speechUnavailable {
            print("SKIP  On-device Apple Speech is unavailable on this Mac")
            return
        } catch ReelAudioAnalysis.AnalysisError.modelUnavailable(let language) {
            print("SKIP  Local Apple Speech model unavailable for \(language)")
            return
        }
        guard let quote = quotes.first(where: { $0.text.lowercased().contains("apple") }),
              let cut = quote.cut(within: 6) else { throw FlowFailure(description: "Expected a timed quote in synthesized speech. Results: \(quotes)") }
        try check(quote.start > 0.4 && cut.start < quote.start && cut.start + cut.duration >= quote.end,
                  "Speech timing includes source delay and padded cut")
        let cached = try await model.reelTranscript(for: shot, source: source, locale: locale) { _, _ in
            throw FlowFailure(description: "A cached transcript should reopen without running speech recognition")
        }
        try check(cached == quotes, "The app-local speech index retains original quote wording and timing")
        print("PASS  On-device Apple Speech transcribed a generated clip and reopened the timestamps from its local index")
    }

    static func overlayLetters(_ generator: AVAssetImageGenerator, seconds: Double, placement: ReelTextPlacement) async throws -> Int {
        let frame = try await generator.image(at: CMTime(seconds: seconds, preferredTimescale: 600)).image
        let box = placement.rect(in: CGSize(width: frame.width, height: frame.height))
        let sample = try required(frame.cropping(to: box.insetBy(dx: 60, dy: 6)), "Crop to the overlay area")
        let width = 200, height = 42
        let context = try required(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                             bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                                             bitmapInfo: CGImageAlphaInfo.none.rawValue), "Overlay luminance context")
        context.draw(sample, in: CGRect(x: 0, y: 0, width: width, height: height))
        let pixels = try required(context.data?.assumingMemoryBound(to: UInt8.self), "Overlay luminance data")
        return (0..<(width * height)).count { pixels[$0] > 160 }
    }

    static func pixelColor(_ generator: AVAssetImageGenerator, time: Double, x: Double = 0.5, y: Double = 0.5) async throws -> String {
        let frame = try await generator.image(at: CMTime(seconds: time, preferredTimescale: 600)).image
        let sample = try required(frame.cropping(to: CGRect(x: Int(Double(frame.width) * x) - 3,
                                                           y: Int(Double(frame.height) * y) - 3,
                                                           width: 6, height: 6)), "Frame sample")
        var pixel = [UInt8](repeating: 0, count: 4)
        try pixel.withUnsafeMutableBytes { buffer in
            let context = try required(CGContext(data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8,
                                                bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue), "Color context")
            context.draw(sample, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        let (r, g, b) = (Int(pixel[0]), Int(pixel[1]), Int(pixel[2]))
        if r > 150 && g > 90 && b < 75 { return "orange" }
        if r > 140 && g < 95 && b < 95 { return "red" }
        if g > r + 50 && g > b + 50 { return "green" }
        if b > r + 60 && b > g + 60 { return "blue" }
        if b > 130 && r > 130 && g < 90 { return "magenta" }
        return max(r, g, b) < 40 ? "dark" : "other"
    }
}
