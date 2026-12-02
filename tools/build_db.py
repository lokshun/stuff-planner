"""CONTRAT
Construit StuffPlanner_Data : lecture des sources, puis écriture par emit_lua.
  build(source_dir, out_dir, interfaces, quests=None, items=None, recipes=None, crafts=None, drops=(), instances=(),
        npcs=(), npc_names=None, report=None, overlay=None, era_items=(), quest_names=None, item_names=None,
        neighbors=None, blacklist=(), object_names=None)
    -> {"quests": n, "items": n, "origins": n, "instances": n, "npcNames": n, "questNames": n, "itemNames": n, "eraItems": n,
        "instanceQuests": n, "worldDrops": n, "memory": octets,
        "eraMemory": octets, "blacklisted": n, "events": n, "starts": {type: n} (quêtes à récompense par type de
        départ, sources/quest_starts.py), "unknownStarts": [questID...] (à récompense, sans aucun lieu)} ; blacklist ({questID}, questie.load_blacklist) et
    quêtes d'événement (specialFlags 2) retirées avant tout ;
    npc_names ({langue: {npcID: nom}}) réduit aux donneurs, aux boss et aux créatures du butin de monde, un fichier par langue ; quest_names,
    item_names (même forme) réduits aux quêtes et objets émis, object_names aux objets du monde de départ : repli des noms du client ; `quests` et `items`
    remplacent les fichiers de source_dir ; overlay ({"quests": {id: champs}}, tools/overlay.json
    de merge_exports.py) devient Overlay.lua, sa table `world` des origines (precompute.world_drops sur neighbors) ; `origins` est précalculé ; seuls les objets ayant une
    origine sont émis ; era_items (precompute.era_differences) réduit aux objets émis sans `forever`, écrit
    dans EraItems.lua ; neighbors ({uiMapID: [uiMapID...]}, sources/zones.py) devient Neighbors.lua ; `memory` : estimation en jeu (lua_memory) hors EraItems, `eraMemory` : EraItems seul ; report(ligne) reçoit le rapport
    de validation ; ValueError sans rien écrire si une erreur bloquante est trouvée
  read_interfaces(addon_dir) -> {"Camelot": 16001, ...}, lu dans les TOC de l'addon principal
  overlay_starters(overlay) -> {npcID} : donneurs observés en jeu (overlay quests.starter), PNJ et noms émis
    comme ceux de la base
Sources (cache dans tools/cache) : QuestieDB, wago.tools (Forever et Classic Era), NorgannonDB, Spyglass,
CMaNGOS classic-db puis ForeverChanges (répartition fixes / choix des récompenses de quête).
Quêtes en liste noire Questie ou d'événement (specialFlags 2) retirées (compteur affiché).
Quêtes absentes de la base Classic de QuestieDB et objets absents d'ItemSparse Classic Era : forever = 1.
Effets d'objets : sources/wago_effects.py, valeurs chiffrées à la main dans tools/effect_values.json.
Départs de quête : sources/quest_starts.py, corrections à la main dans tools/starter_fixes.json (prioritaires) ;
quêtes à récompense sans aucun lieu listées dans build/unknown_starts.txt.
Usage : python tools/build_db.py ; affiche les comptes en une ligne.
"""

import json
import re
import sys
from pathlib import Path

import emit_lua
import lua_memory
import merge_exports
import precompute
import schema
import validate_db
from sources import (
    cmangos, foreverchanges, norgannon, quest_starts, quest_steps, questie, spyglass, wago, wago_effects, wago_era,
    zones,
)

ROOT = Path(__file__).resolve().parents[1]
DEFAULT_SOURCES = ROOT / "tools" / "tests" / "fixtures"
CACHE_DIR = ROOT / "tools" / "cache"
ADDON_DIR = ROOT / "StuffPlanner"
OUT_DIR = ROOT / "StuffPlanner_Data"
OVERLAY = ROOT / "tools" / "overlay.json"
STARTER_FIXES = ROOT / "tools" / "starter_fixes.json"
EFFECT_VALUES = ROOT / "tools" / "effect_values.json"
UNKNOWN_STARTS = ROOT / "build" / "unknown_starts.txt"
TABLES = ("quests", "items")


