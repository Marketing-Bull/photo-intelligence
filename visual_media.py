"""Read small analysis frames from local media without writing image files."""

import math
from dataclasses import dataclass
from functools import lru_cache
from collections import Counter
from pathlib import Path
import shutil
import subprocess

import Quartz as q
from Foundation import NSData, NSMutableData, NSURL

MOTION_THRESHOLD = 0.006

@dataclass(frozen=True)
class ShotSpan:
    start: float
    end: float
    motion: float


@dataclass
class Frame:
    time: float | None
    image: object
    fingerprint: tuple
    span: ShotSpan | None = None


def visual_signals(frame, record=None):
    size = 32
    canvas, data = context(size, size)
    q.CGContextDrawImage(canvas, ((0, 0), (size, size)), frame.image)
    pixels = list(zip(data[0::4], data[1::4], data[2::4]))
    gray = [(r * 3 + g * 6 + b) / 10 for r, g, b in pixels]
    brightness = sum(gray) / len(gray)
    width, height = q.CGImageGetWidth(frame.image), q.CGImageGetHeight(frame.image)
    crop_start = (1 - min(1, (height * 9 / 16) / width)) / 2
    total_edge = outer_edge = 0
    for y in range(1, size):
        for x in range(1, size):
            index = y * size + x
            edge = abs(gray[index] - gray[index - 1]) + abs(gray[index] - gray[index - size])
            total_edge += edge
            if x / size < crop_start or x / size > 1 - crop_start:
                outer_edge += edge
    detail = total_edge / (2 * (size - 1) ** 2)
    curvature = sum(abs(4 * gray[i] - gray[i - 1] - gray[i + 1] - gray[i - size] - gray[i + size])
                    for y in range(1, size - 1) for x in range(1, size - 1) for i in (y * size + x,))
    means = [sum(channel) / len(channel) for channel in zip(*pixels)]
    spread = sum(abs(value - mean) for pixel in pixels for value, mean in zip(pixel, means)) / (3 * len(pixels))
    bins = Counter(tuple(value // 24 for value in pixel) for pixel in pixels)
    flat = sum(count for _, count in bins.most_common(3)) / len(pixels)
    return {
        "width": (record or {}).get("pixelWidth"),
        "height": (record or {}).get("pixelHeight"),
        "exposure": "low" if brightness < 38 else "high" if brightness > 218 else "balanced",
        "detail": round(detail, 2),
        "edgeSharpness": round(curvature / total_edge, 3) if detail >= 1.5 else None,
        "blank": spread < 3.5,
        "limitedContext": flat >= 0.94 and detail < 8,
        "motion": round(frame.span.motion, 3) if frame.span else None,
        "cropRisk": crop_start > 0.12 and detail >= 3 and outer_edge / max(1, total_edge) >= 0.55,
    }


def executable(name):
    candidates = (shutil.which(name), f"/opt/homebrew/bin/{name}", f"/usr/local/bin/{name}")
    return next((p for p in candidates if p and Path(p).is_file()), None)


def run_binary(command, timeout=12):
    try:
        return subprocess.run(command, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                              stderr=subprocess.DEVNULL, timeout=timeout, check=True).stdout
    except (OSError, subprocess.SubprocessError):
        return None


def read_photo(path):
    source = q.CGImageSourceCreateWithURL(NSURL.fileURLWithPath_(path), None)
    if source is None:
        return None
    return q.CGImageSourceCreateThumbnailAtIndex(source, 0, {
        q.kCGImageSourceCreateThumbnailFromImageAlways: True,
        q.kCGImageSourceCreateThumbnailWithTransform: True,
        q.kCGImageSourceThumbnailMaxPixelSize: 480,
    })


def context(width, height):
    data = bytearray(width * height * 4)
    canvas = q.CGBitmapContextCreate(data, width, height, 8, width * 4,
                                    q.CGColorSpaceCreateDeviceRGB(), q.kCGImageAlphaPremultipliedLast)
    return canvas, data


def fingerprint(image):
    canvas, data = context(9, 8)
    q.CGContextDrawImage(canvas, ((0, 0), (9, 8)), image)
    rgb = [tuple(data[index:index+3]) for index in range(0, len(data), 4)]
    values = [r * 3 + g * 6 + b for r, g, b in rgb]
    bits = sum((values[y * 9 + x] > values[y * 9 + x + 1]) << (y * 8 + x)
               for y in range(8) for x in range(8))
    color = tuple(sum(pixel[c] for pixel in rgb) // len(rgb) for c in range(3))
    return bits, color


def resembles(left, right):
    a, ac = left
    b, bc = right
    return (a ^ b).bit_count() <= 6 and sum(abs(x - y) for x, y in zip(ac, bc)) <= 30


def scene_delta(left, right):
    distances = [abs(left[i] - right[i]) + abs(left[i + 1] - right[i + 1]) + abs(left[i + 2] - right[i + 2])
                 for i in range(0, len(left), 3)]
    return sum(distances) / (len(distances) * 765), sum(value >= 90 for value in distances) / len(distances)


def scene_motion(left, right):
    # Offset the average color change so a whole-frame fade does not appear to move objects.
    channels = zip(zip(left[0::3], right[0::3]), zip(left[1::3], right[1::3]), zip(left[2::3], right[2::3]))
    differences = [[after - before for before, after in pixel] for pixel in channels]
    offset = [sum(channel) / len(channel) for channel in zip(*differences)]
    return sum(abs(value - average) for pixel in differences for value, average in zip(pixel, offset)) / (
        len(differences) * 765
    )


def scene_spans(path, duration, ffmpeg, cancelled=None):
    # Limit the amount decoded on long originals. The sparse seek path remains available.
    if duration > 120 or duration < 0.5 or (cancelled and cancelled()):
        return []
    try:
        stat = Path(path).stat()
    except OSError:
        return []
    spans = scan_scenes(str(path), duration, ffmpeg, (stat.st_size, stat.st_mtime_ns))
    return [] if cancelled and cancelled() else spans


@lru_cache(maxsize=32)
def scan_scenes(path, duration, ffmpeg, revision):
    """Cache timing and motion measurements in memory for one unchanged file."""
    width, height = 48, 32
    size = width * height * 3
    rate = min(6, 300 / duration)
    payload = run_binary([ffmpeg, "-v", "error", "-nostdin", "-i", path, "-map", "0:v:0",
                          "-filter_threads", "1", "-vf", f"fps={rate:.6f}:round=up,scale={width}:{height},format=rgb24",
                          "-frames:v", "301", "-f", "rawvideo", "-pix_fmt", "rgb24", "pipe:1"])
    if not payload:
        return ()
    frames = [payload[offset:offset + size] for offset in range(0, len(payload) - size + 1, size)]
    if len(frames) < 3:
        return ()
    differences = [scene_delta(left, right) for left, right in zip(frames, frames[1:])]
    boundaries = [0]
    for i in range(1, len(differences) - 1):
        jump, coverage = differences[i]
        neighbors = max(differences[i - 1][0], differences[i + 1][0])
        # A cut changes much of the frame at once and persists on both sides.
        if jump >= 0.15 and coverage >= 0.55 and jump >= 2.4 * max(0.025, neighbors):
            if (i + 1 - boundaries[-1]) / rate >= 0.35 and duration - (i + 1) / rate >= 0.25:
                boundaries.append(i + 1)
    stops = zip(boundaries, boundaries[1:] + [len(frames)])
    spans = []
    for first, stop in stops:
        motion = sorted(scene_motion(frames[index], frames[index + 1]) for index in range(first, stop - 1))
        midpoint = motion[len(motion) // 2] if motion else 0.0
        end = min(duration, stop / rate) if stop < len(frames) else duration
        spans.append(ShotSpan(first / rate, end, midpoint))
    return tuple(spans)


def representative_times(spans, *, indexing, preferred):
    if indexing:
        # Keep a center and an optional later view of a longer, changing shot.
        ranks = [spans[round(i * (len(spans) - 1) / 17)] for i in range(18)] if len(spans) > 18 else spans
        centers = [(span.start + span.end) / 2 for span in ranks]
        alternates = [span.start + (span.end - span.start) * 0.75 for span in ranks
                      if span.end - span.start >= 4 and span.motion >= MOTION_THRESHOLD]
        return sorted(centers + alternates[:18 - len(centers)])
    # Present at most three samples. Spread them across the detected scenes.
    if len(spans) > 3:
        spans = [spans[0], spans[len(spans) // 2], spans[-1]]
    times = list(preferred[:1])
    for span in spans:
        center = (span.start + span.end) / 2
        if not any(span.start <= moment < span.end for moment in times):
            times.append(center)
    if len(times) == 1 and spans and spans[0].motion >= MOTION_THRESHOLD:
        span = spans[0]
        times.extend(span.start + fraction * (span.end - span.start) for fraction in (0.22, 0.78))
    return times[:3]


def jpeg(image):
    output = NSMutableData.data()
    destination = q.CGImageDestinationCreateWithData(output, "public.jpeg", 1, None)
    q.CGImageDestinationAddImage(destination, image, {q.kCGImageDestinationLossyCompressionQuality: 0.81})
    if not q.CGImageDestinationFinalize(destination):
        raise ValueError("A visual analysis sample could not be encoded.")
    return bytes(output)


def samples(record, source, ffmpeg, ffprobe, *, indexing=False, preferred=(), strict=False, anchor=None, cancelled=None):
    if record["kind"] == "photo":
        for path in source["images"]:
            image = read_photo(path)
            if image is not None:
                return [Frame(None, image, fingerprint(image))], None
        return [], None

    path = source["video"]
    if not (path and ffmpeg and ffprobe):
        return [], None
    value = run_binary([ffprobe, "-v", "error", "-select_streams", "v:0",
                        "-show_entries", "stream=duration:format=duration",
                        "-of", "default=nw=1:nk=1", path])
    try:
        duration = next(float(line) for line in (value or b"").splitlines()
                        if line not in (b"N/A", b"") and float(line) > 0)
    except (StopIteration, ValueError):
        return [], None
    if not math.isfinite(duration):
        return [], None
    # Spread the samples across the entire clip, including longer originals.
    last = max(0.0, duration - min(0.06, duration / 4))
    spans = scene_spans(path, duration, ffmpeg, cancelled)
    if anchor is not None:
        span = next((span for span in spans if span.start <= anchor < span.end), ShotSpan(0, duration, 0))
        pad = min(0.06, (span.end - span.start) / 4)
        low, high = span.start + pad, min(last, span.end - pad)
        times = [max(low, min(high, anchor + offset)) for offset in (-0.65, 0, 0.65)]
    elif spans and not (strict and preferred):
        times = representative_times(spans, indexing=indexing, preferred=preferred)
    elif indexing:
        count = min(18, max(2, math.ceil(duration / 4)))
        times = [last * (i + 0.5) / count for i in range(count)]
    else:
        regular = [last * fraction for fraction in (0.12, 0.5, 0.88)]
        times = preferred[:3] if strict and preferred else (*preferred[:1], *regular)[:3]
    frames = []
    for time in sorted({round(max(0, min(last, time)), 3) for time in times}):
        if cancelled and cancelled():
            return [], duration
        data = run_binary([ffmpeg, "-v", "error", "-nostdin", "-ss", str(time), "-i", path,
                           "-map", "0:v:0", "-frames:v", "1", "-filter_threads", "1",
                           "-vf", "scale=400:400:force_original_aspect_ratio=decrease",
                           "-f", "image2pipe", "-c:v", "mjpeg", "pipe:1"])
        if not data:
            continue
        source = q.CGImageSourceCreateWithData(NSData.dataWithBytes_length_(data, len(data)), None)
        image = q.CGImageSourceCreateImageAtIndex(source, 0, None) if source else None
        if image is not None:
            span = next((span for span in spans if span.start <= time < span.end), None)
            frames.append(Frame(time, image, fingerprint(image), span))
    return frames, duration
