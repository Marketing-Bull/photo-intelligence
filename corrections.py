"""Per-library corrections and photo summaries, stored separately from the moment index."""

from collections import defaultdict
from contextlib import closing
from datetime import datetime, timezone
import hashlib
import json
from pathlib import Path
import sqlite3
import unicodedata
from uuid import uuid4


ROOT_CATEGORIES = {
    "people": "People", "animals": "Animals", "food-and-drink": "Food & Drink",
    "nature-and-outdoors": "Nature & Outdoors", "places-and-travel": "Places & Travel",
    "sports-and-fitness": "Sports & Fitness", "events-and-celebrations": "Events & Celebrations",
    "work-and-products": "Work & Products", "art-and-performance": "Art & Performance",
    "vehicles-and-transit": "Vehicles & Transit", "screens-and-text": "Screens & Text", "daily-life": "Daily Life",
}
SUBCATEGORIES = {
    "cooking": ("Cooking", "food-and-drink"), "serving": ("Serving", "food-and-drink"),
    "plated-food": ("Plated Food", "food-and-drink"), "hiking": ("Hiking", "nature-and-outdoors"),
    "wildlife": ("Wildlife", "animals"), "live-performance": ("Live Performance", "art-and-performance"),
}
FACETS = ("subject", "action", "setting", "framing", "visibleText")


def normalized(value):
    decomposed = unicodedata.normalize("NFKD", value).casefold()
    return " ".join("".join(char for char in decomposed if not unicodedata.combining(char)).split())


def clean_name(value, limit=100):
    if not isinstance(value, str):
        raise ValueError("Enter a name or description.")
    value = " ".join(value.split())
    if not value or len(value) > limit:
        raise ValueError(f"Enter 1 to {limit} characters.")
    return value


def unique_names(values):
    if not isinstance(values, list) or len(values) > 24:
        raise ValueError("Use up to 24 values.")
    return list({normalized(clean_name(value)): clean_name(value) for value in values}.values())


def apple_person(name, identifier=None):
    name = " ".join((name or "").split())
    if not name or name == "_UNKNOWN_":
        return None
    key = str(identifier).lower() if identifier else "name:" + normalized(name)
    return {"id": "apple:" + key, "name": name}


def timestamp():
    return datetime.now(timezone.utc).isoformat(timespec="seconds")


def target_key(asset, tick):
    return f"{asset}:{tick}"


class CorrectionsStore:
    def __init__(self, library, index_directory=None):
        directory = (Path(index_directory) / "Corrections" if index_directory else
                     Path.home() / "Library/Application Support/Photo Intelligence/Local Corrections")
        directory = directory.expanduser().resolve()
        if any(part.casefold().endswith(".photoslibrary") for part in directory.parts):
            raise ValueError("Local corrections need a folder outside the Photos library.")
        key = hashlib.sha256(str(Path(library).expanduser().resolve()).encode()).hexdigest()
        self.path = directory / f"{key}.sqlite3"

    def connect(self, write=False):
        if self.path.is_symlink():
            raise ValueError("Local corrections must use a regular file.")
        if not write:
            db = sqlite3.connect(self.path.as_uri() + "?mode=ro", uri=True)
            db.execute("PRAGMA query_only=ON")
            return db
        self.path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
        self.path.touch(mode=0o600, exist_ok=True)
        db = sqlite3.connect(self.path)
        db.executescript("""
            CREATE TABLE IF NOT EXISTS entries (
                kind TEXT NOT NULL, key TEXT NOT NULL, body TEXT NOT NULL, PRIMARY KEY(kind, key)
            );
            CREATE TABLE IF NOT EXISTS undo (
                id INTEGER PRIMARY KEY, previous TEXT NOT NULL
            );
        """)
        return db

    def snapshot(self):
        if not self.path.exists():
            return {}
        with closing(self.connect()) as db:
            return {(kind, key): json.loads(body) for kind, key, body in db.execute("SELECT * FROM entries")}

    def write(self, updates, *, undoable=True):
        """Read and update affected values under one transaction."""
        with closing(self.connect(write=True)) as db, db:
            db.execute("BEGIN IMMEDIATE")
            previous = []
            for kind, key, change in updates:
                row = db.execute("SELECT body FROM entries WHERE kind=? AND key=?", (kind, key)).fetchone()
                old = json.loads(row[0]) if row else None
                new = change(old or {}) if callable(change) else change
                if new != old:
                    previous.append((kind, key, old))
                    self._put(db, kind, key, new)
            if previous and undoable:
                db.execute("INSERT INTO undo(previous) VALUES (?)", (json.dumps(previous),))
            return len(previous)

    def undo(self):
        if not self.path.is_file():
            return False
        with closing(self.connect(write=True)) as db, db:
            db.execute("BEGIN IMMEDIATE")
            row = db.execute("SELECT id, previous FROM undo ORDER BY id DESC LIMIT 1").fetchone()
            if not row:
                return False
            for kind, key, value in json.loads(row[1]):
                self._put(db, kind, key, value)
            db.execute("DELETE FROM undo WHERE id=?", (row[0],))
            return True

    @staticmethod
    def _put(db, kind, key, value):
        if value is None:
            db.execute("DELETE FROM entries WHERE kind=? AND key=?", (kind, key))
        else:
            db.execute("INSERT OR REPLACE INTO entries VALUES (?, ?, ?)", (kind, key, json.dumps(value)))


