import AVFoundation
import Foundation

enum ReelAudioMixing {
    struct Clip {
        let parameters: AVAudioMixInputParameters
        let activity: CMTimeRange?
    }

    struct SoundtrackSource {
        let asset: AVURLAsset
        let track: AVAssetTrack
        let range: CMTimeRange
    }

    static func soundtrack(_ url: URL) async throws -> ReelSoundtrack {
        let bookmark = try? url.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
        let setting = ReelSoundtrack(path: url.path, bookmark: bookmark)
        _ = try await source(setting)
        return setting
    }

    static func source(_ setting: ReelSoundtrack) async throws -> SoundtrackSource {
        let reference: URL?
        if let data = setting.bookmark {
            var stale = false
            reference = try? URL(resolvingBookmarkData: data, options: [.withoutUI, .withoutMounting],
                                 relativeTo: nil, bookmarkDataIsStale: &stale)
        } else { reference = nil }
        guard let url = reference.flatMap({ LocalMedia.availableURL($0.path) }) ?? LocalMedia.availableURL(setting.path)
        else { throw ReelError.unavailableSoundtrack(setting.name) }
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .audio).first,
              (try? await asset.load(.isPlayable)) == true else { throw ReelError.unavailableSoundtrack(setting.name) }
        let range = try await track.load(.timeRange)
        guard range.duration.isNumeric, range.duration.seconds >= 0.05 else { throw ReelError.unavailableSoundtrack(setting.name) }
        return SoundtrackSource(asset: asset, track: track, range: range)
    }

    static func addClip(asset: AVURLAsset, source: URL, range: CMTimeRange, shownRange: ShotTimeRange,
                        cursor: CMTime, to composition: AVMutableComposition, mix: ReelMix) async throws -> Clip? {
        let volume = unit(mix.clipVolume)
        guard volume > 0, let track = try await asset.loadTracks(withMediaType: .audio).first else { return nil }
        let actual = range.intersection(try await track.load(.timeRange))
        guard actual.isValid, actual.duration > .zero else { return nil }
        guard let output = composition.addMutableTrack(withMediaType: .audio,
                                                       preferredTrackID: kCMPersistentTrackID_Invalid) else { throw ReelError.renderFailed }
        let destination = CMTimeRange(start: cursor + (actual.start - range.start), duration: actual.duration)
        try output.insertTimeRange(actual, of: track, at: destination.start)
        let parameters = AVMutableAudioMixInputParameters(track: output)
        setRamps(parameters, in: destination, volume: volume, fadeIn: mix.clipFade, fadeOut: mix.clipFade)

        var activity: CMTimeRange?
        if let music = mix.soundtrack, unit(music.volume) > 0, unit(music.ducking) > 0 {
            if let level = try? await ReelAudioAnalysis.level(source, range: shownRange),
               level.rms + 20 * log10(volume) >= -44 { activity = destination }
            try Task.checkCancellation()
        }
        return Clip(parameters: parameters, activity: activity)
    }

    static func addSoundtrack(_ settings: ReelSoundtrack, to composition: AVMutableComposition,
                              duration: CMTime, activity: [CMTimeRange]) async throws -> AVAudioMixInputParameters? {
        let gain = unit(settings.volume)
        if gain == 0 { return nil }
        let source = try await source(settings)
        guard settings.offset.isFinite, settings.start.isFinite, settings.offset >= 0, settings.start >= 0,
              settings.offset < source.range.duration.seconds, settings.start < duration.seconds else { throw ReelError.soundtrackTiming }
        let offset = time(settings.offset), start = time(settings.start)
        let length = min(source.range.duration - offset, duration - start)
        guard length.seconds >= 0.05 else { throw ReelError.soundtrackTiming }
        guard let output = composition.addMutableTrack(withMediaType: .audio,
                                                       preferredTrackID: kCMPersistentTrackID_Invalid) else { throw ReelError.renderFailed }
        // The track references its asset weakly until it is inserted into the composition.
        try withExtendedLifetime(source.asset) {
            try output.insertTimeRange(CMTimeRange(start: source.range.start + offset, duration: length), of: source.track, at: start)
        }
        let parameters = AVMutableAudioMixInputParameters(track: output)
        setRamps(parameters, in: CMTimeRange(start: start, duration: length), volume: gain,
                 fadeIn: settings.fadeIn, fadeOut: settings.fadeOut, ducking: unit(settings.ducking), activity: activity)
        return parameters
    }

    private static func setRamps(_ parameters: AVMutableAudioMixInputParameters, in range: CMTimeRange,
                                 volume: Double, fadeIn: Double, fadeOut: Double, ducking: Double = 0,
                                 activity: [CMTimeRange] = []) {
        let start = range.start.seconds, end = range.end.seconds
        let lead = boundedFade(fadeIn, duration: range.duration.seconds)
        let tail = boundedFade(fadeOut, duration: range.duration.seconds)
        let attack = 0.12, release = 0.24
        var ducks: [CMTimeRange] = []
        if ducking > 0 {
            for active in activity where active.end.seconds + release > start && active.start.seconds - attack < end {
                if let last = ducks.last, active.start.seconds <= last.end.seconds + attack + release {
                    ducks[ducks.count - 1] = last.union(active)
                } else { ducks.append(active) }
            }
        }
        var times = Set([range.start, range.end, time(start + lead), time(end - tail)])
        for duck in ducks {
            for value in [duck.start.seconds - attack, duck.start.seconds, duck.end.seconds, duck.end.seconds + release] {
                times.insert(time(min(end, max(start, value))))
            }
        }
        let boundaries = times.filter { $0 >= range.start && $0 <= range.end }.sorted()
        func value(at position: Double) -> Float {
            let head = lead > 0 ? unit((position - start) / lead) : 1
            let foot = tail > 0 ? unit((end - position) / tail) : 1
            let reduction = ducks.map { active in
                min(unit(1 + (position - active.start.seconds) / attack),
                    unit(1 + (active.end.seconds - position) / release))
            }.max() ?? 0
            return Float(volume * min(head, foot) * (1 - ducking * reduction))
        }
        for (left, right) in zip(boundaries, boundaries.dropFirst()) where left < right {
            parameters.setVolumeRamp(fromStartVolume: value(at: left.seconds), toEndVolume: value(at: right.seconds),
                                      timeRange: CMTimeRange(start: left, end: right))
        }
    }

    private static func boundedFade(_ value: Double, duration: Double) -> Double {
        min(duration / 2, max(0, value.isFinite ? value : 0))
    }

    private static func unit(_ value: Double) -> Double { value.isFinite ? min(1, max(0, value)) : 0 }
    private static func time(_ seconds: Double) -> CMTime { CMTime(seconds: seconds, preferredTimescale: 6_000) }
}
