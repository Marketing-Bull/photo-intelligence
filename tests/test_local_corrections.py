"""Test legacy-index compatibility and the read-only CLI against local corrections."""

from contextlib import closing, redirect_stderr, redirect_stdout
from hashlib import sha256
from io import StringIO
import json
from pathlib import Path
import sys
from tempfile import TemporaryDirectory
from types import SimpleNamespace
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

from corrections import Catalog, CorrectionsStore, target_key
from fixture_worker import fixture_assets
from moment_index import MomentIndex, Scope
from photo_intelligence import SearchIndex, main
from shot_quality_benchmark import build_fixtures
from visual_media import executable


def run_case(root):
    library = root / "Synthetic.photoslibrary"
    index_path = root / "existing-index"
    originals = library / "originals"
    originals.mkdir(parents=True)
    fixtures = build_fixtures(root, executable("ffmpeg"))
    (originals / "first.mp4").write_bytes(fixtures["cut"].read_bytes())
    (originals / "still.jpg").write_bytes(fixtures["edge"].read_bytes())
    assets = fixture_assets(library)
    assets[0].person_info = [SimpleNamespace(uuid="first-person", name="  José  Vega  ")]
    assets[2].person_info = [SimpleNamespace(uuid="second-person", name="José Vega")]
    assets = [assets[0], assets[2]]
    baseline = {file: sha256(file.read_bytes()).digest() for file in originals.iterdir()}
    corrections = CorrectionsStore(library, index_path)
    assert not corrections.path.exists()
    with closing(SearchIndex(assets, corrections)) as index, closing(MomentIndex(library, index_path)) as moments:
        record = index.records["first"]
        assert moments.index_asset(record, {"video": assets[0].path}, (executable("ffmpeg"), executable("ffprobe"))) == "indexed"
        shot, sibling = moments.find([record], Scope())["moments"]
        moments.set_tags("first", shot["tick"], ["old scoped tag"])
        signature = moments.shot_signature(record, shot["tick"])
        moments.save_annotation(record, shot["tick"], signature,
                                {"description": "Older review", "tags": ["old review"], "roles": ["opener"],
                                 "categories": ["food-and-drink"]}, reviewed=True)
        # Optional tables from more recent builds may be absent in a saved legacy index.
        with moments.db:
            moments.db.execute("DROP TABLE moment_evidence")
            moments.db.execute("DROP TABLE index_checks")
        raw = list(index.raw_records.values())
    saved = next(index_path.glob("*.sqlite3"))
    before = sha256(saved.read_bytes()).digest()

    def cli(*args):
        with patch("photo_intelligence.load_library", return_value=(assets, {})), patch.object(
            sys, "argv", ["photo_intelligence", "--library", str(library), "--index-directory", str(index_path), *args]
        ), redirect_stdout(StringIO()) as output, redirect_stderr(StringIO()) as error:
            assert main() == 0, error.getvalue()
        return json.loads(output.getvalue())

    catalog = Catalog(raw)
    assert len(catalog.people) == 2
    assert cli("find", "--person", " JOSÉ   VEGA ")["count"] == 2
    assert cli("find", "--person", "apple:second-person")["matches"][0]["id"] == "still"
    catalog.save_person(corrections, {"key": "apple:first-person", "name": "José R. Vega", "aliases": ["Pepe"]})
    assert cli("search", "Pepe")["matches"][0]["id"] == "first"
    catalog = Catalog(raw, corrections.snapshot())
    catalog.save_category(corrections, {"name": "Kitchen Practice", "parent": "cooking"})
    catalog = Catalog(raw, corrections.snapshot())
    custom = next(key for key, item in catalog.categories.items() if item["name"] == "Kitchen Practice")
    keys = [("target", target_key("first", shot["tick"]), catalog.target_update(edit)) for edit in (
        {"field": "category", "value": custom, "mode": "add"},
        {"field": "people", "value": "apple:second-person", "mode": "add"},
        {"field": "setting", "value": "Practice room"},
    )]
    for update in keys:
        corrections.write([update])
    result = cli("find", "--type", "video", "--moments", "--person", "apple:second-person",
                 "--category", "Food & Drink", "--facet", "setting=Practice Room")
    match, = result["matches"]
    assert match["momentID"] == shot["id"] and sibling["id"] != match["momentID"]
    assert any(person["source"] == "shot" for person in match["peopleDetails"])
    assert match["description"] == "Older review" and "old scoped tag" in match["tags"]
    assert cli("find", "--person", "Pepe", "--tags", "old review")["count"] == 1

    Catalog(raw, corrections.snapshot()).save_category(corrections, {"key": custom, "name": "Practice Cooking"})
    assert cli("find", "--category", "Kitchen Practice")["matches"][0]["categoryNames"] == ["Food & Drink", "Practice Cooking"]
    Catalog(raw, corrections.snapshot()).merge_category(corrections, {"key": custom, "value": "plated-food"})
    assert "Plated Food" in cli("find", "--category", "Practice Cooking")["matches"][0]["categoryNames"]
    assert corrections.undo()
    assert "Practice Cooking" in cli("find", "--category", "Practice Cooking")["matches"][0]["categoryNames"]
    filters = cli("filters")
    assert len(filters["peopleDetails"]) == 2

    record = raw[1]
    corrections.write([("summary", "still", {"text": "Decorative orange bands along a gray backdrop.",
                                            "modified": record["modified"], "provider": "Fixture"})], undoable=False)
    assert cli("find", "gray backdrop")["matches"][0]["photoSummary"]["provider"] == "Fixture"
    assert sha256(saved.read_bytes()).digest() == before
    assert all(sha256(path.read_bytes()).digest() == digest for path, digest in baseline.items())


if __name__ == "__main__":
    with TemporaryDirectory() as directory:
        run_case(Path(directory))
    print("PASS  Legacy index + normalized people, duplicate IDs, aliases, scoped edits, rename, merge, undo and CLI summaries")