def read_interfaces(addon_dir):
    interfaces = {}
    for toc in sorted(Path(addon_dir).glob("StuffPlanner_*.toc")):
        match = re.search(r"^## Interface:\s*(\d+)", toc.read_text(encoding="utf-8"), re.MULTILINE)
        if not match:
            raise ValueError(f"{toc.name} : ## Interface introuvable")
        interfaces[toc.stem.removeprefix("StuffPlanner_")] = int(match.group(1))
    return interfaces


def _bosses(origins):
    raid_kinds = (schema.ORIGIN_KINDS["dungeon"], schema.ORIGIN_KINDS["raid"], schema.ORIGIN_KINDS["world"])
    return {
        entry[3] for origin in origins for entry in origin["entries"]
        if entry[0] in raid_kinds and len(entry) > 3 and entry[3]
    }


# Une langue ne charge que son fichier : l'anglais comble ses trous, plutôt que le repli « Quest #id ».
def _wanted_names(by_locale, wanted):
    english = {key: name for key, name in (by_locale or {}).get("enUS", {}).items() if key in wanted}
    names = {}
    for locale, table in (by_locale or {}).items():
        kept = {key: name for key, name in table.items() if key in wanted}
        if kept:
            names[locale] = {**english, **kept}
    return names


def build(
    source_dir,
    out_dir,
    interfaces,
    quests=None,
    items=None,
    recipes=None,
    crafts=None,
    drops=(),
    instances=(),
    npcs=(),
    npc_names=None,
    report=None,
    overlay=None,
    era_items=(),
    quest_names=None,
    item_names=None,
    neighbors=None,
    blacklist=(),
    object_names=None,
):
    tables = {}
    for table in TABLES:
        path = Path(source_dir) / f"{table}.json"
        tables[table] = json.loads(path.read_text(encoding="utf-8"))
    if quests is not None:
        tables["quests"] = quests
    if items is not None:
        tables["items"] = items
    tables["quests"], blacklisted, events = precompute.available_quests(tables["quests"], set(blacklist))
    world = precompute.world_drops((overlay or {}).get("world", {}), neighbors or {})
    tables["origins"] = precompute.origin_records(
        tables["quests"], tables["items"], recipes or {}, drops, crafts, world
    )
    with_origin = {origin["id"] for origin in tables["origins"]}
    tables["items"] = [item for item in tables["items"] if item["id"] in with_origin]
    tables["instances"] = list(instances)
    starters = quest_steps.npc_ids(tables["quests"]) | overlay_starters(overlay)
    tables["npcs"] = [npc for npc in npcs if npc["id"] in starters]
    findings = validate_db.validate(tables)
    lines = validate_db.report_lines(findings)
    if report:
        for line in lines:
            report(line)
    if any(finding.blocking for finding in findings):
        errors = [line for line, finding in zip(lines, findings) if finding.blocking]
        raise ValueError("Base refusée : " + " ; ".join(errors))
    common = {item["id"] for item in tables["items"] if not item.get("forever")}
    era = [record for record in era_items if record["id"] in common]
    names = _wanted_names(npc_names, starters | _bosses(tables["origins"]))
    quest_names = _wanted_names(quest_names, {quest["id"] for quest in tables["quests"]})
    item_names = _wanted_names(item_names, {item["id"] for item in tables["items"]})
    object_names = _wanted_names(object_names, quest_starts.object_ids(tables["quests"]))
    emit_lua.write_addon(
        out_dir, {**tables, "eraItems": era}, interfaces, names, overlay, quest_names, item_names, neighbors, object_names
    )
    counts = {table: len(records) for table, records in tables.items()}
    counts["eraItems"] = len(era)
    counts["blacklisted"], counts["events"] = blacklisted, events
    counts["worldDrops"] = sum(
        1 for origin in tables["origins"] for entry in origin["entries"] if entry[0] == schema.ORIGIN_KINDS["world"]
    )
    counts["instanceQuests"] = sum(1 for quest in tables["quests"] if quest.get("instance"))
    counts["guessedQuests"] = sum(1 for quest in tables["quests"] if quest.get("confidence") == 2)
    counts["eraMemory"] = lua_memory.estimate({"eraItems": era})
    counts["npcNames"] = len(names.get("enUS", {}))
    counts["questNames"] = len(quest_names.get("enUS", {}))
    counts["itemNames"] = len(item_names.get("enUS", {}))
    counts["memory"] = lua_memory.estimate(tables)
    rewarded = [quest for quest in tables["quests"] if quest.get("rewards") or quest.get("choices")]
    counts["starts"] = quest_starts.counts(rewarded)
    counts["unknownStarts"] = quest_starts.unknown(rewarded)
    return counts


