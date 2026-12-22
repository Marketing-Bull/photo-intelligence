"""Reusable reel slots, local template files, and fit estimates."""

from datetime import date
import json
from pathlib import Path
from uuid import uuid4

from corrections import clean_name


BUILTINS = {item["id"]: item for item in json.loads(Path(__file__).with_name("reel_formats.json").read_text())}
ROLES = {"opener", "action", "before", "payoff", "closing", "cutaway", "establishing", "reaction", "transition"}
BEATS = ("setup", "action", "payoff")


def all_templates(catalog):
    return {**BUILTINS, **{key: value for (kind, key), value in catalog.entries.items() if kind == "template"}}


def read_story_options(options):
    if options is None:
        return {}, (), None, ()
    if not isinstance(options, dict):
        raise ValueError("Choose valid story beats.")
    beats, pins, size = options.get("beats", {}), options.get("pinned", []), options.get("size")
    if (not isinstance(beats, dict) or any(key not in BEATS or not isinstance(value, str) or len(value) > 220
                                          for key, value in beats.items())
        or not isinstance(pins, list) or (size is not None and (type(size) is not int or not 1 <= size <= 4))):
        raise ValueError("Choose valid story beats and locked slots.")
    validated = []
    for pin in pins:
        if not isinstance(pin, dict):
            raise ValueError("Choose valid locked footage.")
        position, asset_id, moment = pin.get("position"), pin.get("assetID"), pin.get("moment", 0)
        if (size is None or type(position) is not int or not 0 <= position < size or not isinstance(asset_id, str)
            or type(moment) not in (int, float) or not 0 <= moment < 86_400):
            raise ValueError("Choose valid locked footage.")
        row = {"position": position, "assetID": asset_id, "moment": moment}
        for field in ("visible", "subject", "action", "outcome"):
            value = pin.get(field, "")
            if not isinstance(value, str) or len(value) > 650:
                raise ValueError("Choose valid locked footage.")
            row[field] = value
        validated.append(row)
    if len({row["assetID"] for row in validated}) != len(validated) or len(
        {row["position"] for row in validated}
    ) != len(validated):
        raise ValueError("Each locked position needs a distinct source.")
    previous = options.get("previous", [])
    if not isinstance(previous, list) or any(not isinstance(key, str) for key in previous):
        raise ValueError("Choose valid footage for refresh.")
    return beats, validated, size, previous


def estimate_fit(templates, candidates, sources, total):
    report = []
    for choice in templates:
        slots = []
        possible = []
        required = []
        for slot in choice["slots"]:
            confirmed, potential = set(), set()
            for record in candidates:
                if record["kind"] not in slot["media"] or (slot.get("framing") == "portrait" and
                                                           record["orientation"] != "portrait"):
                    continue
                if slot.get("motion") == "required" and record["kind"] != "video":
                    continue
                for row in sources[record["id"]]["moments"]:
                    tech = row.get("technical") or {}
                    if tech.get("blank"):
                        continue
                    clip = row.get("timeRange")
                    if clip and clip["duration"] < min(0.75, slot["seconds"] / 2):
                        continue
                    if slot.get("motion") == "required" and tech.get("motion") is not None and tech["motion"] < 0.006:
                        continue
                    potential.add(record["id"])
                    evidence = (row["annotation"] or {}).get("effective", {})
                    roles = evidence.get("roles", [])
                    if slot.get("evidence") == "outcome" and "payoff" not in roles:
                        continue
                    if slot.get("evidence") == "action" and not (evidence.get("visibleAction") or "action" in roles):
                        continue
                    if slot.get("motion") == "required" and tech.get("motion") is None:
                        continue
                    if row["indexed"]:
                        confirmed.add(record["id"])
            slots.append({"id": slot["id"], "role": slot["role"], "seconds": slot["seconds"],
                          "optional": slot.get("optional", False), "eligible": len(confirmed),
                          "pending": len(potential - confirmed)})
            possible.append(potential)
            if not slot.get("optional"):
                required.append(potential)
        report.append({"id": choice["id"], "title": choice["title"], "slots": slots,
                       "sample": len(candidates), "scopeCount": total,
                       "missing": max(len(required) - distinct_slot_count(required),
                                      choice["minimum"] - distinct_slot_count(possible), 0)})
    return report


def distinct_slot_count(sources):
    assigned = {}

    def claim(position, seen):
        for source in sources[position] - seen:
            seen.add(source)
            if source not in assigned or claim(assigned[source], seen):
                assigned[source] = position
                return True
        return False

    return sum(claim(position, set()) for position in range(len(sources)))


