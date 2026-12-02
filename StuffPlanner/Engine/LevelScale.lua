-- CONTRAT
-- Échelle de niveau des stats offensives en % pour les profils par défaut « leveling ». Pur : aucun appel à
-- l'API WoW. Hypothèse WoWSims : cotes par % constantes quel que soit le niveau (API_NOTES) ; 1 % de critique
-- ou de toucher rapporte moins de dégâts à bas niveau, les stats de base gardent leur valeur.
--   ns.LevelScale.KEYS = {HIT, HIT_DW, SPELL_HIT, CRIT, SPELL_CRIT, HASTE, EXPERTISE = true}
--   ns.LevelScale.factor(level) -> clamp((level / 60)^1,8 ; 0,1 ; 1) ; level nil : 0,1
--   ns.LevelScale.profile(leveling, sixty, level) -> profil (nouvelle table, mêmes champs que leveling) :
--     poids en % = poids du profil 60 de la spé × factor si les deux ont la même référence (même rôle) ;
--     sinon (pas de 60, tank, soigneur, Survie : autre référence) poids en % du leveling × factor.
--     Autres poids du leveling inchangés ; plafonds du leveling, complétés par ceux du 60 pour les clés
--     reprises. Une table par (leveling, level), gardée (clé faible) ; leveling et sixty jamais modifiés.
-- Profils personnalisés : non concernés (StatValue.expand gère déjà le niveau, pas de double compte).

local _, ns = ...

local LevelScale = {}
ns.LevelScale = LevelScale

local MAX_LEVEL, EXPONENT, FLOOR = 60, 1.8, 0.1

LevelScale.KEYS = {
    HIT = true, HIT_DW = true, SPELL_HIT = true, CRIT = true, SPELL_CRIT = true, HASTE = true, EXPERTISE = true,
}

local cache = setmetatable({}, { __mode = "k" })

function LevelScale.factor(level)
    if not level then
        return FLOOR
    end
    return math.max(FLOOR, math.min(1, (level / MAX_LEVEL) ^ EXPONENT))
end

local function copy(values)
    local result = {}
    for key, value in pairs(values or {}) do
        result[key] = value
    end
    return result
end

-- Poids en % de départ : ceux du 60 si même référence (même rôle), sinon ceux du leveling.
local function percentSource(leveling, sixty)
    if sixty and leveling.reference ~= nil and sixty.reference == leveling.reference then
        return sixty.weights, sixty.caps
    end
    return leveling.weights, nil
end

local function build(leveling, sixty, level)
    local profile = copy(leveling)
    local weights, caps = copy(leveling.weights), copy(leveling.caps)
    local source, sourceCaps = percentSource(leveling, sixty)
    local factor = LevelScale.factor(level)
    for key in pairs(LevelScale.KEYS) do
        local weight = source[key]
        weights[key] = weight and weight * factor or nil
        if weight and sourceCaps and caps[key] == nil then
            caps[key] = sourceCaps[key]
        end
    end
    profile.weights, profile.caps = weights, caps
    return profile
end

function LevelScale.profile(leveling, sixty, level)
    local byLevel = cache[leveling]
    if not byLevel then
        byLevel = {}
        cache[leveling] = byLevel
    end
    local key = level or 0
    local profile = byLevel[key]
    if not profile then
        profile = build(leveling, sixty, level)
        byLevel[key] = profile
    end
    return profile
end
