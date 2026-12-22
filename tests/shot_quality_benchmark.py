"""Run shot-quality and reel-selection probes on synthetic media."""

import argparse
from contextlib import closing
from hashlib import sha256
import json
from pathlib import Path
from subprocess import run
import sys
from tempfile import TemporaryDirectory
from time import monotonic
from types import SimpleNamespace

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

from content_ideas import Candidate, Observation, analyze, strongest
from local_vision import AppleVision, OllamaVision
from moment_index import MomentIndex, Scope, media_signature
from photo_intelligence import cli_find
from shot_analysis import analyze_shot
from visual_media import MOTION_THRESHOLD, executable, samples, scene_spans, visual_signals


WIDTH, HEIGHT, RATE = 160, 90, 12


def canvas(background, rectangles=()):
    data = bytearray(bytes(background) * WIDTH * HEIGHT)
    for x, y, w, h, color in rectangles:
        for line in range(y, y + h):
            start = (line * WIDTH + x) * 3
            data[start:start + w * 3] = bytes(color) * w
    return bytes(data)


def build_fixtures(root, ffmpeg):
    def write(name, frames, photo=False):
        path = root / name
        run([ffmpeg, "-v", "error", "-f", "rawvideo", "-pix_fmt", "rgb24",
             "-s", f"{WIDTH}x{HEIGHT}", "-r", str(RATE), "-i", "pipe:0",
             *(["-frames:v", "1"] if photo else ["-c:v", "libx264", "-pix_fmt", "yuv420p"]), str(path)],
            input=b"".join(frames), check=True)
        return path

    red = canvas((170, 28, 22), [(20, 25, 25, 34, (250, 250, 235))])
    blue = canvas((25, 40, 188), [(105, 25, 25, 34, (245, 245, 90))])
    dark = canvas((1, 5, 10))
    flash = canvas((250, 250, 250))
    fade = [canvas((int(170 - 145 * i / 47), 32, int(22 + 166 * i / 47))) for i in range(48)]
    motion = [canvas((36, 71, 92), [(15 + 2 * i, 32, 26, 29, (245, 150, 40))]) for i in range(48)]
    edge = canvas((118, 118, 105), [(126, y, 27, 4, (245, 245, 240)) for y in range(4, 87, 8)])
    paths = {
        "plain": write("plain.jpg", [dark], photo=True),
        "edge": write("edge.jpg", [edge], photo=True),
        "cut": write("cut.mp4", [red] * 24 + [blue] * 24),
        "motion": write("motion.mp4", motion),
        "flash": write("flash.mp4", [red] * 24 + [flash] * 2 + [red] * 22),
        "fade": write("fade.mp4", fade),
    }
    blurred = root / "soft-edge.jpg"
    run([ffmpeg, "-v", "error", "-i", str(paths["edge"]), "-vf", "gblur=sigma=2.8",
         "-frames:v", "1", str(blurred)], check=True)
    paths["softEdge"] = blurred
    return paths


def record(name, path):
    return {"id": name, "title": name, "filename": path.name, "kind": "video" if path.suffix == ".mp4" else "photo",
            "date": "2026-02-02", "modified": "fixture", "labels": [], "keywords": [], "people": [],
            "places": [], "context": [], "albums": [], "albumIDs": [], "favorite": False,
            "pixelWidth": WIDTH, "pixelHeight": HEIGHT, "orientation": "landscape"}


def sources(path):
    return {"video": str(path) if path.suffix == ".mp4" else None,
            "images": [] if path.suffix == ".mp4" else [str(path)], "availability": "localFile"}


class ScriptedVision:
    calls = 0

    def chat(self, system, user, schema, images, *, tokens):
        self.calls += 1
        assert images and all(image[:2] == b"\xff\xd8" for image in images)
        return {"description": "A colored rectangle against a plain background.", "tags": ["colored rectangle"],
                "visible_action": "", "role_evidence": "Perhaps a visible reveal.", "role_confidence": 5,
                "category_confidence": 5, "roles": ["payoff"], "categories": ["screens-and-text"]}


