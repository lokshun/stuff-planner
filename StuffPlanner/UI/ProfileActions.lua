-- CONTRAT
-- Actions sur les profils de la liste (ns.ProfileGrid) : menus ns.RowMenu et renommage en place.
-- Cadres seulement (vérifiés en jeu). Charger après RowMenu.lua, RowMenuPresenter.lua,
-- ProfilePagePresenter.lua, ProfileImport.lua et Profiles/Manager.lua.
--   ns.ProfileActions.create(parent) : champ de renommage (enfant de parent)
--   ns.ProfileActions.openCustom(id, label, cell, anchor?) : menu d'un profil personnalisé
--     (ProfilePagePresenter.customEntries) : utiliser, comparer / ne plus comparer, renommer (champ sur cell ;
--     Entrée ou perte du focus gardent le nom, Échap annule), exporter (ProfileImport.export), supprimer
--     (le menu devient la confirmation ProfilePagePresenter.deleteEntries) ; anchor : sous ce cadre, sinon
--     au curseur
--   ns.ProfileActions.openProvided(id) : menu d'un profil fourni (RowMenuPresenter.profileEntries)
--   ns.ProfileActions.sync(shown) : ferme le renommage si son profil n'est plus dans shown ({[id] = true})
-- Chaque changement appelle ns.MainFrame.refresh.

local _, ns = ...

local L = ns.L

local ProfileActions = {}
ns.ProfileActions = ProfileActions

local nameBox, editingID

local function refresh()
    ns.MainFrame.refresh()
end

local function use(id)
    ns.Profiles.set(id)
    refresh()
end

local function compare(id)
    if ns.Profiles.setSecondary(id) then
        refresh()
    end
end

local function closeNameBox()
    editingID = nil
    nameBox:ClearFocus()
    nameBox:Hide()
end

-- Garde le nom saisi ; false (champ laissé ouvert) si le nom est refusé.
local function commitName()
    if not editingID then
        return true
    end
    if ns.Profiles.renameCustom(editingID, nameBox:GetText()) then
        closeNameBox()
        refresh()
        return true
    end
    return false
end

local function onFocusLost()
    if editingID and not commitName() then
        closeNameBox()
    end
end

local function startRename(id, label, cell)
    editingID = id
    nameBox:ClearAllPoints()
    nameBox:SetPoint("TOPLEFT", cell, "TOPLEFT", 6, 0)
    nameBox:SetPoint("BOTTOMRIGHT", cell, "BOTTOMRIGHT", -2, 0)
    nameBox:SetFrameLevel(cell:GetFrameLevel() + 5)
    nameBox:SetText(label)
    nameBox:Show()
    nameBox:SetFocus()
    nameBox:HighlightText()
end

function ProfileActions.create(parent)
    nameBox = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
    nameBox:SetAutoFocus(false)
    nameBox:SetMaxLetters(ns.Customs.NAME_MAX)
    nameBox:SetScript("OnEnterPressed", commitName)
    nameBox:SetScript("OnEscapePressed", closeNameBox)
    nameBox:SetScript("OnEditFocusLost", onFocusLost)
    nameBox:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(L.PROFILE_RENAME_HINT, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    nameBox:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    nameBox:Hide()
end

function ProfileActions.openCustom(id, label, cell, anchor)
    local compared = ns.Profiles.secondaryID() == id
    local entries = ns.ProfilePagePresenter.customEntries({
        active = ns.Profiles.activeID() == id, secondary = compared,
    })
    ns.RowMenu.open(entries, function(key)
        if key == "delete" then
            return ns.ProfilePagePresenter.deleteEntries(label)
        end
        ns.RowMenu.close()
        if key == "use" then
            use(id)
        elseif key == "compare" or key == "uncompare" then
            compare(key == "compare" and id or nil)
        elseif key == "rename" then
            startRename(id, label, cell)
        elseif key == "export" then
            ns.ProfileImport.export(ns.Profiles.get(id))
        elseif key == "confirmDelete" then
            ns.Profiles.deleteCustom(id)
            refresh()
        end
    end, { anchor = anchor, keepOpen = true })
end

function ProfileActions.openProvided(id)
    local compared = ns.Profiles.secondaryID() == id
    local entries = ns.RowMenuPresenter.profileEntries({
        active = ns.Profiles.activeID() == id, secondary = compared,
    })
    ns.RowMenu.open(entries, function(key)
        if key == "use" then
            use(id)
        else
            compare(not compared and id or nil)
        end
    end)
end

function ProfileActions.sync(shown)
    if editingID and not shown[editingID] then
        closeNameBox()
    end
end
