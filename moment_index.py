"""User tags and sampled observations in a database separate from Photos."""

from collections import defaultdict
from contextlib import closing
from dataclasses import dataclass
from datetime import date
import hashlib
import json
import math
from pathlib import Path
import re
import sqlite3

from visual_media import context, executable, q, resembles, samples, visual_signals
from corrections import FACETS, ROOT_CATEGORIES, normalized
from retrieval import photo_similarity, query_parts, rank_text, sentence_vector


SHOT_ROLES = ("opener", "establishing", "action", "cutaway", "reaction", "transition", "payoff")
SHOT_CATEGORIES = tuple(ROOT_CATEGORIES)


def terms(text):
    return set(re.findall(r"[^\W_]+", text.casefold()))


def clean_tags(values):
    if not isinstance(values, list) or any(not isinstance(value, str) for value in values):
        raise ValueError("Enter tags separated by commas.")
    unique = {}
    for value in values:
        tag = " ".join(value.split())
        if not tag:
            continue
        if len(tag) > 48:
            raise ValueError("Keep each tag to 48 characters or fewer.")
        unique.setdefault(tag.casefold(), tag)
    if len(unique) > 24:
        raise ValueError("Use up to 24 tags per photo or moment.")
    return list(unique.values())


def orientation(width, height):
    if not width or not height:
        return None
    if 0.9 <= width / height <= 1.1:
        return "square"
    return "portrait" if height > width else "landscape"


def media_signature(record, paths):
    source = paths["video"] if record["kind"] == "video" else next(iter(paths["images"]), None)
    if source is not None:
        file = Path(source)
        try:
            stat = file.stat()
        except OSError:
            return None
        return hashlib.sha256(f"v1:{file}:{stat.st_size}:{stat.st_mtime_ns}".encode()).hexdigest()
    return None


def clean_annotation(fields):
    if not isinstance(fields, dict) or not isinstance(fields.get("description"), str):
        raise ValueError("Enter a shot description.")
    description = " ".join(fields["description"].split())
    if len(description) > 500:
        raise ValueError("Keep the shot description to 500 characters or fewer.")
    roles = fields.get("roles")
    if not isinstance(roles, list) or any(role not in SHOT_ROLES for role in roles):
        raise ValueError("Choose a supported shot role.")
    categories = fields.get("categories", [])
    if not isinstance(categories, list) or any(category not in SHOT_CATEGORIES for category in categories):
        raise ValueError("Choose a supported shot category.")
    return {"description": description, "tags": clean_tags(fields.get("tags")),
            "roles": [role for role in SHOT_ROLES if role in roles],
            "categories": [category for category in SHOT_CATEGORIES if category in categories]}


