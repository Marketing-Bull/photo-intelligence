import SwiftUI

struct ReelTimelineView: View {
    let model: LibrarySearch
    let projectID: String
    @Environment(\.dismiss) private var dismiss
    @State private var selectedID: String?
    @State private var sources: [String: ReelSource] = [:]
    @State private var sourceVersion = 0
    @State private var error: String?
    @State private var title = ""
    @State private var showsHistory = false
    @State private var showsOpeningText = false
    @State private var showsSound = false

    private var idea: ContentIdea? { model.ideas.first { $0.id == projectID } }
    private var selected: ContentIdea.Shot? { idea?.shots.first { $0.id == selectedID } ?? idea?.shots.first }
    private var sourceKey: String { "\(sourceVersion):" + (idea?.shots.map(\.asset.id).joined(separator: ",") ?? "") }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            if let idea {
                heading(idea)
                timeline(idea)
                pacing(idea)
                Divider()
                if let selected {
                    TimelineShotEditor(model: model, idea: idea, shot: selected, source: sources[selected.asset.id],
                                       refreshSources: { sourceVersion += 1 })
                        .id(selected.id)
                }
            }
            if let status = error ?? model.projectStatus {
                Text(status).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(22)
        .frame(minWidth: 800, idealWidth: 900, minHeight: 635)
        .onAppear { title = idea?.title ?? ""; selectedID = model.shotSelection }
        .onChange(of: idea?.title) { _, value in title = value ?? "" }
        .task(id: sourceKey) { await load() }
        .sheet(isPresented: $showsHistory) { ReelHistoryView(model: model, projectID: projectID) }
        .sheet(isPresented: $showsOpeningText) {
            if let idea { ReelOpeningTextView(model: model, idea: idea, sources: idea.shots.first.flatMap { sources[$0.asset.id]?.sources }) }
        }
        .sheet(isPresented: $showsSound) {
            if let idea { ReelSoundMixView(model: model, idea: idea) }
        }
    }

    private func heading(_ idea: ContentIdea) -> some View {
        HStack {
            TextField("Reel project name", text: $title)
                .font(.title2.weight(.semibold)).textFieldStyle(.plain)
                .onSubmit { model.renameProject(projectID, title: title) }
            Spacer()
            Button("Save Project", systemImage: "folder") {
                model.renameProject(projectID, title: title)
                model.saveProject(projectID)
            }
            Button("History", systemImage: "clock.arrow.circlepath") { showsHistory = true }
                .disabled(!model.savedProjects.contains { $0.id == idea.id && !$0.history.isEmpty })
            Button("Opening Text", systemImage: "textformat") { showsOpeningText = true }
            Button("Sound & Mix", systemImage: "waveform") { showsSound = true }
            Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
        }
    }

