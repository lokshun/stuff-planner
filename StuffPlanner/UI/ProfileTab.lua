-- CONTRAT
-- Onglet « Profil » : sous-onglets ns.Chips Poids / Progression / Personnages (ProfilePagePresenter.views,
-- vue gardée dans StuffPlannerDB.ui.profileView), contenu défilant (UIPanelScrollFrameTemplate, barre cachée
-- quand tout tient), position de défilement gardée par vue pendant la session.
-- Poids : carte du profil actif (ns.ProfileSummary, ProfilePagePresenter.card ; « Changer de profil… » :
-- ProfilePagePresenter.changeEntries, Profiles.set ; « Personnaliser » remplace la vue par l'éditeur plein
-- ns.PriorityList, en haut, jusqu'à son Retour ; « Comparer… » : RowMenuPresenter.compareEntries,
-- Profiles.setSecondary ; « Voir tout » gardé pendant la session), puis la liste des profils (section
-- ns.Section repliable, ns.ProfileGrid sur ProfilePagePresenter.list, menus ns.ProfileActions, import
-- ns.ProfileImport ; ouverte par défaut). Progression et Personnages : ns.JournalSections.
-- MainFrame.show("journal") : vue Progression, en haut.
-- Charger après MainFrame.lua, Chips.lua, Profiles/Manager.lua, ProfilePresenter.lua,
-- ProfilePagePresenter.lua, PriorityList.lua, ProfileGrid.lua, ProfileSummary.lua et JournalSections.lua.
-- S'inscrit par ns.MainFrame.addTab("profile", …) ; rafraîchi par ns.MainFrame.refresh.
-- Repli sauvegardé dans StuffPlannerDB.ui.profileGrid (false = replié).

local _, ns = ...

local L = ns.L

local SCROLLBAR_SPACE = 24

local scroll, content, weightsFrame, summaryFrame, viewBar, views, editorFrame
local sections = {}
local scrolls = {}
local gridFrame
local expanded = false -- « Voir tout » de la carte
local editing = false -- éditeur « Personnaliser » ouvert à la place de la vue Poids

local function selectProfile(id)
    ns.Profiles.set(id)
    ns.MainFrame.refresh()
end

-- Info-bulle d'une case : nil = « Choix automatique », montré par le profil qu'il résout.
local function describeProfile(id)
    local auto = id == nil
    local profileID = auto and ns.Profiles.automaticID() or id
    return ns.ProfilePresenter.tooltip(profileID and ns.Profiles.get(profileID), auto)
end

local function profileOptions()
    return ns.ProfilePresenter.options(ns.Profiles.available(), ns.Profiles.get, ns.Profiles.activeID())
end

local function openChange(anchor)
    local entries = ns.ProfilePagePresenter.changeEntries({
        options = profileOptions(), manual = ns.Profiles.manualID() ~= nil,
        auto = ns.Profiles.get(ns.Profiles.automaticID()),
    })
    ns.RowMenu.open(entries, function(key)
        selectProfile(key ~= ns.ProfilePagePresenter.AUTO_KEY and key or nil)
    end, { anchor = anchor })
end

local function openCompare(anchor)
    local entries = ns.RowMenuPresenter.compareEntries(profileOptions(), ns.Profiles.secondaryID())
    ns.RowMenu.open(entries, function(key)
        if ns.Profiles.setSecondary(key ~= "uncompare" and key or nil) then
            ns.MainFrame.refresh()
        end
    end, { anchor = anchor })
end

local function cardContext()
    local secondaryID = ns.Profiles.secondaryID()
    return {
        profile = ns.Profiles.active(), reason = ns.Profiles.automaticReason(),
        manual = ns.Profiles.manualID() ~= nil, secondary = secondaryID and ns.Profiles.get(secondaryID),
    }
end

local function renderGrid()
    local grid = ns.ProfilePresenter.grid(ns.Profiles.available(), ns.Profiles.get,
        ns.Profiles.activeID(), ns.Profiles.manualID(), ns.Profiles.secondaryID())
    local list = ns.ProfilePagePresenter.list(grid, ns.Profiles.get, ns.Profiles.get(ns.Profiles.automaticID()))
    return ns.ProfileGrid.render(list, selectProfile, describeProfile)
