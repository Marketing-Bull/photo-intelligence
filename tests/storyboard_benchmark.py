"""Confirm the reel patterns select supported, distinct stories on a saved evidence fixture."""

from pathlib import Path
import sys
from tempfile import TemporaryDirectory
from types import SimpleNamespace

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from content_ideas import Candidate, Observation
from corrections import Catalog, CorrectionsStore
from story_planner import audit_copy, select_stories, story_context, supported_outcome
from story_templates import BUILTINS, edit_template, estimate_fit, fit_metrics, save_fit
from visual_media import ShotSpan


def observation(number, visible, *, subject="coffee cup", action="", outcome="", contextual=True,
                quality=8, relevance=8, date=None):
    frame = SimpleNamespace(time=2.0, span=ShotSpan(0, 5, 0.02), fingerprint=(
        0x114771D76C11 << number, (number * 28, number * 17, 255 - number * 26)
    ))
    record = {"id": str(number), "kind": "video", "orientation": "portrait", "albumIDs": ["demo"] if contextual else [],
              "albums": ["Coffee practice"] if contextual else [],
              "places": ["Kitchen"] if contextual else [], "date": date or f"2026-02-03T10:{number:02}:00+00:00"}
    return Observation(Candidate(number, record, [frame], 5, "localFile"), 0, visible, quality, 8, relevance,
                       {"motion": 0.02, "blank": False}, subject, action, outcome)


def run():
    before = observation(1, "An empty white coffee cup sits beside a kettle.")
    action = observation(2, "Coffee pours into the white coffee cup from a kettle.", action="pour coffee into the cup")
    after = observation(3, "A filled white coffee cup sits beside a kettle.", outcome="filled coffee cup")
    side = observation(4, "The white coffee cup and kettle are seen from above.")
    unrelated = observation(5, "A cyclist tightens a loose wheel at a repair stand.", subject="bicycle wheel",
                            quality=10, relevance=10, contextual=False, date="2025-12-12T08:20:00+00:00")
    false_result = observation(6, "A coffee cup is visible on a table.",
                               outcome="coffee cup wins national championship")
    assert supported_outcome(after) and not supported_outcome(false_result)
    evidence = [unrelated, before, action, after, side, false_result]
    totals = {}
    for template in ("recap", "howTo", "reveal", "favorites"):
        options = select_stories(evidence, [BUILTINS[template]])
        assert options, template
        _, shots = options[0]
        ids = [item.candidate.number for _, item in shots]
        assert len(set(ids)) == len(ids) and 5 not in ids
        if template == "recap":
            assert ids == sorted(ids)
        if template in ("howTo", "reveal"):
            assert ids[-1] == 3
        if template == "howTo":
            assert ids[1] == 2
        if template == "reveal":
            assert ids[0] != 3
        assert "Same capture day" in story_context(shots)
        totals[template] = {"complete": True, "distinctShots": len(ids), "variations": len(options)}
    assert len(select_stories(evidence, [BUILTINS["favorites"]])) == 2
    assert not select_stories([before, action, unrelated, false_result], [BUILTINS["reveal"]])
    _, locked = select_stories(evidence, [BUILTINS["favorites"]], {"setup": "empty cup beside kettle"},
                               locked={0: 4}, size=3)[0]
    assert locked[0][1].candidate.number == 4
    prior_unlocked = {item.candidate.record["id"] for _, item in locked[1:]}
    _, refreshed = select_stories(evidence, [BUILTINS["favorites"]], locked={0: 4}, size=3,
                                  previous=prior_unlocked)[0]
    assert refreshed[0][1].candidate.number == 4
    assert {item.candidate.record["id"] for _, item in refreshed[1:]} != prior_unlocked
    warnings = audit_copy("Morgan Lane won 12 contests. A filled coffee cup.", after.visible)
    assert any("Morgan Lane" in row for row in warnings) and any("12" in row for row in warnings)

    with TemporaryDirectory() as root:
        path = Path(root)
        store = CorrectionsStore(path / "Synthetic.photoslibrary", path)
        edit_template(store, Catalog([]), {"operation": "templateDuplicate", "key": "howTo", "name": "Brew Steps"})
        catalog = Catalog([], store.snapshot())
        key = next(key for kind, key in catalog.entries if kind == "template")
        edit_template(store, catalog, {"operation": "templateRename", "key": key, "name": "Pour Steps"})
        assert Catalog([], store.snapshot()).entries[("template", key)]["title"] == "Pour Steps"
        for template, result in totals.items():
            save_fit(store, Catalog([], store.snapshot()), {"key": template, "name": template, "rating": 4,
                      "diversity": result["distinctShots"], "complete": True})
        metrics = fit_metrics(Catalog([], store.snapshot()))
        assert len(metrics) == 4 and all(row["rated"] == row["complete"] == 1 and row["fit"] == 4 for row in metrics)
        assert all(row["diversity"] == totals[row["id"]]["distinctShots"] for row in metrics)

    rows = [{"indexed": True, "timeRange": {"duration": 2}, "annotation": {"effective": {"roles": ["opener"]}}}]
    candidates = [before.candidate.record]
    report = estimate_fit([BUILTINS["reveal"]], candidates, {"1": {"moments": rows}}, 1)
    assert report[0]["slots"][-1]["eligible"] == 0 and report[0]["slots"][-1]["pending"] == 1
    assert report[0]["missing"] == 1
    return totals


if __name__ == "__main__":
    print("Saved storyboard cases:", run())
