-- CONTRAT
-- Choix automatique du profil par défaut (pur, sans API WoW). Charger avant Profiles/Manager.lua.
--   ns.AutoChoice.pick(ids, defaults, level, talentSpec) -> profileID | nil, raison (« talents » | « default »)
--     ids : profils de la classe, triés (Profiles.available) ; defaults : ns.ProfileDefaults ;
--     talentSpec : jeton lu dans les talents (Compat.TalentSpec) | nil.
--   Spé : talentSpec si un profil par défaut de cette spé est dans ids (raison « talents »), sinon celle du
--   premier profil (ordre alphabétique, raison « default »). Phase : « 60 » dès le niveau 60, « leveling »
--   avant ; l'autre phase si celle-ci manque. nil si le premier profil n'est pas un profil par défaut.

local _, ns = ...

local AutoChoice = {}
ns.AutoChoice = AutoChoice

local MAX_LEVEL = 60

local function hasSpec(ids, defaults, spec)
    for _, id in ipairs(ids) do
        local profile = defaults[id]
        if profile and profile.spec == spec then
            return true
        end
    end
    return false
end

function AutoChoice.pick(ids, defaults, level, talentSpec)
    local first = defaults[ids[1]]
    if not first then
        return nil
    end
    local spec, reason = first.spec, "default"
    if talentSpec and hasSpec(ids, defaults, talentSpec) then
        spec, reason = talentSpec, "talents"
    end
    local wanted = (level or 0) >= MAX_LEVEL and "60" or "leveling"
    local fallback
    for _, id in ipairs(ids) do
        local profile = defaults[id]
        if profile and profile.spec == spec then
            if profile.phase == wanted then
                return id, reason
            end
            fallback = fallback or id
        end
    end
    return fallback, reason
end