@dataclass
class Scope:
    album: str = ""
    kind: str = "any"
    orientation: str = "any"
    from_date: str = ""
    to_date: str = ""
    tag_query: str = ""
    favorites: bool = False
    clear: bool = False
    minimum: float = 0
    role: str = ""
    person: str = ""
    category: str = ""
    facets: tuple = ()
    excluded_people: tuple = ()
    excluded_tags: tuple = ()
    excluded_categories: tuple = ()
    exclude_weak: bool = False
    exclude_duplicates: bool = False
    collection: str = ""

    @classmethod
    def read(cls, fields):
        if fields is None:
            return cls()
        if not isinstance(fields, dict):
            raise ValueError("Invalid footage filters.")
        strings = {}
        for key in ("album", "kind", "orientation", "fromDate", "toDate", "tags", "role", "person", "category", "collection"):
            text = fields.get(key, "any" if key in ("kind", "orientation") else "")
            if not isinstance(text, str) or len(text) > 300:
                raise ValueError("Invalid footage filters.")
            strings[key] = text.strip()
        if strings["kind"] not in ("any", "photo", "video") or strings["orientation"] not in (
            "any", "portrait", "landscape", "square"
        ):
            raise ValueError("Choose a supported footage type and orientation.")
        for key in ("fromDate", "toDate"):
            value = strings[key]
            if value:
                try:
                    if date.fromisoformat(value).isoformat() != value:
                        raise ValueError()
                except ValueError:
                    raise ValueError("Use YYYY-MM-DD for capture dates.") from None
        if strings["fromDate"] and strings["toDate"] and strings["fromDate"] > strings["toDate"]:
            raise ValueError("The start date must come before the end date.")
        if strings["role"] and strings["role"] not in SHOT_ROLES:
            raise ValueError("Choose a supported shot role.")
        facets = fields.get("facets", {})
        if not isinstance(facets, dict) or any(
            key not in FACETS or not isinstance(value, str) or len(value) > 200 for key, value in facets.items()
        ):
            raise ValueError("Use a valid subject, action, setting, framing, or visible text filter.")
        minimum = fields.get("minimumSeconds", 0)
        if type(minimum) not in (int, float) or not math.isfinite(minimum) or not 0 <= minimum <= 60:
            raise ValueError("Choose a minimum clip length between 0 and 60 seconds.")
        exclusions = []
        for key in ("excludedPeople", "excludedTags", "excludedCategories"):
            values = fields.get(key, [])
            if not isinstance(values, list) or any(not isinstance(value, str) or len(value) > 300 for value in values):
                raise ValueError("Choose valid exclusions.")
            exclusions.append(tuple(value for value in values if value.strip()))
        return cls(strings["album"], strings["kind"], strings["orientation"], strings["fromDate"],
                   strings["toDate"], strings["tags"], fields.get("favoritesOnly") is True,
                   fields.get("clearOnly") is True, minimum, strings["role"], strings["person"], strings["category"],
                   tuple((key, normalized(value)) for key, value in facets.items() if value.strip()),
                   *exclusions, fields.get("excludeWeak") is True, fields.get("excludeDuplicates") is True,
                   strings["collection"])

    def matches_asset(self, record):
        day = (record["date"] or "")[:10]
        return (
            (not self.album or self.album in record["albumIDs"])
            and (self.kind == "any" or self.kind == record["kind"])
            and (not self.favorites or record["favorite"])
            and (not self.person or normalized(self.person) in
                 record.get("personKeys", [normalized(name) for name in record["people"]]))
            and (not self.from_date or (day and day >= self.from_date))
            and (not self.to_date or (day and day <= self.to_date))
            and (not self.minimum or record["kind"] == "video")
        )

    def matches_moment(self, record, moment, tags):
        if self.orientation != "any" and (moment or {}).get("orientation", record["orientation"]) != self.orientation:
            return False
        if self.clear and not (moment and moment["clear"]):
            return False
        if self.minimum:
            span = shot_bounds(moment) if moment else None
            if not span or span[1] - span[0] < self.minimum:
                return False
        required = {tag.strip().casefold() for tag in self.tag_query.split(",") if tag.strip()}
        return required <= {tag.casefold() for tag in tags}


def read_only_index(path):
    wal = path.with_name(path.name + "-wal")
    shm = path.with_name(path.name + "-shm")
    uri = path.as_uri() + "?mode=ro"

    def version():
        info = path.stat()
        return info.st_ino, info.st_size, info.st_mtime_ns, info.st_ctime_ns

    # Use SQLite's live reader if the app has an open WAL. A closed, checkpointed index can be
    # copied into memory without creating temporary files or WAL companions beside the user's index.
    for _ in range(2):
        if wal.is_file() and shm.is_file():
            db = sqlite3.connect(uri, uri=True)
            db.execute("PRAGMA query_only=ON")
            return db
        before = version()
        if not wal.exists() and not shm.exists():
            snapshot = sqlite3.connect(":memory:")
            try:
                with closing(sqlite3.connect(uri + "&immutable=1", uri=True)) as source:
                    source.backup(snapshot)
                if version() == before and not wal.exists() and not shm.exists():
                    snapshot.execute("PRAGMA query_only=ON")
                    return snapshot
            except (OSError, sqlite3.Error):
                snapshot.close()
                raise
            snapshot.close()
    raise OSError("The moment index is changing. Retry after the current write finishes.")