def _guessed(quests):
    return sum(1 for quest in quests if quest.get("confidence") == precompute.GUESSED_SPLIT)


def _split(quests, cmangos_split, forever_split):
    before = _guessed(quests)
    quests = precompute.split_rewards(quests, cmangos_split)
    after_cmangos = _guessed(quests)
    quests = precompute.split_rewards(quests, forever_split)
    remaining = _guessed(quests)
    print(
        f"Répartitions : {before - after_cmangos} par CMaNGOS, {after_cmangos - remaining} par ForeverChanges, "
        f"{remaining} devinées restantes"
    )
    return quests


def overlay_starters(overlay):
    return {fields["starter"] for fields in (overlay or {}).get("quests", {}).values() if fields.get("starter")}


def load_sources(world_items=(), extra_npcs=()):
    questie_dir = questie.fetch(CACHE_DIR / "questie")
    quests = questie.load_quests(questie_dir)
    cmangos_dir = cmangos.fetch(CACHE_DIR / "cmangos")
    quests = _split(quests, cmangos.load_quest_rewards(cmangos_dir), foreverchanges.load_split(
        foreverchanges.fetch(CACHE_DIR / "foreverchanges")
    ))
    quests = quest_steps.add_steps(quests, questie_dir)
    wago_dir = wago.fetch(CACHE_DIR / "wago")
    era_dir = wago_era.fetch(CACHE_DIR / "wago_era")
    spy_dir = spyglass.fetch(CACHE_DIR / "spyglass")
    norgannon_dir = norgannon.fetch(CACHE_DIR / "norgannon")
    npc_zones = questie.npc_zones(questie_dir)
    norgannon_drops, norgannon_instances = norgannon.load(norgannon_dir, npc_zones)
    spy_drops, spy_instances = spyglass.load_drops(spy_dir)
    drops = precompute.merge_drops(norgannon_drops, spy_drops)
    ranks = {**cmangos.load_ranks(cmangos_dir), **questie.npc_ranks(questie_dir)}
    merged = precompute.mark_rares(
        precompute.merge_instances(norgannon_instances, spy_instances), ranks, cmangos.load_random_spawns(cmangos_dir)
    )
    instances = {record["id"]: record for record in merged}
    bosses = {npc for record in merged for npc in record.get("bosses") or ()}
    bosses |= {drop["npc"] for drop in drops if drop["npc"] is not None}
    trash = cmangos.load_trash_drops(
        cmangos_dir, npc_zones, norgannon.area_instances(norgannon_dir),
        {record["id"]: bool(record.get("raid")) for record in merged}, bosses,
    )
    drops = precompute.merge_drops(drops, trash)
    scan = spyglass.load_scan(spy_dir)
    forever_items = wago.load_items(wago_dir)
    wago_effects.fetch(CACHE_DIR / "wago")
    items = wago_effects.add_effects(
        precompute.enrich_items(forever_items, scan), wago_effects.load_effects(wago_dir),
        wago_effects.load_values(EFFECT_VALUES),
    )
    known = {item["id"] for item in items}
    wanted = {item for quest in quests for item in quest["rewards"] + quest["choices"]}
    wanted |= {drop["item"] for drop in drops} | set(world_items)
    era_items = wago_era.load_items(era_dir)
    hidden = precompute.hidden_items(
        wanted - known, wago.load_bases(wago_dir), scan, era_items
    )
    quests = precompute.mark_instances(
        precompute.mark_forever(quests, questie.load_classic_quest_ids(questie_dir)),
        questie.load_quest_areas(questie_dir),
        norgannon.area_instances(norgannon_dir),
        instances,
    )
    fixes = json.loads(STARTER_FIXES.read_text(encoding="utf-8")) if STARTER_FIXES.exists() else None
    quests = quest_starts.add_starts(quests, questie_dir, norgannon.area_instances(norgannon_dir), instances, fixes)
    return {
        "quests": quests,
        "items": precompute.mark_forever(items + hidden, set(era_items)),
        "recipes": wago.load_recipes(wago_dir),
        "crafts": wago.load_crafts(wago_dir),
        "drops": drops,
        "instances": list(instances.values()),
        "npcs": questie.load_npcs(questie_dir, quest_steps.npc_ids(quests) | set(extra_npcs)),
        "npc_names": questie.load_npc_names(questie_dir),
        "quest_names": questie.load_names(questie_dir, "quest"),
        "item_names": questie.load_names(questie_dir, "item"),
        "object_names": questie.load_names(questie_dir, "object"),
        "neighbors": zones.neighbors(questie.area_map(questie_dir)),
        "blacklist": questie.load_blacklist(questie_dir),
        "era_items": precompute.era_differences(forever_items, era_items, scan),
    }


