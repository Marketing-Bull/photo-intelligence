import AVFoundation
import Foundation

private actor ExportStage {
    private var message = "Opening inputs"

    func update(_ progress: ReelRenderProgress) { message = progress.message }
    func latest() -> String { message }
}

extension FirstCycleFlow {
    static func reelExportMatrix(root: URL, library: URL) async throws {
        let matrix = root.appendingPathComponent("export-fixtures")
        let previewRoot = root.appendingPathComponent("preview-tests")
        try FileManager.default.createDirectory(at: previewRoot, withIntermediateDirectories: true)
        let heic = matrix.appendingPathComponent("photo.heic")
        let rotated = matrix.appendingPathComponent("rotated.mp4")
        let variable = matrix.appendingPathComponent("variable.mp4")
        let original = library.appendingPathComponent("originals/first.mp4")
        let shotRange = ShotTimeRange(start: 0.15, duration: 1.2, moment: 0.7)
        let photo = ReelInput(name: "HEIC still", isVideo: false,
                              sources: PreviewSources(video: nil, images: [heic.path], availability: .localFile), holdSeconds: 1.2)
        func video(_ url: URL) -> ReelInput {
            ReelInput(name: url.lastPathComponent, isVideo: true,
                      sources: PreviewSources(video: url.path, images: [], availability: .localFile), timeRange: shotRange)
        }
        let inputs = [photo, video(original), video(rotated), video(variable)]
        var music = try await ReelAudioMixing.soundtrack(matrix.appendingPathComponent("soundtrack.wav"))
        music.offset = 0.4
        music.start = 0.2
        music.volume = 1
        music.ducking = 0.85
        music.fadeIn = 0.4
        music.fadeOut = 0.55
        let mix = ReelMix(clipVolume: 0.7, clipFade: 0.12, soundtrack: music)
        let assembler = ReelAssembler()

        let native = AVURLAsset(url: rotated)
        let nativeTrack = try required(try await native.loadTracks(withMediaType: .video).first, "Rotated fixture video track")
        let transform = try await nativeTrack.load(.preferredTransform)
        try check(abs(transform.b) > 0.9, "Rotation is stored in the source orientation transform")
        let silent = try await AVURLAsset(url: variable).loadTracks(withMediaType: .audio)
        try check(silent.isEmpty, "Variable-frame-rate fixture is silent")

        let square: RenderedReel
        let stage = ExportStage()
        do {
            square = try await assembler.render(inputs, openingHook: "A new frame", preset: .square,
                                                mix: mix, previewDirectory: previewRoot) { await stage.update($0) }
        } catch { throw FlowFailure(description: "Render square with the soundtrack at \(await stage.latest()): \(error)") }
        defer { square.removePreview() }
        let preset = ReelExportPreset.square
        let filename = ReelAssembler.suggestedFilename(in: root, title: "Fixture/Media", preset: preset)
        let destination = root.appendingPathComponent(filename)
        try await assembler.save(square, to: destination)
        let nextName = ReelAssembler.suggestedFilename(in: root, title: "Fixture/Media", preset: preset)
        try check(filename.hasSuffix(".mp4") && nextName != filename, "The next export gets an unused default name")
        let preview = try Data(contentsOf: square.file)
        let exported = try Data(contentsOf: destination)
        try check(preview == exported, "Preview and export have matching encoded frames and audio")

        let player = AVPlayer(url: square.file)
        let item = try required(player.currentItem, "The rendered mix opens in the same player used by the reel sheet")
        let videoTrack = try await item.asset.loadTracks(withMediaType: .video).first
        let squareSize = try await videoTrack?.load(.naturalSize)
        let fps = try await videoTrack?.load(.nominalFrameRate)
        let length = try await item.asset.load(.duration).seconds
        try check(squareSize == preset.size && fps == 30 && abs(length - 4.8) <= 0.05, "Square preset resolution, frame rate and runtime are valid")

        let levels: [Double]
        do { levels = try await measureMix(destination) }
        catch { throw FlowFailure(description: "Read exported soundtrack levels: \(error)") }
        let (beforeMusic, fadeIn, full, ducked, release, fadeOut) = (levels[0], levels[1], levels[2], levels[3], levels[4], levels[5])
        try check(beforeMusic < -55 && fadeIn < full - 4 && ducked < full - 8
                  && abs(full - release) < 3 && fadeOut < full - 9,
                  "Rendered audio follows trim, level, ducking and fade settings. Measured dBFS: \(levels)")

        let squareFrames = AVAssetImageGenerator(asset: item.asset)
        squareFrames.requestedTimeToleranceBefore = .zero
        squareFrames.requestedTimeToleranceAfter = .zero
        let heicColor = try await pixelColor(squareFrames, time: 0.5)
        let rotatedCenter = try await pixelColor(squareFrames, time: 2.8)
        let rotatedEdge = try await pixelColor(squareFrames, time: 2.8, x: 0.14)
        let vfrColor = try await pixelColor(squareFrames, time: 4.2)
        try check([heicColor, rotatedCenter, rotatedEdge, vfrColor] == ["orange", "blue", "dark", "magenta"],
                  "Decoded square preview keeps HEIC color, rotation and silent VFR frames in order")

        let landscape: RenderedReel
        do {
            landscape = try await assembler.render([photo, video(rotated), video(variable)], openingHook: "Wide reel",
                                                    preset: .landscape, previewDirectory: previewRoot)
        } catch { throw FlowFailure(description: "Render silent landscape: \(error)") }
        defer { landscape.removePreview() }
        let landscapeVideo = AVURLAsset(url: landscape.file)
        let wideTrack = try await landscapeVideo.loadTracks(withMediaType: .video).first
        let wideSize = try await wideTrack?.load(.naturalSize)
        let wideAudio = try await landscapeVideo.loadTracks(withMediaType: .audio)
        try check(wideSize == ReelExportPreset.landscape.size && wideAudio.isEmpty,
                  "Landscape preset handles a silent mixed-media reel")
        try await verifyExportCancellation(assembler, root: root, previews: previewRoot, inputs: inputs, completed: square)
        print("PASS  Local soundtrack mix, ducking and fades, square and landscape presets, exact preview parity, HEIC/rotation/VFR, and cancellation cleanup")
    }

