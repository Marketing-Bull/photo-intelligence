import AppKit
import AVFoundation
import SwiftUI
import UniformTypeIdentifiers

struct ReelView: View {
    let idea: ContentIdea
    let library: LibrarySearch
    let draft: DraftCopy?
    @Environment(\.dismiss) private var dismiss
    @State private var assembler = ReelAssembler()
    @State private var reel: RenderedReel?
    @State private var player: AVPlayer?
    @State private var renderID: UUID? = UUID()
    @State private var progress = ReelRenderProgress(message: "Finding local media…", fraction: 0)
    @State private var renderError: String?
    @State private var exportError: String?
    @State private var savedFile: URL?
    @State private var saveTask: Task<Void, Never>?
    @State private var saveProgress = 0.0
    @State private var level: ReelAudioAnalysis.Level?
    @State private var preset: ReelExportPreset

    private var isSaving: Bool { saveTask != nil }
    private var isRendering: Bool { renderID != nil && reel == nil && renderError == nil }

    init(idea: ContentIdea, library: LibrarySearch, draft: DraftCopy?) {
        self.idea = idea
        self.library = library
        self.draft = draft
        _preset = State(initialValue: draft?.exportPreset ?? .vertical)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Assemble Reel").font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
                    Text(idea.title).foregroundStyle(.secondary)
                    if let template = idea.reelTemplate { Text(template).font(.callout).foregroundStyle(.secondary) }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 5) {
                    Picker("Export Preset", selection: $preset) {
                        ForEach(ReelExportPreset.allCases) { Text($0.title).tag($0) }
                    }
                    .disabled(isSaving)
                    Text(preset.specification).font(.caption).foregroundStyle(.secondary)
                }
                .frame(width: 215)
            }

            HStack(alignment: .top, spacing: 22) {
                let size = preset.previewSize(inside: CGSize(width: 410, height: 422))
                preview
                    .frame(width: size.width, height: size.height)
                    .background(Color.black.opacity(0.88), in: RoundedRectangle(cornerRadius: 12))
                    .clipShape(.rect(cornerRadius: 12))
                    .frame(width: 410, height: 422)
                ScrollView { shotOrder }.frame(height: 422)
            }

            Divider()
            HStack {
                if let message = exportError {
                    Label(message, systemImage: "exclamationmark.circle")
                        .foregroundStyle(.red)
                } else if let path = savedFile {
                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting([path])
                    } label: {
                        Label("Show Export in Finder", systemImage: "checkmark.circle")
                    }
                    .buttonStyle(.link)
                }
                Spacer()
                if isRendering { Button("Cancel Render") { renderID = nil } }
                if isSaving {
                    ProgressView(value: saveProgress).frame(width: 100).accessibilityLabel("Saving movie")
                    Button("Cancel Export") { saveTask?.cancel() }
                }
                Button("Done") { dismiss() }
                    .disabled(isSaving)
                    .keyboardShortcut(.cancelAction)
                Button(isSaving ? "Saving…" : "Export MP4…", action: chooseDestination)
                    .buttonStyle(.borderedProminent)
                    .disabled(reel == nil || isSaving)
            }
        }
        .padding(24)
        .frame(width: 790)
        .interactiveDismissDisabled(isSaving)
        .task(id: renderID) { if let renderID { await assemble(renderID) } }
        .task(id: reel?.file) { await measurePreview() }
        .onChange(of: preset) { _, value in
            library.updateDraft(idea.id) { $0.exportPreset = value }
            restartPreview()
        }
        .onDisappear {
            renderID = nil
            saveTask?.cancel()
            clearPreview()
        }
    }

    @ViewBuilder
    private var preview: some View {
        if let player {
            LocalVideoPlayer(player: player)
                .accessibilityLabel("Reel preview")
        } else if let renderError {
            VStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.title2)
                Text(renderError)
                    .multilineTextAlignment(.center)
                Button("Retry Preview") { restartPreview() }
            }
            .foregroundStyle(.white)
            .padding(18)
        } else if isRendering {
            VStack(spacing: 12) {
                ProgressView(value: progress.fraction).tint(.white).padding(.horizontal, 12)
                Text(progress.message)
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
            }
            .padding(15)
        } else {
            VStack(spacing: 10) {
                Text("Preview canceled").foregroundStyle(.white)
                Button("Render Preview") { restartPreview() }
            }
        }
    }

    private var shotOrder: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Shot order")
                .font(.headline)
            if let reel {
                Text("\(reel.seconds.formatted(.number.precision(.fractionLength(1)))) seconds")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            ForEach(Array(idea.shots.enumerated()), id: \.element.id) { offset, shot in
                HStack(spacing: 9) {
                    Text("\(offset + 1).")
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Image(systemName: shot.asset.kind.icon)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(shot.asset.kind.name)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(shot.role).fontWeight(.medium)
                        Text(shot.asset.displayTitle)
                            .lineLimit(1)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 5)
                    if let reel {
                        Text("\(reel.shotDurations[offset].formatted(.number.precision(.fractionLength(1)))) s")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
                .font(.callout)
                .padding(8)
                .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 7))
            }
            if let level {
                Divider()
                LabeledContent("Preview Mix", value: level.label).font(.callout)
                ProgressView(value: min(1, max(0, (level.rms + 60) / 60))).accessibilityLabel("Average preview mix level")
                Text("Peak \(level.peak.formatted(.number.precision(.fractionLength(0)))) dBFS · up to 30 s measured")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func clearPreview() {
        player?.pause()
        player = nil
        reel?.removePreview()
        reel = nil
        level = nil
    }

    private func restartPreview() {
        clearPreview()
        renderError = nil
        exportError = nil
        savedFile = nil
        progress = .init(message: "Finding local media…", fraction: 0)
        renderID = UUID()
    }

    private func assemble(_ attempt: UUID) async {
        let requestedPreset = preset
        do {
            let sources = try await library.resolveReel(idea.shots, draft: draft)
            let style: ReelTitleCopy = draft?.titleCopy ?? (idea.reelTemplate == nil ? .hidden : .hook)
            let title = style.text(hook: draft?.hook ?? idea.hook, title: idea.title)
            let output = try await assembler.render(sources, openingHook: title,
                                                    titlePlacement: draft?.titlePlacement ?? .upper,
                                                    preset: requestedPreset, mix: draft?.reelMix ?? ReelMix()) { update in
                await MainActor.run { if renderID == attempt { progress = update } }
            }
            guard !Task.isCancelled, attempt == renderID else {
                output.removePreview()
                return
            }
            reel = output
            player = AVPlayer(url: output.file)
        } catch is CancellationError {
            // The sheet owns the lifetime of the preview.
        } catch {
            if !Task.isCancelled, attempt == renderID { renderError = error.localizedDescription }
        }
    }

    private func measurePreview() async {
        guard let url = reel?.file else { return }
        let value = try? await ReelAudioAnalysis.level(url, range: nil)
        if !Task.isCancelled, reel?.file == url { level = value }
    }

    private func chooseDestination() {
        guard let reel else { return }
        let panel = NSSavePanel()
        panel.title = "Export Reel"
        panel.prompt = "Export"
        panel.allowedContentTypes = [.mpeg4Movie]
        panel.canCreateDirectories = true
        let folder = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask).first ?? FileManager.default.homeDirectoryForCurrentUser
        panel.directoryURL = folder
        panel.nameFieldStringValue = ReelAssembler.suggestedFilename(in: folder, title: idea.title, preset: reel.preset)
        panel.begin { response in
            guard response == .OK, let destination = panel.url else { return }
            saveProgress = 0
            savedFile = nil
            exportError = nil
            saveTask = Task {
                defer { saveTask = nil }
                do {
                    try await assembler.save(reel, to: destination) { update in
                        await MainActor.run { saveProgress = update }
                    }
                    savedFile = destination
                    library.recordTemplateFit(idea, complete: true)
                } catch is CancellationError {
                    return
                } catch {
                    exportError = error.localizedDescription
                }
            }
        }
    }
}
