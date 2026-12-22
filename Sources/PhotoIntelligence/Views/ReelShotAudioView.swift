import SwiftUI

struct ReelShotAudioView: View {
    let model: LibrarySearch
    let ideaID: String
    let shot: ContentIdea.Shot
    let sources: PreviewSources
    let duration: Double
    @Environment(\.dismiss) private var dismiss
    @State private var level: ReelAudioAnalysis.Level?
    @State private var measured = false
    @State private var levelError: String?
    @State private var transcriptError: String?
    @State private var editError: String?
    @State private var quotes: [SpeechQuote]?
    @State private var range: ShotTimeRange?
    @State private var previewQuote: SpeechQuote?
    @State private var request: UUID?
    @State private var running = false
    @State private var captions: [ReelCaption] = []

    private var locale: Locale { .current }
    private var locked: Bool { model.isLocked(ideaID: ideaID, shotID: shot.id) }
    private var url: URL? { sources.video.flatMap(LocalMedia.availableURL) }
    private var previewRange: ShotTimeRange? { previewQuote?.cut(within: duration) ?? range }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Audio & Captions").font(.title2.weight(.semibold))
                    Text(shot.asset.displayTitle).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                Button("Done", action: { dismiss() }).keyboardShortcut(.cancelAction)
            }
            Divider()
            HStack(alignment: .top, spacing: 24) {
                VStack(alignment: .leading, spacing: 10) {
                    AssetPreviewView(sources: sources, error: nil, asset: shot.asset, timeRange: previewRange)
                    if let previewQuote {
                        Text(previewQuote.text).font(.callout).lineLimit(4)
                        HStack {
                            Button("Use Quote as Trim") { applyQuote(previewQuote) }.disabled(locked)
                            Button("Return to Shot") { self.previewQuote = nil }
                        }
                    }
                    if let editError { Text(editError).font(.caption).foregroundStyle(.secondary) }
                }.frame(width: 300)
                ScrollView {
                    VStack(alignment: .leading, spacing: 15) {
                        sourceAudio
                        Divider()
                        transcript
                        Divider()
                        captionEditor
                    }.padding(.trailing, 5)
                }.frame(minWidth: 390, minHeight: 430)
            }
        }
        .padding(22)
        .onAppear {
            range = shot.timeRange
            captions = (model.drafts[ideaID]?.reelCaptions ?? []).filter { $0.shotID == shot.id && $0.assetID == shot.asset.id }
        }
        .task(id: previewRange) { await measure() }
        .task(id: request) { if request != nil { await transcribe() } }
    }

    private var sourceAudio: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Source Audio").font(.headline)
            if let level {
                LabeledContent("\(level.label)", value: "Peak \(level.peak.formatted(.number.precision(.fractionLength(0)))) dBFS")
                ProgressView(value: min(1, max(0, (level.rms + 60) / 60)))
                    .accessibilityLabel("Average audio level")
                Text("Average \(level.rms.formatted(.number.precision(.fractionLength(0)))) dBFS · up to 30 seconds measured")
                    .font(.caption).foregroundStyle(.secondary)
            } else if let levelError {
                Text(levelError).font(.callout).foregroundStyle(.secondary)
            } else if measured {
                Text("The selected range has no audio track.").font(.callout).foregroundStyle(.secondary)
            } else {
                ProgressView("Measuring audio…").controlSize(.small)
            }
        }
    }

    private var transcript: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Source Transcript").font(.headline)
                Spacer()
                if running {
                    ProgressView().controlSize(.small)
                    Button("Cancel") { request = nil }
                } else {
                    Button("Transcribe on This Mac") { request = UUID() }.disabled(url == nil)
                }
            }
            if let transcriptError { Text(transcriptError).font(.caption).foregroundStyle(.secondary) }
            if let quotes {
                if quotes.isEmpty { Text("No speech was detected in this clip.").font(.callout).foregroundStyle(.secondary) }
                ForEach(Array(quotes.enumerated()), id: \.offset) { _, quote in
                    VStack(alignment: .leading, spacing: 6) {
                        Text("\(time(quote.start))–\(time(quote.end)) s").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        Text(quote.text).textSelection(.enabled)
                        HStack {
                            Button("Preview Quote") { previewQuote = quote }
                            Button("Add as Caption") { addCaption(quote) }
                        }.controlSize(.small).disabled(quote.cut(within: duration) == nil)
                    }.padding(.bottom, 5)
                }
            }
        }
    }

    private var captionEditor: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("On-screen Captions").font(.headline)
                Spacer()
                Button("Add Caption", systemImage: "plus") { addCaption(nil) }
            }
            Text("Set times in source seconds. Only the portion within your reel trim appears in the export.")
                .font(.caption).foregroundStyle(.secondary)
            ForEach($captions) { $caption in
                VStack(alignment: .leading, spacing: 5) {
                    TextField("Caption text", text: $caption.text, axis: .vertical).lineLimit(1...3)
                    HStack {
                        TextField("In", value: $caption.start, format: .number.precision(.fractionLength(2)))
                        TextField("Out", value: $caption.end, format: .number.precision(.fractionLength(2)))
                        Button("Remove Caption", systemImage: "trash") { captions.removeAll { $0.id == caption.id } }
                            .labelStyle(.iconOnly)
                    }
                }.textFieldStyle(.roundedBorder)
            }
            Button("Save Captions") {
                if model.saveShotCaptions(captions, ideaID: ideaID, shot: shot, duration: duration) {
                    editError = "Captions applied to the reel."
                } else {
                    editError = "Use 1–120 characters per caption and nonoverlapping times within the clip."
                }
            }.buttonStyle(.borderedProminent)
        }
    }

    private func time(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(2))) }

    private func measure() async {
        measured = false
        level = nil
        levelError = nil
        guard let url else { measured = true; return }
        do {
            let stats = try await ReelAudioAnalysis.level(url, range: previewRange)
            if !Task.isCancelled { level = stats; measured = true }
        } catch {
            if !Task.isCancelled { levelError = error.localizedDescription }
        }
    }

    private func transcribe() async {
        guard let url else { return }
        running = true
        transcriptError = nil
        defer { running = false }
        do {
            let result = try await model.reelTranscript(for: shot, source: url, locale: locale)
            try Task.checkCancellation()
            quotes = result
        } catch {
            if !Task.isCancelled { transcriptError = error.localizedDescription }
        }
    }

    private func addCaption(_ quote: SpeechQuote?) {
        let start = quote?.start ?? range?.start ?? 0
        let end = min(duration, quote?.end ?? (start + min(range?.duration ?? 1.5, 1.5)))
        captions.append(ReelCaption(shotID: shot.id, assetID: shot.asset.id,
                                    text: String((quote?.text ?? "").prefix(120)), start: start, end: end))
        editError = nil
    }

    private func applyQuote(_ quote: SpeechQuote) {
        guard let cut = quote.cut(within: duration),
              model.applyTimelineEdit(ideaID, shot: shot.id, start: cut.start, end: cut.start + cut.duration,
                                      sourceDuration: duration, crop: shot.crop ?? ReelCrop()) else {
            editError = "Unlock the shot and select a quote within the local clip."
            return
        }
        range = cut
        previewQuote = nil
        editError = "Quote trim applied to the reel."
    }
}
