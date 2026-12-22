"""Exercise natural shot retrieval with saved, synthetic queries."""

from contextlib import closing
from datetime import date
from pathlib import Path
from tempfile import TemporaryDirectory
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from corrections import Catalog, CorrectionsStore, apple_person
from moment_index import MomentIndex, Scope, terms
from retrieval import infer_intent, sentence_vector


QUERIES = [
    ("pouring coffee", "coffee"),
    ('"ceramic cup"', "coffee"),
    ("transfer a beverage into a mug", "coffee"),
    ("dog by the ocean", "puppy"),
    ("yoga instructor", "gym"),
    ("handlebar brake", "bicycle"),
]


def fixture_records():
    rows = [
        ("coffee", "A cook pours coffee into a ceramic cup.", ["coffee", "drink"]),
        ("dishes", "A ceramic plate is set beside a plastic cup.", ["ceramic", "cup"]),
        ("puppy", "A puppy is running next to sea waves.", ["puppy", "sea"]),
        ("gym", "A yoga instructor stretches at a gym.", ["yoga", "instructor"]),
        ("bicycle", "A mechanic adjusts the handlebar brake on a bicycle.", ["bicycle", "tools"]),
        ("wreck", "A cook pours coffee while Casey watches.", ["drink", "blurred"]),
    ]
    by_id = {}
    for key, description, labels in rows:
        by_id[key] = {
            "id": key, "kind": "photo", "modified": "test", "date": "2026-06-03", "title": key,
            "filename": key + ".jpg", "description": None, "photoSummary": {"text": description},
            "labels": labels, "keywords": [], "places": [], "context": [], "albums": [], "albumIDs": [],
            "orientation": "landscape", "favorite": key == "coffee",
            "applePeople": [apple_person("Casey Vale", "casey")] if key == "wreck" else [],
            "people": [],
        }
    return by_id


def run(root):
    library = root / "Synthetic.photoslibrary"
    directory = root / "index"
    records = fixture_records()
    corrections = CorrectionsStore(library, directory)
    entries = {
        ("person", "local:ana"): {"name": "Ana Rice", "aliases": ["Ana"]},
        ("target", "coffee:-1"): {"peopleAdd": ["local:ana"], "categoryAdd": ["cooking"],
                                  "review": {"description": "A cook pours coffee into a ceramic cup.",
                                             "tags": ["morning routine"], "roles": ["action"], "categories": []}},
        ("target", "wreck:-1"): {"peopleAdd": ["local:ana"], "categoryAdd": ["cooking"],
                                 "review": {"description": "Coffee with Casey", "tags": ["blurred"],
                                            "roles": ["action"], "categories": []}},
        ("collection", "demo"): {"name": "Breakfast reel", "items": ["coffee:-1"]},
    }
    corrections.write([(kind, key, value) for (kind, key), value in entries.items()])
    catalog = Catalog(records.values(), corrections.snapshot())
    live = []
    for row in records.values():
        translated = catalog.asset_view(row)
        # These fixture summaries stand in for completed local inference.
        translated["photoSummary"] = row["photoSummary"]
        live.append(translated)
    have_embeddings = sentence_vector("An ordinary phrase") is not None
    with closing(MomentIndex(library, directory)) as index:
        scorecard = {"baselineRecallAt3": 0, "retrievalRecallAt3": 0, "baselineEmpty": 0, "retrievalEmpty": 0}
        for query, expected in QUERIES:
            baseline = [row["id"] for row in live if terms(query) <=
                        terms(" ".join(row["labels"] + [row["photoSummary"]["text"]]))]
            current = index.find(live, Scope(), query, catalog=catalog)["moments"]
            actual = [shot["asset"]["id"] for shot in current]
            scorecard["baselineRecallAt3"] += expected in baseline[:3]
            scorecard["retrievalRecallAt3"] += expected in actual[:3]
            scorecard["baselineEmpty"] += not baseline
            scorecard["retrievalEmpty"] += not actual
            if have_embeddings or expected not in ("coffee", "puppy") or query in ('"ceramic cup"', "pouring coffee"):
                assert expected in actual[:3], (query, actual)
        assert scorecard["retrievalRecallAt3"] > scorecard["baselineRecallAt3"]

        text, scope, chips = infer_intent('photos of Ana from June 2026 without Casey Vale without tag "blurred"',
                                          Scope(), catalog, today=date(2026, 12, 12))
        assert {chip["id"].split(":")[0] for chip in chips} == {"kind", "person", "date", "person-exclude", "tag"}
        assert scope.from_date == "2026-06-01" and scope.to_date == "2026-06-30" and scope.person == "local:ana"
        assert index.find(live, scope, text, catalog=catalog)["total"] == 1
        _, unfiltered, _ = infer_intent("photos of Ana without Casey Vale", Scope(), catalog,
                                       ignored=["person-exclude:apple:casey"])
        assert index.find(live, unfiltered, catalog=catalog)["total"] == 2

        hard = Scope.read({"person": "Ana", "category": "Food & Drink", "role": "action",
                           "fromDate": "2026-06-01", "toDate": "2026-06-30", "excludedTags": ["blurred"]})
        filtered = index.find(live, hard, "pouring coffee", catalog=catalog)["moments"]
        assert [shot["asset"]["id"] for shot in filtered] == ["coffee"]
        assert filtered[0]["matchReasons"][0]["source"] == "Reviewed description"
        for field in ("person", "category", "role", "fromDate"):
            conflict = {"person": "Casey Vale", "category": "Animals", "role": "cutaway", "fromDate": "2027-01-01"}
            blocked = Scope.read({field: conflict[field], "excludedTags": ["blurred"]})
            assert index.find(live, blocked, "transfer a beverage into a mug", catalog=catalog)["total"] == 0
        quoted = index.find(live, Scope(), '"ceramic cup"', catalog=catalog)["moments"]
        assert [shot["asset"]["id"] for shot in quoted] == ["coffee"]
        assert index.find(live, Scope.read({"tags": "morning routines"}), "pouring", catalog=catalog)["total"] == 0
        assert index.find(live, Scope.read({"collection": "Breakfast Reel", "favoritesOnly": True}),
                          catalog=catalog)["total"] == 1
        if have_embeddings:
            assert not index.find(live, Scope(), "transfer a beverage into a mug", related=False, catalog=catalog)["total"]
            assert index.find(live, Scope(), "transfer a beverage into a mug", catalog=catalog)["moments"][0][
                "matchReasons"][0]["source"].startswith("Related ")
    return scorecard, have_embeddings


if __name__ == "__main__":
    with TemporaryDirectory() as directory:
        result, embeddings = run(Path(directory))
    print("Apple sentence embeddings:", "available" if embeddings else "unavailable")
    print("Saved queries:", len(QUERIES), result)
