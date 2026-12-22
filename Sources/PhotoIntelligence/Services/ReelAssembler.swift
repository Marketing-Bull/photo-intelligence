import AVFoundation
import CoreGraphics
import CoreVideo
import Darwin
import Foundation
import CoreText

actor ReelAssembler {
    private static let photoSeconds = 2
    private static let clipSeconds = CMTime(value: 4, timescale: 1)

    private struct TimedCaption {
        let text: String
        let range: CMTimeRange
    }

    func render(
        _ inputs: [ReelInput],
        openingHook: String? = nil,
        titlePlacement: ReelTextPlacement = .upper,
        preset: ReelExportPreset = .vertical,
        mix: ReelMix = ReelMix(),
        previewDirectory: URL? = nil,
        progress: @escaping @Sendable (ReelRenderProgress) async -> Void = { _ in }
    ) async throws -> RenderedReel {
        guard !inputs.isEmpty else { throw ReelError.renderFailed }
        let files = FileManager.default
        let root = previewDirectory ?? files.temporaryDirectory
        let folder = root.appendingPathComponent("PhotoIntelligence-\(UUID().uuidString)")
        try files.createDirectory(at: folder, withIntermediateDirectories: false,
                                  attributes: [.posixPermissions: 0o700])
        var keepPreview = false
        var stillClips: [URL] = []
        defer {
            if keepPreview {
                for url in stillClips { try? files.removeItem(at: url) }
            } else {
                try? files.removeItem(at: folder)
            }
        }

        let composition = AVMutableComposition()
        let layout = AVMutableVideoComposition()
        let canvas = preset.size
        let frameRate = preset.frameRate
        layout.renderSize = canvas
        layout.frameDuration = CMTime(value: 1, timescale: frameRate)
        var instructions: [AVMutableVideoCompositionInstruction] = []
        var durations: [Double] = []
        var captions: [TimedCaption] = []
        var audio: [AVAudioMixInputParameters] = []
        var audioActivity: [CMTimeRange] = []
        var cursor = CMTime.zero

        for (index, input) in inputs.enumerated() {
            try Task.checkCancellation()
            await progress(.init(message: "Preparing shot \(index + 1) of \(inputs.count)…", fraction: 0.22 * Double(index) / Double(inputs.count)))
            let source: URL
            if input.isVideo {
                guard let path = input.sources.video, let url = LocalMedia.availableURL(path) else {
                    throw ReelError.unavailableShot(input.name)
                }
                source = url
            } else {
                guard let image = LocalMedia.decodeImage(input.sources.images, maxPixelSize: 1_920) else {
                    throw ReelError.unavailableShot(input.name)
                }
                source = folder.appendingPathComponent("still-\(index).mov")
                try await encodeStill(image, to: source, seconds: input.holdSeconds, frameRate: frameRate)
                stillClips.append(source)
            }
            let asset = AVURLAsset(url: source)
            guard let track = try await asset.loadTracks(withMediaType: .video).first,
                  let outputTrack = composition.addMutableTrack(
                    withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid
                  ) else { throw ReelError.invalidShot(input.name) }
            let (time, naturalSize, orientation) = try await track.load(.timeRange, .naturalSize, .preferredTransform)
            let oriented = CGRect(origin: .zero, size: naturalSize).applying(orientation).standardized
            guard time.duration.isNumeric, time.duration > .zero,
                  oriented.width.isFinite, oriented.height.isFinite,
                  oriented.width > 0, oriented.height > 0 else { throw ReelError.invalidShot(input.name) }
            let chosen = input.timeRange
            if let chosen {
                guard chosen.start.isFinite, chosen.duration.isFinite, chosen.start >= 0, chosen.duration > 0,
                      chosen.start + chosen.duration <= time.duration.seconds + 0.08
                else { throw ReelError.invalidTrim(input.name) }
            }
            let requested = chosen.map { CMTime(seconds: $0.duration, preferredTimescale: 600) }
                ?? input.holdSeconds.map { CMTime(seconds: $0, preferredTimescale: 600) } ?? Self.clipSeconds
            let duration = min(time.duration, requested)
            guard duration.isNumeric, duration > .zero else { throw ReelError.invalidShot(input.name) }
            let offset = chosen.map { CMTime(seconds: $0.start, preferredTimescale: 600) } ?? .zero
            let start = min(max(.zero, offset), time.duration - duration)
            let range = CMTimeRange(start: time.start + start, duration: duration)
            try outputTrack.insertTimeRange(range, of: track, at: cursor)
            let shown = ShotTimeRange(start: start.seconds, duration: duration.seconds, moment: start.seconds + duration.seconds / 2)
            if let clip = try await ReelAudioMixing.addClip(asset: asset, source: source, range: range, shownRange: shown,
                                                           cursor: cursor, to: composition, mix: mix) {
                audio.append(clip.parameters)
                if let activity = clip.activity { audioActivity.append(activity) }
            }
            let shownRange = CMTimeRange(start: start, duration: duration)
            for caption in input.captions.sorted(by: { $0.start < $1.start }) {
                guard caption.start.isFinite, caption.end.isFinite, caption.end > caption.start else { continue }
                let cue = CMTimeRange(start: CMTime(seconds: caption.start, preferredTimescale: 600),
                                      end: CMTime(seconds: caption.end, preferredTimescale: 600)).intersection(shownRange)
                guard cue.isValid, cue.duration.seconds >= 0.08 else { continue }
                let timing = CMTimeRange(start: cursor + (cue.start - start), duration: cue.duration)
                if let previous = captions.last, previous.range.end > timing.start { continue }
                captions.append(TimedCaption(text: caption.text, range: timing))
            }

            let fitted = (input.crop ?? ReelCrop()).rect(for: oriented.size, in: canvas)
            let transform = orientation
                .concatenating(CGAffineTransform(translationX: -oriented.minX, y: -oriented.minY))
                .concatenating(CGAffineTransform(scaleX: fitted.width / oriented.width,
                                                y: fitted.height / oriented.height))
                .concatenating(CGAffineTransform(translationX: fitted.minX, y: fitted.minY))
            let layer = AVMutableVideoCompositionLayerInstruction(assetTrack: outputTrack)
            layer.setTransform(transform, at: cursor)
            let instruction = AVMutableVideoCompositionInstruction()
            instruction.backgroundColor = CGColor(gray: 0, alpha: 1)
            instruction.timeRange = CMTimeRange(start: cursor, duration: duration)
            instruction.layerInstructions = [layer]
            instructions.append(instruction)
            durations.append(duration.seconds)
            cursor = cursor + duration
        }

        try Task.checkCancellation()
        await progress(.init(message: "Preparing text and audio…", fraction: 0.22))
        if let soundtrack = mix.soundtrack,
           let parameters = try await ReelAudioMixing.addSoundtrack(soundtrack, to: composition, duration: cursor,
                                                                   activity: audioActivity) { audio.append(parameters) }
        if let openingHook, !openingHook.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            // Core Animation post-processing can replace the entire movie with white frames.
            // Keep the title in the same track compositor as the shots.
            let titleURL = folder.appendingPathComponent("title.mov")
            let end = min(cursor, CMTime(seconds: 2.5, preferredTimescale: 600))
            let image = try Self.textCard(openingHook, placement: titlePlacement, preset: preset)
            try await encodeStill(image, to: titleURL, seconds: 2.5, frameRate: frameRate, title: true)
            stillClips.append(titleURL)
            let titleAsset = AVURLAsset(url: titleURL)
            guard let source = try await titleAsset.loadTracks(withMediaType: .video).first,
                  let track = composition.addMutableTrack(withMediaType: .video,
                                                           preferredTrackID: kCMPersistentTrackID_Invalid)
            else { throw ReelError.renderFailed }
            try track.insertTimeRange(CMTimeRange(start: .zero, duration: end), of: source, at: .zero)
            let overlay = AVMutableVideoCompositionLayerInstruction(assetTrack: track)
            let box = titlePlacement.rect(in: canvas)
            overlay.setTransform(CGAffineTransform(translationX: box.minX, y: box.minY), at: .zero)
            let fade = min(end, CMTime(seconds: 0.3, preferredTimescale: 600))
            overlay.setOpacity(0.9, at: .zero)
            overlay.setOpacityRamp(fromStartOpacity: 0.9, toEndOpacity: 0,
                                   timeRange: CMTimeRange(start: end - fade, duration: fade))
            for instruction in instructions where instruction.timeRange.start < end {
                instruction.layerInstructions.insert(overlay, at: 0)
            }
        }
        if !captions.isEmpty {
            guard let track = composition.addMutableTrack(withMediaType: .video,
                                                           preferredTrackID: kCMPersistentTrackID_Invalid)
            else { throw ReelError.renderFailed }
            for (index, cue) in captions.enumerated() {
                try Task.checkCancellation()
                await progress(.init(message: "Preparing caption \(index + 1) of \(captions.count)…",
                                     fraction: 0.22 + 0.08 * Double(index) / Double(captions.count)))
                let url = folder.appendingPathComponent("caption-\(index).mov")
                let image = try Self.textCard(cue.text, placement: .captions, preset: preset)
                try await encodeStill(image, to: url, seconds: cue.range.duration.seconds + 1.0 / Double(frameRate),
                                      frameRate: frameRate, title: true)
                stillClips.append(url)
                let asset = AVURLAsset(url: url)
                guard let source = try await asset.loadTracks(withMediaType: .video).first else { throw ReelError.renderFailed }
                try track.insertTimeRange(CMTimeRange(start: .zero, duration: cue.range.duration), of: source, at: cue.range.start)
            }
            let overlay = AVMutableVideoCompositionLayerInstruction(assetTrack: track)
            let box = ReelTextPlacement.captions.rect(in: canvas)
            overlay.setTransform(CGAffineTransform(translationX: box.minX, y: box.minY), at: .zero)
            overlay.setOpacity(0.94, at: .zero)
            for instruction in instructions where captions.contains(where: {
                $0.range.start < instruction.timeRange.end && instruction.timeRange.start < $0.range.end
            }) {
                instruction.layerInstructions.insert(overlay, at: 0)
            }
        }
        layout.instructions = instructions
        let output = folder.appendingPathComponent("Preview.\(preset.fileExtension)")
        guard let export = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetHighestQuality),
              export.supportedFileTypes.contains(.mp4) else { throw ReelError.renderFailed }
        export.outputURL = output
        export.outputFileType = .mp4
        export.videoComposition = layout
        export.shouldOptimizeForNetworkUse = true
        if !audio.isEmpty {
            let audioMix = AVMutableAudioMix()
            audioMix.inputParameters = audio
            export.audioMix = audioMix
        }
        await progress(.init(message: "Rendering the reel…", fraction: 0.30))
        try Task.checkCancellation()
        let monitor = Task {
            while !Task.isCancelled {
                await progress(.init(message: "Rendering the reel…", fraction: 0.30 + 0.70 * Double(export.progress)))
                do { try await Task.sleep(for: .milliseconds(125)) } catch { return }
            }
        }
        await withTaskCancellationHandler {
            await export.export()
        } onCancel: {
            export.cancelExport()
        }
        monitor.cancel()
        await monitor.value
        try Task.checkCancellation()
        guard export.status == .completed else { throw export.error ?? ReelError.renderFailed }
        keepPreview = true
        await progress(.init(message: "Preview ready", fraction: 1))
        return RenderedReel(file: output, shotDurations: durations, preset: preset)
    }

    private static func fit(_ media: CGSize, into canvas: CGSize) -> CGRect {
        let scale = min(canvas.width / media.width, canvas.height / media.height)
        let width = media.width * scale
        let height = media.height * scale
        return CGRect(x: (canvas.width - width) / 2, y: (canvas.height - height) / 2,
                      width: width, height: height)
    }

    static func textCard(_ text: String, placement: ReelTextPlacement, preset: ReelExportPreset = .vertical) throws -> CGImage {
        let card = placement.rect(in: preset.size)
        let width = max(2, Int(card.width) / 2 * 2), height = max(2, Int(card.height) / 2 * 2)
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                  bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { throw ReelError.renderFailed }
        ctx.setFillColor(CGColor(gray: 0.04, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let clean = text.split(whereSeparator: { $0 == " " || $0 == "\t" }).joined(separator: " ")
        let limit = placement == .captions ? 120 : 140
        let clipped = clean.count > limit ? String(clean.prefix(limit - 1)) + "…" : clean
        let inset = 28.0
        let textWidth = CGFloat(width) - inset * 2
        var alignment = CTTextAlignment.center
        let paragraph = withUnsafePointer(to: &alignment) { pointer in
            var setting = CTParagraphStyleSetting(spec: .alignment, valueSize: MemoryLayout<CTTextAlignment>.size,
                                                  value: pointer)
            return CTParagraphStyleCreate(&setting, 1)
        }
        for size in stride(from: placement == .captions ? 52 : 58, through: 24, by: -2) {
            let copy = NSAttributedString(string: clipped, attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName("HelveticaNeue-Bold" as CFString, CGFloat(size), nil),
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 1, alpha: 1),
                NSAttributedString.Key(kCTParagraphStyleAttributeName as String): paragraph
            ])
            let setter = CTFramesetterCreateWithAttributedString(copy)
            let all = CFRange(location: 0, length: 0)
            let bounds = CTFramesetterSuggestFrameSizeWithConstraints(setter, all, nil,
                                                                       CGSize(width: textWidth, height: 10000), nil)
            let maxHeight = CGFloat(height) - 16
            guard bounds.height <= maxHeight || size == 24 else { continue }
            let textHeight = min(maxHeight, ceil(bounds.height) + 4)
            let box = CGRect(x: inset, y: (CGFloat(height) - textHeight) / 2, width: textWidth, height: textHeight)
            CTFrameDraw(CTFramesetterCreateFrame(setter, all, CGPath(rect: box, transform: nil), nil), ctx)
            break
        }
        guard let image = ctx.makeImage() else { throw ReelError.renderFailed }
        return image
    }

    private func encodeStill(_ image: CGImage, to output: URL, seconds: Double?, frameRate: Int32, title: Bool = false) async throws {
        let width = title ? image.width : max(2, image.width - image.width % 2)
        let height = title ? image.height : max(2, image.height - image.height % 2)
        let writer = try AVAssetWriter(outputURL: output, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferCGImageCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true,
        ])
        guard writer.canAdd(input) else { throw ReelError.renderFailed }
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? ReelError.renderFailed }
        defer { if writer.status == .writing { writer.cancelWriting() } }
        writer.startSession(atSourceTime: .zero)

        var pixels: CVPixelBuffer?
        guard let pool = adaptor.pixelBufferPool,
              CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pixels) == kCVReturnSuccess,
              let pixels else { throw ReelError.renderFailed }
        try draw(image, into: pixels)
        let hold = max(0.5, seconds ?? Double(Self.photoSeconds))
        let count = Int((hold * Double(frameRate)).rounded())
        for frame in 0..<count {
            try Task.checkCancellation()
            while !input.isReadyForMoreMediaData {
                guard writer.status == .writing else { throw writer.error ?? ReelError.renderFailed }
                try await Task.sleep(for: .milliseconds(10))
            }
            let time = CMTime(value: Int64(frame), timescale: frameRate)
            guard adaptor.append(pixels, withPresentationTime: time) else {
                throw writer.error ?? ReelError.renderFailed
            }
        }
        writer.endSession(atSourceTime: CMTime(value: Int64(count), timescale: frameRate))
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? ReelError.renderFailed }
    }

    private func draw(_ image: CGImage, into pixels: CVPixelBuffer) throws {
        guard CVPixelBufferLockBaseAddress(pixels, []) == kCVReturnSuccess else { throw ReelError.renderFailed }
        defer { CVPixelBufferUnlockBaseAddress(pixels, []) }
        guard let context = CGContext(
            data: CVPixelBufferGetBaseAddress(pixels),
            width: CVPixelBufferGetWidth(pixels), height: CVPixelBufferGetHeight(pixels),
            bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(pixels),
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.noneSkipFirst.rawValue
        ) else { throw ReelError.renderFailed }
        let canvas = CGSize(width: context.width, height: context.height)
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        context.fill(CGRect(origin: .zero, size: canvas))
        context.interpolationQuality = .high
        context.draw(image, in: Self.fit(CGSize(width: image.width, height: image.height), into: canvas))
    }

    static func suggestedFilename(in folder: URL, title: String, preset: ReelExportPreset) -> String {
        let allowed = title.components(separatedBy: CharacterSet(charactersIn: "/:\\").union(.controlCharacters))
            .joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
        let title = allowed.isEmpty ? "Photo Intelligence Reel" : String(allowed.prefix(90))
        let base = "\(title) - \(preset.title)"
        var number = 1
        while true {
            let name = number == 1 ? base : "\(base) \(number)"
            let filename = "\(name).\(preset.fileExtension)"
            if !FileManager.default.fileExists(atPath: folder.appendingPathComponent(filename).path) { return filename }
            number += 1
        }
    }

    func save(_ reel: RenderedReel, to destination: URL,
              progress: @Sendable (Double) async -> Void = { _ in }) async throws {
        let parent = destination.deletingLastPathComponent().resolvingSymlinksInPath()
        guard destination.isFileURL,
              !parent.pathComponents.contains(where: { $0.lowercased().hasSuffix(".photoslibrary") }) else {
            throw ReelError.protectedDestination
        }

        let files = FileManager.default
        let output = parent.appendingPathComponent(destination.lastPathComponent)
        guard !files.fileExists(atPath: output.path) else { throw ReelError.destinationExists }
        try Task.checkCancellation()
        let stage = parent.appendingPathComponent(".PhotoIntelligence-\(UUID().uuidString)")
        try files.createDirectory(at: stage, withIntermediateDirectories: false,
                                  attributes: [.posixPermissions: 0o700])
        defer { try? files.removeItem(at: stage) }
        let copy = stage.appendingPathComponent("Reel.\(reel.preset.fileExtension)")
        guard files.createFile(atPath: copy.path, contents: nil, attributes: [.posixPermissions: 0o600]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        let total = try reel.file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard total > 0 else { throw ReelError.renderFailed }
        let input = try FileHandle(forReadingFrom: reel.file)
        defer { try? input.close() }
        let staged = try FileHandle(forWritingTo: copy)
        defer { try? staged.close() }
        var written = 0
        await progress(0)
        while let bytes = try input.read(upToCount: 1_048_576), !bytes.isEmpty {
            try Task.checkCancellation()
            try staged.write(contentsOf: bytes)
            written += bytes.count
            await progress(min(0.99, Double(written) / Double(total)))
        }
        guard written == total else { throw ReelError.renderFailed }
        try staged.synchronize()
        try staged.close()
        try Task.checkCancellation()
        let moved = copy.path.withCString { source in
            output.path.withCString { target in renamex_np(source, target, UInt32(RENAME_EXCL)) }
        }
        if moved != 0 {
            let code = errno
            if code == EEXIST { throw ReelError.destinationExists }
            throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
        }
        await progress(1)
    }
}
