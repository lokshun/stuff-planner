-- CONTRAT
-- Options de comparaison des armes et paire main droite + main gauche face à une deux-mains portée.
-- Pur : aucun appel à l'API WoW. Charger avant Engine/Scoring.lua (Scoring.score, slotStats appelés à l'exécution).
--   ns.WeaponPair.wearsTwoHand(player, data) -> bool (player.equippedTypes[16], sinon la base)
--   options(fields, slots, player, data, itemID) -> {{slot, removed = {slot...}, partner?}...}
--     2M : contre main droite + main gauche ; 2M portée : objet seul contre elle, plus, pour chaque main
--     possible, l'objet avec le partenaire de l'autre main (player.pairPartners, autre que l'objet lui-même) ;
--     sinon main droite, ou main gauche si la classe a la double arme. partner = {itemID, slot, stats}.
--   partners(entries, player, profile, data?, step?) -> {[16] = {meilleur, second}, [17] = {...}}
--     entries = {{itemID, fields}...} (fields : slot, itemClass, itemSubClass, classMask?, reqLevel?, stats) ;
--     par main, les deux meilleurs au score seul (Scoring.score + slotStats, > 0), équipables (Proficiency,
--     Masks), reqLevel <= niveau ; main droite : types 13, 21 ; main gauche : 14, 22, 23, et 13 si double arme.
--     Un itemID une fois par main. step() appelé après chaque entrée.
--   canDualWield(player) -> bool ; DUAL_WIELD = {[classe] = niveau d'apprentissage} (Classic)

local _, ns = ...

local WeaponPair = {}
ns.WeaponPair = WeaponPair

local MAIN_HAND, OFF_HAND = 16, 17
local ONE_HAND, TWO_HAND = 13, 17
local DUAL_WIELD = { ROGUE = 10, WARRIOR = 20, HUNTER = 20 }
WeaponPair.DUAL_WIELD = DUAL_WIELD

local MAIN_TYPES = { [ONE_HAND] = true, [21] = true }
local OFF_TYPES = { [14] = true, [22] = true, [23] = true }

function WeaponPair.canDualWield(player)
    local level = DUAL_WIELD[player.class]
    return level ~= nil and (player.level or 0) >= level
end

function WeaponPair.wearsTwoHand(player, data)
    local worn = player.equippedTypes and player.equippedTypes[MAIN_HAND]
    if worn then
        return worn == TWO_HAND
    end
    local itemID = player.equipped[MAIN_HAND]
    local fields = itemID and data.item(itemID)
    return fields ~= nil and fields.slot == TWO_HAND
end

-- Mains où l'objet peut aller.
local function handsOf(fields, player)
    local hands = {}
    if MAIN_TYPES[fields.slot] then
        hands[#hands + 1] = MAIN_HAND
    end
    if OFF_TYPES[fields.slot] or (fields.slot == ONE_HAND and WeaponPair.canDualWield(player)) then
        hands[#hands + 1] = OFF_HAND
    end
    return hands
end

local function partnerFor(player, hand, itemID)
    local list = player.pairPartners and player.pairPartners[hand]
    for _, entry in ipairs(list or {}) do
        if entry.itemID ~= itemID then
            return entry
        end
    end
    return nil
end

function WeaponPair.options(fields, slots, player, data, itemID)
    local slot = slots[1]
    if fields.slot == TWO_HAND then
        return { { slot = MAIN_HAND, removed = { MAIN_HAND, OFF_HAND } } }
    end
    if WeaponPair.wearsTwoHand(player, data) then
        local options = { { slot = slot, removed = { MAIN_HAND } } }
        for _, hand in ipairs(handsOf(fields, player)) do
            local partner = partnerFor(player, hand == MAIN_HAND and OFF_HAND or MAIN_HAND, itemID)
            if partner then
                options[#options + 1] = { slot = hand, removed = { MAIN_HAND }, partner = partner }
            end
        end
        return options
    end
    local options = { { slot = slot, removed = { slot } } }
    if fields.slot == ONE_HAND and WeaponPair.canDualWield(player) then
        options[#options + 1] = { slot = OFF_HAND, removed = { OFF_HAND } }
    end
    return options
end

local function usable(fields, player)
    return fields and fields.stats and (fields.reqLevel or 1) <= (player.level or 1)
        and ns.Proficiency.canEquip(player.class, player.level, fields.itemClass, fields.itemSubClass)
        and ns.Masks.hasClass(fields.classMask, player.class)
end

local function insert(list, entry)
    for _, other in ipairs(list) do
        if other.itemID == entry.itemID then
            return
        end
    end
    list[#list + 1] = entry
    table.sort(list, function(a, b)
        if a.score ~= b.score then
            return a.score > b.score
        end
        return a.itemID < b.itemID
    end)
    list[3] = nil
end

function WeaponPair.partners(entries, player, profile, _, step)
    local result = { [MAIN_HAND] = {}, [OFF_HAND] = {} }
    for _, entry in ipairs(entries) do
        local fields = entry.fields
        if usable(fields, player) then
            for _, hand in ipairs(handsOf(fields, player)) do
                local stats = ns.Scoring.slotStats(fields.stats, hand)
                local score = ns.Scoring.score(stats, profile.weights)
                if score > 0 then
                    insert(result[hand], { itemID = entry.itemID, slot = hand, stats = fields.stats, score = score })
                end
            end
        end
        if step then
            step()
        end
    end
    return result
end