    private func timeline(_ idea: ContentIdea) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 9) {
                ForEach(Array(idea.shots.enumerated()), id: \.element.id) { position, shot in
                    let locked = model.isLocked(ideaID: projectID, shotID: shot.id)
                    Button {
                        selectedID = shot.id
                        model.shotSelection = shot.id
                    } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            ReelThumbnail(shot: shot, sources: sources[shot.asset.id]?.sources)
                                .frame(width: 115, height: 64)
                                .clipShape(.rect(cornerRadius: 5))
                            HStack(spacing: 4) {
                                Text("\(position + 1) · \(shot.role)").lineLimit(1)
                                Spacer(minLength: 0)
                                if locked { Image(systemName: "lock.fill").accessibilityLabel("Locked") }
                            }
                            Text("\(shot.pacingSeconds.formatted(.number.precision(.fractionLength(1)))) s")
                                .foregroundStyle(.secondary)
                        }
                        .font(.caption)
                        .padding(7)
                        .frame(width: 129)
                        .background(selected?.id == shot.id ? Color.accentColor.opacity(0.15) : Color.secondary.opacity(0.08),
                                    in: .rect(cornerRadius: 7))
                    }
                    .buttonStyle(.plain)
                    .draggable(shot.id)
                    .dropDestination(for: String.self) { values, _ in
                        guard let moving = values.first else { return false }
                        if model.reorderShot(projectID, shot: moving, before: shot.id) {
                            selectedID = moving
                            return true
                        }
                        return false
                    }
                    .help("Drag to change the shot order")
                }
                Text("Drop at End")
                    .font(.caption).foregroundStyle(.secondary)
                    .frame(width: 82, height: 95)
                    .background(Color.secondary.opacity(0.07), in: .rect(cornerRadius: 7))
                    .dropDestination(for: String.self) { values, _ in
                        guard let moving = values.first, model.reorderShot(projectID, shot: moving, before: nil)
                        else { return false }
                        selectedID = moving
                        return true
                    }
            }
            .padding(.vertical, 2)
        }
    }

    private func pacing(_ idea: ContentIdea) -> some View {
        let actual = idea.shots.reduce(0) { $0 + $1.pacingSeconds }
        let template = model.reelTemplates.first { $0.id == idea.templateID }
        let durations = Dictionary(uniqueKeysWithValues: (template?.slots ?? []).map { ($0.id, $0.seconds) })
        let suggested = idea.shots.reduce(0) { $0 + (durations[$1.storySlot ?? ""] ?? $1.pacingSeconds) }
        let target = model.drafts[idea.id]?.targetSeconds ?? suggested
        return HStack {
            Text("Runtime \(actual.formatted(.number.precision(.fractionLength(1)))) s")
                .font(.callout.weight(.semibold))
            Text("Target")
            TextField("Target duration", value: Binding(
                get: { model.drafts[idea.id]?.targetSeconds ?? suggested },
                set: { value in
                    if value.isFinite && value > 0 { model.updateDraft(idea.id) { $0.targetSeconds = value } }
                }
            ), format: .number.precision(.fractionLength(1)))
            .textFieldStyle(.roundedBorder).frame(width: 68)
            Text("s")
            if abs(actual - target) >= 0.1 {
                Text("\(abs(actual - target).formatted(.number.precision(.fractionLength(1)))) s \(actual > target ? "over" : "under")")
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Picker("Frame", selection: Binding(
                get: { model.drafts[idea.id]?.exportPreset ?? ReelExportPreset.vertical },
                set: { value in model.updateDraft(idea.id) { $0.exportPreset = value } }
            )) {
                ForEach(ReelExportPreset.allCases) { Text($0.title).tag($0) }
            }.fixedSize()
            if let selected {
                Button("Duplicate", systemImage: "plus.square.on.square") {
                    selectedID = model.duplicateShot(projectID, shot: selected.id)
                }
                Button("Remove", systemImage: "minus.circle") {
                    model.removeProjectShot(projectID, shot: selected.id)
                    selectedID = model.shotSelection
                }
                .disabled(idea.shots.count < 2 || model.isLocked(ideaID: projectID, shotID: selected.id))
            }
        }
        .font(.callout)
    }

    private func load() async {
        guard let idea else { return }
        do {
            let ids = Array(Set(idea.shots.map(\.asset.id))).sorted()
            let rows = try await model.loadReelSources(ids)
            guard !Task.isCancelled else { return }
            sources = Dictionary(uniqueKeysWithValues: rows.map { ($0.assetID, $0) })
            error = nil
        } catch is CancellationError {
        } catch {
            self.error = error.localizedDescription
        }
    }
}

struct ReelThumbnail: View {
    let shot: ContentIdea.Shot
    let sources: PreviewSources?
    @State private var image: CGImage?
    private var key: ThumbnailKey { ThumbnailKey(sources: sources, seconds: shot.timeRange?.moment) }

    private struct ThumbnailKey: Equatable {
        let sources: PreviewSources?
        let seconds: Double?
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.78)
            if let image {
                Image(image, scale: 1, label: Text(shot.asset.displayTitle)).resizable().scaledToFit()
            } else {
                Image(systemName: shot.asset.kind.icon).foregroundStyle(.white.opacity(0.65))
            }
        }
        .task(id: key) {
            guard let sources else { image = nil; return }
            let result = await LocalMedia.thumbnail(sources, seconds: shot.timeRange?.moment)
            if !Task.isCancelled { image = result }
        }
    }
}

