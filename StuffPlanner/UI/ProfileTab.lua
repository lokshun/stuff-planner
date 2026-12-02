-- CONTRAT
-- Onglet « Profil » : sous-onglets ns.Chips Poids / Progression / Personnages (ProfilePagePresenter.views,
-- vue gardée dans StuffPlannerDB.ui.profileView), contenu défilant (UIPanelScrollFrameTemplate, barre cachée
-- quand tout tient), position de défilement gardée par vue pendant la session.
-- Poids : carte du profil actif (ns.ProfileSummary, ProfilePagePresenter.card ; « Changer de profil… » :
-- ProfilePagePresenter.changeEntries, Profiles.set ; « Personnaliser » ouvre « Mes stats » et y défile ;
-- « Comparer… » : RowMenuPresenter.compareEntries, Profiles.setSecondary ; « Voir tout » gardé pendant la
-- session), puis sections ns.Section repliables : choix du profil (ns.ProfileGrid, ouverte par défaut),
-- « Mes stats » (ns.PriorityList). Progression et Personnages : ns.JournalSections.
-- MainFrame.show("journal") : vue Progression, en haut.
-- Charger après MainFrame.lua, Chips.lua, Profiles/Manager.lua, ProfilePresenter.lua,
-- ProfilePagePresenter.lua, PriorityList.lua, ProfileGrid.lua, ProfileSummary.lua et JournalSections.lua.
-- S'inscrit par ns.MainFrame.addTab("profile", …) ; rafraîchi par ns.MainFrame.refresh.
-- Repli sauvegardé dans StuffPlannerDB.ui.profileGrid (false = replié) et profileStats.

local _, ns = ...

local L = ns.L

local SCROLLBAR_SPACE = 24
local STATS = { key = "profileStats" }

local scroll, content, weightsFrame, summaryFrame, viewBar, views
local sections = {}
local scrolls = {}
local gridFrame, statsSection
local expanded = false -- « Voir tout » de la carte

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

-- Renommer / Supprimer du profil personnalisé actif, dans la grille.
local gridActions = {
    rename = function(id, text)
        local renamed = ns.Profiles.renameCustom(id, text)
        if renamed then
            ns.MainFrame.refresh()
        end
        return renamed
    end,
    delete = function(id)
        ns.Profiles.deleteCustom(id)
        ns.MainFrame.refresh()
    end,
    -- Clic droit : menu (RowMenuPresenter.profileEntries) : utiliser, comparer / ne plus comparer.
    secondary = function(id)
        local compared = ns.Profiles.secondaryID() == id
        local entries = ns.RowMenuPresenter.profileEntries({
            active = ns.Profiles.activeID() == id, secondary = compared,
        })
        ns.RowMenu.open(entries, function(key)
            if key == "use" then
                selectProfile(id)
            elseif ns.Profiles.setSecondary(not compared and id or nil) then
                ns.MainFrame.refresh()
            end
        end)
    end,
}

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
    return ns.ProfileGrid.render(grid, selectProfile, describeProfile, gridActions)
end

local function renderStats()
    return ns.PriorityList.refresh()
end

local function renderWeights()
    local theme = ns.Theme
    local card = ns.ProfilePagePresenter.card(cardContext())
    local y = -(ns.ProfileSummary.render(card, expanded) + theme.spacing.gap)
    for _, section in ipairs(sections) do
        section.top = -y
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
    weightsFrame:SetShown(key == "weights")
    for name, view in pairs(views) do
        view.body:SetShown(name == key)
        view.body:SetPoint("TOPLEFT")
    end
    content:SetHeight(math.max(1, key == "weights" and renderWeights() or views[key].render()))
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

-- Ouvre une section de la vue Poids et fait défiler jusqu'à son en-tête (« Modifier » du résumé).
local function reveal(spec)
    ns.Section.setOpen(spec, true)
    showView("weights", 0)
    for _, section in ipairs(sections) do
        if section.key == spec.key then
            scroll:SetVerticalScroll(math.min(section.top, scroll:GetVerticalScrollRange()))
        end
    end
end

local function editStats()
    reveal(STATS)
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
    statsSection = ns.PriorityList.create(weightsFrame)
    statsSection:SetWidth(weightsFrame:GetWidth())
    addSection(STATS, L.PROFILE_MY_STATS, statsSection, renderStats)
    views = ns.JournalSections.create(content)
    return panel
end

ns.MainFrame.addTab("profile", {
    create = create, refresh = refresh, order = 4, label = L.TAB_PROFILE, icon = "Interface\\Icons\\INV_Misc_Note_01",
})

ns.MainFrame.onReveal("journal", function()
    showView("progress", 0)
end)
