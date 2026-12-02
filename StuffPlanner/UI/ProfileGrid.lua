-- CONTRAT
-- Liste des profils de la vue Poids : ligne automatique nommée, une ligne par spé (colonnes montée de niveau
-- et 60, cases avec les 2 premières stats), intertitre « Mes profils » et profils personnalisés avec un bouton
-- « ... », puis bouton « Importer (Pawn ou chaîne)… » et son panneau (ns.ProfileImport).
-- Cadres seulement (vérifiés en jeu). Charger après Theme.lua, Skin.lua, ProfileTooltip.lua, ProfileImport.lua,
-- ProfileActions.lua et Profiles/Customs.lua.
--   ns.ProfileGrid.create(parent) -> frame
--   ns.ProfileGrid.render(list, onSelect, describe?) -> hauteur (pixels) ; list = ProfilePagePresenter.list ;
--     onSelect(id | nil) au clic gauche (nil = automatique) ; describe(id | nil) -> ProfilePresenter.tooltip |
--     nil, affiché au survol (ProfileTooltip) ; clic droit : ProfileActions.openProvided (profil fourni) ou
--     openCustom (profil personnalisé, même menu que « ... »)
-- Case active : coche, fond et texte verts ; case comparée : bleue, mot « comparé » (list). Aucune case n'est
-- désactivée (cliquer l'active ne change rien).

local _, ns = ...

local L = ns.L

local ProfileGrid = {}
ns.ProfileGrid = ProfileGrid

local LABEL_WIDTH, CELL_WIDTH, CELL_HEIGHT = 120, 130, 22
local HEADER_HEIGHT, MORE_WIDTH, IMPORT_HEIGHT = 16, 32, 22
local ACTIVE_ICON = "|TInterface\\Buttons\\UI-CheckBox-Check:14:14|t"

local frame, mineText, importButton, importPanel
local cells, labels, columns, moreButtons = {}, {}, {}, {}
local used

local function setColor(region, color)
    region:SetTextColor(color.r, color.g, color.b)
end

local function fullWidth()
    return LABEL_WIDTH + 2 * CELL_WIDTH + ns.Theme.spacing.gap / 2
end

local function showTooltip(cell)
    local hint
    if cell.custom then
        hint = L.PROFILE_MENU_HINT
    elseif cell.profileID and cell.state ~= true then
        hint = cell.state == "secondary" and L.PROFILE_SECONDARY_ON or L.PROFILE_SECONDARY_HINT
    end
    ns.ProfileTooltip.show(cell, cell.describe and cell.describe(cell.profileID), hint)
end

local function openMenu(cell, anchor)
    if cell.custom then
        ns.ProfileActions.openCustom(cell.profileID, cell.label, cell, anchor)
    elseif cell.profileID then
        ns.ProfileActions.openProvided(cell.profileID)
    end
end

local function newCell()
    local theme = ns.Theme
    local cell = CreateFrame("Button", nil, frame)
    cell:SetHeight(CELL_HEIGHT)
    cell.bg = cell:CreateTexture(nil, "BACKGROUND")
    cell.bg:SetAllPoints()
    local highlight = cell:CreateTexture(nil, "HIGHLIGHT")
    highlight:SetAllPoints()
    highlight:SetColorTexture(1, 1, 1, 0.08)
    cell.text = cell:CreateFontString(nil, "OVERLAY", theme.fonts.small)
    cell.text:SetPoint("LEFT", 6, 0)
    cell.text:SetPoint("RIGHT", -6, 0)
    cell.text:SetWordWrap(false)
    cell:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    cell:SetScript("OnClick", function(self, button)
        if button ~= "RightButton" then
            self.onSelect(self.profileID)
        else
            openMenu(self)
        end
    end)
    cell:SetScript("OnEnter", showTooltip)
    cell:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    return cell
end

-- Case suivante, placée en (x, y) depuis le haut à gauche du tableau.
-- entry = {id?, text, label?, active, secondary} ; opts = {custom, align}.
local function placeCell(x, y, width, entry, onSelect, describe, opts)
    used = used + 1
    local cell = cells[used] or newCell()
    cells[used] = cell
    local theme = ns.Theme
    local state = entry.active or (entry.secondary and "secondary")
    cell:ClearAllPoints()
    cell:SetPoint("TOPLEFT", frame, "TOPLEFT", x, y)
    cell:SetWidth(width)
    cell.text:SetJustifyH(opts and opts.align or "CENTER")
    cell.text:SetText(state == true and ACTIVE_ICON .. " " .. entry.text or entry.text)
    local color = state == true and theme.colors.gain or state and theme.colors.instance or nil
    local tint = color or theme.colors.border
    cell.bg:SetColorTexture(tint.r, tint.g, tint.b, color and 0.35 or 0.1)
    setColor(cell.text, color or theme.colors.text)
    cell.profileID, cell.label, cell.state = entry.id, entry.label, state
    cell.onSelect, cell.describe, cell.custom = onSelect, describe, opts and opts.custom
    cell:Show()
    return cell
end

local function fontString(pool, index, font)
    local text = pool[index]
    if not text then
        text = frame:CreateFontString(nil, "OVERLAY", font)
        text:SetJustifyH("LEFT")
        text:SetWordWrap(false)
        pool[index] = text
    end
    text:Show()
    return text
end

local function newMoreButton()
    local button = ns.Skin.button(frame)
    button:SetSize(MORE_WIDTH, CELL_HEIGHT)
    button:SetText(L.PROFILE_MORE)
    button:SetScript("OnClick", function(self)
        openMenu(self.cell, self)
    end)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(L.PROFILE_MENU_HINT, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    return button
end

local function placeHeaders(list, y)
    local theme = ns.Theme
    local gap = theme.spacing.gap / 2
    for index, phase in ipairs(list.phases) do
        local column = fontString(columns, index, theme.fonts.small)
        column:ClearAllPoints()
        column:SetPoint("TOPLEFT", frame, "TOPLEFT", LABEL_WIDTH + (index - 1) * (CELL_WIDTH + gap), y)
        column:SetWidth(CELL_WIDTH)
        column:SetJustifyH("CENTER")
        column:SetText(phase.label)
        setColor(column, theme.colors.muted)
    end
    return y - HEADER_HEIGHT
end

local function placeSpecs(list, y, onSelect, describe)
    local theme = ns.Theme
    local gap = theme.spacing.gap / 2
    for row, spec in ipairs(list.specs) do
        local label = fontString(labels, row, theme.fonts.body)
        label:ClearAllPoints()
        label:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, y - 4)
        label:SetWidth(LABEL_WIDTH - gap)
        label:SetText(spec.label)
        setColor(label, theme.colors.text)
        for index, phase in ipairs(list.phases) do
            local cell = spec.cells[phase.key]
            if cell then
                placeCell(LABEL_WIDTH + (index - 1) * (CELL_WIDTH + gap), y, CELL_WIDTH, cell, onSelect, describe)
            end
        end
        y = y - CELL_HEIGHT - gap
    end
    for row = #list.specs + 1, #labels do
        labels[row]:Hide()
    end
    return y
end

local function placeExtras(list, y, onSelect, describe)
    local theme = ns.Theme
    local gap = theme.spacing.gap / 2
    local shown = {}
    mineText:SetShown(list.mineText ~= "")
    if list.mineText ~= "" then
        y = y - theme.spacing.gap
        mineText:ClearAllPoints()
        mineText:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, y)
        mineText:SetText(list.mineText)
        y = y - HEADER_HEIGHT
    end
    local width = fullWidth() - MORE_WIDTH - gap
    for index, extra in ipairs(list.extras) do
        local cell = placeCell(0, y, width, extra, onSelect, describe, { custom = true, align = "LEFT" })
        local more = moreButtons[index] or newMoreButton()
        moreButtons[index] = more
        more:ClearAllPoints()
        more:SetPoint("TOPLEFT", frame, "TOPLEFT", width + gap, y)
        more.cell = cell
        more:Show()
        shown[extra.id] = true
        y = y - CELL_HEIGHT - gap
    end
    for index = #list.extras + 1, #moreButtons do
        moreButtons[index]:Hide()
    end
    ns.ProfileActions.sync(shown)
    return y