def validated_template(item, key):
    if not isinstance(item, dict):
        raise ValueError("A reel template must be a JSON object.")
    slots = item.get("slots")
    if not isinstance(slots, list) or not 1 <= len(slots) <= 4:
        raise ValueError("Add one to four template slots.")
    parsed = []
    for position, slot in enumerate(slots):
        if not isinstance(slot, dict):
            raise ValueError("Each template slot must be a JSON object.")
        role = slot.get("role", "opener" if position == 0 else "closing")
        beat = slot.get("beat", "setup" if position == 0 else "payoff" if position == len(slots) - 1 else "action")
        duration = slot.get("seconds")
        motion = slot.get("motion", "any")
        framing = slot.get("framing", "any")
        media = slot.get("media", ["photo", "video"])
        evidence = slot.get("evidence", "")
        if (not isinstance(role, str) or role not in ROLES or beat not in BEATS
            or type(duration) not in (int, float) or not 0.5 <= duration <= 4
            or motion not in ("any", "preferred", "required") or framing not in ("any", "portrait", "vertical-friendly")
            or not isinstance(media, list) or not media or any(kind not in ("photo", "video") for kind in media)
            or evidence not in ("", "action", "outcome")):
            raise ValueError("Check the slot role, duration, motion, framing, media, and evidence.")
        parsed.append({"id": clean_name(slot.get("id", f"slot-{position+1}"), 48), "role": role,
                       "beat": beat, "seconds": duration, "motion": motion, "framing": framing,
                       "media": list(dict.fromkeys(media)), "evidence": evidence, "optional": slot.get("optional") is True})
    if len({slot["id"] for slot in parsed}) != len(parsed) or all(slot["optional"] for slot in parsed):
        raise ValueError("Use unique slot IDs and keep at least one required slot.")
    minimum = item.get("minimum", sum(not slot["optional"] for slot in parsed))
    if type(minimum) is not int or not 1 <= minimum <= len(parsed):
        raise ValueError("Choose a valid minimum number of shots.")
    effective = item.get("effectiveDate") or ""
    if effective and (not isinstance(effective, str) or date.fromisoformat(effective).isoformat() != effective):
        raise ValueError("Enter the template date as YYYY-MM-DD.")
    return {
        "id": key, "title": clean_name(item.get("title"), 80),
        "summary": str(item.get("summary") or "")[:220], "guidance": str(item.get("guidance") or "")[:450],
        "minimum": minimum, "slots": parsed, "source": str(item.get("source") or "Local template")[:120],
        "effectiveDate": effective, "chronological": item.get("chronological") is True,
        "sameSubject": item.get("sameSubject") is True, "family": key,
    }


def edit_template(store, catalog, fields):
    templates = all_templates(catalog)
    action = fields.get("operation")
    current = templates.get(fields.get("key"))
    if action == "templateRename":
        if not current or fields["key"] in BUILTINS:
            raise ValueError("Duplicate a built-in template before renaming it.")
        entry = dict(current, title=clean_name(fields.get("name"), 80))
    else:
        key = "local-" + uuid4().hex
        if action == "templateDuplicate":
            if not current:
                raise ValueError("Select a template to duplicate.")
            family = current.get("family", current["id"])
            entry = validated_template(dict(current, title=fields.get("name") or current["title"] + " Copy",
                                            chronological=family == "recap" or current.get("chronological"),
                                            sameSubject=family == "reveal" or current.get("sameSubject"),
                                            source=current.get("source") or "Photo Intelligence"), key)
            entry["family"] = family
        else:
            raw = fields.get("value")
            if not isinstance(raw, str) or len(raw) > 65_536:
                raise ValueError("Choose a template JSON file up to 64 KB.")
            entry = validated_template(json.loads(raw), key)
    store.write([("template", entry["id"], entry)])


def fit_metrics(catalog):
    totals = {}
    for (kind, _), row in catalog.entries.items():
        if kind != "storyRating":
            continue
        entries = totals.setdefault(row["template"], [])
        entries.append(row)
    return [{"id": key, "rated": sum("fit" in row for row in items),
             "fit": (sum(row.get("fit", 0) for row in items) / max(1, sum("fit" in row for row in items))),
             "diversity": sum(row["diversity"] for row in items) / len(items),
             "complete": sum(row.get("complete", False) for row in items)} for key, items in totals.items()]


def save_fit(store, catalog, fields):
    key, template = fields.get("key"), fields.get("name")
    diversity = fields.get("diversity")
    rating = fields.get("rating")
    if (not isinstance(key, str) or not key or len(key) > 80 or not isinstance(template, str)
        or template not in all_templates(catalog) or type(diversity) is not int or not 1 <= diversity <= 4
        or (rating is not None and (type(rating) is not int or not 1 <= rating <= 5))):
        raise ValueError("Choose a valid template rating.")
    def update(old):
        result = dict(old, template=template, diversity=diversity,
                      complete=old.get("complete", False) or fields.get("complete") is True)
        if rating is not None:
            result["fit"] = rating
        return result
    store.write([("storyRating", key, update)], undoable=False)
