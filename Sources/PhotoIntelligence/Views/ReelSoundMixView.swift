import AppKit
import AVFoundation
import SwiftUI
import UniformTypeIdentifiers

struct ReelSoundMixView: View {
    let model: LibrarySearch
    let idea: ContentIdea
    @Environment(\.dismiss) private var dismiss
    @State private var source: ReelAudioMixing.SoundtrackSource?
    @State private var audioPlayer: AVPlayer?
    @State private var error: String?
    @State private var audition: Task<Void, Never>?

    private var mix: ReelMix { model.drafts[idea.id]?.reelMix ?? ReelMix() }
    private var length: Double { idea.shots.map(\.pacingSeconds).reduce(0, +) }
    private var soundtrack: ReelSoundtrack? { mix.soundtrack }

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack {
                Text("Sound & Mix").font(.title2.weight(.semibold))
                Spacer()
                Button("Done", action: { dismiss() }).keyboardShortcut(.cancelAction)
            }
            GroupBox("Clip audio") {
                VStack(alignment: .leading, spacing: 9) {
                    slider("Clip level", value: mixValue(\.clipVolume), in: 0...1, percentage: true)
                    slider("Fade each clip", value: mixValue(\.clipFade), in: 0...2)
                }.padding(6)
            }
            GroupBox("Soundtrack") {
                VStack(alignment: .leading, spacing: 9) {
                    HStack {
                        if let soundtrack { Text(soundtrack.name).lineLimit(1) }
                        Spacer()
                        Button(soundtrack == nil ? "Choose Local Audio…" : "Replace…", action: chooseAudio)
                        if soundtrack != nil { Button("Remove") { modify { $0.soundtrack = nil } } }
                    }
                    if let soundtrack { soundtrackSettings(soundtrack) }
                }.padding(6)
            }
            if let error { Label(error, systemImage: "exclamationmark.circle").font(.callout).foregroundStyle(.secondary) }
            Text("Assemble Reel plays the full mix and shows its measured level.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(22).frame(width: 510)
        .task(id: soundtrack?.path) { await loadTrack() }
        .onChange(of: soundtrack) { _, _ in stopAudition() }
        .onDisappear { stopAudition() }
    }

    private func soundtrackSettings(_ sound: ReelSoundtrack) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            if let source {
                let duration = source.range.duration.seconds
                let available = max(0, min(length - sound.start, duration - sound.offset))
                slider("Start in reel", value: musicValue(\.start), in: 0...max(length - 0.05, 0.05))
                slider("Start in audio file", value: musicValue(\.offset), in: 0...max(duration - 0.05, 0.05))
                HStack {
                    Text("Reel \(seconds(sound.start))–\(seconds(sound.start + available)) s")
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    Spacer()
                    Button("Play Soundtrack", systemImage: "play.fill") { play(sound, available: available) }
                        .disabled(available < 0.05)
                    Button("Stop", systemImage: "stop.fill") { stopAudition() }.disabled(audioPlayer == nil && audition == nil)
                }
            }
            slider("Music level", value: musicValue(\.volume), in: 0...1, percentage: true)
            slider("Fade in", value: musicValue(\.fadeIn), in: 0...3)
            slider("Fade out", value: musicValue(\.fadeOut), in: 0...3)
            slider("Music reduction under audible clips", value: musicValue(\.ducking), in: 0...1, percentage: true)
        }
    }

    private func slider(_ label: String, value: Binding<Double>, in range: ClosedRange<Double>, percentage: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            LabeledContent(label, value: percentage ? value.wrappedValue.formatted(.percent.precision(.fractionLength(0)))
                           : "\(seconds(value.wrappedValue)) s")
            Slider(value: value, in: range).accessibilityLabel(label)
        }
    }

    private func seconds(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(2))) }

    private func mixValue(_ key: WritableKeyPath<ReelMix, Double>) -> Binding<Double> {
        Binding(get: { mix[keyPath: key] }, set: { value in modify { $0[keyPath: key] = value } })
    }

    private func musicValue(_ key: WritableKeyPath<ReelSoundtrack, Double>) -> Binding<Double> {
        Binding(get: { soundtrack?[keyPath: key] ?? 0 }, set: { value in modify { $0.soundtrack?[keyPath: key] = value } })
    }

    private func modify(_ edit: (inout ReelMix) -> Void) {
        var settings = mix
        edit(&settings)
        model.updateDraft(idea.id) { $0.reelMix = settings }
    }

    private func chooseAudio() {
        let panel = NSOpenPanel()
        panel.prompt = "Choose Soundtrack"
        panel.allowedContentTypes = [.audio]
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        Task {
            guard await panel.begin() == .OK, let url = panel.url else { return }
            do {
                let track = try await ReelAudioMixing.soundtrack(url)
                stopAudition()
                error = nil
                modify { $0.soundtrack = track }
            } catch { self.error = error.localizedDescription }
        }
    }

    private func loadTrack() async {
        source = nil
        error = nil
        guard let soundtrack else { return }
        do {
            let result = try await ReelAudioMixing.source(soundtrack)
            if !Task.isCancelled { source = result }
        } catch { if !Task.isCancelled { self.error = error.localizedDescription } }
    }

    private func play(_ settings: ReelSoundtrack, available: Double) {
        guard let source else { return }
        stopAudition()
        let item = AVPlayerItem(asset: source.asset)
        let start = source.range.start + CMTime(seconds: settings.offset, preferredTimescale: 600)
        item.forwardPlaybackEndTime = start + CMTime(seconds: available, preferredTimescale: 600)
        let player = AVPlayer(playerItem: item)
        player.volume = Float(settings.volume)
        audioPlayer = player
        audition = Task {
            await player.seek(to: start, toleranceBefore: .zero, toleranceAfter: .zero)
            if !Task.isCancelled { player.play() }
        }
    }

    private func stopAudition() {
        audition?.cancel()
        audition = nil
        audioPlayer?.pause()
        audioPlayer = nil
    }
}
