"""Local search intent, ranking, and result evidence."""

from calendar import monthrange
from dataclasses import replace
from datetime import date, timedelta
from functools import lru_cache
import math
import operator
import re
from threading import local

from corrections import normalized


TOKEN = re.compile(r"[^\W_]+")
QUOTED = re.compile(r'"([^"]+)"')
FILLER = {"a", "an", "the", "with", "in", "of", "from", "for", "to", "on", "at", "my", "and",
          "find", "show", "me", "please", "some", "where", "is", "it", "are", "that", "who", "about"}
MONTHS = ("january", "february", "march", "april", "may", "june", "july",
          "august", "september", "october", "november", "december")
THREAD = local()


def token_words(text):
    return TOKEN.findall(normalized(text))


@lru_cache(maxsize=8192)
def variants(word):
    result = {word}
    if len(word) >= 5:
        if word.endswith(("ing", "ed")):
            base = word[:-3] if word.endswith("ing") else word[:-2]
            result.update((base, base + "e"))
            if len(base) > 2 and base[-1] == base[-2]:
                result.add(base[:-1])
        if word.endswith("ies"):
            result.add(word[:-3] + "y")
        if word.endswith("es"):
            result.add(word[:-2])
        if word.endswith("s"):
            result.add(word[:-1])
    elif len(word) >= 4 and word.endswith("s"):
        result.add(word[:-1])
    return frozenset(result)


def query_parts(query):
    phrases = [tuple(token_words(value)) for value in QUOTED.findall(query)]
    words = [word for word in token_words(QUOTED.sub(" ", query)) if word not in FILLER]
    return tuple(dict.fromkeys(words)), tuple(phrase for phrase in phrases if phrase)


def date_period(text, today):
    iso = re.search(r"\b(?:on\s+|from\s+)?(20\d\d-\d\d-\d\d|19\d\d-\d\d-\d\d)"
                    r"(?:\s+(?:through|to)\s+(\d{4}-\d\d-\d\d))?(?!\w)", text, re.I)
    if iso:
        start, end = date.fromisoformat(iso[1]), date.fromisoformat(iso[2] or iso[1])
        if start > end:
            raise ValueError("The start date must come before the end date.")
        return iso, start, end
    months = "|".join(MONTHS)
    match = re.search(rf"\b({months})\s+(20\d\d|19\d\d)\b", text, re.I)
    if match:
        month, year = MONTHS.index(match[1].lower()) + 1, int(match[2])
        return match, date(year, month, 1), date(year, month, monthrange(year, month)[1])
    match = re.search(r"\b(?:in|from|during)\s+(20\d\d|19\d\d)\b", text, re.I)
    if match:
        year = int(match[1])
        return match, date(year, 1, 1), date(year, 12, 31)
    match = re.search(r"\b(this|last)\s+(month|year)\b", text, re.I)
    if match:
        last = match[1].lower() == "last"
        if match[2].lower() == "year":
            year = today.year - last
            return match, date(year, 1, 1), date(year, 12, 31)
        prior = today.replace(day=1) - timedelta(days=1) if last else today
        return match, prior.replace(day=1), prior.replace(day=monthrange(prior.year, prior.month)[1])
    return None


