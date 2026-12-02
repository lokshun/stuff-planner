"""CONTRAT
Valide les enregistrements de la base avant écriture ; aucune lecture de fichier.
  validate(tables) -> [Finding], erreurs bloquantes d'abord ; tables = {"quests", "items", "origins", "instances", "npcs"}
  Finding : category, blocking, count, examples (3 identifiants triés au plus)
  report_lines(findings) -> une ligne par catégorie
Bloquant : doublons, origine sans cible, prérequis négatif ou sur soi-même, niveau < 1, conditions de quête mal
formées (paires d'entiers, quêtes liées > 0 et ≠ soi, maxLevel ≥ 1), quête d'événement restante, niveaux
d'instance inversés, boss en double dans l'ordre, donneur ou PNJ de rendu absent de `npcs`, position ou lieu d'objectif hors de [0, 1],
départ de quête mal formé (startKind hors schema.START_KINDS, startX et startY ensemble, dans [0, 1], avec startMap). Le reste signale des manques connus des sources, sans arrêter la construction
(dont les reliques à `effect` sans `effectStats` : tools/effect_values.json à compléter).
"""

from collections import Counter
from dataclasses import dataclass

import schema

MAX_LEVEL = 60
MAX_EXAMPLES = 3
ESTIMATED_CONFIDENCE = 1
EVENT_FLAG = 2
RELIC_SLOT = 28
DUPLICATE_LABELS = {
    "quests": "doublons de quêtes",
    "items": "doublons d'objets",
    "origins": "doublons d'origines",
    "instances": "doublons d'instances",
    "npcs": "doublons de PNJ",
}


@dataclass(frozen=True)
class Finding:
    category: str
    blocking: bool
    count: int
    examples: list


def _finding(category, blocking, ids):
    unique = sorted(set(ids))
    return Finding(category, blocking, len(unique), unique[:MAX_EXAMPLES])


def _duplicates(tables):
    for table, label in DUPLICATE_LABELS.items():
        counts = Counter(record["id"] for record in tables[table])
        yield label, True, [record_id for record_id, count in counts.items() if count > 1]


def _flat(prereq):
    for entry in prereq:
        if isinstance(entry, list):
            yield from entry
        else:
            yield entry


def _origin_checks(tables):
    items = {record["id"] for record in tables["items"]}
    quests = {record["id"] for record in tables["quests"]}
    instances = {record["id"] for record in tables["instances"]}
    kinds = schema.ORIGIN_KINDS
    no_quest, no_instance, bad_kind = [], [], []
    for origin in tables["origins"]:
        for entry in origin["entries"]:
            kind, target = entry[0], entry[1]
            if kind == kinds["quest"]:
                if target not in quests:
                    no_quest.append(origin["id"])
            elif kind in (kinds["dungeon"], kinds["raid"]):
                if target not in instances:
                    no_instance.append(origin["id"])
            elif kind not in (kinds["craft"], kinds["world"]):
                bad_kind.append(origin["id"])
    yield "origines sans objet", True, [o["id"] for o in tables["origins"] if o["id"] not in items]
    yield "origines sans quête", True, no_quest
    yield "origines sans instance", True, no_instance
    yield "origines de type inconnu", True, bad_kind
    with_origin = {origin["id"] for origin in tables["origins"]}
    yield "objets sans source", False, items - with_origin


def _quest_checks(tables):
    quests = tables["quests"]
    known = {quest["id"] for quest in quests}
    items = {item["id"] for item in tables["items"]}
    yield "prérequis invalides", True, [
        q["id"] for q in quests if any(p <= 0 or p == q["id"] for p in _flat(q["prereq"]))
    ]
    yield "prérequis absents de la base", False, [
        q["id"] for q in quests if any(p > 0 and p not in known for p in _flat(q["prereq"]))
    ]
    yield "récompenses absentes de la base", False, [
        q["id"] for q in quests if any(i not in items for i in q["rewards"] + q["choices"])
    ]
    yield "niveaux de quête invalides", True, [
        q["id"] for q in quests if q["level"] < 1 or q["reqLevel"] < 1
    ]
    yield "quêtes : niveau requis > niveau", False, [
        q["id"] for q in quests if q["reqLevel"] > q["level"]
    ]
    yield "quêtes de niveau > 60", False, [q["id"] for q in quests if q["level"] > MAX_LEVEL]
    yield "conditions de quête invalides", True, [q["id"] for q in quests if not _conditions_ok(q)]
    yield "quêtes d'événement restantes", True, [q["id"] for q in quests if (q.get("flags") or 0) & EVENT_FLAG]
    yield "quêtes liées absentes de la base", False, [
        q["id"] for q in quests if any(linked not in known for linked in _linked(q))
    ]


def _is_int(value):
    return isinstance(value, int) and not isinstance(value, bool)


