-- CONTRAT
-- Spé du personnage lue dans ses talents (suite de Compat.lua, T20.1). Charger après Compat.lua.
-- Détection par fonctionnalité ; sans l'API : nil, jamais d'erreur.
--   SpecFromPoints(class, points) -> jeton de spé | nil (pur) : points = {[onglet]=points dépensés} ;
--     onglet le plus investi (≥ 1 point), égalité : premier onglet ; onglets dans l'ordre du client
--     (TALENT_TABS, même ordre que l'ordre alphabétique des spés)
--   TalentSpec(class) -> jeton de spé | nil : rangs additionnés par onglet (GetNumTalentTabs, GetNumTalents,
--     GetTalentInfo, 5e retour = rang) ; sinon GetSpecialization + GetSpecializationInfo (specID, SPEC_IDS) ;
--     aucun point ni spé : nil
--   HookTalentUpdates(fn) -> fn() après un changement de talents (CHARACTER_POINTS_CHANGED,
--     PLAYER_TALENT_UPDATE, ACTIVE_TALENT_GROUP_CHANGED, PLAYER_SPECIALIZATION_CHANGED, chacun inscrit
--     seulement si le client le connaît) ; rafale regroupée sur 0,5 s (C_Timer.After, sinon immédiat)
-- Jetons : ceux de Profiles/Defaults.lua (spec = "FERAL", ...).

local _, ns = ...

local Compat = ns.Compat

local DELAY = 0.5

local TALENT_TABS = {
    DRUID = { "BALANCE", "FERAL", "RESTORATION" },
    HUNTER = { "BEASTMASTERY", "MARKSMANSHIP", "SURVIVAL" },
    MAGE = { "ARCANE", "FIRE", "FROST" },
    PALADIN = { "HOLY", "PROTECTION", "RETRIBUTION" },
    PRIEST = { "DISCIPLINE", "HOLY", "SHADOW" },
    ROGUE = { "ASSASSINATION", "COMBAT", "SUBTLETY" },
    SHAMAN = { "ELEMENTAL", "ENHANCEMENT", "RESTORATION" },
    WARLOCK = { "AFFLICTION", "DEMONOLOGY", "DESTRUCTION" },
    WARRIOR = { "ARMS", "FURY", "PROTECTION" },
}

-- specID du client moderne -> jeton (Gardien compté en Farouche).
local SPEC_IDS = {
    [102] = "BALANCE", [103] = "FERAL", [104] = "FERAL", [105] = "RESTORATION",
    [253] = "BEASTMASTERY", [254] = "MARKSMANSHIP", [255] = "SURVIVAL",
    [62] = "ARCANE", [63] = "FIRE", [64] = "FROST",
    [65] = "HOLY", [66] = "PROTECTION", [70] = "RETRIBUTION",
    [256] = "DISCIPLINE", [257] = "HOLY", [258] = "SHADOW",
    [259] = "ASSASSINATION", [260] = "COMBAT", [261] = "SUBTLETY",
    [262] = "ELEMENTAL", [263] = "ENHANCEMENT", [264] = "RESTORATION",
    [265] = "AFFLICTION", [266] = "DEMONOLOGY", [267] = "DESTRUCTION",
    [71] = "ARMS", [72] = "FURY", [73] = "PROTECTION",
}

Compat.TALENT_TABS = TALENT_TABS

function Compat.SpecFromPoints(class, points)
    local tabs = TALENT_TABS[class]
    if not tabs or not points then
        return nil
    end
    local best, most = nil, 0
    for tab, spec in ipairs(tabs) do
        local spent = tonumber(points[tab]) or 0
        if spent > most then
            best, most = spec, spent
        end
    end
    return best
end

local function tabPoints()
    if not (GetNumTalentTabs and GetNumTalents and GetTalentInfo) then
        return nil
    end
    local points = {}
    for tab = 1, GetNumTalentTabs() or 0 do
        local spent = 0
        for index = 1, GetNumTalents(tab) or 0 do
            local rank = select(5, GetTalentInfo(tab, index))
            spent = spent + (tonumber(rank) or 0)
        end
        points[tab] = spent
    end
    return points
end

local function specialization()
    if not (GetSpecialization and GetSpecializationInfo) then
        return nil
    end
    local index = GetSpecialization()
    return index and SPEC_IDS[GetSpecializationInfo(index)] or nil
end

function Compat.TalentSpec(class)
    return Compat.SpecFromPoints(class, tabPoints()) or specialization()
end

local EVENTS = { "CHARACTER_POINTS_CHANGED", "PLAYER_TALENT_UPDATE", "ACTIVE_TALENT_GROUP_CHANGED",
    "PLAYER_SPECIALIZATION_CHANGED" }

function Compat.HookTalentUpdates(fn)
    local events = CreateFrame("Frame")
    for _, event in ipairs(EVENTS) do
        pcall(events.RegisterEvent, events, event) -- événement inconnu du client : erreur évitée
    end
    local waiting = false
    events:SetScript("OnEvent", function()
        if not (C_Timer and C_Timer.After) then
            fn()
        elseif not waiting then
            waiting = true
            C_Timer.After(DELAY, function()
                waiting = false
                fn()
            end)
        end
    end)
end
