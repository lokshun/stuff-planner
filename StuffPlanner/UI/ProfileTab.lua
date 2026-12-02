-- CONTRAT
-- Onglet « Profil » : sous-onglets ns.Chips Poids / Progression / Personnages (ProfilePagePresenter.views,
-- vue gardée dans StuffPlannerDB.ui.profileView), contenu défilant (UIPanelScrollFrameTemplate, barre cachée
-- quand tout tient), position de défilement gardée par vue pendant la session.
-- Poids : résumé du profil actif (ns.ProfileSummary ; « Modifier » ouvre « Mes stats » et y défile ;
-- « Comparer… » : RowMenuPresenter.compareEntries, Profiles.setSecondary), puis sections ns.Section
-- repliables : choix du profil (ns.ProfileGrid, ouverte par défaut), « Mes stats » (ns.PriorityList),
-- réglages avancés (ns.WeightBars, import/export ProfileIO). Progression et Personnages : ns.JournalSections.
-- MainFrame.show("journal") : vue Progression, en haut.
-- Charger après MainFrame.lua, Chips.lua, Profiles/Manager.lua, ProfileIO.lua, ProfilePresenter.lua,
-- ProfilePagePresenter.lua, PriorityList.lua, ProfileGrid.lua, ProfileSummary.lua, WeightBars.lua et
-- JournalSections.lua. S'inscrit par ns.MainFrame.addTab("profile", …) ; rafraîchi par ns.MainFrame.refresh.
-- Repli sauvegardé dans StuffPlannerDB.ui.profileGrid (false = replié), profileStats et profileAdvanced.

local _, ns = ...

local L = ns.L

local BUTTON_HEIGHT = 22
local SCROLLBAR_SPACE = 24
local IO_HEIGHT = 140 -- consigne, champ, boutons et message sous les barres
local STATS = { key = "profileStats" }

local scroll, content, weightsFrame, summaryFrame, viewBar, views
local sections = {}
local scrolls = {}
local gridFrame, statsSection, advanced, barsFrame, ioBox, statusText

local function setColor(region, color)
    region:SetTextColor(color.r, color.g, color.b)
end

local function setStatus(text, color)
    statusText:SetText(text or "")
    if color then
        setColor(statusText, color)
    end
end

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

-- Ligne « Comparé à » du résumé.
local function compareText()
    local secondaryID = ns.Profiles.secondaryID()
    for _, option in ipairs(secondaryID and profileOptions() or {}) do
        if option.id == secondaryID then
            return L.PROFILE_COMPARED:format(option.label)
        end
    end
    return L.PROFILE_COMPARE_NONE
end

local function openCompare()
    local entries = ns.RowMenuPresenter.compareEntries(profileOptions(), ns.Profiles.secondaryID())
    ns.RowMenu.open(entries, function(key)
        if ns.Profiles.setSecondary(key ~= "uncompare" and key or nil) then
            ns.MainFrame.refresh()
        end
    end)
end

local function renderGrid()
    local grid = ns.ProfilePresenter.grid(ns.Profiles.available(), ns.Profiles.get,
        ns.Profiles.activeID(), ns.Profiles.manualID(), ns.Profiles.secondaryID())
    return ns.ProfileGrid.render(grid, selectProfile, describeProfile, gridActions)
end

local function renderStats()
    return ns.PriorityList.refresh()
end

local function renderAdvanced()
    local profile = ns.Profiles.active()
    local barsHeight = ns.WeightBars.render(ns.ProfilePresenter.weightRows(profile))
    local height = ns.Theme.spacing.gap + barsHeight + IO_HEIGHT
    advanced:SetHeight(height)
    return height
end

local function renderWeights()
    local theme = ns.Theme
    local summary = ns.ProfilePresenter.summary(ns.Profiles.active())
    local y = -(ns.ProfileSummary.render(summary, compareText()) + theme.spacing.gap)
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