def check_pipeline(paths, tools, base):
    ffmpeg, _ = tools
    cuts = scene_spans(paths["cut"], 4, ffmpeg)
    assert len(cuts) == 2 and abs(cuts[1].start - 2.0) < 0.24, cuts
    for name in ("motion", "flash", "fade"):
        assert len(scene_spans(paths[name], 4, ffmpeg)) == 1, name
    assert scene_spans(paths["motion"], 4, ffmpeg)[0].motion >= MOTION_THRESHOLD
    assert scene_spans(paths["fade"], 4, ffmpeg)[0].motion < MOTION_THRESHOLD
    model = ScriptedVision()
    path = paths["plain"]
    item = record("plain", path)
    plain = analyze_shot(model, item, sources(path), -1, media_signature(item, sources(path)), tools, lambda: False)
    assert not (plain["roles"] or plain["categories"] or model.calls)
    frames, _ = samples(item, sources(path), *tools)
    assert not analyze(model, [Candidate(1, item, frames, None, "localFile")], "")
    assert model.calls == 0

    path = paths["cut"]
    item = record("cut", path)
    window, _ = samples(item, sources(path), *tools, anchor=1.95)
    assert window and all(frame.time < cuts[0].end for frame in window)
    anchor, duration = samples(item, sources(path), *tools, preferred=[2.08], strict=True)
    picked = Observation(Candidate(1, item, anchor, duration, "localFile"), 0, "A yellow rectangle.", 8, 8, 8)
    chosen = picked.range(3.5)
    assert chosen["start"] >= cuts[1].start and chosen["start"] + chosen["duration"] <= 4.01, chosen
    labels = analyze_shot(model, item, sources(path), 2080, media_signature(item, sources(path)), tools, lambda: False)
    assert labels["needsReview"] and not (labels["roles"] or labels["categories"])
    assert "rectangle" in labels["description"]
    frames, _ = samples(record("edge", paths["edge"]), sources(paths["edge"]), *tools)
    assert visual_signals(frames[0])["cropRisk"]
    soft, _ = samples(record("softEdge", paths["softEdge"]), sources(paths["softEdge"]), *tools)
    assert visual_signals(soft[0])["edgeSharpness"] < visual_signals(frames[0])["edgeSharpness"]
    assert plain["technical"]["exposure"] == "low"

    duplicate = Observation(Candidate(2, {"kind": "photo"}, anchor, None, "localFile"), 0,
                            picked.visible, 7, 7, 7)
    assert strongest([picked, duplicate], True, "shortVideo") == [picked]

    library = base / "Synthetic.photoslibrary"
    directory = base / "index"
    with closing(MomentIndex(library, directory)) as index:
        assert index.index_asset(item, sources(path), tools) == "indexed"
        moments = index.find([item], Scope())["moments"]
        assert len(moments) == 2 and all(moment["technical"] for moment in moments)
        assert all(moment["timeRange"]["duration"] <= 2.1 for moment in moments)
        index.save_annotation(item, moments[0]["tick"], media_signature(item, sources(path)), labels,
                              provider="Fixture model")
        queued = index.find([item], Scope(), review_only=True)["moments"]
        assert queued[0]["annotation"]["effective"]["needsReview"] is True
        with index.db:
            index.db.execute("INSERT INTO moments SELECT asset, tick + 1, duration, orientation, clear, detail, "
                             "labels, description FROM moments WHERE tick=?", (moments[0]["tick"],))
            index.db.execute("INSERT INTO moment_evidence SELECT asset, tick + 1, evidence FROM moment_evidence "
                             "WHERE tick=?", (moments[0]["tick"],))
        assert index.find([item], Scope())["total"] == 3
        assert index.find([item], Scope(), group_similar=True)["total"] == 2
        review = {"description": "Yellow rectangle.", "tags": ["fixture tag"],
                  "roles": ["opener"], "categories": ["art-and-performance"]}
        index.save_annotation(item, moments[0]["tick"], media_signature(item, sources(path)), review, reviewed=True)
    digest = {file: sha256(file.read_bytes()).hexdigest() for file in directory.glob("*.sqlite3")}
    with closing(MomentIndex(library, directory, read_only=True)) as index:
        assert len(index.find([item], Scope())["moments"]) == 3
    args = SimpleNamespace(
        query="", album="Fixture Album", person="Fixture Person", type="video", orientation="landscape",
        from_date="2026-02-01", to_date="2026-02-28", tags="fixture tag", role="opener",
        category="art-and-performance", favorites=True, clear=False, minimum_seconds=0,
        asset_id="cut", library=library, index_directory=directory, moments=True, available_only=True,
        include_paths=False, limit=10,
    )
    item.update(people=["Fixture Person"], albums=["Fixture Album"], albumIDs=["fixture-album"], favorite=True)
    source = SimpleNamespace(uuid="cut", path=str(path), path_edited=None, path_derivatives=[], ismovie=True)
    catalog = SimpleNamespace(records={"cut": item})
    found = cli_find(args, catalog, [source])
    assert found["count"] == 1 and "localSources" not in found["matches"][0]
    args.include_paths = True
    assert cli_find(args, catalog, [source])["matches"][0]["localSources"]["video"] == str(path)
    args.person = "Missing Person"
    assert cli_find(args, catalog, [source])["count"] == 0
    assert all(sha256(file.read_bytes()).hexdigest() == value for file, value in digest.items())
    return {"hardCutSeconds": round(cuts[1].start, 3), "falseCuts": 0,
            "selectedReelRange": chosen, "blankRejected": True, "uncertainLabelDeferred": True,
            "crossMediaDuplicateRejected": True, "cropRiskDetected": True, "blurCueDetected": True,
            "cliFiltersReadOnly": True}