    private static func measureMix(_ url: URL) async throws -> [Double] {
        var levels: [Double] = []
        for (start, duration) in [(0.04, 0.09), (0.25, 0.09), (0.78, 0.18), (1.58, 0.22), (2.88, 0.22), (4.66, 0.10)] {
            let range = ShotTimeRange(start: start, duration: duration, moment: start)
            let level = try await ReelAudioAnalysis.level(url, range: range)
            levels.append(level?.rms ?? -120)
        }
        return levels
    }

    private static func verifyExportCancellation(_ assembler: ReelAssembler, root: URL, previews: URL,
                                                 inputs: [ReelInput], completed: RenderedReel) async throws {
        let files = FileManager.default
        let before = Set(try files.contentsOfDirectory(atPath: previews.path))
        let renderGate = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        let rendering = Task {
            defer { renderGate.continuation.finish() }
            return try await assembler.render(inputs + inputs, previewDirectory: previews) { update in
                if update.fraction > 0.30 && update.fraction < 1 {
                    renderGate.continuation.yield(())
                    try? await Task.sleep(for: .milliseconds(100))
                }
            }
        }
        for await _ in renderGate.stream { rendering.cancel(); break }
        do {
            let unexpected = try await rendering.value
            unexpected.removePreview()
            throw FlowFailure(description: "Expected to cancel during reel encoding")
        } catch is CancellationError {}
        let after = Set(try files.contentsOfDirectory(atPath: previews.path))
        try check(before == after, "Canceled render cleans up its working directory")

        let destination = root.appendingPathComponent("Canceled Save.mp4")
        let saveGate = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        let saving = Task {
            defer { saveGate.continuation.finish() }
            try await assembler.save(completed, to: destination) { progress in
                if progress > 0 && progress < 1 {
                    saveGate.continuation.yield(())
                    try? await Task.sleep(for: .milliseconds(100))
                }
            }
        }
        for await _ in saveGate.stream { saving.cancel(); break }
        do {
            try await saving.value
            throw FlowFailure(description: "Expected to cancel before publishing the saved reel")
        } catch is CancellationError {}
        let stages = try files.contentsOfDirectory(atPath: root.path).filter { $0.hasPrefix(".PhotoIntelligence-") }
        try check(!files.fileExists(atPath: destination.path) && stages.isEmpty && files.fileExists(atPath: completed.file.path),
                  "Canceled export cleans up partial files and keeps the playable preview for retry")
        try await assembler.save(completed, to: destination)
        try check(files.fileExists(atPath: destination.path), "The preview can be saved again after cancellation")
    }
}