local function onImport()
    local profile, code, detail = ns.ProfileIO.decode(ioBox:GetText())
    if not profile then
        setStatus(ns.ProfilePresenter.importError(code, detail), ns.Theme.colors.loss)
        return
    end
    local base = profile.name or L.PROFILE_CUSTOM
    local name = ns.ProfilePresenter.newName(base, ns.Profiles.available(), ns.Profiles.get)
    if not ns.Profiles.saveCustom(nil, name, profile) then
        setStatus(L.PROFILE_ERR_FULL, ns.Theme.colors.loss)
        return
    end
    ioBox:ClearFocus()
    local ignored = ns.ProfilePresenter.ignoredText(profile.ignored)
    if ignored then
        setStatus(L.PROFILE_IMPORTED_IGNORED:format(ignored), ns.Theme.colors.warning)
    else
        setStatus(L.PROFILE_IMPORTED, ns.Theme.colors.gain)
    end
    ns.MainFrame.refresh()
end

local function onExport()
    local profile = ns.Profiles.active()
    if not profile then
        setStatus(L.BEST_NO_PROFILE, ns.Theme.colors.warning)
        return
    end
    ioBox:SetText(ns.ProfileIO.encode(profile))
    ioBox:SetFocus()
    ioBox:HighlightText()
    setStatus("")
end

local function button(parent, text, onClick)
    local result = ns.Skin.button(parent)
    result:SetText(text)
    result:SetSize(result:GetFontString():GetStringWidth() + 24, BUTTON_HEIGHT)
    result:SetScript("OnClick", onClick)
    return result
end

local function createAdvanced()
    local theme = ns.Theme
    advanced = CreateFrame("Frame", nil, weightsFrame)
    advanced:SetWidth(weightsFrame:GetWidth())
    barsFrame = ns.WeightBars.create(advanced)
    barsFrame:SetPoint("TOPLEFT")
    local hint = advanced:CreateFontString(nil, "OVERLAY", theme.fonts.small)
    hint:SetPoint("TOPLEFT", barsFrame, "BOTTOMLEFT", 0, -theme.spacing.gap)
    hint:SetPoint("RIGHT")
    hint:SetJustifyH("LEFT")
    hint:SetText(L.PROFILE_IO_HINT)
    ioBox = CreateFrame("EditBox", nil, advanced, "InputBoxTemplate")
    ioBox:SetPoint("TOPLEFT", hint, "BOTTOMLEFT", 6, -theme.spacing.gap)
    ioBox:SetPoint("RIGHT", -4, 0)
    ioBox:SetHeight(24)
    ioBox:SetAutoFocus(false)
    ioBox:SetScript("OnEscapePressed", ioBox.ClearFocus)
    ioBox:SetScript("OnEnterPressed", onImport)
    local import = button(advanced, L.PROFILE_IMPORT, onImport)
    import:SetPoint("TOPLEFT", ioBox, "BOTTOMLEFT", -6, -theme.spacing.gap)
    local export = button(advanced, L.PROFILE_EXPORT, onExport)
    export:SetPoint("LEFT", import, "RIGHT", theme.spacing.gap, 0)
    statusText = advanced:CreateFontString(nil, "OVERLAY", theme.fonts.small)
    statusText:SetPoint("TOPLEFT", import, "BOTTOMLEFT", 0, -theme.spacing.gap)
    statusText:SetPoint("RIGHT")
    statusText:SetJustifyH("LEFT")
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
    summaryFrame = ns.ProfileSummary.create(weightsFrame, editStats, openCompare)
    summaryFrame:SetPoint("TOPLEFT")
    gridFrame = ns.ProfileGrid.create(weightsFrame)
    addSection({ key = "profileGrid", open = true }, L.PROFILE_HEADER, gridFrame, renderGrid)
    statsSection = ns.PriorityList.create(weightsFrame)
    statsSection:SetWidth(weightsFrame:GetWidth())
    addSection(STATS, L.PROFILE_MY_STATS, statsSection, renderStats)
    views = ns.JournalSections.create(content)
    createAdvanced()
    addSection({ key = "profileAdvanced" }, L.PROFILE_ADVANCED, advanced, renderAdvanced)
    return panel
end

ns.MainFrame.addTab("profile", {
    create = create, refresh = refresh, order = 4, label = L.TAB_PROFILE, icon = "Interface\\Icons\\INV_Misc_Note_01",
})

ns.MainFrame.onReveal("journal", function()
    showView("progress", 0)
end)