def compare_baseline(path, baseline):
    code = """
import json, sys
from content_ideas import Candidate, Observation
from visual_media import executable, samples
record = {"kind": "video"}
source = {"video": sys.argv[1]}
frames, duration = samples(record, source, executable("ffmpeg"), executable("ffprobe"),
                           preferred=[2.08], strict=True)
observation = Observation(Candidate(1, record, frames, duration, "localFile"), 0, "", 8, 8, 8)
print(json.dumps(observation.range(3.5)))
"""
    result = run([sys.executable, "-c", code, str(path)], cwd=baseline, capture_output=True, text=True, check=True)
    previous = json.loads(result.stdout)
    assert previous["start"] < 2 < previous["start"] + previous["duration"]
    return previous


def compare_providers(paths, tools, providers):
    reports = {}
    for name in providers:
        model = AppleVision() if name == "apple" else OllamaVision()
        results = []
        try:
            model.open()
            if name == "apple" and not model.vision:
                raise ValueError("On-device Apple image inference is unavailable.")
            for case, tick in (("cut", 2700), ("motion", 2100)):
                path = paths[case]
                item = record(case, path)
                start = monotonic()
                try:
                    labels = analyze_shot(model, item, sources(path), tick,
                                          media_signature(item, sources(path)), tools, lambda: False)
                    results.append({"case": case, "seconds": round(monotonic() - start, 2), "labels": labels})
                except (OSError, ValueError) as error:
                    results.append({"case": case, "seconds": round(monotonic() - start, 2), "error": str(error)})
        except (OSError, ValueError) as error:
            results.append({"error": str(error)})
        finally:
            if name == "ollama":
                model.close()
        reports[name] = results
    return reports


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--provider", action="append", choices=("apple", "ollama"), default=[])
    parser.add_argument("--output", type=Path)
    parser.add_argument("--baseline-resources", type=Path, help="0.8.10 worker resource directory")
    args = parser.parse_args()
    tools = (executable("ffmpeg"), executable("ffprobe"))
    if not all(tools):
        parser.error("FFmpeg and FFprobe are required")
    with TemporaryDirectory() as directory:
        base = Path(directory)
        fixtures = build_fixtures(base, tools[0])
        originals = {path: sha256(path.read_bytes()).hexdigest() for path in fixtures.values()}
        report = {"deterministic": check_pipeline(fixtures, tools, base)}
        if args.baseline_resources:
            report["baselineReelRange"] = compare_baseline(fixtures["cut"], args.baseline_resources.resolve())
        if args.provider:
            report["providers"] = compare_providers(fixtures, tools, args.provider)
        assert all(sha256(path.read_bytes()).hexdigest() == digest for path, digest in originals.items())
    result = json.dumps(report, indent=2)
    if args.output:
        args.output.write_text(result + "\n")
    print(result)


if __name__ == "__main__":
    main()