class Catalog:
    def __init__(self, records, entries=None):
        self.entries = entries or {}
        self.people = {}
        self.collections = {}
        self.shot_people = defaultdict(set)
        self.categories = {key: {"id": key, "name": name, "parent": "", "aliases": []}
                           for key, name in ROOT_CATEGORIES.items()}
        self.categories.update({key: {"id": key, "name": name, "parent": parent, "aliases": []}
                                for key, (name, parent) in SUBCATEGORIES.items()})
        for record in records:
            values = record.get("applePeople")
            if values is None:
                values = [apple_person(name) for name in record.get("people", [])]
            for person in values:
                if person:
                    self.people.setdefault(person["id"], dict(person, original=person["name"], aliases=[]))
        for (kind, key), value in self.entries.items():
            if kind == "person":
                self.people[key] = dict(self.people.get(key, {"id": key}), **value)
            elif kind == "category":
                self.categories[key] = dict(self.categories.get(key, {"id": key}), **value)
            elif kind == "collection":
                self.collections[key] = value
            elif kind == "target" and value.get("peopleAdd"):
                self.shot_people[key.rsplit(":", 1)[0]].update(value["peopleAdd"])
        self.person_keys = {key: {normalized(name) for name in [key, person["name"], *person["aliases"]]}
                            for key, person in self.people.items()}
        self.category_keys = defaultdict(set)
        for key, category in self.categories.items():
            for name in [key, category["name"], *category.get("aliases", [])]:
                self.category_keys[normalized(name)].add(self.canonical_category(key))

    def canonical_category(self, key):
        seen = set()
        while key in self.categories and self.categories[key].get("redirect") and key not in seen:
            seen.add(key)
            key = self.categories[key]["redirect"]
        return key

    def category_chain(self, identifier):
        chain = []
        key = self.canonical_category(identifier)
        while key and key not in chain:
            chain.append(key)
            key = self.canonical_category(self.categories.get(key, {}).get("parent", ""))
        return chain

    def category_matches(self, query, selected):
        keys = self.category_keys.get(normalized(query), set())
        return any(keys.intersection(self.category_chain(key)) for key in selected)

    def apple_ids(self, record):
        if "applePeople" in record:
            return [person["id"] for person in record["applePeople"]]
        return [person["id"] for name in record.get("people", []) if (person := apple_person(name))]

    def target(self, asset, tick):
        return self.entries.get(("target", target_key(asset, tick)), {})

    def summary(self, record):
        row = self.entries.get(("summary", record["id"]))
        return row if row and row.get("modified") == record["modified"] else None

    def effective_people(self, record, tick):
        key = record["id"]
        apple = set(self.apple_ids(record))
        whole = self.target(key, -1)
        local = set(whole.get("peopleAdd", []))
        hidden = set(whole.get("peopleRemove", []))
        if tick >= 0:
            edit = self.target(key, tick)
            local.update(edit.get("peopleAdd", []))
            hidden.update(edit.get("peopleRemove", []))
            hidden.difference_update(edit.get("peopleAdd", []))
        return [dict(self.people[person], source=("shot" if tick >= 0 and person in
                     self.target(key, tick).get("peopleAdd", []) else "local" if person in local else "photos"))
                for person in sorted((apple | local) - hidden, key=self.person_sort) if person in self.people]

    def person_sort(self, key):
        return normalized(self.people.get(key, {}).get("name", key)), key

    def effective_categories(self, record, tick, original):
        edit = self.target(record["id"], tick)
        canonical = self.canonical_category
        values = {canonical(key) for key in [*original, *edit.get("categoryAdd", [])]}
        values.difference_update(canonical(key) for key in edit.get("categoryRemove", []))
        return sorted(values, key=lambda key: (normalized(self.category_name(key)), key))

    def category_name(self, key):
        return self.categories.get(key, {}).get("name", key)

    def people_keywords(self, keys):
        return {name for key in keys for name in self.person_keys.get(key, ())}

    def asset_view(self, record):
        people = self.effective_people(record, -1)
        keys = {person["id"] for person in people} | self.shot_people.get(record["id"], set())
        summary = self.summary(record)
        return dict(record, people=list(dict.fromkeys(person["name"] for person in people)), peopleDetails=people,
                    personKeys=sorted(self.people_keywords(keys)),
                    photoSummary=summary)

    def details(self):
        return {
            "peopleDetails": [self.people[key] for key in sorted(self.people, key=self.person_sort)],
            "categoryDetails": sorted(
                [dict(category, parent=self.canonical_category(category.get("parent", "")))
                 for category in self.categories.values() if not category.get("redirect")],
                key=lambda category: normalized(category["name"]),
            ),
            "collections": sorted([{"id": key, "name": item["name"], "count": len(item.get("items", []))}
                                   for key, item in self.collections.items()], key=lambda row: normalized(row["name"])),
        }

    def collection_ids(self, key):
        if key in self.collections:
            return set(self.collections[key].get("items", []))
        names = [row for row in self.collections.values() if normalized(row["name"]) == normalized(key)]
        return {item for row in names for item in row.get("items", [])}

    def save_collection(self, store, fields):
        name = clean_name(fields.get("name"))
        key = next((key for key, item in self.collections.items() if normalized(item["name"]) == normalized(name)),
                   "collection:" + uuid4().hex)
        store.write([("collection", key, lambda row: dict(row, name=name))])

    def change_collection(self, store, key, moment, mode):
        if not isinstance(key, str) or key not in self.collections or mode not in ("add", "remove"):
            raise ValueError("Select a collection and choose Add or Remove.")

        def update(row):
            items = row.get("items", [])
            if mode == "add" and moment not in items:
                items = [*items, moment]
            if mode == "remove":
                items = [item for item in items if item != moment]
            return dict(row, items=items)

        store.write([("collection", key, update)])

    def save_person(self, store, fields):
        key = fields.get("key") or "local:" + uuid4().hex
        if not isinstance(key, str) or (fields.get("key") and key not in self.people):
            raise ValueError("Select a person from the catalog.")
        name = clean_name(fields.get("name"))
        aliases = [value for value in unique_names(fields.get("aliases", [])) if normalized(value) != normalized(name)]
        store.write([("person", key, {"name": name, "aliases": aliases})])

    def save_category(self, store, fields):
        key = fields.get("key") or "category:" + uuid4().hex
        if not isinstance(key, str):
            raise ValueError("Select an active category.")
        current = self.categories.get(key, {})
        if fields.get("key") and (not current or current.get("redirect")):
            raise ValueError("Select an active category.")
        parent = fields.get("parent", "")
        if not isinstance(parent, str) or (parent and (parent not in self.categories or key in self.category_chain(parent) or
                       self.canonical_category(parent) != parent)):
            raise ValueError("Choose a category outside this category and its subgroups.")
        name = clean_name(fields.get("name"))
        if any(other["id"] != key and not other.get("redirect") and
               normalized(other["name"]) == normalized(name) for other in self.categories.values()):
            raise ValueError("A category with this name already exists. Use that category or choose a different name.")
        aliases = list(current.get("aliases", []))
        if current.get("name") and normalized(current["name"]) != normalized(name):
            aliases.append(current["name"])
        store.write([("category", key, {"name": name, "parent": parent, "aliases": list(dict.fromkeys(aliases))})])

    def merge_category(self, store, fields):
        source, destination = fields.get("key"), fields.get("value")
        if (not isinstance(source, str) or not isinstance(destination, str) or
            source == destination or source not in self.categories or destination not in self.categories or
            self.canonical_category(source) != source or self.canonical_category(destination) != destination or
            source in self.category_chain(destination)):
            raise ValueError("Choose two different categories. A category cannot merge into its own subgroup.")
        value = {key: entry for key, entry in self.categories[source].items() if key != "id"}
        store.write([("category", source, dict(value, redirect=destination))])

    def target_update(self, fields):
        field = fields.get("field")
        if field not in ("people", "category", "tag", *FACETS):
            raise ValueError("Select a field to edit.")
        if field in FACETS:
            value = fields.get("value", "")
            if not isinstance(value, str):
                raise ValueError("Enter a value to save.")
            value = clean_name(value, 200) if value.strip() else ""

            def update(current):
                facets = dict(current.get("facets", {}))
                if value:
                    facets[field] = value
                else:
                    facets.pop(field, None)
                return dict(current, facets=facets, editedAt=timestamp())
            return update
        value = clean_name(fields.get("value"), 300)
        if field == "people" and value not in self.people:
            raise ValueError("Select a person from the catalog.")
        if field == "category":
            value = self.canonical_category(value)
            if value not in self.categories:
                raise ValueError("Select a category from the catalog.")
        operation = fields.get("mode")
        if operation not in ("add", "remove", "reset"):
            raise ValueError("Choose Add, Remove, or Reset.")

        def update(current):
            added, removed = field + "Add", field + "Remove"
            key = normalized(value)
            add = {normalized(item): item for item in current.get(added, [])}
            remove = {normalized(item): item for item in current.get(removed, [])}
            add.pop(key, None)
            remove.pop(key, None)
            if operation == "add":
                add[key] = value
            if operation == "remove":
                remove[key] = value
            return dict(current, **{added: sorted(add.values()), removed: sorted(remove.values())},
                        editedAt=timestamp())
        return update

    def effective_tags(self, edit, original):
        tags = {normalized(value): value for value in [*original, *edit.get("tagAdd", [])]}
        for value in edit.get("tagRemove", []):
            tags.pop(normalized(value), None)
        return list(tags.values())
