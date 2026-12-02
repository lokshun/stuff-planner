-- CONTRAT
-- DPS d'arme selon l'emplacement. Pur : aucun appel à l'API WoW. Charger avant Engine/Scoring.lua.
-- La base garde DPS sur l'objet ; le poids dépend de l'emplacement (WoWSims : PseudoStatMainHandDps,
-- PseudoStatOffHandDps, PseudoStatRangedDps).
--   ns.WeaponDps.KEYS = {[slot]=clé} : 17 -> "OH_DPS", 18 -> "RANGED_DPS" (16 et le reste : "DPS")
--   slotStats(stats, slot) -> stats (même table si rien à renommer) ou copie où DPS devient la clé de slot
--   weight(weights, key) -> weights.DPS pour OH_DPS ou RANGED_DPS sans poids propre (nil) ; nil sinon.
--     Un poids propre nul (0) est gardé : pas de repli (chasseur : DPS de mêlée sans valeur).

local _, ns = ...

local WeaponDps = {}
ns.WeaponDps = WeaponDps

local KEYS = { [17] = "OH_DPS", [18] = "RANGED_DPS" }
WeaponDps.KEYS = KEYS

local SLOT_KEYS = {}
for _, key in pairs(KEYS) do
    SLOT_KEYS[key] = true
end

function WeaponDps.slotStats(stats, slot)
    local key = KEYS[slot]
    if not (key and stats and stats.DPS) then
        return stats
    end
    local copy = {}
    for name, value in pairs(stats) do
        copy[name] = value
    end
    copy[key], copy.DPS = (copy[key] or 0) + copy.DPS, nil
    return copy
end

function WeaponDps.weight(weights, key)
    if SLOT_KEYS[key] then
        return weights.DPS
    end
    return nil
end