end

local function renderWeights()
    local theme = ns.Theme
    local card = ns.ProfilePagePresenter.card(cardContext())
    local y = -(ns.ProfileSummary.render(card, expanded) + theme.spacing.gap)
    for _, section in ipairs(sections) do
        local open
        open, y = section.place(y)
        y = y - theme.spacing.gap
        section.body:SetShown(open)
        if open then
            section.body:ClearAllPoints()
            section.body:SetPoint("TOPLEFT", weightsFrame, "TOPLEFT", 0, y)
            y = y - section.render() - theme.spacing.gap
        end
    end
    weightsFrame:SetHeight(math.max(1, -y))
    return -y
end

local currentView, showView

local function refresh()
    local key, chips = ns.ProfilePagePresenter.views(ns.DB.peek("account", "ui", "profileView"))
    currentView = key
    viewBar:render(chips, showView)
    local weights = key == "weights"
    weightsFrame:SetShown(weights and not editing)
    editorFrame:SetShown(weights and editing)
    for name, view in pairs(views) do
        view.body:SetShown(name == key)
        view.body:SetPoint("TOPLEFT")
    end
    local height
    if weights then
        height = editing and ns.PriorityList.refresh() or renderWeights()
    else
        height = views[key].render()
    end
    content:SetHeight(math.max(1, height))
end

-- Change de vue ; offset nil = position gardée de la vue (sous-onglet), 0 = en haut (/splan journal).
function showView(key, offset)
    scrolls[currentView or key] = scroll:GetVerticalScroll()
    ns.DB.account("ui").profileView = key
    refresh()
    scroll:UpdateScrollChildRect()
    scroll:SetVerticalScroll(math.min(offset or scrolls[key] or 0, scroll:GetVerticalScrollRange()))
end

local function addSection(spec, title, body, render)
    spec.title = title
    local section = ns.Section.new(weightsFrame, spec, refresh)
    section.key, section.body, section.render = spec.key, body, render
    sections[#sections + 1] = section
end

-- « Personnaliser » : éditeur plein sur le profil actif, en haut ; Retour rend la vue Poids en haut.
local function setEditing(open)
    editing = open
    showView("weights", 0)
end

local function editStats()
    ns.PriorityList.open()
    setEditing(true)
end

local function create(parent)
    local panel = CreateFrame("Frame", nil, parent)
    viewBar = ns.Chips.new(panel)
    viewBar.frame:SetPoint("TOPLEFT")
    scroll = CreateFrame("ScrollFrame", nil, panel, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 0, -(ns.Chips.HEIGHT + ns.Theme.spacing.gap))
    scroll:SetPoint("BOTTOMRIGHT", -SCROLLBAR_SPACE, 0)
    scroll.scrollBarHideable = true
    content = CreateFrame("Frame", nil, scroll)
    content:SetSize(ns.WeightBars.WIDTH, 1)
    scroll:SetScrollChild(content)
    weightsFrame = CreateFrame("Frame", nil, content)
    weightsFrame:SetPoint("TOPLEFT")
    weightsFrame:SetWidth(content:GetWidth())
    summaryFrame = ns.ProfileSummary.create(weightsFrame, {
        change = openChange, customize = editStats, compare = openCompare,
        toggle = function()
            expanded = not expanded
            refresh()
        end,
    })
    summaryFrame:SetPoint("TOPLEFT")
    gridFrame = ns.ProfileGrid.create(weightsFrame)
    addSection({ key = "profileGrid", open = true }, L.PROFILE_HEADER, gridFrame, renderGrid)
    editorFrame = ns.PriorityList.create(content, function()
        setEditing(false)
    end)
    editorFrame:SetPoint("TOPLEFT")
    editorFrame:SetWidth(content:GetWidth())
    views = ns.JournalSections.create(content)
    return panel
end

ns.MainFrame.addTab("profile", {
    create = create, refresh = refresh, order = 4, label = L.TAB_PROFILE, icon = "Interface\\Icons\\INV_Misc_Note_01",
})

ns.MainFrame.onReveal("journal", function()
    showView("progress", 0)
end)