end

function ProfileGrid.create(parent)
    local theme = ns.Theme
    frame = CreateFrame("Frame", nil, parent)
    frame:SetSize(fullWidth(), 1)
    mineText = frame:CreateFontString(nil, "OVERLAY", theme.fonts.small)
    mineText:SetJustifyH("LEFT")
    setColor(mineText, theme.colors.muted)
    importButton = ns.Skin.button(frame)
    importButton:SetHeight(IMPORT_HEIGHT)
    importButton:SetScript("OnClick", ns.ProfileImport.toggle)
    importPanel = ns.ProfileImport.create(frame)
    importPanel:SetWidth(fullWidth())
    ns.ProfileActions.create(frame)
    return frame
end

function ProfileGrid.render(list, onSelect, describe)
    local theme = ns.Theme
    used = 0
    placeCell(0, 0, fullWidth(), list.auto, onSelect, describe)
    local y = placeHeaders(list, -(CELL_HEIGHT + theme.spacing.gap))
    y = placeSpecs(list, y, onSelect, describe)
    y = placeExtras(list, y, onSelect, describe)
    for index = used + 1, #cells do
        cells[index]:Hide()
    end
    y = y - theme.spacing.gap
    importButton:ClearAllPoints()
    importButton:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, y)
    importButton:SetText(list.importText)
    importButton:SetWidth(importButton:GetFontString():GetStringWidth() + 24)
    y = y - IMPORT_HEIGHT
    local panelHeight = ns.ProfileImport.render()
    if panelHeight > 0 then
        y = y - theme.spacing.gap
        importPanel:ClearAllPoints()
        importPanel:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, y)
        y = y - panelHeight
    end
    local height = -y
    frame:SetHeight(height)
    return height
end
