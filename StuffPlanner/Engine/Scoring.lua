-- CONTRAT
-- Score d'objet et gain par rapport à l'équipement porté. Pur : aucun appel à l'API WoW.
-- Charger après Engine/Proficiency.lua et Engine/Masks.lua.
--   score(stats, weights, ctx) -> number ; somme de stats[clé] * poids[clé] ; poids effectifs de
--     ns.SpellWeights s'il est chargé (« dégâts et soins » ≥ dégâts + soins, dégâts ≥ école) ;
--     ctx.caps = {[clé]=plafond}, ctx.base = {[clé]=total sans l'objet} : seule la part
--     sous le plafond compte (score marginal) ; FLOORS = {HIT_DW = "HIT"} : part au-delà du plafond
--     de HIT seulement (coups blancs en ambidextrie)
--   delta(itemID, player, profile, data) -> {abs, pct, slot} | nil
--     player = Player.snapshot(), plus equippedStats = {[slot]=stats} facultatif pour les
--     objets portés absents de la base (sinon comptés vides) ; profile = {weights, caps} ;
--     data = façade DataProvider. Seuil, marginal, pct (sur le total porté), empty : ns.Threshold.apply.
--     nil : objet inconnu, sans emplacement, non équipable (Proficiency, classMask).
--     Anneaux, bijoux : emplacement vide d'abord, sinon le plus faible. Deux-mains : comparée
--     à main droite + main gauche ; arme ou main gauche face à une deux-mains : comparée à elle.
--     Une main : main droite, ou main gauche si la classe a la double arme, le meilleur gain.
--     Options d'armes : ns.WeaponPair.options ; 2M portée : aussi l'objet avec player.pairPartners
--     (facultatif, WeaponPair.partners) pour l'autre main ; delta.partner = itemID du partenaire retenu.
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
--   profile.fallback = {weights, caps} facultatif (profil personnalisé : poids par défaut de la classe) : si abs
--     <= 0 (hors marginal, hors ArmorFilter), delta.fallback = gain selon ces poids s'il est > 0 (mêmes emplacements).
--   setMinPct(value) -> Threshold.set (réglage scoring.minPct) ; cache vidé si le seuil change.
--   fallbackOf(delta) -> {abs = delta.fallback, slot, fallback = true} | nil (gain > 0 ou sans repli)
--   invalidate() -> vide le cache et les empreintes (instantané ou profil modifié sur place).
--   dependsOn(itemID, data) -> {slot...} : emplacements portés dont dépend delta (anneaux,
--     bijoux : les deux ; armes, boucliers, mains gauches : 16 et 17) ; {} si inconnu.
--   slotStats(stats, slot) -> stats où DPS prend la clé de l'emplacement (ns.WeaponDps s'il est chargé) ;
--     delta compare objet et objets retirés ainsi, poids absent d'OH_DPS / RANGED_DPS : celui de DPS.
--   PLAYER_TOTALS = {[clé]=champ de l'instantané} : totaux du joueur pris en base des plafonds (toucher)
--   hasClass, hasRace : alias de ns.Masks (Engine/Masks.lua) ; faisabilité d'une quête : ns.Feasible.
-- Effets (ns.Effects, chargé avant) : valeurs ajoutées aux stats proposées et portées selon profile.spec ;
--   anneau ou bijou porté « à juger » écarté s'il y a un autre choix ; delta.uncertain, delta.removed.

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
local PAIRED = { [11] = true, [12] = true }

-- Totaux du joueur connus par l'instantané, pour les plafonds.
local PLAYER_TOTALS = { HIT = "meleeHit", HIT_DW = "meleeHit", SPELL_HIT = "spellHit", AVOID_CRIT = "avoidCrit" }
Scoring.PLAYER_TOTALS = PLAYER_TOTALS
-- Clé comptée seulement au-delà du plafond d'une autre (paliers de WoWSims).
local FLOORS = { HIT_DW = "HIT" }
Scoring.FLOORS = FLOORS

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
            local cap, floor = caps[key], FLOORS[key]
            if floor then
                local from = base[key] or 0
                value = math.max(0, math.min(from + value, cap or math.huge) - math.max(from, caps[floor] or 0))
            elseif cap then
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
        key = sortedPairs(profile.weights) .. "|" .. sortedPairs(profile.caps) .. "|" .. tostring(profile.spec)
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

local function equippedStats(slot, player, profile, data)
    local itemID = player.equipped[slot]
    local fields = itemID and data.item(itemID)
    local stats = player.equippedStats and player.equippedStats[slot] or fields and fields.stats or {}
    return ns.Effects.stats(stats, fields, profile)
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
        removed[#removed + 1] = Scoring.slotStats(equippedStats(slot, player, profile, data), slot)
    end
    stats = Scoring.slotStats(stats, option.slot)
    local partner = option.partner
    if partner then
        stats = sum({ stats, Scoring.slotStats(partner.stats, partner.slot) })
    end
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

local function result(abs, before, option)
    local partner = option.partner and option.partner.itemID
    return { abs = abs, slot = option.slot, partner = partner, removed = option.removed }, before
end

local function bestOf(options, stats, player, profile, data)
    local best, bestBefore
    for _, option in ipairs(options) do
        local abs, before = compare(stats, option, player, profile, data)
        if not best or abs > best.abs then
            best, bestBefore = result(abs, before, option)
        end
    end
    return best, bestBefore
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
        options = ns.Effects.protect(pairedOptions(itemID or fields.id, slots, player), player, profile, data)
    elseif slots[1] == MAIN_HAND_SLOT or slots[1] == OFF_HAND_SLOT then
        options = ns.WeaponPair.options(fields, slots, player, data, itemID or fields.id)
    else
        options = { { slot = slots[1], removed = { slots[1] } } }
    end
    local stats = ns.Effects.stats(fields.stats, fields, profile)
    local best, before = bestOf(options, stats, player, profile, data)
    if best and ns.Threshold then
        ns.Threshold.apply(best, before, player, profile, data)
    end
    local off = best and ns.ArmorFilter and ns.ArmorFilter.apply(best, fields, player)
    ns.Effects.mark(best, fields, player, profile, data)
    if best and best.abs <= 0 and not best.marginal and not off and profile.fallback then
        local other = bestOf(options, stats, player, profile.fallback, data)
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
    if ns.Threshold then
        ns.Threshold.reset()
    end
end

function Scoring.setMinPct(value)
    if ns.Threshold.set(value) then
        Scoring.invalidate()
    end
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