class MomentIndex:
    def __init__(self, library, directory=None, *, read_only=False):
        directory = Path(directory or (Path.home() / "Library/Application Support/Photo Intelligence/Moment Index"))
        directory = directory.expanduser().resolve()
        if any(part.lower().endswith(".photoslibrary") for part in directory.parts):
            raise ValueError("Choose an index folder outside your Photos library.")
        key = hashlib.sha256(str(Path(library).expanduser().resolve()).encode()).hexdigest()
        path = directory / f"{key}.sqlite3"
        if path.is_symlink():
            raise ValueError("The moment index must be a regular local file.")
        if read_only and path.is_file():
            self.db = read_only_index(path)
            self.db.row_factory = sqlite3.Row
            return
        # Mode 0600 applies on the first open, even if the parent already existed.
        if not read_only:
            directory.mkdir(mode=0o700, parents=True, exist_ok=True)
            if not path.exists():
                path.touch(mode=0o600, exist_ok=True)
        self.db = sqlite3.connect(":memory:" if read_only else path)
        self.db.row_factory = sqlite3.Row
        self.db.executescript("""
            PRAGMA journal_mode=WAL;
            CREATE TABLE IF NOT EXISTS media (
                asset TEXT PRIMARY KEY, signature TEXT NOT NULL, modified TEXT NOT NULL
            );
            CREATE TABLE IF NOT EXISTS moments (
                asset TEXT NOT NULL, tick INTEGER NOT NULL, duration REAL, orientation TEXT,
                clear INTEGER NOT NULL, detail REAL NOT NULL, labels TEXT NOT NULL, description TEXT NOT NULL,
                PRIMARY KEY(asset, tick)
            );
            CREATE TABLE IF NOT EXISTS manual_tags (
                asset TEXT NOT NULL, tick INTEGER NOT NULL, tags TEXT NOT NULL, PRIMARY KEY(asset, tick)
            );
            CREATE TABLE IF NOT EXISTS shot_annotations (
                asset TEXT NOT NULL, tick INTEGER NOT NULL, signature TEXT NOT NULL,
                suggestion TEXT, review TEXT, PRIMARY KEY(asset, tick)
            );
            CREATE TABLE IF NOT EXISTS index_checks (
                asset TEXT PRIMARY KEY, modified TEXT NOT NULL, status TEXT NOT NULL
            );
        """)

    def close(self):
        self.db.close()

    def record_check(self, record, status):
        with self.db:
            self.db.execute("INSERT OR REPLACE INTO index_checks VALUES (?, ?, ?)",
                            (record["id"], record["modified"], status))

    def coverage(self, records):
        revisions = {record["id"]: record["modified"] for record in records}
        checked = {row["asset"]: row["status"] for row in self.db.execute("SELECT * FROM index_checks")
                   if revisions.get(row["asset"]) == row["modified"]}
        summary = dict(items=len(revisions), indexedItems=0, moments=0, waitingItems=0, waitingMoments=0,
                       unavailable=sum(status in ("posterOnly", "unavailable") for status in checked.values()),
                       originalsUnavailable=sum(status in ("localEdit", "localPhotoPreview", "localVideoPreview", "posterOnly",
                                                           "unavailable") for status in checked.values()),
                       checked=len(checked))
        for row in self.db.execute("""
            SELECT asset, modified, count(*) AS moments,
                   sum(CASE WHEN review IS NULL AND suggestion IS NULL THEN 1 ELSE 0 END) AS waiting
            FROM moments JOIN media USING(asset)
            LEFT JOIN shot_annotations USING(asset, tick, signature)
            GROUP BY asset
        """):
            if revisions.get(row["asset"]) == row["modified"]:
                summary["indexedItems"] += 1
                summary["moments"] += row["moments"]
                if row["waiting"]:
                    summary["waitingItems"] += 1
                    summary["waitingMoments"] += row["waiting"]
        return summary

    def batch(self, asset_ids):
        """Read indexed moments and manual tags, limited to the selected library items."""
        self.db.execute("BEGIN")
        try:
            return self._read_batch(asset_ids)
        finally:
            self.db.rollback()

    def _read_batch(self, asset_ids):
        moments, tags, revisions = defaultdict(list), {}, {}
        has_evidence = self.db.execute(
            "SELECT 1 FROM sqlite_master WHERE type='table' AND name='moment_evidence'"
        ).fetchone()
        has_annotations = self.db.execute(
            "SELECT 1 FROM sqlite_master WHERE type='table' AND name='shot_annotations'"
        ).fetchone()
        ids = list(asset_ids)
        for offset in range(0, len(ids), 700):
            chunk = ids[offset:offset + 700]
            values = ",".join("?" for _ in chunk)
            for row in self.db.execute(f"SELECT * FROM media WHERE asset IN ({values})", chunk):
                revisions[row["asset"]] = row["modified"]
            for row in self.db.execute(f"SELECT * FROM moments WHERE asset IN ({values}) ORDER BY tick", chunk):
                moment = dict(row)
                moment["labels"] = json.loads(moment["labels"])
                moments[row["asset"]].append(moment)
            annotations = {}
            annotation_rows = self.db.execute(
                f"""SELECT shot_annotations.* FROM shot_annotations JOIN media USING(asset)
                    WHERE asset IN ({values}) AND shot_annotations.signature=media.signature""", chunk
            ) if has_annotations else ()
            for row in annotation_rows:
                suggestion = json.loads(row["suggestion"]) if row["suggestion"] is not None else None
                annotations[row["asset"], row["tick"]] = {
                    "suggestion": suggestion,
                    "provider": suggestion.get("provider") if suggestion else None,
                    "effective": json.loads(row["review"] if row["review"] is not None else row["suggestion"]),
                    "reviewed": row["review"] is not None,
                }
            evidence = {}
            if has_evidence:
                evidence = {
                    (row["asset"], row["tick"]): json.loads(row["evidence"])
                    for row in self.db.execute(f"SELECT * FROM moment_evidence WHERE asset IN ({values})", chunk)
                }
            for asset in chunk:
                for moment in moments.get(asset, ()):
                    moment["annotation"] = annotations.get((asset, moment["tick"]))
                    moment["evidence"] = evidence.get((asset, moment["tick"]), {})
            for row in self.db.execute(f"SELECT * FROM manual_tags WHERE asset IN ({values})", chunk):
                tags[row["asset"], row["tick"]] = json.loads(row["tags"])
        return moments, tags, revisions

    def shot_signature(self, record, tick):
        if type(tick) is not int or tick < -1:
            raise ValueError("Choose a valid shot.")
        row = self.db.execute(
            """SELECT signature FROM moments JOIN media USING(asset)
               WHERE asset=? AND tick=? AND modified=?""",
            (record["id"], tick, record["modified"]),
        ).fetchone()
        if not row:
            raise ValueError("This shot changed. Refresh the index and select it again.")
        return row["signature"]

    def save_annotation(self, record, tick, signature, fields, *, reviewed=False, provider=None):
        annotation = clean_annotation(fields)
        if provider is not None:
            annotation["provider"] = provider
        if not reviewed:
            annotation.update({key: fields[key] for key in ("technical", "visibleAction", "editorialReason",
                                                             "needsReview", "span") if key in fields})
            from corrections import timestamp
            annotation["generatedAt"] = timestamp()
        encoded = json.dumps(annotation)
        # Start a write transaction before checking the signature against this exact moment.
        with self.db:
            self.db.execute("BEGIN IMMEDIATE")
            if self.shot_signature(record, tick) != signature:
                raise ValueError("This shot changed during analysis. Select it again.")
            suggestion, review = (None, encoded) if reviewed else (encoded, None)
            self.db.execute("""
                INSERT INTO shot_annotations VALUES (?, ?, ?, ?, ?)
                ON CONFLICT(asset, tick) DO UPDATE SET
                    suggestion=COALESCE(excluded.suggestion, CASE
                        WHEN excluded.signature=shot_annotations.signature THEN shot_annotations.suggestion END),
                    review=COALESCE(excluded.review, CASE
                        WHEN excluded.signature=shot_annotations.signature THEN shot_annotations.review END),
                    signature=excluded.signature
            """, (record["id"], tick, signature, suggestion, review))

    def set_tags(self, asset, tick, values):
        if type(tick) is not int or tick < -1:
            raise ValueError("Choose a valid moment.")
        if tick != -1 and not self.db.execute(
            "SELECT 1 FROM moments WHERE asset=? AND tick=?", (asset, tick)
        ).fetchone():
            raise ValueError("This moment changed. Refresh the results and select it again.")
        tags = clean_tags(values)
        with self.db:
            if tags:
                self.db.execute("INSERT OR REPLACE INTO manual_tags VALUES (?, ?, ?)",
                                (asset, tick, json.dumps(tags)))
            else:
                self.db.execute("DELETE FROM manual_tags WHERE asset=? AND tick=?", (asset, tick))
        return tags

    def remember(self, record, time, description):
        """Attach a model observation to an already indexed frame at the matching moment."""
        tick = round(time * 1000) if time is not None else -1
        row = self.db.execute(
            """SELECT moments.tick FROM moments JOIN media USING(asset)
               WHERE asset=? AND modified=? ORDER BY abs(moments.tick - ?) LIMIT 1""",
            (record["id"], record["modified"], tick),
        ).fetchone()
        if row and abs(row["tick"] - tick) <= 500:
            with self.db:
                self.db.execute("UPDATE moments SET description=? WHERE asset=? AND tick=?",
                                (description, record["id"], row["tick"]))

    def index_asset(self, record, paths, classifiers, force=False, cancelled=None):
        signature = media_signature(record, paths)
        if signature is None:
            return "unavailable"
        row = self.db.execute("SELECT signature, modified FROM media WHERE asset=?", (record["id"],)).fetchone()
        if row and not force and (row["signature"], row["modified"]) == (signature, record["modified"]):
            return "cached"
        frames, duration = samples(record, paths, *classifiers, indexing=True, cancelled=cancelled)
        if not frames:
            return "cancelled" if cancelled and cancelled() else "unreadable"
        rows = []
        evidence = []
        last = None
        for frame in frames:
            if cancelled and cancelled():
                return "cancelled"
            if last and frame.span is None and resembles(last.fingerprint, frame.fingerprint):
                continue
            tick = round(frame.time * 1000) if frame.time is not None else -1
            orient = orientation(q.CGImageGetWidth(frame.image), q.CGImageGetHeight(frame.image))
            detail, clear, light = measure(frame.image)
            labels = [value for value in (orient, light, "higher detail" if clear else None) if value]
            labels.extend(classify(frame.image))
            rows.append((record["id"], tick, duration, orient, clear, detail, json.dumps(labels), ""))
            findings = visual_signals(frame, record)
            span = [frame.span.start, frame.span.end] if frame.span else None
            evidence.append((record["id"], tick, json.dumps(dict(span=span, technical=findings,
                                                                fingerprint=frame.fingerprint))))
            last = frame
        with self.db:
            if row and row["signature"] == signature:
                existing = dict(self.db.execute("SELECT tick, description FROM moments WHERE asset=?", (record["id"],)))
                rows = [item[:-1] + (existing.get(item[1], ""),) for item in rows]
            self.db.execute("DELETE FROM moments WHERE asset=?", (record["id"],))
            self.db.executemany("INSERT INTO moments VALUES (?, ?, ?, ?, ?, ?, ?, ?)", rows)
            self.db.execute("""
                CREATE TABLE IF NOT EXISTS moment_evidence (
                    asset TEXT NOT NULL, tick INTEGER NOT NULL, evidence TEXT NOT NULL, PRIMARY KEY(asset, tick)
                )
            """)
            self.db.execute("DELETE FROM moment_evidence WHERE asset=?", (record["id"],))
            self.db.executemany("INSERT INTO moment_evidence VALUES (?, ?, ?)", evidence)
            self.db.execute("INSERT OR REPLACE INTO media VALUES (?, ?, ?)",
                            (record["id"], signature, record["modified"]))
        return "indexed"

    def find(self, records, scope, query="", excluding=(), reference=None, limit=120, *, review_only=False,
             group_similar=False, catalog=None, related=True, similar=None, read_fingerprint=None,
             reference_tick=None, slot=None, included=None):
        filtered = [r for r in records if r["id"] not in excluding and scope.matches_asset(r)]
        if similar and reference:
            labels = set(reference["labels"] + reference["keywords"])
            day = (reference["date"] or "")[:10]
            filtered.sort(key=lambda record: (
                -len(labels.intersection(record["labels"] + record["keywords"])),
                abs(date.fromisoformat(day).toordinal() - date.fromisoformat(record["date"][:10]).toordinal())
                if day and record["date"] else math.inf,
            ))
        ids = [record["id"] for record in filtered]
        if reference and reference["id"] not in ids:
            ids.append(reference["id"])
        if slot:
            ids = list(dict.fromkeys([*ids, *(asset for asset, _ in slot["neighbors"])]))
        observations, manual, revisions = self.batch(ids)
        parts = query_parts(query)
        query_vector = sentence_vector(query) if related and len(parts[0]) >= 2 and not parts[1] else None
        excluded_people = {normalized(value) for value in scope.excluded_people}
        excluded_tags = {normalized(value) for value in scope.excluded_tags}
        collection = catalog.collection_ids(scope.collection) if catalog and scope.collection else None
        neighbors = []
        if slot:
            neighbors = [(entry.get("evidence") or {}).get("fingerprint")
                         for asset, tick in slot["neighbors"] for entry in observations.get(asset, ())
                         if entry["tick"] == tick]
        affinity = set()
        if reference:
            asset_id = reference["id"]
            affinity = terms(" ".join(reference["labels"] + reference["keywords"] + manual.get((asset_id, -1), [])))
            if revisions.get(asset_id) == reference["modified"]:
                for moment in observations[asset_id]:
                    annotation = (moment["annotation"] or {}).get("effective", {})
                    affinity.update(terms(" ".join(moment["labels"] + annotation.get("tags", [])
                                                   + [annotation.get("description", moment["description"])])))
        hits = []
        for record in filtered:
            asset_id = record["id"]
            indexed = observations[asset_id] if revisions.get(asset_id) == record["modified"] else []
            vocab = terms(" ".join(
                [record.get("title") or "", record.get("filename") or "", record.get("description") or ""]
                + record["labels"] + record["keywords"] + (record["people"] if not catalog else [])
                + record["places"] + record["context"]
                + record["albums"]
                + [(record.get("photoSummary") or {}).get("text", "")]
            ))
            inherited = manual.get((asset_id, -1), [])
            if catalog:
                inherited = catalog.target(asset_id, -1).get("manualTags", inherited)
            for moment in indexed or [None]:
                tick = moment["tick"] if moment else -1
                moment_id = f"{asset_id}:{tick}"
                if (included is not None and moment_id not in included) or (collection is not None and moment_id not in collection):
                    continue
                if similar and reference and asset_id == reference["id"] and tick == reference_tick:
                    continue
                edit = catalog.target(asset_id, tick) if catalog else {}
                editable = edit.get("manualTags", manual.get((asset_id, tick), []))
                labels = moment["labels"] if moment else []
                annotation = moment["annotation"] if moment else None
                if "review" in edit:
                    annotation = dict(annotation or {}, effective=edit["review"], reviewed=True,
                                      reviewedAt=edit.get("reviewedAt"))
                if review_only and not (annotation and annotation.get("suggestion") and not annotation["reviewed"]):
                    continue
                effective = annotation["effective"] if annotation else {}
                roles = effective.get("roles", [])
                if scope.role and scope.role not in roles:
                    continue
                categories = effective.get("categories", [])
                people = catalog.effective_people(record, tick) if catalog else []
                keywords = catalog.people_keywords(person["id"] for person in people) if catalog else set()
                if catalog:
                    categories = catalog.effective_categories(record, tick, categories)
                    if scope.person and normalized(scope.person) not in keywords:
                        continue
                else:
                    keywords = {normalized(name) for name in record["people"]}
                if keywords & excluded_people:
                    continue
                if scope.category and not (catalog.category_matches(scope.category, categories) if catalog
                                           else scope.category in categories):
                    continue
                if any(catalog.category_matches(value, categories) if catalog else value in categories
                       for value in scope.excluded_categories):
                    continue
                facets = edit.get("facets", {})
                if any(normalized(facets.get(key, "")) != value for key, value in scope.facets):
                    continue
                description = effective.get("description", moment["description"] if moment else "")
                tags = list(dict.fromkeys(inherited + editable + labels + effective.get("tags", [])))
                if catalog:
                    tags = catalog.effective_tags(edit, tags)
                filter_tags = tags + record["keywords"] + record["labels"]
                if catalog and edit.get("tagRemove"):
                    filter_tags = catalog.effective_tags(edit, filter_tags)
                if not scope.matches_moment(record, moment, filter_tags):
                    continue
                if excluded_tags & {normalized(tag) for tag in filter_tags}:
                    continue
                category_names = [catalog.category_name(key) for identifier in categories
                                  for key in catalog.category_chain(identifier)] if catalog else categories
                summary = (record.get("photoSummary") or {}).get("text", "")
                fields = [
                    ("Reviewed description" if annotation and annotation["reviewed"] else "Shot description",
                     description, 12 if annotation and annotation["reviewed"] else 7),
                    ("Photo summary", summary, 10),
                    ("Visible action", effective.get("visibleAction", ""), 8),
                    ("People", " · ".join(sorted(keywords)), 8),
                    ("Local tags", " · ".join(catalog.effective_tags(edit, inherited + editable + effective.get("tags", []))
                                              if catalog else inherited + editable + effective.get("tags", [])), 8),
                    ("Shot details", " · ".join(roles + category_names + list(facets.values())), 7),
                    ("Photos metadata", " · ".join(record["labels"] + record["keywords"] + record["places"]
                                                  + record["context"] + record["albums"] + labels), 4),
                    ("Title or filename", " · ".join(value for value in
                     [record.get("title"), record.get("filename"), record.get("description")] if value), 2),
                ]
                ranked = rank_text(parts, fields, query_vector)
                if ranked is None:
                    continue
                text_score, reasons = ranked
                if scope.person and people:
                    matched_people = [person["name"] for person in people
                                      if normalized(scope.person) in catalog.person_keys.get(person["id"], ())]
                    if matched_people:
                        reasons.append({"source": "Person filter", "text": ", ".join(matched_people)})
                if scope.category and category_names:
                    reasons.append({"source": "Category filter", "text": ", ".join(dict.fromkeys(category_names))})
                score = text_score + min(6, len(vocab & affinity)) + (moment["detail"] if moment else 0)
                evidence = moment["evidence"] if moment else {}
                technical = evidence.get("technical") or {}
                sharpness = technical.get("edgeSharpness")
                if scope.exclude_weak and (technical.get("blank") or technical.get("exposure") in ("low", "high")
                                           or (sharpness is not None and sharpness < 0.45)
                                           or (moment and not technical and not moment["clear"])):
                    continue
                fingerprint = evidence.get("fingerprint")
                if similar:
                    fingerprint = fingerprint or (read_fingerprint(record, tick) if read_fingerprint else None)
                    similarity = photo_similarity(similar, fingerprint)
                    if similarity < 0.63:
                        continue
                    score += 40 * similarity
                    reasons.append({"source": "Visual similarity", "text": "Similar frame colors and layout."})
                if slot:
                    fit, detail = slot_score(slot, moment, roles, technical, fingerprint, neighbors)
                    score += fit
                    if detail:
                        reasons.append({"source": "Slot fit", "text": detail})
                hits.append((score, record["date"] or "", {
                    "id": moment_id,
                    "asset": record,
                    "tick": tick,
                    "indexed": moment is not None,
                    "orientation": moment["orientation"] if moment else record["orientation"],
                    "tags": tags,
                    "editableTags": editable,
                    "assetTags": inherited,
                    "visualTags": labels,
                    "description": description,
                    "annotation": annotation,
                    "peopleDetails": people if catalog else None,
                    "effectiveCategories": categories,
                    "facets": facets,
                    "correctionDate": edit.get("editedAt"),
                    "localCorrection": edit,
                    "technical": evidence.get("technical"),
                    "matchReasons": reasons,
                    "_similarity": (evidence.get("span"), fingerprint),
                    "timeRange": time_range(moment),
                }))
        hits.sort(key=lambda item: item[:2], reverse=True)
        selected = [item[2] for item in hits]
        if scope.exclude_duplicates or (group_similar and not review_only):
            selected = group_moments(selected, cross_assets=scope.exclude_duplicates)
        for result in selected:
            result.pop("_similarity", None)
        return {"total": len(selected), "moments": selected[:limit]}


