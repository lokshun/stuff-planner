-- CONTRAT
-- Seuil d'amélioration et pourcentage de gain d'un delta de Scoring. Pur : aucun appel à l'API WoW.
-- Charger après Engine/Totals.lua (Scoring l'appelle à chaque calcul de delta).
--   ns.Threshold.minPct() -> seuil en % du score retiré (défaut 1, borné à 0..5)
--   ns.Threshold.set(value) -> vrai si le seuil change ; nil ou non-nombre : défaut. Passer par
--     Scoring.setMinPct (cache des deltas vidé).
--   ns.Threshold.apply(delta, before, player, profile, data) -> delta modifié sur place :
--     0 < abs < max(MIN_POINTS, minPct % de before) : abs = 0, marginal = true (« ~ équivalent ») ;
--     pct = abs / Totals.equipped(player, profile) * 100, nil si ce total vaut 0 ; total = ce total (Format.gain) ;
--     empty = true si before vaut 0 (emplacement vide ou objet porté sans valeur).
--   ns.Threshold.reset() -> oublie les totaux portés gardés (par instantané et profil).
--   MIN_POINTS = 0,5 : plancher du seuil en points.

local _, ns = ...

local Threshold = {}
ns.Threshold = Threshold

local DEFAULT_PCT, MAX_PCT = 1, 5
Threshold.MIN_POINTS = 0.5

local WEAK_KEYS = { __mode = "k" }
local minPct = DEFAULT_PCT
local totals = setmetatable({}, WEAK_KEYS)

function Threshold.minPct()
    return minPct
end

function Threshold.set(value)
    value = type(value) == "number" and math.max(0, math.min(MAX_PCT, value)) or DEFAULT_PCT
    if value == minPct then
        return false
    end
    minPct = value
    return true
end

function Threshold.reset()
    totals = setmetatable({}, WEAK_KEYS)
end

local function equippedTotal(player, profile, data)
    local byProfile = totals[player]
    if not byProfile then
        byProfile = setmetatable({}, WEAK_KEYS)
        totals[player] = byProfile
    end
    local total = byProfile[profile]
    if total == nil then
        total = ns.Totals.equipped(player, profile, data)
        byProfile[profile] = total
    end
    return total
end

function Threshold.apply(delta, before, player, profile, data)
    local floor = math.max(Threshold.MIN_POINTS, minPct / 100 * before)
    if delta.abs > 0 and delta.abs < floor then
        delta.abs, delta.marginal = 0, true
    end
    local total = equippedTotal(player, profile, data)
    delta.pct = total > 0 and delta.abs / total * 100 or nil
    delta.total = total
    delta.empty = before == 0 or nil
    return delta
end
