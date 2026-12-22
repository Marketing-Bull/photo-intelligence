import AVFoundation
import Foundation
import Speech

enum ReelAudioAnalysis {
    struct Level: Sendable {
        let rms: Double
        let peak: Double
        let nearFullScale: Double

        var label: String {
            if nearFullScale >= 0.002 { return "Possible clipping" }
            if peak <= -65 { return "Silent" }
            if rms < -32 { return "Quiet" }
            return "Audio present"
        }
    }

    static func level(_ url: URL, range: ShotTimeRange?) async throws -> Level? {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .audio).first else { return nil }
        let trackRange = try await track.load(.timeRange)
        let offset = try await asset.loadTracks(withMediaType: .video).first?.load(.timeRange).start ?? .zero
        let start = range.map { offset + CMTime(seconds: $0.start, preferredTimescale: 600) } ?? trackRange.start
        let duration = CMTime(seconds: min(30, range?.duration ?? trackRange.duration.seconds), preferredTimescale: 600)
        let section = trackRange.intersection(CMTimeRange(start: start, duration: duration))
        guard section.isValid, section.duration > .zero else { return nil }

        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ])
        guard reader.canAdd(output) else { throw AnalysisError.audioUnreadable }
        output.alwaysCopiesSampleData = false
        reader.timeRange = section
        reader.add(output)
        guard reader.startReading() else { throw reader.error ?? AnalysisError.audioUnreadable }
        defer { if reader.status == .reading { reader.cancelReading() } }

        var squareSum = 0.0
        var peak = 0.0
        var count = 0
        var nearFullScale = 0
        while let buffer = output.copyNextSampleBuffer() {
            try Task.checkCancellation()
            guard let data = CMSampleBufferGetDataBuffer(buffer) else { continue }
            let sampleCount = CMBlockBufferGetDataLength(data) / MemoryLayout<Int16>.stride
            guard sampleCount > 0 else { continue }
            var samples = [Int16](repeating: 0, count: sampleCount)
            let result = samples.withUnsafeMutableBytes { destination in
                CMBlockBufferCopyDataBytes(data, atOffset: 0, dataLength: destination.count,
                                           destination: destination.baseAddress!)
            }
            guard result == kCMBlockBufferNoErr else { throw AnalysisError.audioUnreadable }
            for sample in samples {
                let amplitude = abs(Double(sample) / 32_768)
                peak = max(peak, amplitude)
                squareSum += amplitude * amplitude
                if amplitude >= 0.99 { nearFullScale += 1 }
            }
            count += sampleCount
        }
        if reader.status == .failed { throw reader.error ?? AnalysisError.audioUnreadable }
        guard count > 0 else { return nil }
        return Level(rms: decibels(sqrt(squareSum / Double(count))), peak: decibels(peak),
                     nearFullScale: Double(nearFullScale) / Double(count))
    }

    private static func decibels(_ amplitude: Double) -> Double { 20 * log10(max(0.000_001, amplitude)) }

    static func transcribe(_ url: URL, locale: Locale) async throws -> [SpeechQuote] {
        guard #available(macOS 27, *), SpeechTranscriber.isAvailable else { throw AnalysisError.speechUnavailable }
        guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: locale) else {
            throw AnalysisError.unsupportedLanguage
        }
        let module = SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [],
                                       attributeOptions: [.audioTimeRange])
        guard await AssetInventory.status(forModules: [module]) == .installed else {
            throw AnalysisError.modelUnavailable(locale.localizedString(forIdentifier: locale.identifier) ?? locale.identifier)
        }
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .audio).first else { return [] }
        let audioStart = try await track.load(.timeRange).start.seconds
        let videoStart = try await asset.loadTracks(withMediaType: .video).first?.load(.timeRange).start.seconds ?? 0
        let input = try await AssetInputSequenceProvider.provider(from: asset, track: track, compatibleWith: [module])
        let analyzer = SpeechAnalyzer(modules: [module])
        return try await withTaskCancellationHandler {
            async let quotes = collect(module, offset: audioStart - videoStart)
            do {
                _ = try await analyzer.analyzeSequence(input.analyzerInputs)
                try await analyzer.finalizeAndFinishThroughEndOfInput()
                return try await quotes
            } catch {
                await analyzer.cancelAndFinishNow()
                throw error
            }
        } onCancel: {
            Task { await analyzer.cancelAndFinishNow() }
        }
    }

    @available(macOS 27, *)
    private static func collect(_ module: SpeechTranscriber, offset: Double) async throws -> [SpeechQuote] {
        var quotes: [SpeechQuote] = []
        for try await result in module.results where result.isFinal {
            if !result.text.runs.contains(where: { $0.audioTimeRange != nil }) {
                let copy = String(result.text.characters).trimmingCharacters(in: .whitespacesAndNewlines)
                let start = max(0, result.range.start.seconds + offset)
                let end = result.range.end.seconds + offset
                if start.isFinite, end.isFinite, end > start, !copy.isEmpty {
                    quotes.append(SpeechQuote(text: copy, start: start, end: end))
                }
                continue
            }
            var text = ""
            var start: Double?
            var end = 0.0
            func appendQuote() {
                let copy = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if let start, start.isFinite, end.isFinite, end > max(0, start), !copy.isEmpty {
                    quotes.append(SpeechQuote(text: copy, start: max(0, start), end: end))
                }
                text = ""
                start = nil
            }
            for run in result.text.runs {
                let copy = String(result.text[run.range].characters)
                if let time = run.audioTimeRange {
                    let next = time.start.seconds + offset
                    if start != nil && (next - end > 0.50 || text.count >= 70) { appendQuote() }
                    if start == nil { start = next }
                    end = time.end.seconds + offset
                }
                text += copy
                if copy.last.map({ ".!?。！？".contains($0) }) == true { appendQuote() }
            }
            appendQuote()
        }
        return quotes.sorted { $0.start < $1.start }
    }

    enum AnalysisError: LocalizedError {
        case audioUnreadable, speechUnavailable, unsupportedLanguage, modelUnavailable(String)

        var errorDescription: String? {
            switch self {
            case .audioUnreadable: "Could not read the audio in this clip."
            case .speechUnavailable: "On-device transcription needs a Mac that supports Apple Speech on macOS 27 or later."
            case .unsupportedLanguage: "Apple Speech does not support this language on this Mac."
            case .modelUnavailable(let language): "The on-device Apple Speech model for \(language) is unavailable."
            }
        }
    }
}
