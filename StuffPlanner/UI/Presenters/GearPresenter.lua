-- CONTRAT
-- Lignes de l'onglet Équipement : objet porté, son score, meilleure amélioration de la zone,
-- à défaut celle du palier courant du Parcours.
-- Pur : aucun appel d'API. Charger après Theme.lua, Format.lua, Scoring.lua, RowPresenter.lua et
-- GearAlternatives.lua.
--   ns.GearPresenter.build(player, profile, data, entries?, worn?, route?, routeAlternatives?, expanded?,
--     quests?)
--     -> {row, …} (17 emplacements,
--     ordre de la fiche de personnage, sans chemise ni tabard)
--     player = Player.snapshot() ; profile = {weights, caps} | nil ; entries = Chat.bestInZone
--     (triées par gain, delta.slot renseigné) ; worn = {[slot] = {stats, quality, icon}} lu en jeu,
--     prioritaire sur la base pour les stats ; route = entrées du palier courant (Tiers.current
--     de RouteResults : lignes de Planner.rank), utilisées pour les emplacements sans gain de zone
--     row = {slot, slotName (nom de chaîne globale, ex. "HEADSLOT"), itemID | nil,
--            name (L.GEAR_EMPTY si vide), icon, quality, nameColor,
--            scoreText ("" vide ou sans profil, "?" stats inconnues ; info-bulle), estimated (RowPresenter.estimated),
--            upgrade = RowPresenter.resultRow | nil (premier gain > 0 de l'emplacement ; repli hors profil,
--              delta.fallback, seulement sans vrai gain en zone ni au palier ; upgradeGain nil) ; hors zone :
--              RowPresenter.present de la ligne du palier + questID (source quête), itemSource, outside = true,
--            upgradeGain (delta.abs) | nil, gainLabel, gainColor (de upgrade, "" sans),
--            detailText, detailColor (detailText de upgrade, sans son nom, préfixé L.GEAR_ROUTE · durée
--              (Format.duration de row.seconds, upgrade.durationText) hors zone ;
--              sinon L.GEAR_ESTIMATED ou L.GEAR_NO_UPGRADE),
--            wornText (en-tête : L.GEAR_WORN nom coloré (L.GEAR_SCORE score) ; vide : L.GEAR_EMPTY gris),
--            upgradeIcon, upgradeScoreText / raidScoreText (L.GEAR_SCORE de l'objet proposé, nil sans profil
--              ni stats en base) ; gains toujours en points}
--            raid = RowPresenter.present + itemSource, gain | nil : meilleur objet de raid (zone ou palier)
--              s'il fait mieux que upgrade (raids jamais en upgrade) ; raidGain, raidGainLabel, raidGainColor,
--              raidText (nom · detailText, « Raid » compris)} ; « · avec <nom> » si partner (paire contre une 2M)
--            alternatives = GearAlternatives.of | nil (routeAlternatives = Tiers alternatives) ;
--              expandKey = slot, expanded = expanded[slot] (true / false : choix du joueur), à défaut vrai si
--              l'upgrade est un butin à faible taux (lowDrop) qui a des alternatives ; quests = Tiers quests
--              ({[slot] = ligne de quête}) : upgrade d'artisanat ou à faible taux, ou emplacement vide dont
--              l'upgrade n'est pas une quête :
--              une quête toujours en tête des alternatives ; emplacement vide sans upgrade : quests[slot]
--              devient l'upgrade (hors zone)
--   ns.GearPresenter.summary(rows) -> {count, total, text} (L.GEAR_SUMMARY | L.GEAR_NONE)
--   ns.GearPresenter.filter(rows, onlyUpgrades) -> lignes avec upgrade ou raid (toutes si faux), ordre gardé
--   ns.GearPresenter.sortByGain(rows) -> copie triée : plus fort gain (upgradeGain ou raidGain) d'abord,
--     lignes sans gain ensuite, ordre de la fiche à égalité
--   ns.GearPresenter.sortBySlot(rows) -> copie triée par row.slot dans l'ordre de la fiche (sans slot : à la fin),
--     ordre reçu à égalité
--   ns.GearPresenter.slotName(slot) -> nom de chaîne globale de l'emplacement ("BACKSLOT") | nil

local _, ns = ...

local L = ns.L

local GearPresenter = {}
ns.GearPresenter = GearPresenter


local SLOTS = {
    { 1, "HEADSLOT" }, { 2, "NECKSLOT" }, { 3, "SHOULDERSLOT" }, { 15, "BACKSLOT" },
    { 5, "CHESTSLOT" }, { 9, "WRISTSLOT" }, { 10, "HANDSSLOT" }, { 6, "WAISTSLOT" },
    { 7, "LEGSSLOT" }, { 8, "FEETSLOT" }, { 11, "FINGER0SLOT" }, { 12, "FINGER1SLOT" },
    { 13, "TRINKET0SLOT" }, { 14, "TRINKET1SLOT" }, { 16, "MAINHANDSLOT" },
    { 17, "SECONDARYHANDSLOT" }, { 18, "RANGEDSLOT" },
}