def _linked(quest):
    return list(quest.get("exclusive") or ()) + [quest[key] for key in ("parent", "next") if quest.get(key) is not None]


def _conditions_ok(quest):
    pairs = [quest.get(key) for key in ("skill", "minRep", "maxRep") if quest.get(key) is not None]
    if any(not (isinstance(pair, list) and len(pair) == 2 and all(map(_is_int, pair))) for pair in pairs):
        return False
    if quest.get("maxLevel") is not None and not (_is_int(quest["maxLevel"]) and quest["maxLevel"] >= 1):
        return False
    return all(_is_int(linked) and 0 < linked != quest["id"] for linked in _linked(quest))


def _item_checks(tables):
    items = tables["items"]
    yield "niveaux d'objet invalides", True, [
        i["id"] for i in items if i["ilvl"] < 1 or i["reqLevel"] < 1
    ]
    yield "objets : niveau requis > 60", False, [i["id"] for i in items if i["reqLevel"] > MAX_LEVEL]
    yield "objets : niveau requis > niveau d'objet", False, [
        i["id"] for i in items if i["reqLevel"] > i["ilvl"]
    ]
    yield "objets sans stats", False, [i["id"] for i in items if not i["stats"]]
    yield "objets à stats estimées", False, [
        i["id"] for i in items if i["confidence"] == ESTIMATED_CONFIDENCE
    ]
    yield "reliques sans valeur d'effet", False, [
        i["id"] for i in items if i.get("slot") == RELIC_SLOT and i.get("effect") and not i.get("effectStats")
    ]


def _instance_checks(tables):
    instances = tables["instances"]
    yield "niveaux d'instance inversés", True, [
        record["id"]
        for record in instances
        if record.get("minLevel") is not None
        and record.get("maxLevel") is not None
        and record["minLevel"] > record["maxLevel"]
    ]
    yield "boss en double dans l'ordre", True, [
        record["id"] for record in instances if len(set(record.get("bosses") or ())) != len(record.get("bosses") or ())
    ]
    yield "instances sans ordre de boss", False, [record["id"] for record in instances if not record.get("bosses")]
    yield "boss à butin hors de l'ordre", False, sorted(_unordered_bosses(tables))


def _unordered_bosses(tables):
    ordered = {record["id"]: set(record.get("bosses") or ()) for record in tables["instances"]}
    kinds = (schema.ORIGIN_KINDS["dungeon"], schema.ORIGIN_KINDS["raid"])
    found = set()
    for origin in tables["origins"]:
        for entry in origin["entries"]:
            npc = entry[3] if len(entry) > 3 else None
            if entry[0] in kinds and npc and entry[1] in ordered and ordered[entry[1]] and npc not in ordered[entry[1]]:
                found.add(entry[1])
    return found


def _npc_checks(tables):
    npcs = {record["id"] for record in tables["npcs"]}
    yield "donneurs absents de la base", True, [
        q["id"] for q in tables["quests"] if q.get("starter") is not None and q["starter"] not in npcs
    ]
    yield "positions de PNJ hors carte", True, [
        n["id"] for n in tables["npcs"] if not (0 <= n["x"] <= 1 and 0 <= n["y"] <= 1)
    ]
    yield "PNJ de rendu absents de la base", True, [
        q["id"] for q in tables["quests"] if q.get("ender") is not None and q["ender"] not in npcs
    ]
    yield "lieux d'objectif invalides", True, [q["id"] for q in tables["quests"] if not _objective_ok(q)]
    yield "départs de quête invalides", True, [q["id"] for q in tables["quests"] if not _start_ok(q)]


def _start_ok(quest):
    if quest.get("startKind") not in (None, *schema.START_KINDS.values()):
        return False
    x, y = quest.get("startX"), quest.get("startY")
    if x is None and y is None:
        return True
    return None not in (x, y, quest.get("startMap")) and 0 <= x <= 1 and 0 <= y <= 1


def _objective_ok(quest):
    point = [quest.get(key) for key in ("objMap", "objX", "objY")]
    if all(value is None for value in point):
        return True
    return None not in point and 0 <= point[1] <= 1 and 0 <= point[2] <= 1


def validate(tables):
    checks = (
        _duplicates, _origin_checks, _quest_checks, _item_checks, _instance_checks, _npc_checks,
    )
    found = [
        _finding(category, blocking, ids)
        for check in checks
        for category, blocking, ids in check(tables)
        if ids
    ]
    return sorted(found, key=lambda finding: not finding.blocking)


def report_lines(findings):
    lines = []
    for finding in findings:
        label = "ERREUR" if finding.blocking else "Avertissement"
        examples = ", ".join(str(example) for example in finding.examples)
        lines.append(f"{label} {finding.category} : {finding.count} (ex. {examples})")
    return lines
