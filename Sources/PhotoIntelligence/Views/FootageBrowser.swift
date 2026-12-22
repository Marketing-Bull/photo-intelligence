import SwiftUI

struct FootageScopeView: View {
    @Binding var scope: FootageScope
    let model: LibrarySearch
    @State private var name = ""

    var body: some View {
        Form {
            Section("Saved filters") {
                if !model.savedScopes.isEmpty {
                    Menu("Use Saved Filters") {
                        ForEach(model.savedScopes) { preset in
                            Button(preset.name) { scope = preset.scope }
                        }
                        Menu("Remove Saved Filters") {
                            ForEach(model.savedScopes) { preset in
                                Button(preset.name, role: .destructive) { model.removeScope(preset.id) }
                            }
                        }
                    }
                }
                HStack {
                    TextField("Filter name", text: $name)
                    Button("Save Filters") {
                        model.saveScope(named: name, scope: scope)
                        name = ""
                    }
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            Section("Source") {
                Picker("Album", selection: $scope.album) {
                    Text("Entire library").tag("")
                    ForEach(model.albums) { album in Text(album.title).tag(album.id) }
                    if !scope.album.isEmpty && !model.albums.contains(where: { $0.id == scope.album }) {
                        Text("Album no longer available").tag(scope.album)
                    }
                }
                Picker("Media type", selection: $scope.kind) {
                    Text("Photos and videos").tag("any")
                    Text("Photos").tag("photo")
                    Text("Videos").tag("video")
                }
                Picker("Person", selection: $scope.person) {
                    Text("Any").tag("")
                    ForEach(model.peopleDetails) { Text(model.personOption($0)).tag($0.id) }
                    if !scope.person.isEmpty && !model.peopleDetails.contains(where: { $0.id == scope.person }) {
                        Text(scope.person).tag(scope.person)
                    }
                }
                .disabled(model.peopleDetails.isEmpty && scope.person.isEmpty)
                if model.peopleDetails.isEmpty {
                    Text("This library has no named people yet.").foregroundStyle(.secondary)
                }
                TextField("Captured from", text: $scope.fromDate, prompt: Text("YYYY-MM-DD"))
                TextField("Captured through", text: $scope.toDate, prompt: Text("YYYY-MM-DD"))
                Toggle("Favorites only", isOn: $scope.favoritesOnly)
                if !model.collections.isEmpty {
                    Picker("Collection", selection: Binding(get: { scope.collection ?? "" }, set: {
                        scope.collection = $0.isEmpty ? nil : $0
                    })) {
                        Text("All footage").tag("")
                        ForEach(model.collections) { Text("\($0.name) (\($0.count))").tag($0.id) }
                    }
                }
            }
            Section("Shot filters") {
                Picker("Orientation", selection: $scope.orientation) {
                    Text("Any").tag("any")
                    Text("Portrait").tag("portrait")
                    Text("Landscape").tag("landscape")
                    Text("Square").tag("square")
                }
                TextField("Required tags", text: $scope.tags, prompt: Text("Comma-separated"))
                Picker("Shot role", selection: $scope.role) {
                    Text("Any").tag("")
                    ForEach(ShotRole.allCases) { role in Text(role.title).tag(role.rawValue) }
                }
                Picker("Category", selection: $scope.category) {
                    Text("Any").tag("")
                    ForEach(model.categoryDetails) { Text(model.categoryOption($0)).tag($0.id) }
                    if !scope.category.isEmpty && !model.categoryDetails.contains(where: { $0.id == scope.category }) {
                        Text(scope.category).tag(scope.category)
                    }
                }
                Picker("Minimum video length", selection: $scope.minimumSeconds) {
                    Text("Any").tag(0.0)
                    Text("2 seconds").tag(2.0)
                    Text("4 seconds").tag(4.0)
                    Text("8 seconds").tag(8.0)
                }
                Toggle("Well-lit, higher-detail shots", isOn: $scope.clearOnly)
            }
            Section("Exclude") {
                TextField("People", text: list(\.excludedPeople), prompt: Text("Names or aliases"))
                TextField("Tags", text: list(\.excludedTags), prompt: Text("Comma-separated tags"))
                TextField("Categories", text: list(\.excludedCategories), prompt: Text("Comma-separated categories"))
                Toggle("Near-duplicate frames", isOn: Binding(get: { scope.excludeDuplicates == true },
                                                                set: { scope.excludeDuplicates = $0 ? true : nil }))
                Toggle("Shots with weak visual signals", isOn: Binding(get: { scope.excludeWeak == true },
                                                                        set: { scope.excludeWeak = $0 ? true : nil }))
            }
            Button("Clear Filters") { scope = FootageScope() }
                .disabled(scope.isDefault)
        }
        .formStyle(.grouped)
        .frame(width: 395, height: 585)
    }

    private func list(_ key: WritableKeyPath<FootageScope, [String]?>) -> Binding<String> {
        Binding(get: { scope[keyPath: key]?.joined(separator: ",") ?? "" },
                set: { scope[keyPath: key] = $0.isEmpty ? nil : $0.components(separatedBy: ",") })
    }
}

struct FootageBrowser: View {
    @Bindable var model: LibrarySearch
    @Binding var scope: FootageScope
    var replacement: ShotReplacement? = nil
    var close: (() -> Void)? = nil
    @State private var query = ""
    @State private var showingScope = false
    @State private var showingCoverage = false
    @State private var showingAnalysisPlan = false
    @State private var showingSummary = false
    @State private var showingCorrections = false
    @State private var reviewOnly = false
    @State private var showSimilar = false
    @State private var ignoredIntent: Set<String> = []
    @State private var searchSeed: FootageMoment?
    @State private var exactOnly = false
    @State private var showPicks = false
    @State private var submittedQuery = ""
    @State private var replacementError: String?

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(replacement == nil ? "Shot Browser" : "Replace shot")
                        .font(.system(size: 26, weight: .semibold))
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    if replacement == nil {
                        Button("Summarize Photos", systemImage: "text.alignleft") {
                            model.planAnalysis(query: "", scope: photoScope, onlyAsset: focusedAsset?.id, photos: true)
                            showingSummary = true
                        }
                        .disabled(!ready || model.isGeneratingIdeas || model.isIndexingFootage ||
                                  model.isAnalyzingShots || focusedAsset?.kind == .video)
                        .popover(isPresented: $showingSummary) {
                            PhotoSummaryPopover(model: model) { limit in
                                showingSummary = false
                                model.summarizePhotos(scope: photoScope, onlyAsset: focusedAsset?.id, limit: limit)
                            }
                        }
                        Button("Local Corrections…", systemImage: "tag") { showingCorrections = true }
                            .disabled(!ready)
                    }
                }
                if replacement == nil {
                    Text("Find specific moments, review tags, and choose shots for an edit.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 9) {
                    TextField("Search footage and tags", text: $query,
                              prompt: Text("Subject, action, filename, or tag"))
                        .textFieldStyle(.roundedBorder)
                        .onSubmit(find)
                    Button(scope.isDefault ? "Filters" : "Filters Applied", systemImage: "slider.horizontal.3") {
                        showingScope.toggle()
                    }
                    .disabled(focusedAsset != nil)
                    .popover(isPresented: $showingScope) {
                        FootageScopeView(scope: $scope, model: model)
                    }
                    Button("Find", action: find)
                        .buttonStyle(.borderedProminent)
                        .disabled(!ready)
                    if let close { Button("Cancel", action: close).keyboardShortcut(.cancelAction) }
                }
                if query == submittedQuery && !model.searchIntent.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 7) {
                            ForEach(model.searchIntent) { chip in
                                Button(chip.label, systemImage: "xmark.circle") {
                                    ignoredIntent.insert(chip.id)
                                    find()
                                }
                                .buttonStyle(.bordered)
                                .help("Remove this inferred filter")
                            }
                        }
                    }
                }
                if let searchSeed {
                    HStack {
                        Text("Visually similar to \(searchSeed.asset.displayTitle)").lineLimit(1)
                        Button("Clear Example") { self.searchSeed = nil; find() }
                            .buttonStyle(.link)
                    }
                    .help("Compares indexed fingerprints and samples eligible local items without fingerprints.")
                }
                if let focusedAsset {
                    HStack {
                        Label(focusedAsset.displayTitle, systemImage: focusedAsset.kind.icon).lineLimit(1)
                        Button("Search All Footage") {
                            model.clearFocusedAsset()
                            query = model.footageQuery
                            find()
                        }
                        .buttonStyle(.link)
                    }
                }
                HStack {
                    if model.isIndexingFootage || model.isAnalyzingShots {
                        FootageJobStatus(model: model)
                    } else if replacement == nil {
                        Button(focusedAsset == nil ? "Index Source" : "Index This Item", systemImage: "viewfinder") {
                            find()
                            model.indexFootage(scope: currentScope, onlyAsset: focusedAsset?.id)
                        }
                        .disabled(!ready || model.isGeneratingIdeas)
                        .help("Index media from the selected library source.")
                        Button("Auto-Tag Scope", systemImage: "sparkles") {
                            model.planAnalysis(query: query, scope: currentScope, onlyAsset: focusedAsset?.id)
                            showingAnalysisPlan = true
                        }
                        .disabled(!ready || model.isGeneratingIdeas || model.isSavingShotReview)
                        .popover(isPresented: $showingAnalysisPlan) {
                            AnalysisBatchPopover(model: model) { limit in
                                showingAnalysisPlan = false
                                find()
                                model.analyzeShots(query: query, scope: currentScope,
                                                   onlyAsset: focusedAsset?.id, limit: limit)
                            }
                        }
                    }
                    Spacer()
                    if replacement == nil, let coverage = model.coverage {
                        Button("Index Status", systemImage: "internaldrive") { showingCoverage.toggle() }
                            .popover(isPresented: $showingCoverage) { IndexCoverageView(coverage: coverage) }
                    }
                    if model.footageTotal > 0 {
                        Text(model.footageTotal <= model.footage.count
                             ? "\(model.footageTotal.formatted()) results"
                             : "\(model.footage.count.formatted()) of \(model.footageTotal.formatted()) results")
                    }
                }
                .font(.callout)
                .foregroundStyle(.secondary)
                if replacement == nil && ready {
                    HStack {
                        Toggle("Review Queue", isOn: $reviewOnly).toggleStyle(.button)
                            .onChange(of: reviewOnly) { find() }
                        if reviewOnly {
                            Button("Skip Shot") { model.skipReview() }
                                .keyboardShortcut(.rightArrow, modifiers: .command)
                                .disabled(model.footage.count < 2 || model.isSavingShotReview)
                        } else {
                            Toggle("Show Similar Moments", isOn: $showSimilar)
                                .toggleStyle(.checkbox)
                                .onChange(of: showSimilar) { find() }
                            Toggle("Exact Text", isOn: $exactOnly).toggleStyle(.button)
                                .onChange(of: exactOnly) { find() }
                            if !model.pickedShots.isEmpty || showPicks {
                                Toggle("Reel Picks", isOn: $showPicks).toggleStyle(.button)
                                    .onChange(of: showPicks) { find() }
                            }
                        }
                        Spacer()
                        if !model.pickedShots.isEmpty {
                            Button("Make Reel from \(model.pickedShots.count) Picks", systemImage: "film") {
                                model.createFromPicks()
                            }
                            .buttonStyle(.borderedProminent)
                        }
                    }
                }
                if replacement == nil, let status = model.footageStatus,
                   !model.isIndexingFootage && !model.isAnalyzingShots {
                    Text(status).font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(18)
            Divider()
            if let reason = model.footageError ?? replacementError {
                Label(reason, systemImage: "exclamationmark.triangle")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 8)
                Divider()
            }
            if case .failed(let reason) = model.phase {
                ContentUnavailableView("Library unavailable", systemImage: "exclamationmark.triangle",
                                       description: Text(reason))
            } else if !ready || (model.isSearchingFootage && model.footage.isEmpty) {
                ProgressView("Searching the footage index")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if model.footage.isEmpty {
                ContentUnavailableView("No matching footage", systemImage: "photo.on.rectangle",
                                       description: Text(model.footageEmptyMessage ?? "Choose a source and use Find to browse footage."))
            } else {
                results
            }
        }
        .task(id: ready) {
            if ready {
                if replacement == nil && focusedAsset == nil { query = model.footageQuery }
                find()
            }
        }
        .onChange(of: query) {
            if replacement == nil && focusedAsset == nil { model.footageQuery = query }
        }
        .task(id: model.selectedMoment?.asset.id) {
            model.requestPreview(for: model.selectedMoment?.asset.id)
        }
        .onChange(of: query) { ignoredIntent = [] }
        .sheet(isPresented: $showingCorrections) {
            LocalCorrectionsView(model: model, scope: currentScope, query: query, onlyAsset: focusedAsset?.id)
        }
    }

    private var focusedAsset: PhotoAsset? { replacement == nil ? model.focusedAsset : nil }
    private var currentScope: FootageScope { focusedAsset == nil ? scope : FootageScope() }

    private var photoScope: FootageScope {
        var selection = currentScope
        selection.kind = "photo"
        selection.minimumSeconds = 0
        return selection
    }

    private var ready: Bool {
        if case .ready = model.phase { return true }
        return false
    }

    private var results: some View {
        HSplitView {
            List(selection: $model.momentSelection) {
                ForEach(model.footage) { moment in
                    HStack(alignment: .top, spacing: 9) {
                        Image(systemName: moment.asset.kind.icon)
                            .foregroundStyle(.secondary)
                            .frame(width: 19)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(moment.asset.displayTitle).fontWeight(.medium).lineLimit(1)
                            Text(moment.detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            if let roles = moment.annotation?.effective.roles, !roles.isEmpty {
                                Text(roles.map(\.title).joined(separator: " · "))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            if !moment.asset.people.isEmpty {
                                Label(moment.asset.people.joined(separator: ", "), systemImage: "person")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                    .tag(moment.id)
                }
            }
            .listStyle(.inset)
            .frame(minWidth: 260, idealWidth: 345)
            Group {
                if let moment = model.selectedMoment {
                    FootageDetail(moment: moment, model: model, reviewOnly: reviewOnly,
                                  choose: replacement == nil ? nil : replace,
                                  useExample: {
                        searchSeed = moment
                        model.clearFocusedAsset()
                        find()
                    })
                        .id(moment.id)
                } else {
                    ContentUnavailableView("Choose a result", systemImage: "photo")
                }
            }
            .frame(minWidth: 340, maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func find() {
        replacementError = nil
        submittedQuery = query
        let shots = model.ideas.first(where: { $0.id == replacement?.ideaID })?.shots ?? []
        let excluded = shots.filter { $0.id != replacement?.shotID && $0.momentID == nil }.map(\.asset.id)
        let position = shots.firstIndex { $0.id == replacement?.shotID }
        let options = FootageSearchOptions(
            ignoredIntent: Array(ignoredIntent), includedIDs: showPicks ? model.pickedShots.compactMap(\.momentID) : nil,
            referenceTick: searchSeed?.tick, exactOnly: exactOnly, slot: position.map { slot(at: $0, in: shots) }
        )
        let reference = searchSeed?.asset.id ?? position.map { shots[$0].asset.id }
        model.findFootage(query, scope: currentScope, excluding: excluded, reference: reference,
                          onlyAsset: focusedAsset?.id, reviewOnly: reviewOnly,
                          groupSimilar: replacement == nil && !showSimilar, options: options)
    }

    private func slot(at index: Int, in shots: [ContentIdea.Shot]) -> SlotSearch {
        let shot = shots[index]
        let alias: [String: String] = ["hook": "opener", "opening": "opener", "result": "payoff",
                                       "reveal": "payoff", "establishing shot": "establishing"]
        let role = shot.role.lowercased()
        let neighbors = [index - 1, index + 1].filter { shots.indices.contains($0) }.map { position in
            let other = shots[position]
            return SlotSearch.Neighbor(assetID: other.asset.id, tick: other.timeRange.map {
                Int(($0.moment * 1000).rounded())
            } ?? -1)
        }
        return SlotSearch(role: alias[role] ?? role, length: shot.timeRange?.duration ?? shot.holdSeconds ?? 0,
                          portrait: true, neighbors: neighbors)
    }

    private func replace(_ moment: FootageMoment) {
        guard let replacement else { return }
        if model.replaceShot(replacement, with: moment) {
            close?()
        } else {
            replacementError = "Choose a local shot of the right media type. Locked shots stay in place."
        }
    }
}

struct FootageJobStatus: View {
    let model: LibrarySearch

    var body: some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text(message).font(.callout)
            Button(model.isIndexingFootage ? "Stop Indexing" : "Stop Analysis") {
                if model.isIndexingFootage {
                    model.stopIndexingFootage()
                } else {
                    model.stopShotAnalysis()
                }
            }
            .disabled(model.isStoppingJob)
        }
        .help("You can search and preview media while this job runs.")
    }

    private var message: String {
        if model.isStoppingJob { return "Stopping after the current step…" }
        if model.isIndexingFootage { return model.indexProgress ?? "Preparing to index…" }
        return model.shotAnalysisProgress ?? "Preparing shot analysis…"
    }
}

private struct IndexCoverageView: View {
    let coverage: IndexCoverage

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("Library Index").font(.headline)
            LabeledContent("Indexed library items", value: "\(coverage.indexedItems.formatted()) / \(coverage.items.formatted())")
            LabeledContent("Indexed moments", value: coverage.moments.formatted())
            LabeledContent("Items awaiting richer tags", value: coverage.waitingItems.formatted())
            LabeledContent("Moments awaiting richer tags", value: coverage.waitingMoments.formatted())
            Divider()
            LabeledContent("Missing original after local check", value: coverage.originalsUnavailable.formatted())
            LabeledContent("No usable local media", value: coverage.unavailable.formatted())
            Text("Local availability checked for \(coverage.checked.formatted()) of \(coverage.items.formatted()) items. Run Index Source again to refresh these checks or continue a stopped run.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .frame(width: 360)
    }
}

private struct AnalysisBatchPopover: View {
    let model: LibrarySearch
    let start: (Int) -> Void
    @State private var limit = 25

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Analyze Indexed Shots").font(.headline)
            if model.isPlanningAnalysis {
                ProgressView("Counting shots in this scope…")
            } else if let plan = model.analysisPlan {
                Text("\(plan.pending.formatted()) of \(plan.matches.formatted()) matching shots need analysis.")
                if plan.pending > 0 {
                    Picker("Maximum in this batch", selection: $limit) {
                        Text("25 shots").tag(25)
                        Text("100 shots").tag(100)
                        Text("250 shots").tag(250)
                    }
                    Text("Completed suggestions are saved as the batch runs. Later batches pick up the remaining shots.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button("Analyze \(min(limit, plan.pending).formatted()) Shots") { start(limit) }
                        .buttonStyle(.borderedProminent)
                }
            } else {
                Text(model.footageError ?? "Could not count eligible shots.")
            }
        }
        .padding(18)
        .frame(width: 330, alignment: .leading)
    }
}

private struct PhotoSummaryPopover: View {
    let model: LibrarySearch
    let start: (Int?) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Summarize Photos").font(.headline)
            if model.isPlanningAnalysis {
                ProgressView("Checking the selected source…")
            } else if let plan = model.analysisPlan {
                Text("\(plan.pending.formatted()) of \(plan.matches.formatted()) photos still need summaries.")
                Text("Summaries use the on-device model and are saved as each photo finishes.")
                    .font(.caption).foregroundStyle(.secondary)
                if plan.pending > 0 {
                    HStack {
                        Button("Start with \(min(25, plan.pending))") { start(25) }
                            .buttonStyle(.borderedProminent)
                        Button("Process All Remaining") { start(nil) }
                    }
                }
            } else {
                Text(model.footageError ?? "Could not count photos.")
            }
        }
        .padding(18)
        .frame(width: 328, alignment: .leading)
    }
}

private struct FootageDetail: View {
    let moment: FootageMoment
    @Bindable var model: LibrarySearch
    let reviewOnly: Bool
    let choose: ((FootageMoment) -> Void)?
    let useExample: () -> Void
    @State private var tags = ""
    @State private var wholeItem = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 11) {
                Text(moment.asset.displayTitle).font(.title3.weight(.semibold))
                Text(moment.detail).font(.callout).foregroundStyle(.secondary)
                AssetPreviewView(sources: preview,
                                 error: model.previewAssetID == moment.asset.id ? model.previewError : nil,
                                 asset: moment.asset, timeRange: moment.timeRange)
                if let availability = preview?.availability {
                    Label(availability.title, systemImage: availability.usable ? "internaldrive" : "icloud")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                if let reasons = moment.matchReasons, !reasons.isEmpty {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Why this matched").font(.callout.bold())
                        ForEach(reasons, id: \.self) {
                            Text("\($0.source) · \($0.text)").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                HStack {
                    Button("Find Visually Similar", systemImage: "viewfinder", action: useExample)
                        .disabled(preview?.usable != true)
                    if !model.collections.isEmpty, moment.indexed || moment.asset.kind == .photo {
                        Menu("Collections") {
                            ForEach(model.collections) { collection in
                                Button("Add to \(collection.name)") {
                                    model.correct(CorrectionCommand(operation: "collectionItem", key: collection.id,
                                                                    mode: "add"), moment: moment)
                                }
                                Button("Remove from \(collection.name)") {
                                    model.correct(CorrectionCommand(operation: "collectionItem", key: collection.id,
                                                                    mode: "remove"), moment: moment)
                                }
                            }
                        }
                    }
                }
                if let choose {
                    Button("Use This Shot") { choose(moment) }
                        .buttonStyle(.borderedProminent)
                        .disabled(!eligible)
                } else if !reviewOnly {
                    Button(isPicked ? "Remove Reel Pick" : "Pick for Reel", systemImage: isPicked ? "checkmark.circle.fill" : "plus.circle") {
                        model.toggleReelPick(moment)
                    }
                    .disabled(!isPicked && (!eligible || model.pickedShots.count >= 5))
                    if !isPicked && model.pickedShots.count >= 5 {
                        Text("This reel already has five picks.").font(.caption).foregroundStyle(.secondary)
                    }
                }
                if moment.asset.kind == .video && moment.timeRange == nil && preview?.usable != false {
                    Text("Index this video’s source to choose a time range.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let signals = moment.technical ?? moment.annotation?.suggestion?.technical {
                    technicalDetails(signals)
                }
                if let summary = moment.asset.photoSummary {
                    PhotoSummaryView(summary: summary)
                }
                MomentCorrectionsView(model: model, moment: moment)
                if moment.indexed {
                    Divider()
                    ShotAnnotationEditor(moment: moment, model: model, reviewOnly: reviewOnly)
                }
                if moment.annotation == nil && !moment.description.isEmpty {
                    Text(moment.description).foregroundStyle(.secondary)
                }
                if !moment.visualTags.isEmpty {
                    tagList("Indexed tags", tags: moment.visualTags)
                }
                if !moment.asset.labels.isEmpty {
                    tagList("Apple classifications", tags: moment.asset.labels)
                }
                Divider()
                HStack {
                    Text("My tags").font(.headline)
                    Spacer()
                    if moment.tick >= 0 {
                        Toggle("Whole video", isOn: $wholeItem)
                            .toggleStyle(.checkbox)
                            .onChange(of: wholeItem) { loadTags() }
                    }
                }
                HStack {
                    TextField("My tags", text: $tags, prompt: Text("For example, reveal, opener"))
                        .textFieldStyle(.roundedBorder)
                    Button("Save Tags") { model.saveTags(tags, moment: moment, wholeItem: wholeItem) }
                }
                Text("Comma-separated. Saved locally in Photo Intelligence.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
        }
        .onAppear { loadTags() }
        .onChange(of: moment.assetTags) { loadTags() }
        .onChange(of: moment.editableTags) { loadTags() }
    }

    private var preview: PreviewSources? {
        model.previewAssetID == moment.asset.id ? model.preview : nil
    }

    private var eligible: Bool {
        if moment.asset.kind == .video { return preview?.video != nil && moment.timeRange != nil }
        return preview?.images.isEmpty == false
    }

    private var isPicked: Bool { model.pickedShots.contains { $0.id == moment.id } }

    private func technicalDetails(_ signals: ShotTechnicalSignals) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Picture detail").font(.callout.bold())
            Text([
                signals.width.flatMap { width in signals.height.map { "\(width) × \($0)" } },
                signals.exposure.map { "\($0.capitalized) exposure" },
                signals.detail.map { $0 < 3 ? "Low edge detail" : "Defined edges" },
                signals.edgeSharpness.map { $0 < 0.45 ? "Soft edges" : "Clear edges" },
                signals.motion.map { $0 >= 0.006 ? "Visible frame motion" : "Little frame motion" }
            ].compactMap { $0 }.joined(separator: " · "))
            if signals.cropRisk == true {
                Label("A centered 9:16 crop may cut off details near the edge.", systemImage: "crop")
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    private func loadTags() {
        tags = (wholeItem ? moment.assetTags : moment.editableTags).joined(separator: ", ")
    }

    private func tagList(_ title: String, tags: [String]) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.callout.bold())
            Text(tags.joined(separator: " · ")).font(.callout).foregroundStyle(.secondary)
        }
    }
}

private struct ShotAnnotationEditor: View {
    let moment: FootageMoment
    let model: LibrarySearch
    let reviewOnly: Bool
    @State private var description = ""
    @State private var tags = ""
    @State private var roles: Set<ShotRole> = []
    @State private var categories: Set<ShotCategory> = []
    @FocusState private var editingDescription: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("What happens in this shot").font(.headline)
                Spacer()
                if let annotation = moment.annotation {
                    Text(annotation.reviewed ? "Reviewed" : "\(annotation.provider ?? "On-device") suggestion")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            if let annotation = moment.annotation {
                if let date = annotation.suggestion?.generatedAt {
                    Text("\(annotation.provider ?? "On-device") · \(localDate(date))")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if let date = annotation.reviewedAt {
                    Text("Reviewed locally · \(localDate(date))").font(.caption).foregroundStyle(.secondary)
                }
            }
            if let suggestion = moment.annotation?.suggestion {
                if let action = suggestion.visibleAction, !action.isEmpty {
                    Text("Observed action · \(action)").font(.caption).foregroundStyle(.secondary)
                }
                if let reason = suggestion.editorialReason, !reason.isEmpty {
                    Text("Suggested edit use · \(reason)").font(.caption).foregroundStyle(.secondary)
                }
                if suggestion.needsReview == true && moment.annotation?.reviewed == false {
                    Label("Some categories or roles need review", systemImage: "tag")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            TextField("Description", text: $description, prompt: Text("Describe the visible action"),
                      axis: .vertical)
                .lineLimit(2...4)
                .textFieldStyle(.roundedBorder)
                .focused($editingDescription)
            TextField("Shot tags", text: $tags, prompt: Text("Search tags, separated by commas"))
                .textFieldStyle(.roundedBorder)
            HStack {
                Menu("Categories") {
                    ForEach(ShotCategory.allCases) { category in
                        Toggle(category.title, isOn: Binding(
                            get: { categories.contains(category) },
                            set: { selected in
                                if selected { categories.insert(category) } else { categories.remove(category) }
                            }
                        ))
                    }
                }
                .fixedSize()
                Text(categories.isEmpty ? "None selected" : draft.categories.map(\.title).joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text("Roles").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 98), alignment: .leading)], alignment: .leading) {
                ForEach(ShotRole.allCases) { role in
                    Toggle(role.title, isOn: Binding(
                        get: { roles.contains(role) },
                        set: { selected in
                            if selected { roles.insert(role) } else { roles.remove(role) }
                        }
                    ))
                    .toggleStyle(.checkbox)
                }
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { actions }
                VStack(alignment: .leading, spacing: 8) { actions }
            }
        }
        .onAppear { load(moment.annotation?.effective ?? ShotLabels()) }
        .onChange(of: moment.annotation) { old, new in
            if draft == (old?.effective.editable ?? ShotLabels()) {
                load(new?.effective ?? ShotLabels())
            }
        }
    }

    private var busy: Bool {
        model.isSavingShotReview || model.isSearchingFootage
    }

    private var draft: ShotLabels {
        ShotLabels(description: description.trimmingCharacters(in: .whitespacesAndNewlines),
                   tags: tags.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                       .filter { !$0.isEmpty },
                   roles: ShotRole.allCases.filter { roles.contains($0) },
                   categories: ShotCategory.allCases.filter { categories.contains($0) })
    }

    @ViewBuilder private var actions: some View {
        if reviewOnly {
            Button("Edit") { editingDescription = true }
                .keyboardShortcut("e", modifiers: .command)
        } else {
            Button(moment.annotation?.suggestion == nil ? "Suggest Tags & Roles" : "Refresh Suggestions",
                   systemImage: "sparkles") {
                model.analyzeShots(moment: moment)
            }
            .disabled(busy || model.isGeneratingIdeas || model.isIndexingFootage || model.isAnalyzingShots)
        }
        if let suggestion = moment.annotation?.suggestion, suggestion.editable != draft {
            Button("Use Suggestions") { load(suggestion) }
                .disabled(busy)
        }
        Button(reviewOnly ? (draft == moment.annotation?.suggestion?.editable ? "Accept & Next" : "Save & Next") : "Save Review") {
            model.reviewShot(draft, moment: moment, advance: reviewOnly)
        }
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(busy || (moment.annotation?.reviewed == true && draft == moment.annotation?.effective.editable)
                      || (moment.annotation == nil && draft == ShotLabels()))
    }

    private func load(_ labels: ShotLabels) {
        description = labels.description
        tags = labels.tags.joined(separator: ", ")
        roles = Set(labels.roles)
        categories = Set(labels.categories)
    }
}

struct ShotPickerSheet: View {
    @Bindable var model: LibrarySearch
    let replacement: ShotReplacement
    @Environment(\.dismiss) private var dismiss
    @State private var scope: FootageScope
    @State private var currentSource: PreviewSources?
    @State private var sourceError: String?

    private var current: ContentIdea.Shot? {
        model.ideas.first(where: { $0.id == replacement.ideaID })?.shots.first(where: { $0.id == replacement.shotID })
    }

    init(model: LibrarySearch, replacement: ShotReplacement) {
        self.model = model
        self.replacement = replacement
        var scope = model.footageScope
        if let idea = model.ideas.first(where: { $0.id == replacement.ideaID }) {
            if idea.format == .carousel || idea.format == .singlePhoto {
                scope.kind = "photo"
                scope.minimumSeconds = 0
            } else if idea.format == .shortVideo && idea.shots.count == 1 && idea.manual != true {
                scope.kind = "video"
            }
        }
        _scope = State(initialValue: scope)
    }

    var body: some View {
        HSplitView {
            if let current {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Current Shot").font(.title3.weight(.semibold))
                    Text(current.asset.displayTitle)
                    if let range = current.timeRange { Text(range.label).font(.caption).foregroundStyle(.secondary) }
                    AssetPreviewView(sources: currentSource, error: sourceError,
                                     asset: current.asset, timeRange: current.timeRange)
                    Spacer()
                }
                .padding(16)
                .frame(minWidth: 225, idealWidth: 260, maxWidth: 310)
            }
            FootageBrowser(model: model, scope: $scope, replacement: replacement) { dismiss() }
                .frame(minWidth: 660)
        }
        .frame(minWidth: 920, idealWidth: 1010, minHeight: 610, idealHeight: 610)
        .task(id: current?.id) {
            guard let current else { return }
            do {
                let data = try await model.loadReelSources([current.asset.id]).first
                guard !Task.isCancelled else { return }
                currentSource = data?.sources
                sourceError = data?.sources.usable == true ? nil : "The current source is unavailable locally."
            } catch is CancellationError {
            } catch { sourceError = error.localizedDescription }
        }
        .onDisappear { model.requestPreview(for: model.selectedIdeaShot?.asset.id) }
    }
}
