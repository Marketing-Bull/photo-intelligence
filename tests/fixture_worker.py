"""Serve fixed, synthetic Photos records through the real local worker."""

import argparse
from datetime import datetime, timezone
import json
from pathlib import Path
import sys
import time
from types import SimpleNamespace

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import local_vision
import moment_index
import photo_intelligence


def fixture_assets(library):
    media = library / "originals"
    album = SimpleNamespace(uuid="demo", title="Demo Album")
    timestamp = datetime(2026, 6, 5, tzinfo=timezone.utc)
    definitions = (
        ("first", "Rehearsal first video", True, media / "first.mp4", []),
        ("second", "Rehearsal second video", True, media / "second.mp4", []),
        ("still", "Rehearsal rehearsal still", False, media / "still.jpg", []),
        ("preview", "Preview-only still", False, None, [library / "resources" / "preview.jpg"]),
        ("poster", "Video with poster only", True, None, [library / "resources" / "preview.jpg"]),
        ("offline", "Offline video", True, None, []),
    )
    return [
        SimpleNamespace(
            uuid=asset_id, title=title, ismovie=video, path=str(path) if path else None, path_edited=None,
            path_derivatives=[str(value) for value in derivatives], original_filename=path.name if path else title,
            date=timestamp, date_modified=timestamp, labels=["theater"], keywords=["rehearsal"],
            search_info=None, album_info=[album], persons=["Fixture Person"] if path else [],
            width=320, height=240, orientation=1, description=None, favorite=asset_id == "first",
        )
        for asset_id, title, video, path, derivatives in definitions
    ]


class FixtureVision:
    provider = "Fixture model"

    def __enter__(self):
        return self

    def __exit__(self, *_):
        pass

    def open(self, progress):
        progress("Fixture analysis is ready")

    def chat(self, system, user, schema, images, *, tokens):
        assert images and all(image.startswith(b"\xff\xd8") for image in images)
        fields = schema.get("properties", {})
        if "items" in fields:
            row, = json.loads(user.split("Records: ")[-1])
            identifier = row["id"]
            return {"items": [{
                "id": identifier, "frame": row["frames"][0]["frame"], "visual_quality": 9,
                "visible": f"A white rectangle is visible against a colored field in view {identifier}.",
                "subject": "white rectangle", "action": "", "outcome": "", "story_value": 9,
                "relevance": 9,
            }]}
        if "hook" in fields:
            hook = "A new look at the white rectangle" if "Use a different colored field" in user else "A white rectangle on a bright background"
            return {"title": "A study in color", "hook": hook,
                    "caption": "Alex Rivera won 20 awards. A sequence of colored fields.",
                    "direction": "Cut between distinct views of the same shape."}
        return {"description": "The frame has a strong color.", "tags": ["color study"],
                "categories": ["art-and-performance"], "roles": ["opener"],
                "visible_action": "", "role_evidence": "The composition has clear shapes.",
                "role_confidence": 8, "category_confidence": 8}


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--library", required=True, type=Path)
    parser.add_argument("--index-directory", required=True, type=Path)
    parser.add_argument("command", choices=["serve"])
    args = parser.parse_args()
    photo_intelligence.load_library = lambda library: (fixture_assets(library), {})
    local_vision.LocalVision = FixtureVision
    original_samples = moment_index.samples

    def slower_samples(*args, **kwargs):
        # Make cancellation and a concurrent lookup deterministic.
        time.sleep(0.25)
        return original_samples(*args, **kwargs)

    moment_index.samples = slower_samples
    return photo_intelligence.serve(args.library, args.index_directory)


if __name__ == "__main__":
    raise SystemExit(main())