def group_moments(moments, cross_assets=False):
    if cross_assets:
        buckets = defaultdict(list)
        visible = []
        for moment in moments:
            _, key = moment["_similarity"]
            if key:
                bands = [(index, (key[0] >> (index * 8)) & 255) for index in range(8)]
                if any(resembles(key, other) for band in bands for other in buckets[band]):
                    continue
                for band in bands:
                    buckets[band].append(key)
            visible.append(moment)
        return visible
    visible, by_asset = [], defaultdict(list)
    for moment in moments:
        span, fingerprint = moment["_similarity"]
        group = by_asset[moment["asset"]["id"]]
        if fingerprint and span and any(
            span == other_span and resembles(fingerprint, other_fingerprint)
            for other_span, other_fingerprint in group if other_fingerprint
        ):
            continue
        group.append((span, fingerprint))
        visible.append(moment)
    return visible


def slot_score(slot, moment, roles, technical, fingerprint, neighbors):
    score = 0
    reasons = []
    if slot["role"] and slot["role"] in roles:
        score += 8
        reasons.append(f"Matches the {slot['role']} role")
    if slot["length"] and moment and moment.get("duration"):
        start, stop = shot_bounds(moment)
        if stop - start >= slot["length"]:
            score += 5
            reasons.append("Has sufficient video duration")
        else:
            score -= min(6, 3 * (slot["length"] - (stop - start)))
    if slot["portrait"] and technical.get("cropRisk"):
        score -= 3
    if fingerprint and any(photo_similarity(fingerprint, neighbor) >= 0.91 for neighbor in neighbors):
        score -= 12
    return score, " · ".join(reasons)


