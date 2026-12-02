"""CONTRAT
Effets d'objets du client Forever (wago.tools, même build que sources/wago.py) et valeurs chiffrées à la main.
  TABLES -> tables lues ici (ItemEffect, ItemXItemEffect ; SpellEffect vient de wago.TABLES)
  USE, EQUIP, PROC -> drapeaux du champ `effect` (somme) : Utiliser, Équipé hors stats, Chance au toucher
  STAT_AURAS -> auras d'un effet « Équipé » déjà comptées dans les stats (wago, scans), ou utilitaires sans
    valeur de combat (vitesse de course, furtivité) : ignorées
  fetch(cache_dir, opener=None) -> dossier cache_dir/BUILD complété ; RuntimeError si réseau en échec
  load_effects(source_dir) -> {itemID: drapeaux > 0}, sans réseau ; ValueError si une colonne a disparu
  load_values(path) -> {itemID: {SPEC | "ALL": {STAT: nombre}}} depuis tools/effect_values.json
    (clés commençant par « _ » ignorées : sources, notes) ; fichier absent : {}
  add_effects(items, effects, values) -> nouveaux enregistrements : `effect` (drapeaux) et `effectStats`
    (valeurs de la table) posés quand ils existent
Déclencheurs d'ItemEffect.TriggerType : 0 Utiliser, 1 Équipé, 2 Chance au toucher ; les autres (apprendre
une recette…) sont ignorés. Un effet « Équipé » dont toutes les auras sont dans STAT_AURAS est une stat.
"""

import json
from pathlib import Path

from sources import cache, wago

TABLES = ("ItemEffect", "ItemXItemEffect")
COLUMNS = {
    "ItemEffect": ("ID", "TriggerType", "SpellID"),
    "ItemXItemEffect": ("ID", "ItemEffectID", "ItemID"),
    "SpellEffect": ("ID", "SpellID", "EffectAura"),
}
USE, EQUIP, PROC = 1, 2, 4
TRIGGERS = {0: USE, 1: EQUIP, 2: PROC}
# Auras de stats (SpellAuraNames) : 13 dégâts des sorts, 22 résistance, 29 caractéristique, 30 compétence,
# 34 points de vie, 47 parade, 49 esquive, 51 blocage, 52 critique, 54 toucher, 55 toucher des sorts,
# 57 et 71 critique des sorts, 85 régénération de mana, 98 compétence d'arme, 99 et 124 puissance d'attaque,
# 115 et 135 soins, 123 pénétration des sorts, 158 valeur de blocage, 161 régénération de vie, 189 cote ;
# utilitaires : 16, 17 et 154 furtivité et sa détection, 31 vitesse de course.
STAT_AURAS = frozenset({0, 13, 16, 17, 22, 29, 30, 31, 34, 47, 49, 51, 52, 54, 55, 57, 71, 85, 98, 99, 115, 123,
                        124, 135, 154, 158, 161, 189})


def fetch(cache_dir, opener=None):
    urls = {f"{table}.csv": wago.URL.format(table=table, build=wago.BUILD) for table in TABLES}
    return cache.complete(Path(cache_dir) / wago.BUILD, urls, opener)


def _auras(source_dir):
    auras = {}
    for row in wago.read_table(source_dir, "SpellEffect", COLUMNS["SpellEffect"]).values():
        auras.setdefault(int(row["SpellID"]), set()).add(int(row["EffectAura"]))
    return auras


def _flag(row, auras):
    flag = TRIGGERS.get(int(row["TriggerType"]))
    spell = int(row["SpellID"])
    if flag is None or spell <= 0:
        return 0
    if flag == EQUIP and auras.get(spell, {0}) <= STAT_AURAS:
        return 0
    return flag


def load_effects(source_dir):
    effects = wago.read_table(source_dir, "ItemEffect", COLUMNS["ItemEffect"])
    links = wago.read_table(source_dir, "ItemXItemEffect", COLUMNS["ItemXItemEffect"])
    auras = _auras(source_dir)
    flags = {}
    for link in links.values():
        effect = effects.get(int(link["ItemEffectID"]))
        flag = _flag(effect, auras) if effect else 0
        if flag:
            item_id = int(link["ItemID"])
            flags[item_id] = flags.get(item_id, 0) | flag
    return flags


def load_values(path):
    path = Path(path)
    if not path.exists():
        return {}
    raw = json.loads(path.read_text(encoding="utf-8"))
    values = {}
    for item_id, by_spec in raw.items():
        if item_id.startswith("_"):
            continue
        kept = {spec: stats for spec, stats in by_spec.items() if not spec.startswith("_")}
        if kept:
            values[int(item_id)] = kept
    return values


def add_effects(items, effects, values):
    result = []
    for item in items:
        extra = {}
        if effects.get(item["id"]):
            extra["effect"] = effects[item["id"]]
        if values.get(item["id"]):
            extra["effectStats"] = values[item["id"]]
        result.append({**item, **extra} if extra else item)
    return result
