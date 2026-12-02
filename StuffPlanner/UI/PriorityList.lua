-- CONTRAT
-- Mode « Personnaliser » de l'onglet Profil : éditeur plein (remplace la vue Poids) où l'utilisateur classe
-- autant de stats qu'il veut, l'addon en déduit les poids (ns.Priorities). Charger après
-- Profiles/Priorities.lua, ProfilePresenter.lua, ProfilePagePresenter.lua, StatPicker.lua, PriorityRows.lua
-- (lignes à barre de poids, plafonds HIT et SPELL_HIT saisis en %, préremplis à l'ajout par
-- Priorities.defaultCap) et PriorityEditor.lua (cadres).
--   ns.PriorityList.create(parent, onClose) -> frame ; onClose() : Retour (l'appelant rend la vue Poids)
--   ns.PriorityList.open() : brouillon = ordre du profil actif (order s'il vient des priorités, sinon poids
--     décroissants) et ses plafonds ; profil personnel actif = modifié (Enregistrer), sinon nouveau
--   ns.PriorityList.refresh() -> hauteur (pixels) ; 0 avant create
-- Textes et boutons : ProfilePagePresenter.editorState (titre, « basé sur », note, « Modifications non
-- enregistrées »). Retour avec brouillon : le bouton demande confirmation, second clic = quitter.
-- Enregistrer -> Profiles.saveCustom(id) ; Enregistrer sous… -> champ de nom (ProfilePresenter.newName
-- « Mes stats »), Entrée = nouveau profil, Échap annule ; Annuler = brouillon rendu au dernier enregistré ;
-- Repartir de la spé = ordre et plafonds de Profiles.baseID. Plein : L.PROFILE_ERR_FULL.
-- saveCustom émet SP_PROFILE_CHANGED (onglet Zone, mini-suivi).

local _, ns = ...

local L = ns.L

local PriorityList = {}
ns.PriorityList = PriorityList

local ROW_HEIGHT = ns.PriorityRows.ROW_HEIGHT

local ui, closeHandler
local rows = {}
-- contexte de ProfilePagePresenter.editorState : {draft = {order, caps}, base, editingID, name,
-- saved = {order, caps}, confirming} ; plus message, messageColor (erreur ou « enregistré »)
local editor

local function copy(profile)
    local order = {}
    for i, key in ipairs(profile and (profile.order or ns.Priorities.fromWeights(profile.weights)) or {}) do
        order[i] = key
    end
    local caps = {}
    for key, value in pairs(profile and profile.caps or {}) do
        caps[key] = value
    end
    return order, caps
end

local function setMessage(text, color)
    editor.message, editor.messageColor = text, color
end

-- Toute modification du brouillon efface le message et annule une demande de retour.
local function changed()
    editor.confirming = false
    setMessage(nil)
    return PriorityList.refresh()
end

local function edit(order)
    editor.draft.order = order
    changed()
end

local function onCap(index, text)
    local key = editor.draft.order[index]
    if not key then
        return
    end
    local cap, code = ns.Priorities.parseCap(text)
    if not cap and code ~= "EMPTY" then
        setMessage(L.PRIORITY_CAP_INVALID, ns.Theme.colors.loss)
        PriorityList.refresh()
    elseif editor.draft.caps[key] ~= cap then
        editor.draft.caps[key] = cap
        changed()
    else
        PriorityList.refresh()
    end
end

local handlers = {
    move = function(index, delta)
        edit(ns.Priorities.move(editor.draft.order, index, delta))
    end,
    remove = function(index)
        edit(ns.Priorities.remove(editor.draft.order, index))
    end,
    cap = onCap,
}

local function row(index)
    local line = rows[index]
    if not line then
        line = ns.PriorityRows.create(ui.frame, index, handlers)
        line:SetPoint("TOPLEFT", ui.hint, "BOTTOMLEFT", 0, -ns.Theme.spacing.gap - (index - 1) * ROW_HEIGHT)
        rows[index] = line
    end
    return line
end

-- Stat plafonnable ajoutée sans plafond : celui du profil de spé, sinon la valeur connue de sa phase.
local function fillCap(key)
    if editor.draft.caps[key] ~= nil then
        return
    end
    local baseID = ns.Profiles.baseID()
    local base = baseID and ns.Profiles.get(baseID)
    editor.draft.caps[key] = ns.Priorities.defaultCap(key, base and base.phase, base and base.caps)
end

local function onAdd()
    ns.StatPicker.open(ui.add, ns.ProfilePresenter.statGroups(editor.draft.order), function(key)
        fillCap(key)
        edit(ns.Priorities.add(editor.draft.order, key))
    end)
end

local function closeName()
    ui.nameBox:ClearFocus()
    ui.nameBox:Hide()
end

-- id nil : nouveau profil nommé name. Le brouillon devient l'état enregistré du profil sauvé.
local function save(id, name)
    local draft = editor.draft
    local weights, code, detail = ns.Priorities.toWeights(draft.order)
    if not weights then
        local message = code == "EMPTY" and L.PRIORITY_EMPTY or ns.ProfilePresenter.importError(code, detail)
        setMessage(message, ns.Theme.colors.loss)
        return PriorityList.refresh()
    end
    local savedID = ns.Profiles.saveCustom(id, name, { weights = weights, caps = draft.caps, order = draft.order })
    if not savedID then
        setMessage(L.PROFILE_ERR_FULL, ns.Theme.colors.loss)
        return PriorityList.refresh()
    end
    local label = ns.ProfilePresenter.label(ns.Profiles.get(savedID))
    local order, caps = copy(draft)
    editor.saved = { order = order, caps = caps }
    editor.editingID, editor.name, editor.confirming = savedID, label, false
    closeName()
    setMessage(L.PRIORITY_SAVED:format(label), ns.Theme.colors.gain)
    ns.MainFrame.refresh()
end

local on = {
    add = onAdd,
    save = function()
        save(editor.editingID, nil)
    end,
    saveAs = function()
        local box = ui.nameBox
        box:SetText(ns.ProfilePresenter.newName(L.PROFILE_MY_STATS, ns.Profiles.available(), ns.Profiles.get))
        box:Show()
        box:SetFocus()
        box:HighlightText()
        PriorityList.refresh()
    end,
    name = function(text)
        save(nil, text)
    end,
    nameCancel = function()
        closeName()
        PriorityList.refresh()
    end,
    cancel = function()
        editor.draft.order, editor.draft.caps = copy(editor.saved)
        changed()
    end,
    reset = function()
        local baseID = ns.Profiles.baseID()
        local base = baseID and ns.Profiles.get(baseID)
        editor.draft.order, editor.draft.caps = copy(base)
        editor.base = base
        changed()
    end,
    back = function()
        local state = ns.ProfilePagePresenter.editorState(editor)
        if state.confirmBack and not editor.confirming then
            editor.confirming = true
            return PriorityList.refresh()
        end
        closeName()
        editor = nil
        closeHandler()
    end,
}

function PriorityList.open()
    local profile = ns.Profiles.active()
    local id = ns.Profiles.activeID()
    local editingID = id and ns.Profiles.isCustom(id) and id or nil
    local order, caps = copy(profile)
    local savedOrder, savedCaps = copy(profile)
    editor = {
        draft = { order = order, caps = caps }, base = profile, editingID = editingID,
        name = editingID and ns.ProfilePresenter.label(profile) or nil,
        saved = { order = savedOrder, caps = savedCaps },
    }
    if ui then
        closeName()
    end
end

function PriorityList.refresh()
    if not ui then
        return 0
    end
    if not editor then
        PriorityList.open()
    end
    local order = editor.draft.order
    local presented = ns.ProfilePresenter.priorityRows(order, ns.Priorities.toWeights(order), editor.draft.caps,
        ns.Priorities.CAPPABLE)
    for i = 1, math.max(#rows, #order) do
        ns.PriorityRows.render(row(i), presented[i], #order)
    end
    return ns.PriorityEditor.layout(ui, ns.ProfilePagePresenter.editorState(editor), #order, {
        canAdd = #ns.Priorities.candidates(order) > 0, message = editor.message, color = editor.messageColor,
    })
end

function PriorityList.create(parent, onClose)
    closeHandler = onClose
    ui = ns.PriorityEditor.create(parent, on)
    return ui.frame
end