def time_range(moment, seconds=4.0):
    if not moment or moment["tick"] < 0 or not moment["duration"]:
        return None
    anchor = moment["tick"] / 1000
    low, high = shot_bounds(moment)
    length = min(seconds, high - low)
    return {"start": max(low, min(high - length, anchor - length * 0.4)),
            "duration": length, "moment": anchor}


def shot_bounds(moment):
    suggestion = (moment.get("annotation") or {}).get("suggestion") or {}
    return moment.get("evidence", {}).get("span") or suggestion.get("span") or (0, moment["duration"] or 0)


def measure(image):
    size = 24
    canvas, data = context(size, size)
    q.CGContextDrawImage(canvas, ((0, 0), (size, size)), image)
    gray = [(data[i] * 3 + data[i+1] * 6 + data[i+2]) / 10
            for i in range(0, len(data), 4)]
    brightness = sum(gray) / len(gray)
    edge = sum(abs(gray[j] - gray[j+1]) for j in range(len(gray)-1) if j % size != size-1)
    detail = edge / (size * (size-1))
    light = "low light" if brightness < 52 else "bright" if brightness > 170 else None
    return min(1, detail / 40), 35 <= brightness <= 230 and detail >= 7, light


def classify(image):
    try:
        import Vision
        request = Vision.VNClassifyImageRequest.alloc().init()
        handler = Vision.VNImageRequestHandler.alloc().initWithCGImage_options_(image, {})
        success, _ = handler.performRequests_error_([request], None)
        if success:
            return list(dict.fromkeys(result.identifier() for result in request.results()[:4]
                                      if result.confidence() >= 0.35))
    except (AttributeError, ImportError, RuntimeError, ValueError):
        pass
    return []
