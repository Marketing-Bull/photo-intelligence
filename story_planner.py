"""Choose coherent reel shots from observed evidence before asking for copy."""

from datetime import datetime, timezone
import re

from retrieval import photo_similarity, query_parts, variants
from visual_media import MOTION_THRESHOLD, resembles


GENERIC = {"visible", "shot", "frame", "person", "people", "someone", "something", "image",
           "show", "shows", "seen", "there", "is", "view", "holding", "stands", "sits",
           "camera", "moves", "moving", "background", "foreground", "one", "two", "three"}


def cues(text):
    words, _ = query_parts(text)
    return set().union(*(variants(word) for word in words if word not in GENERIC and len(word) > 2))


def overlap(a, b):
    return len(a & b) / max(1, min(len(a), len(b)))


def scene_terms(item):
    return cues(item.subject or item.visible)


def caption_terms(item):
    return cues(f"{item.visible} {item.subject} {item.action} {item.outcome}")


def supported_outcome(item):
    outcome = cues(item.outcome)
    return len(outcome) >= 2 and len(outcome & cues(item.visible)) / len(outcome) >= 0.72


def subject_matches(a, b):
    left, right = scene_terms(a), scene_terms(b)
    return bool(left & right) and overlap(left, right) >= 0.4


def capture_time(value):
    try:
        time = datetime.fromisoformat(value or "")
        return time if time.tzinfo is not None else time.replace(tzinfo=timezone.utc)
    except (TypeError, ValueError):
        return None


def moment_context(a, b):
    """Link shots that share imagery or a nearby capture context."""
    left, right = a.candidate.record, b.candidate.record
    shared = subject_matches(a, b)
    albums = set(left.get("albumIDs", [])) & set(right.get("albumIDs", []))
    places = set(left.get("places", [])) & set(right.get("places", []))
    first, second = (capture_time(row.get("date")) for row in (left, right))
    hours = abs((first - second).total_seconds()) / 3600 if first and second else float("inf")
    visual = photo_similarity(a.fingerprint, b.fingerprint) >= 0.85
    return (3 if shared else 0) + (2 if visual else 0) + (
        3 if hours < 3 and (albums or places) else 1 if hours < 18 and (albums or places) else 0
    )


def story_context(sequence):
    records = [item.candidate.record for _, item in sequence]
    dates = {(record.get("date") or "")[:10] for record in records}
    hints = []
    if len(records) > 1 and len(dates) == 1 and "" not in dates:
        hints.append("Same capture day")
    for field, title in (("places", "Shared Photos place"), ("albums", "Shared album")):
        shared = set.intersection(*(set(record.get(field, [])) for record in records))
        if shared and len(records) > 1:
            hints.append(f"{title} · {sorted(shared)[0]}")
    return hints


def slot_eligible(item, slot):
    item_kind = item.candidate.record["kind"]
    signals = item.signals or {}
    if item_kind not in slot["media"] or signals.get("blank"):
        return False
    if slot.get("framing") == "portrait" and item.candidate.record.get("orientation") != "portrait":
        return False
    if slot.get("motion") == "required" and (
        item_kind != "video" or not item.action or (signals.get("motion") or 0) < MOTION_THRESHOLD
    ):
        return False
    if item.candidate.duration is not None and item.range(slot["seconds"])["duration"] < min(0.75, slot["seconds"] / 2):
        return False
    evidence = slot.get("evidence")
    action = cues(item.action)
    return not ((evidence == "outcome" and not supported_outcome(item)) or
                (evidence == "action" and not (action and len(action & cues(item.visible)) / len(action) >= 0.55)))


def slot_value(item, slot, beats):
    role = slot["role"]
    signals = item.signals or {}
    value = item.relevance * 1.1 + item.story * 0.7 + item.quality * 0.5
    if role == "opener":
        value += item.quality * 1.1 + item.relevance * 0.9 + (3 if item.action else 0)
        value += 2 if item.candidate.record.get("orientation") == "portrait" and not signals.get("cropRisk") else 0
    if role == "payoff":
        value += 7 if supported_outcome(item) else -5
    if slot.get("motion") == "preferred" and (item.signals or {}).get("motion", 0):
        value += 1.5
    if slot.get("framing") in ("portrait", "vertical-friendly") and signals.get("cropRisk"):
        value -= 3
    value += 9 * overlap(cues(beats.get(slot["beat"], "")), caption_terms(item))
    return value


