-- CONTRAT
-- Cadres de l'éditeur « Personnaliser » (logique : ns.PriorityList). Cadres seulement (vérifiés en jeu).
-- Charger après Theme.lua, Skin.lua et PriorityRows.lua, avant PriorityList.lua.
--   ns.PriorityEditor.create(parent, on) -> ui ; on = {back, add, save, saveAs, cancel, reset, name(text),
--     nameCancel} ; ui = {frame, back, title, basedOn, note, hint, add, save, saveAs, cancel, reset, nameBox,
--     status} ; ← Retour en haut à gauche, titre à sa droite ; champ de nom caché (Entrée -> on.name,
--     Échap -> on.nameCancel, info-bulle L.PRIORITY_NAME_HINT)
--   ns.PriorityEditor.layout(ui, state, count, view) -> hauteur : state = ProfilePagePresenter.editorState ;
--     count = lignes de stats (placées par l'appelant sous ui.hint, ROW_HEIGHT chacune) ;
--     view = {canAdd, message?, color?} ; message remplace state.statusText (couleur muted sinon)

local _, ns = ...

local L = ns.L

local PriorityEditor = {}
ns.PriorityEditor = PriorityEditor

local ROW_HEIGHT = ns.PriorityRows.ROW_HEIGHT
local BUTTON_HEIGHT = 22
local ARROW_SIZE = ns.PriorityRows.ARROW_SIZE
local ARROW_LEFT = { 1, 0, 1, 1, 0, 0, 0, 1 } -- miroir horizontal
local NAME_WIDTH = 200
local STATUS_HEIGHT = 14

local function button(parent, text, onClick)
    local result = ns.Skin.button(parent)
    result:SetText(text)
    result:SetSize(result:GetFontString():GetStringWidth() + 24, BUTTON_HEIGHT)
    result:SetScript("OnClick", onClick)
    return result
end

-- Flèche dessinée à gauche (side = "LEFT") ou à droite du texte, qui se décale d'autant.
local function arrow(target, coords, side)
    local offset = ARROW_SIZE + 6
    target.arrowSpace = offset
    target:SetWidth(target:GetWidth() + offset)
    target:GetFontString():SetPoint("CENTER", side == "LEFT" and offset / 2 or -offset / 2, 0)
    local texture = target:CreateTexture(nil, "ARTWORK")
    texture:SetSize(ARROW_SIZE, ARROW_SIZE)
    texture:SetPoint(side, side == "LEFT" and 8 or -8, 0)
    texture:SetTexture(ns.PriorityRows.ARROW_TEXTURE)
    texture:SetTexCoord(unpack(coords))
end

local function text(frame, font, color)
    local result = frame:CreateFontString(nil, "OVERLAY", font)
    result:SetPoint("RIGHT")
    result:SetJustifyH("LEFT")
    if color then
        result:SetTextColor(color.r, color.g, color.b)
    end
    return result
end

local function nameBox(frame, anchor, on)
    local box = CreateFrame("EditBox", nil, frame, "InputBoxTemplate")
    box:SetSize(NAME_WIDTH, BUTTON_HEIGHT)
    box:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 6, -ns.Theme.spacing.gap)
    box:SetAutoFocus(false)
    box:SetMaxLetters(ns.Customs.NAME_MAX)
    box:SetScript("OnEnterPressed", function(self)
        on.name(self:GetText())
    end)
    box:SetScript("OnEscapePressed", on.nameCancel)
    box:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(L.PRIORITY_NAME_HINT, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    box:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    box:Hide()
    return box
end

function PriorityEditor.create(parent, on)
    local theme = ns.Theme
    local gap = theme.spacing.gap
    local frame = CreateFrame("Frame", nil, parent)
    local ui = { frame = frame }
    ui.back = button(frame, L.PRIORITY_BACK, on.back)
    ui.back:SetPoint("TOPLEFT")
    arrow(ui.back, ARROW_LEFT, "LEFT")
    ui.title = text(frame, theme.fonts.header)
    ui.title:SetPoint("LEFT", ui.back, "RIGHT", 2 * gap, 0)
    ui.basedOn = text(frame, theme.fonts.small, theme.colors.muted)
    ui.note = text(frame, theme.fonts.small, theme.colors.muted)
    ui.hint = text(frame, theme.fonts.small)
    ui.add = button(frame, L.PRIORITY_ADD, on.add)
    arrow(ui.add, ns.PriorityRows.ARROW_DOWN, "RIGHT")
    ui.save = button(frame, L.PRIORITY_SAVE, on.save)
    ui.save:SetPoint("TOPLEFT", ui.add, "BOTTOMLEFT", 0, -gap)
    ui.saveAs = button(frame, L.PRIORITY_SAVE_AS, on.saveAs)
    ui.saveAs:SetPoint("LEFT", ui.save, "RIGHT", gap, 0)
    ui.cancel = button(frame, L.PRIORITY_CANCEL, on.cancel)
    ui.cancel:SetPoint("LEFT", ui.saveAs, "RIGHT", gap, 0)
    ui.reset = button(frame, L.PRIORITY_RESET_SPEC, on.reset)
    ui.reset:SetPoint("LEFT", ui.add, "RIGHT", gap, 0) -- actions de liste ; Enregistrer… sur la ligne dessous
    ui.nameBox = nameBox(frame, ui.save, on)
    ui.status = text(frame, theme.fonts.small)
    return ui
end

local function lineHeight(fontString)
    return fontString:GetText() ~= "" and fontString:GetStringHeight() + ns.Theme.spacing.gap or 0
end

-- Titre, « basé sur », note, aide, lignes, Ajouter, boutons, champ de nom, état.
function PriorityEditor.layout(ui, state, count, view)
    local gap = ns.Theme.spacing.gap
    ui.back:SetText(state.backText)
    ui.back:SetWidth(ui.back:GetFontString():GetStringWidth() + 24 + ui.back.arrowSpace)
    ui.title:SetText(state.titleText)
    ui.basedOn:SetText(state.basedOnText)
    ui.note:SetText(state.noteText)
    local decay = ns.Priorities.decay(count)
    ui.hint:SetText(L.PRIORITY_HINT .. " " .. L.PRIORITY_DECAY:format(math.floor((1 - decay) * 100 + 0.5)))
    local head = BUTTON_HEIGHT + gap
    ui.basedOn:SetPoint("TOPLEFT", 0, -head)
    ui.note:SetPoint("TOPLEFT", 0, -(head + lineHeight(ui.basedOn)))
    local top = head + lineHeight(ui.basedOn) + lineHeight(ui.note)
    ui.hint:SetPoint("TOPLEFT", 0, -top)
    local rowsHeight = count * ROW_HEIGHT
    ui.add:ClearAllPoints()
    ui.add:SetPoint("TOPLEFT", ui.hint, "BOTTOMLEFT", 0, -2 * gap - rowsHeight)
    ui.add:SetEnabled(view.canAdd)
    ui.save:SetEnabled(state.canSave)
    ui.saveAs:SetEnabled(state.canSaveAs)
    ui.cancel:SetEnabled(state.canCancel)
    local nameHeight = ui.nameBox:IsShown() and BUTTON_HEIGHT + gap or 0
    ui.status:SetPoint("TOPLEFT", ui.save, "BOTTOMLEFT", 0, -gap - nameHeight)
    local color = view.message and view.color or ns.Theme.colors.muted
    ui.status:SetText(view.message or state.statusText)
    ui.status:SetTextColor(color.r, color.g, color.b)
    local height = top + ui.hint:GetStringHeight() + rowsHeight + 2 * BUTTON_HEIGHT + nameHeight
        + STATUS_HEIGHT + 5 * gap
    ui.frame:SetHeight(height)
    return height
end