def infer_intent(query, scope, catalog, ignored=(), today=None):
    """Move recognized constraints out of the text and into the editable scope."""
    fields, chips = {}, []
    literals = []

    def mask(match):
        literals.append(match[0])
        return f" __literal_{len(literals) - 1}__ "

    # "without tag ..." can use quotes for multiword exclusion values. Other quoted phrases stay literal.
    def set_filter(id, label, **values):
        if id not in ignored:
            fields.update(values)
            chips.append({"id": id, "label": label})
        return " "

    def negative(match):
        kind, quoted, bare = match.groups()
        value = quoted or bare
        target = {"tag": "excluded_tags", "category": "excluded_categories"}[kind.lower()]
        return set_filter(f"{kind.lower()}:{normalized(value)}", f"Exclude {value}",
                          **{target: (*fields.get(target, getattr(scope, target)), value)})

    query = re.sub(r'\b(?:without|exclude|excluding)\s+(tag|category):?\s+(?:"([^"]+)"|([\w-]+))',
                   negative, query, flags=re.I)
    work = QUOTED.sub(mask, query)
    if period := date_period(work, today or date.today()):
        match, start, end = period
        if not scope.from_date and not scope.to_date:
            set_filter("date", f"{start.isoformat()} to {end.isoformat()}",
                       from_date=start.isoformat(), to_date=end.isoformat())
        work = work[:match.start()] + " " + work[match.end():]

    def media(match):
        kind = "video" if match[1].lower().startswith(("video", "clip")) else "photo"
        if scope.kind == "any":
            set_filter("kind", "Videos" if kind == "video" else "Photos", kind=kind)
        return " "

    header = r"^\s*(?:(?:find|show)(?:\s+me)?\s+)?(?:my\s+)?"
    both = re.match(header + r"(?:photos|pictures|images|videos|clips)\s+(?:and|or)\s+"
                    r"(?:photos|pictures|images|videos|clips)\b", work, re.I)
    work = work[both.end():] if both else re.sub(
        header + r"(photos|pictures|images|videos|clips)\b", media, work, flags=re.I
    )
    if catalog:
        names = {}
        for key, person in catalog.people.items():
            for name in [person["name"], *person.get("aliases", [])]:
                if len(name.strip()) < 2:
                    continue
                names.setdefault(normalized(name), []).append((key, person["name"], name.strip()))
        for matches in sorted(names.values(), key=lambda group: -len(group[0][2])):
            key, display, name = matches[0]
            keys = tuple(dict.fromkeys(row[0] for row in matches))
            literal = r"\s+".join(map(re.escape, name.split()))
            pattern = rf"(?<!\w)(?:(without|excluding|exclude)\s+)?({literal})(?!\w)"
            match = re.search(pattern, work, re.I)
            if not match:
                continue
            if match[1]:
                set_filter(f"person-exclude:{key}", f"Exclude {display}",
                           excluded_people=(*fields.get("excluded_people", scope.excluded_people), *keys))
            elif not scope.person and "person" not in fields:
                set_filter("person", display, person=key if len(keys) == 1 else name)
            else:
                continue
            work = work[:match.start()] + " " + work[match.end():]
    for index, literal in enumerate(literals):
        work = work.replace(f"__literal_{index}__", literal)
    return " ".join(work.split()), replace(scope, **fields), chips


def embedding_model():
    if not hasattr(THREAD, "embedding"):
        THREAD.embedding = None
        try:
            import objc
            from Foundation import NSBundle

            bundle = NSBundle.bundleWithPath_("/System/Library/Frameworks/NaturalLanguage.framework")
            if bundle and bundle.load():
                THREAD.embedding = objc.lookUpClass("NLEmbedding").sentenceEmbeddingForLanguage_("en")
        except (ImportError, LookupError, AttributeError, RuntimeError, ValueError):
            pass
    return THREAD.embedding


@lru_cache(maxsize=8192)
def sentence_vector(text):
    model = embedding_model()
    if not model or not text:
        return None
    try:
        vector = list(model.vectorForString_(text[:700]) or ())
        norm = math.sqrt(sum(value * value for value in vector))
        return tuple(value / norm for value in vector) if norm else None
    except (ValueError, RuntimeError, TypeError):
        return None


def vector_similarity(query_vector, text):
    if not query_vector or not text:
        return 0
    vector = sentence_vector(text)
    return sum(map(operator.mul, query_vector, vector)) if vector and len(vector) == len(query_vector) else 0


def rank_text(parts, fields, query_vector=None):
    words, phrases = parts
    if not words and not phrases:
        return 0, []
    missing = set(words)
    remaining = set(phrases)
    evidence = []
    score = 0
    for label, text, weight in fields:
        if not text:
            continue
        tokens = token_words(text)
        segments = [" " + " ".join(token_words(segment)) + " " for segment in text.split(" · ")]
        stems = set().union(*(variants(word) for word in tokens))
        matched = {word for word in missing if variants(word) & stems}
        matched_phrases = {phrase for phrase in remaining if
                           any(" " + " ".join(phrase) + " " in segment for segment in segments)}
        if matched or matched_phrases:
            score += weight * (len(matched) + 2 * len(matched_phrases))
            evidence.append({"source": label, "text": text[:240]})
            missing.difference_update(matched)
            remaining.difference_update(matched_phrases)
    if remaining:
        return None
    if not missing:
        return 100 + score, evidence[:3]
    semantic = [(vector_similarity(query_vector, text), label, text) for label, text, weight in fields[:3] if text]
    similarity, label, context = max(semantic, default=(0, "", ""))
    if similarity >= 0.47:
        return similarity * 70 + min(20, score), [{"source": f"Related {label.lower()}", "text": context[:240]}]
    return None


def photo_similarity(left, right):
    if not left or not right:
        return 0
    pattern = (left[0] ^ right[0]).bit_count() / 64
    color = sum(abs(a - b) for a, b in zip(left[1], right[1])) / 765
    return 1 - (0.65 * pattern + 0.35 * color)