private struct TimelineShotEditor: View {
    let model: LibrarySearch
    let idea: ContentIdea
    let shot: ContentIdea.Shot
    let source: ReelSource?
    let refreshSources: () -> Void
    @State private var duration: Double?
    @State private var start = 0.0
    @State private var end = 2.0
    @State private var crop = ReelCrop()
    @State private var safeAreas = true
    @State private var frame: CGImage?
    @State private var relinkID = ""
    @State private var error: String?
    @State private var checking = false
    @State private var showsAudio = false

    private struct EditorKey: Equatable {
        let sources: PreviewSources?
        let range: ShotTimeRange?
        let hold: Double?
        let crop: ReelCrop?
    }

    private var locked: Bool { model.isLocked(ideaID: idea.id, shotID: shot.id) }
    private var isVideo: Bool { shot.asset.kind == .video }
    private var available: Bool { source.map { LibrarySearch.canUse($0.sources, for: shot.asset.kind) } == true }
    private var previewRange: ShotTimeRange? {
        guard isVideo, end > start else { return nil }
        return ShotTimeRange(start: start, duration: end - start, moment: (start + end) / 2)
    }

    var body: some View {
        ScrollView {
            HStack(alignment: .top, spacing: 22) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Trim Preview").font(.callout.weight(.semibold))
                    AssetPreviewView(sources: source?.sources, error: source != nil && !available ? "Source unavailable" : nil,
                                     asset: shot.asset, timeRange: previewRange)
                }
                .frame(maxWidth: .infinity)
                VStack(alignment: .leading, spacing: 9) {
                    HStack {
                        Text(shot.asset.displayTitle).font(.headline).lineLimit(1)
                        Spacer()
                        Button(locked ? "Unlock" : "Lock", systemImage: locked ? "lock.fill" : "lock.open") {
                            model.toggleShotLock(ideaID: idea.id, shotID: shot.id)
                        }
                    }
                    if available { timingControls }
                    if available, isVideo, let duration, duration > 0.1 {
                        Button("Audio & Captions", systemImage: "captions.bubble") { showsAudio = true }
                    }
                    if source != nil && !available { recoveryControls }
                    if let error { Text(error).font(.caption).foregroundStyle(.secondary) }
                    if available { cropControls }
                }
                .frame(minWidth: 265, idealWidth: 290)
                cropPreview
            }
            .padding(.vertical, 4)
        }
        .frame(minHeight: 330)
        .sheet(isPresented: $showsAudio) {
            if let sources = source?.sources, let duration {
                ReelShotAudioView(model: model, ideaID: idea.id, shot: shot, sources: sources, duration: duration)
            }
        }
        .task(id: EditorKey(sources: source?.sources, range: shot.timeRange, hold: shot.holdSeconds, crop: shot.crop)) {
            start = shot.timeRange?.start ?? 0
            end = start + shot.pacingSeconds
            crop = shot.crop ?? ReelCrop()
            guard let source else { return }
            let actual = await LocalMedia.videoDuration(source.sources.video)
            let rendered = await LocalMedia.thumbnail(source.sources, seconds: shot.timeRange?.moment)
            guard !Task.isCancelled else { return }
            duration = actual
            frame = rendered
            if let actual { start = min(start, max(0, actual - 0.1)); end = min(end, actual) }
        }
    }

    private var timingControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            if isVideo, let duration, duration > 0.1 {
                LabeledContent("In", value: "\(start.formatted(.number.precision(.fractionLength(2)))) s")
                Slider(value: Binding(get: { start }, set: { start = min($0, end - 0.1) }), in: 0...(duration - 0.1))
                    .accessibilityLabel("Trim in point")
                LabeledContent("Out", value: "\(end.formatted(.number.precision(.fractionLength(2)))) s")
                Slider(value: Binding(get: { end }, set: { end = max($0, start + 0.1) }), in: 0.1...duration)
                    .accessibilityLabel("Trim out point")
                Text("\(duration.formatted(.number.precision(.fractionLength(2)))) s available in source")
                    .font(.caption).foregroundStyle(.secondary)
            } else if !isVideo {
                LabeledContent("Still hold", value: "\(end.formatted(.number.precision(.fractionLength(1)))) s")
                Slider(value: $end, in: 0.5...max(8, shot.holdSeconds ?? 0), step: 0.1)
                    .accessibilityLabel("Still hold duration")
            }
            HStack {
                Menu("Pacing Preset") {
                    Button("Quick · 0.8 s") { preset(0.8) }
                    Button("Standard · 1.6 s") { preset(1.6) }
                    Button("Hold · 3.0 s") { preset(3) }
                }
                Button("Apply Shot Edit") {
                    if !model.applyTimelineEdit(idea.id, shot: shot.id, start: start, end: end,
                                                sourceDuration: duration, crop: crop) {
                        error = "Choose a usable trim and unlock the shot to apply it."
                    } else { error = nil }
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .disabled(locked || (isVideo && duration == nil))
    }

    private var cropControls: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("Crop").font(.callout.weight(.semibold))
            Slider(value: $crop.scale, in: 1...4, step: 0.05) { Text("Zoom") }.accessibilityLabel("Crop zoom")
            Slider(value: $crop.x, in: -1...1, step: 0.05) { Text("Horizontal") }.accessibilityLabel("Horizontal crop position")
            Slider(value: $crop.y, in: -1...1, step: 0.05) { Text("Vertical") }.accessibilityLabel("Vertical crop position")
            Button("Reset Crop") { crop = ReelCrop() }
        }.disabled(locked)
    }

    private var cropPreview: some View {
        let preset = model.drafts[idea.id]?.exportPreset ?? .vertical
        let size = preset.previewSize(inside: CGSize(width: 158, height: 240))
        return VStack(alignment: .leading, spacing: 7) {
            Text("\(preset.title) Crop Preview").font(.callout.weight(.semibold))
            GeometryReader { geometry in
                let canvas = geometry.size
                ZStack {
                    Color.black
                    if let frame {
                        let rect = crop.rect(for: CGSize(width: frame.width, height: frame.height), in: canvas)
                        Image(frame, scale: 1, label: Text("Cropped shot"))
                            .resizable().frame(width: rect.width, height: rect.height)
                            .position(x: rect.midX, y: rect.midY)
                    }
                    if safeAreas {
                        let safe = ReelTextPlacement.safeArea(in: canvas)
                        RoundedRectangle(cornerRadius: 3)
                            .strokeBorder(Color.white.opacity(0.8), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                            .frame(width: safe.width, height: safe.height).position(x: safe.midX, y: safe.midY)
                    }
                }
                .clipped()
            }
            .frame(width: size.width, height: size.height)
            Toggle("Safe areas", isOn: $safeAreas).font(.caption)
        }
    }

    private var recoveryControls: some View {
        VStack(alignment: .leading, spacing: 7) {
            if source?.asset == nil {
                Text("Photos no longer returns this saved ID.")
            } else {
                Text("The Photos item exists. Make its media available locally, then check again.")
            }
            Text("Saved ID · \(shot.asset.id)").textSelection(.enabled)
            Button("Check Again", action: refreshSources)
            TextField("Replacement Photos ID", text: $relinkID)
            Button("Relink Through Photos") {
                checking = true
                Task {
                    defer { checking = false }
                    do {
                        _ = try await model.relinkProjectShot(idea.id, shot: shot.id, photosID: relinkID)
                        error = nil
                        refreshSources()
                    } catch { self.error = error.localizedDescription }
                }
            }
            .disabled(locked || checking || relinkID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .font(.callout)
    }

    private func preset(_ seconds: Double) {
        if isVideo, let duration {
            let width = min(seconds, duration)
            start = min(start, duration - width)
            end = start + width
        } else { end = seconds }
    }
}

private struct ReelHistoryView: View {
    let model: LibrarySearch
    let projectID: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Project History").font(.headline)
                Spacer()
                Button("Done") { dismiss() }
            }
            if let project = model.savedProjects.first(where: { $0.id == projectID }) {
                List(project.history) { revision in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(revision.date.formatted(date: .abbreviated, time: .shortened)).fontWeight(.medium)
                        let changes = project.state.changes(since: revision.state)
                        Text(changes.isEmpty ? revision.note : changes.joined(separator: " · "))
                            .font(.caption).foregroundStyle(.secondary)
                        Button("Restore This Version") { model.restoreProject(projectID, revision: revision.id) }
                    }
                    .padding(.vertical, 3)
                }
                .frame(height: 275)
            }
        }
        .padding(18).frame(width: 470)
    }
}