local SLOT_NAMES, SLOT_ORDER = {}, {}
for i, slot in ipairs(SLOTS) do
    SLOT_NAMES[slot[1]] = slot[2]
    SLOT_ORDER[slot[1]] = i
end

function GearPresenter.slotName(slot)
    return SLOT_NAMES[slot]
end

local function isRaid(entry)
    return entry.source ~= nil and entry.source.type == "raid"
end

-- Ligne retenue si elle est du genre demandé : vrai gain, ou repli hors profil (fallback).
local function eligible(entry, fallback, best)
    local slot = entry.delta and entry.delta.slot
    return slot and not best[slot] and entry.delta.abs > 0 and not isRaid(entry)
        and (entry.delta.fallback == true) == fallback, slot
end

local function zoneUpgrades(best, entries, data, fallback)
    for _, entry in ipairs(entries or {}) do
        local ok, slot = eligible(entry, fallback, best)
        if ok then
            best[slot] = ns.RowPresenter.resultRow(entry, data)
            best[slot].gain, best[slot].partner = entry.delta.abs, entry.delta.partner
        end
    end
end

local function outsideRow(entry, data)
    local row = ns.RowPresenter.present(entry, data)
    row.questID = entry.source and entry.source.type == "quest" and entry.source.id or nil
    row.outside, row.itemSource, row.gain = true, entry.source, entry.delta.abs
    row.partner = entry.delta.partner
    row.durationText = ns.Format.duration(entry.seconds)
    return row
end

local function routeUpgrades(best, route, data, fallback)
    for _, entry in ipairs(route or {}) do
        local ok, slot = eligible(entry, fallback, best)
        if ok then
            best[slot] = outsideRow(entry, data)
        end
    end
end

-- Plus gros gain de raid par emplacement, dans la zone et le palier courant.
local function raidUpgrades(entries, route, data)
    local best = {}
    for _, list in ipairs({ entries or {}, route or {} }) do
        for _, entry in ipairs(list) do
            local slot = entry.delta and entry.delta.slot
            if slot and isRaid(entry) and entry.delta.abs > 0 and not entry.delta.fallback
                and (not best[slot] or entry.delta.abs > best[slot].gain) then
                local row = ns.RowPresenter.present(entry, data)
                row.itemSource, row.gain, row.partner = entry.source, entry.delta.abs, entry.delta.partner
                best[slot] = row
            end
        end
    end
    return best
end

local function scoreText(stats, profile, slot)
    if not profile then
        return ""
    elseif not stats then
        return "?"
    end
    local score = ns.Scoring.score(ns.Scoring.slotStats(stats, slot), profile.weights)
    return ns.Format.number(score, nil, math.abs(score) < 1 and 2 or 1)
end

-- « score 4.0 » de l'objet proposé ; nil sans profil ou stats inconnues.
local function itemScoreText(itemID, profile, data, slot)
    local item = profile and itemID and data.item(itemID)
    return item and item.stats and L.GEAR_SCORE:format(scoreText(item.stats, profile, slot)) or nil
end

local function wornText(row)
    if not row.itemID then
        return ns.Theme.colorize(L.GEAR_EMPTY, ns.Theme.colors.muted)
    end
    local text = L.GEAR_WORN:format(ns.Theme.colorize(row.name, row.nameColor))
    if row.scoreText ~= "" then
        text = text .. " (" .. L.GEAR_SCORE:format(row.scoreText) .. ")"
    end
    return text
end

local function present(slot, slotName, player, profile, data, read)
    local itemID = player.equipped and player.equipped[slot]
    local row = { slot = slot, slotName = slotName, itemID = itemID, estimated = false }
    if not itemID then
        row.name, row.scoreText = L.GEAR_EMPTY, ""
        row.nameColor = ns.Theme.colors.muted
        return row
    end
    local item = data.item(itemID)
    row.name = ns.Names.item(itemID)
    row.icon = ns.Names.itemIcon(itemID, (item and item.icon) or (read and read.icon))
    row.quality = (item and item.quality) or (read and read.quality)
    row.nameColor = ns.Theme.quality(row.quality)
    row.estimated = ns.RowPresenter.estimated(itemID, item)
    row.scoreText = scoreText((read and read.stats) or (item and item.stats), profile, slot)
    return row
end

local SEPARATOR = " · "

local function withPartner(text, partner)
    local suffix = partner and L.GEAR_PAIR_WITH:format(ns.Names.item(partner))
    return suffix and (text ~= "" and text .. SEPARATOR .. suffix or suffix) or text
end

