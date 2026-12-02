-- CONTRAT
-- Score d'objet et gain par rapport à l'équipement porté. Pur : aucun appel à l'API WoW.
-- Charger après Engine/Proficiency.lua et Engine/Masks.lua.
--   score(stats, weights, ctx) -> number ; somme de stats[clé] * poids[clé] ; poids effectifs de
--     ns.SpellWeights s'il est chargé (« dégâts et soins » ≥ dégâts + soins, dégâts ≥ école) ;
--     ctx.caps = {[clé]=plafond}, ctx.base = {[clé]=total sans l'objet} : seule la part
--     sous le plafond compte (score marginal)
--   delta(itemID, player, profile, data) -> {abs, pct, slot} | nil
--     player = Player.snapshot(), plus equippedStats = {[slot]=stats} facultatif pour les
--     objets portés absents de la base (sinon comptés vides) ; profile = {weights, caps} ;
--     data = façade DataProvider. pct = abs / score retiré * 100, nil si ce score vaut 0.
--     nil : objet inconnu, sans emplacement, non équipable (Proficiency, classMask).
--     Anneaux, bijoux : emplacement vide d'abord, sinon le plus faible. Deux-mains : comparée
--     à main droite + main gauche ; arme ou main gauche face à une deux-mains : comparée à elle.
--     Une main : main droite, ou main gauche si la classe a la double arme, le meilleur gain.
--     Stats complétées par StatValue.withDerived (DEF -> raté, critiques subis) s'il est chargé.
--     Totaux de plafond : HIT = player.meleeHit, SPELL_HIT = player.spellHit, AVOID_CRIT =
--     player.avoidCrit, moins les objets
--     retirés. Résultat en cache par (itemID, empreinte de weights et caps) : table partagée,
--     à ne pas modifier. Le cache se vide quand player n'est plus la même table. Empreinte calculée
--     une fois par table de profil : profil modifié sur place, appeler invalidate().
--   deltaFields(fields, player, profile, data [, key]) -> comme delta, pour des champs donnés
--     ({slot, itemClass, itemSubClass, classMask?, stats} : objet lu en jeu, hors base ou à suffixe) ;
--     cache par (key, empreinte) si key est donnée, aucun sinon.
--     player.equippedTypes = {[slot]=InventoryType} facultatif : objets portés hors base (deux-mains).
--   profile.fallback = {weights, caps} facultatif (profil personnalisé : poids par défaut de la classe) : si
--     abs <= 0, delta.fallback = gain selon ces poids quand il est > 0 (mêmes options d'emplacement).
--   fallbackOf(delta) -> {abs = delta.fallback, slot, fallback = true} | nil (gain > 0 ou sans repli)
--   invalidate() -> vide le cache et les empreintes (instantané ou profil modifié sur place).
--   dependsOn(itemID, data) -> {slot...} : emplacements portés dont dépend delta (anneaux,
--     bijoux : les deux ; armes, boucliers, mains gauches : 16 et 17) ; {} si inconnu.
--   slotStats(stats, slot) -> stats où DPS prend la clé de l'emplacement (ns.WeaponDps s'il est chargé) ;
--     delta compare objet et objets retirés ainsi, poids absent d'OH_DPS / RANGED_DPS : celui de DPS.
--   PLAYER_TOTALS = {[clé]=champ de l'instantané} : totaux du joueur pris en base des plafonds (toucher)
--   hasClass, hasRace : alias de ns.Masks (Engine/Masks.lua) ; faisabilité d'une quête : ns.Feasible.

local _, ns = ...

local Scoring = {}
ns.Scoring = Scoring

local MAIN_HAND_SLOT, OFF_HAND_SLOT = 16, 17

-- InventoryType -> emplacements candidats.
local SLOTS = {
    [1] = { 1 }, [2] = { 2 }, [3] = { 3 }, [4] = { 4 }, [5] = { 5 }, [20] = { 5 },
    [6] = { 6 }, [7] = { 7 }, [8] = { 8 }, [9] = { 9 }, [10] = { 10 },
    [11] = { 11, 12 }, [12] = { 13, 14 }, [16] = { 15 },
    [13] = { MAIN_HAND_SLOT }, [17] = { MAIN_HAND_SLOT }, [21] = { MAIN_HAND_SLOT },
    [14] = { OFF_HAND_SLOT }, [22] = { OFF_HAND_SLOT }, [23] = { OFF_HAND_SLOT },
    [15] = { 18 }, [25] = { 18 }, [26] = { 18 }, [28] = { 18 },
    [19] = { 19 },
}
local ONE_HAND, TWO_HAND = 13, 17
local PAIRED = { [11] = true, [12] = true }

-- Classe -> niveau d'apprentissage de la double arme (Classic).
local DUAL_WIELD = { ROGUE = 10, WARRIOR = 20, HUNTER = 20 }

-- Totaux du joueur connus par l'instantané, pour les plafonds.
local PLAYER_TOTALS = { HIT = "meleeHit", SPELL_HIT = "spellHit", AVOID_CRIT = "avoidCrit" }
Scoring.PLAYER_TOTALS = PLAYER_TOTALS

local cache, cachedPlayer = {}, nil
local WEAK_KEYS = { __mode = "k" }
local prints = setmetatable({}, WEAK_KEYS)

function Scoring.score(stats, weights, ctx)
    local caps = ctx and ctx.caps or {}
    local base = ctx and ctx.base or {}
    local total = 0
    stats = ns.StatValue and ns.StatValue.withDerived(stats) or stats
    for key, value in pairs(stats or {}) do
        local weight = ns.SpellWeights and ns.SpellWeights.weight(weights, key) or weights[key]
        weight = weight or (ns.WeaponDps and ns.WeaponDps.weight(weights, key))
        if weight then
            local cap = caps[key]
            if cap then
                value = math.min(value, math.max(0, cap - (base[key] or 0)))
            end
            total = total + value * weight
        end
    end
    return total
end

local function sortedPairs(map)
    local keys = {}
    for key in pairs(map or {}) do
        keys[#keys + 1] = key
    end
    table.sort(keys)
    local parts = {}
    for _, key in ipairs(keys) do
        parts[#parts + 1] = key .. "=" .. tostring(map[key])
    end
    return table.concat(parts, ",")
end

local function ownPrint(profile)
    local key = prints[profile]
    if not key then
        key = sortedPairs(profile.weights) .. "|" .. sortedPairs(profile.caps)
        prints[profile] = key
    end
    return key
end

local function fingerprint(profile)
    local fallback = profile.fallback
    return fallback and (ownPrint(profile) .. "#" .. ownPrint(fallback)) or ownPrint(profile)
end

function Scoring.slotStats(stats, slot)
    return ns.WeaponDps and ns.WeaponDps.slotStats(stats, slot) or stats
end

Scoring.hasClass = ns.Masks.hasClass
Scoring.hasRace = ns.Masks.hasRace

local function equippedStats(slot, player, data)
    local stats = player.equippedStats and player.equippedStats[slot]
    if stats then
        return stats
    end
    local itemID = player.equipped[slot]
    local fields = itemID and data.item(itemID)
    return fields and fields.stats or {}
end

local function sum(list)
    local total = {}
    for _, stats in ipairs(list) do
        for key, value in pairs(stats) do
            total[key] = (total[key] or 0) + value
        end
    end
    return total
end

-- Compare l'objet aux emplacements retirés ; renvoie abs, score retiré.
local function compare(stats, option, player, profile, data)
    local removed = {}
    for _, slot in ipairs(option.removed) do
        removed[#removed + 1] = Scoring.slotStats(equippedStats(slot, player, data), slot)
    end
    stats = Scoring.slotStats(stats, option.slot)
    local removedStats = sum(removed)
    local removedAll = ns.StatValue and ns.StatValue.withDerived(removedStats) or removedStats
    local base = {}
    for key, field in pairs(PLAYER_TOTALS) do
        base[key] = (player[field] or 0) - (removedAll[key] or 0)
    end
    local ctx = { caps = profile.caps, base = base }
    local before = Scoring.score(removedStats, profile.weights, ctx)
    return Scoring.score(stats, profile.weights, ctx) - before, before
end

local function result(abs, before, slot)
    return { abs = abs, pct = before ~= 0 and abs / before * 100 or nil, slot = slot }
end

local function bestOf(options, stats, player, profile, data)
    local best
    for _, option in ipairs(options) do
        local abs, before = compare(stats, option, player, profile, data)
        if not best or abs > best.abs then
            best = result(abs, before, option.slot)
        end
    end
    return best
end

local function pairedOptions(itemID, slots, player)
    local free, others = {}, {}
    for _, slot in ipairs(slots) do
        local worn = player.equipped[slot]
        if not worn then
            free[#free + 1] = slot
        elseif worn ~= itemID then
            others[#others + 1] = slot
        end
    end
    local candidates = #free > 0 and { free[1] } or others
    if #candidates == 0 then
        candidates = { slots[1] }
    end
    -- Le plus faible porté donne le plus grand gain : bestOf le retient.
    local options = {}
    for _, slot in ipairs(candidates) do
        options[#options + 1] = { slot = slot, removed = { slot } }
    end
    return options
end

local function wearsTwoHand(player, data)
    local worn = player.equippedTypes and player.equippedTypes[MAIN_HAND_SLOT]
    if worn then
        return worn == TWO_HAND
    end
    local itemID = player.equipped[MAIN_HAND_SLOT]
    local fields = itemID and data.item(itemID)
    return fields ~= nil and fields.slot == TWO_HAND
end

local function weaponOptions(fields, slots, player, data)
    local slot = slots[1]
    if fields.slot == TWO_HAND then
        return { { slot = MAIN_HAND_SLOT, removed = { MAIN_HAND_SLOT, OFF_HAND_SLOT } } }
    end
    if wearsTwoHand(player, data) then
        return { { slot = slot, removed = { MAIN_HAND_SLOT } } }
    end
    local options = { { slot = slot, removed = { slot } } }
    local dualLevel = DUAL_WIELD[player.class]
    if fields.slot == ONE_HAND and dualLevel and (player.level or 0) >= dualLevel then
        options[#options + 1] = { slot = OFF_HAND_SLOT, removed = { OFF_HAND_SLOT } }
    end
    return options
end

local function canUse(fields, player)
    local proficiency = ns.Proficiency
    return proficiency.canEquip(player.class, player.level, fields.itemClass, fields.itemSubClass)
        and Scoring.hasClass(fields.classMask, player.class)
end

local function compute(itemID, fields, player, profile, data)
    local slots = fields and SLOTS[fields.slot]
    if not slots or not canUse(fields, player) then
        return nil
    end
    local options
    if PAIRED[fields.slot] then
        options = pairedOptions(itemID or fields.id, slots, player)
    elseif slots[1] == MAIN_HAND_SLOT or slots[1] == OFF_HAND_SLOT then
        options = weaponOptions(fields, slots, player, data)
    else
        options = { { slot = slots[1], removed = { slots[1] } } }
    end
    local best = bestOf(options, fields.stats, player, profile, data)
    if best and best.abs <= 0 and profile.fallback then
        local other = bestOf(options, fields.stats, player, profile.fallback, data)
        best.fallback = other and other.abs > 0 and other.abs or nil
    end
    return best
end

function Scoring.fallbackOf(delta)
    if delta and delta.abs <= 0 and delta.fallback then
        return { abs = delta.fallback, slot = delta.slot, fallback = true }
    end
    return nil
end

local function cachedDelta(key, itemID, fields, player, profile, data)
    if player ~= cachedPlayer then
        cache, cachedPlayer = {}, player
    end
    key = key .. "|" .. fingerprint(profile)
    local cached = cache[key]
    if cached == nil then
        cached = compute(itemID, fields, player, profile, data) or false
        cache[key] = cached
    end
    return cached or nil
end

function Scoring.delta(itemID, player, profile, data)
    return cachedDelta(itemID, itemID, data.item(itemID), player, profile, data)
end

function Scoring.deltaFields(fields, player, profile, data, key)
    if key == nil then
        return compute(nil, fields, player, profile, data)
    end
    return cachedDelta("live:" .. key, nil, fields, player, profile, data)
end

function Scoring.invalidate()
    cache = {}
    prints = setmetatable({}, WEAK_KEYS)
end

function Scoring.dependsOn(itemID, data)
    local fields = data.item(itemID)
    local slots = fields and SLOTS[fields.slot]
    if not slots then
        return {}
    end
    if slots[1] == MAIN_HAND_SLOT or slots[1] == OFF_HAND_SLOT then
        return { MAIN_HAND_SLOT, OFF_HAND_SLOT }
    end
    local copy = {}
    for i, slot in ipairs(slots) do
        copy[i] = slot
    end
    return copy
end