def main():
    sys.stdout.reconfigure(encoding="utf-8")
    try:
        overlay = merge_exports.load_overlay(OVERLAY) if OVERLAY.exists() else None
        sources = load_sources((overlay or {}).get("world", {}), overlay_starters(overlay))
        if overlay:
            sources["overlay"] = overlay
        counts = build(DEFAULT_SOURCES, OUT_DIR, read_interfaces(ADDON_DIR), report=print, **sources)
    except (RuntimeError, ValueError) as error:
        print(error, file=sys.stderr)
        return 1
    print(
        f"Base : {counts['quests']} quêtes, {counts['items']} objets, "
        f"{counts['origins']} objets avec origine, {counts['instances']} instances, "
        f"{counts['npcs']} PNJ placés (donneurs et rendus), {counts['eraItems']} objets différents sur Classic Era, "
        f"{counts['instanceQuests']} quêtes de donjon ou de raid, "
        f"{counts['guessedQuests']} quêtes aux récompenses devinées, "
        f"retirées : {counts['blacklisted']} en liste noire Questie, {counts['events']} d'événement, "
        f"{counts['worldDrops']} butins de monde, "
        f"noms de base : {counts['questNames']} quêtes, {counts['itemNames']} objets"
    )
    starts = ", ".join(f"{count} {kind}" for kind, count in sorted(counts["starts"].items()))
    unknown = counts["unknownStarts"]
    UNKNOWN_STARTS.parent.mkdir(exist_ok=True)
    UNKNOWN_STARTS.write_text("".join(f"{quest_id}\n" for quest_id in unknown), encoding="utf-8")
    print(f"Départs des quêtes à récompense : {starts} ; {len(unknown)} sans lieu ({UNKNOWN_STARTS.name})")
    print(f"Mémoire estimée en jeu : {counts['memory'] // 1024} Ko (Lua 5.1, 64 bits), EraItems {counts['eraMemory'] // 1024} Ko")
    return 0


if __name__ == "__main__":
    sys.exit(main())