local function describe(row)
    local colors, upgrade = ns.Theme.colors, row.upgrade
    if not upgrade then
        row.gainLabel, row.gainColor = "", colors.neutral
        row.detailColor = row.estimated and colors.warning or colors.muted
        row.detailText = row.estimated and L.GEAR_ESTIMATED or L.GEAR_NO_UPGRADE
        return
    end
    row.gainLabel, row.gainColor = upgrade.gainLabel, upgrade.gainColor
    row.upgradeGain = not upgrade.offProfile and upgrade.gain or nil
    row.upgradeIcon = upgrade.icon
    local text = upgrade.detailText
    if upgrade.outside then
        local prefix = upgrade.durationText and (L.GEAR_ROUTE .. SEPARATOR .. upgrade.durationText) or L.GEAR_ROUTE
        text = text ~= "" and (prefix .. SEPARATOR .. text) or prefix
    end
    row.detailText = withPartner(text, upgrade.partner)
    row.detailColor = colors.text
end

local function describeRaid(row, raid)
    if not raid or raid.gain <= (row.upgradeGain or 0) then
        return
    end
    row.raid, row.raidGain, row.raidGainLabel, row.raidGainColor = raid, raid.gain, raid.gainLabel, raid.gainColor
    local name = ns.Theme.colorize(raid.name, raid.nameColor)
    row.raidText = withPartner(raid.detailText ~= "" and (name .. SEPARATOR .. raid.detailText) or name, raid.partner)
end

function GearPresenter.build(player, profile, data, entries, worn, route, routeAlternatives, expanded, quests)
    local upgrades = {}
    zoneUpgrades(upgrades, entries, data, false)
    routeUpgrades(upgrades, route, data, false)
    zoneUpgrades(upgrades, entries, data, true)
    routeUpgrades(upgrades, route, data, true)
    local raids = raidUpgrades(entries, route, data)
    local rows = {}
    for i, slot in ipairs(SLOTS) do
        local row = present(slot[1], slot[2], player, profile, data, worn and worn[slot[1]])
        local quest = quests and quests[slot[1]]
        row.upgrade = upgrades[slot[1]]
        if not row.upgrade and not row.itemID and quest and quest.delta and quest.delta.abs > 0 then
            row.upgrade = outsideRow(quest, data)
        end
        if row.upgrade then
            local chosen = row.upgrade
            row.alternatives = ns.GearAlternatives.of(slot[1], chosen, {
                entries = entries, route = route, routeAlternatives = routeAlternatives, data = data,
                quest = quest, needQuest = chosen.sourceKind == "craft" or chosen.lowDrop
                    or (not row.itemID and not chosen.questID),
            })
            row.expandKey = slot[1]
            local choice = expanded and expanded[slot[1]]
            row.expanded = choice == true or (choice == nil and chosen.lowDrop and row.alternatives ~= nil)
        end
        describe(row)
        describeRaid(row, raids[slot[1]])
        row.wornText = wornText(row)
        row.upgradeScoreText = row.upgrade and itemScoreText(row.upgrade.itemID, profile, data, row.slot)
        row.raidScoreText = row.raid and itemScoreText(row.raid.itemID, profile, data, row.slot)
        rows[i] = row
    end
    return rows
end

function GearPresenter.summary(rows)
    local count, total = 0, 0
    for _, row in ipairs(rows) do
        if row.upgradeGain then
            count, total = count + 1, total + row.upgradeGain
        end
    end
    local text = count == 0 and L.GEAR_NONE
        or L.GEAR_SUMMARY:format(count, "+" .. ns.Format.number(total, nil, total < 1 and 2 or 1))
    return { count = count, total = total, text = text }
end

function GearPresenter.filter(rows, onlyUpgrades)
    local kept = {}
    for _, row in ipairs(rows) do
        if not onlyUpgrades or row.upgrade or row.raid then
            kept[#kept + 1] = row
        end
    end
    return kept
end

function GearPresenter.sortBySlot(rows)
    local sorted, position = {}, {}
    for i, row in ipairs(rows) do
        sorted[i], position[row] = row, i
    end
    table.sort(sorted, function(a, b)
        local orderA, orderB = SLOT_ORDER[a.slot] or math.huge, SLOT_ORDER[b.slot] or math.huge
        if orderA ~= orderB then
            return orderA < orderB
        end
        return position[a] < position[b]
    end)
    return sorted
end

local function rowGain(row)
    return math.max(row.upgradeGain or 0, row.raidGain or 0)
end

function GearPresenter.sortByGain(rows)
    local sorted, position = {}, {}
    for i, row in ipairs(rows) do
        sorted[i], position[row] = row, i
    end
    table.sort(sorted, function(a, b)
        local gainA, gainB = rowGain(a), rowGain(b)
        if gainA ~= gainB then
            return gainA > gainB
        end
        return position[a] < position[b]
    end)
    return sorted
end