def select_stories(observations, templates, beats=None, locked=None, size=None, previous=()):
    """Rank complete, distinct sequences. An existing lock pins its ordinal position."""
    locked, beats = locked or {}, beats or {}
    available = {item.candidate.number: item for item in observations}
    reserved = set(locked.values())
    previous_assets = set(previous)
    ranked = []
    for template in templates:
        family = template.get("family", template["id"])
        chronological = family == "recap" or template.get("chronological")
        same_subject = family == "reveal" or template.get("sameSubject")
        beams = [(0, ())]
        for slot in template["slots"]:
            expanded = []
            for value, sequence in beams:
                position = len(sequence)
                if slot.get("optional"):
                    expanded.append((value, sequence))
                if size is not None and position >= size:
                    continue
                required = locked.get(position)
                pool = [available[required]] if required in available else ([] if required else observations)
                for item in pool:
                    identifier = item.candidate.number
                    if any(previous.candidate.record["id"] == item.candidate.record["id"] for _, previous in sequence):
                        continue
                    if not required and (identifier in reserved or not slot_eligible(item, slot)):
                        continue
                    if not required and same_subject and slot["role"] == "before" and supported_outcome(item):
                        continue
                    relation = 0
                    if sequence:
                        previous = sequence[-1][1]
                        if not required and resembles(previous.fingerprint, item.fingerprint):
                            continue
                        prior, current = (capture_time(row.candidate.record.get("date")) for row in (previous, item))
                        if chronological and prior and current and current < prior:
                            continue
                        relation = max(moment_context(item, other) for _, other in sequence)
                        if not relation and not required:
                            continue
                        if family in ("favorites", "howTo") and not subject_matches(sequence[0][1], item):
                            continue
                        if same_subject and slot["role"] == "payoff" and not subject_matches(sequence[0][1], item):
                            continue
                    reuse = 5 if not required and item.candidate.record["id"] in previous_assets else 0
                    expanded.append((value + slot_value(item, slot, beats) + relation - (12 if sequence else 0) - reuse,
                                     sequence + ((slot, item),)))
            beams = sorted(expanded, key=lambda row: row[0], reverse=True)[:36]
        for value, sequence in beams:
            if len(sequence) < template["minimum"] or (size is not None and len(sequence) != size):
                continue
            if len(sequence) == 1 and sequence[0][1].candidate.duration is None:
                continue
            if any(position >= len(sequence) or sequence[position][1].candidate.number != number
                   for position, number in locked.items()):
                continue
            if same_subject and (len(sequence) < 2 or not supported_outcome(sequence[-1][1])
                                 or not subject_matches(sequence[0][1], sequence[-1][1])):
                continue
            if len(sequence) > 2:
                value += 3
            ranked.append((value / max(1, len(sequence)) + min(4, len(sequence) - 1), template, sequence))
    ranked.sort(key=lambda row: row[0], reverse=True)
    result = []
    for _, template, sequence in ranked:
        if result:
            primary = result[0][1]
            if (sequence[0][1].candidate.number == primary[0][1].candidate.number
                or resembles(sequence[0][1].fingerprint, primary[0][1].fingerprint)):
                continue
        result.append((template, sequence))
        if len(result) == 2 or size is not None:
            break
    return result


NAME = re.compile(r"\b[A-Z][a-z]+(?:\s+[A-Z][a-z]+)+\b")
CLAIM = re.compile(r"\b(?:[0-9]+(?:[.,][0-9]+)?%?|won|winner|proved|proven|cured|guaranteed|world first|record[- ]breaking)\b",
                   re.IGNORECASE)


def audit_copy(text, evidence):
    """Flag unsupported names, figures, and strong outcome claims for review."""
    visible = evidence.casefold()
    candidates = [match[0] for match in (*NAME.finditer(text), *CLAIM.finditer(text))]
    return [f"Verify this claim against the chosen footage: {match}"
            for match in dict.fromkeys(candidates) if match.casefold() not in visible][:6]
