-- CONTRAT
-- Effets d'objets (Utiliser, Équipé hors stats, Chance au toucher : champ `effect` de la base) : valeurs
-- chiffrées à la main (`effectStats`, tools/effect_values.json) et objets « à juger ». Pur : aucun appel
-- à l'API WoW. Charger avant Engine/Scoring.lua.
--   ns.Effects.values(fields, profile) -> {STAT=n} | nil : effectStats[profile.spec], sinon effectStats.ALL
--   ns.Effects.stats(stats, fields, profile) -> stats plus les valeurs d'effet (nouvelle table), ou stats
--     tel quel sans valeur ; fields nil : stats
--   ns.Effects.uncertain(fields, profile) -> bool : effet (fields.effect) sans valeur pour la spé
--   ns.Effects.protect(options, player, profile, data) -> options d'anneau ou de bijou sans celles qui
--     retirent un objet porté « à juger », s'il en reste une (il n'est jamais remplacé d'office)
--   ns.Effects.mark(delta, fields, player, profile, data) -> delta.uncertain = true si l'objet proposé, son
--     partenaire (delta.partner) ou un objet retiré (delta.removed) est « à juger » ; delta nil : rien

local _, ns = ...

local Effects = {}
ns.Effects = Effects

function Effects.values(fields, profile)
    local byKey = fields and fields.effectStats
    if not byKey then
        return nil
    end
    return profile and profile.spec and byKey[profile.spec] or byKey.ALL
end

function Effects.stats(stats, fields, profile)
    local values = Effects.values(fields, profile)
    if not values then
        return stats
    end
    local total = {}
    for key, value in pairs(stats or {}) do
        total[key] = value
    end
    for key, value in pairs(values) do
        total[key] = (total[key] or 0) + value
    end
    return total
end

function Effects.uncertain(fields, profile)
    return fields ~= nil and fields.effect ~= nil and Effects.values(fields, profile) == nil
end

local function wornUncertain(slot, player, profile, data)
    local itemID = player.equipped[slot]
    return itemID ~= nil and Effects.uncertain(data.item(itemID), profile)
end

function Effects.protect(options, player, profile, data)
    local kept = {}
    for _, option in ipairs(options) do
        if not wornUncertain(option.slot, player, profile, data) then
            kept[#kept + 1] = option
        end
    end
    return #kept > 0 and kept or options
end

function Effects.mark(delta, fields, player, profile, data)
    if not delta then
        return
    end
    local uncertain = Effects.uncertain(fields, profile)
        or (delta.partner ~= nil and Effects.uncertain(data.item(delta.partner), profile))
    for _, slot in ipairs(delta.removed or {}) do
        uncertain = uncertain or wornUncertain(slot, player, profile, data)
    end
    delta.uncertain = uncertain or nil
end
