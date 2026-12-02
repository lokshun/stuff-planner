-- CONTRAT
-- Filtre strict du type d'armure principal (réglage scoring.bestArmor). Pur : aucun appel à l'API WoW.
-- Charger après Engine/Scoring.lua (Scoring l'appelle à chaque calcul de delta s'il est chargé).
--   ns.ArmorFilter.enabled() -> bool (défaut true)
--   ns.ArmorFilter.set(value) -> vrai si l'état change (Scoring.invalidate alors) ; non-booléen : défaut.
--   ns.ArmorFilter.excluded(fields, player) -> bool : filtre actif et Proficiency.isOffArmor(classe, niveau).
--   ns.ArmorFilter.apply(delta, fields, player) -> excluded(...) ; delta modifié sur place si exclu à gain > 0 :
--     offArmor = gain réel, abs = 0, pct = 0 (listes d'améliorations sans lui ; fiches et info-bulle
--     montrent offArmor, « type d'armure secondaire »). Poids ARMOR des tanks inchangé.

local _, ns = ...

local ArmorFilter = {}
ns.ArmorFilter = ArmorFilter

local enabled = true

function ArmorFilter.enabled()
    return enabled
end

function ArmorFilter.set(value)
    if type(value) ~= "boolean" then
        value = true
    end
    if value == enabled then
        return false
    end
    enabled = value
    ns.Scoring.invalidate()
    return true
end

function ArmorFilter.excluded(fields, player)
    return enabled and ns.Proficiency.isOffArmor(player.class, player.level, fields)
end

function ArmorFilter.apply(delta, fields, player)
    local excluded = ArmorFilter.excluded(fields, player)
    if excluded and delta.abs > 0 then
        delta.offArmor, delta.abs, delta.pct = delta.abs, 0, 0
    end
    return excluded
end
