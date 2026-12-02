-- CONTRAT
-- Carte du profil actif en tête de la vue Poids de l'onglet Profil. Cadres seulement (vérifiés en jeu).
-- Charger après Theme.lua, Skin.lua et WeightBars.lua, avant ProfileTab.lua.
--   ns.ProfileSummary.create(parent, actions) -> frame (largeur du parent, fond ns.Skin.panel) ;
--     actions = {change(button), customize(), compare(button), toggle()} : boutons « Changer de profil… »,
--     « Personnaliser », « Comparer… » ; toggle au clic sur « Voir tout (+N) » / « Voir moins »
--   ns.ProfileSummary.render(card, expanded) -> hauteur (pixels) ; card = ProfilePagePresenter.card : titre,
--     provenance, rôle, source (lignes vides sautées), barres (card.bars, card.allBars si expanded), lien
--     Voir tout / Voir moins (si card.more > 0), explication du gain bleu (bleu si card.compared), boutons
--     (« Personnaliser » si card.editable) ; boutons à la ligne s'ils ne tiennent pas sur une

local _, ns = ...

local L = ns.L

local ProfileSummary = {}
ns.ProfileSummary = ProfileSummary

local BUTTON_HEIGHT = 22
local LINK_HEIGHT = 16
local FIELDS = { "originText", "roleText", "sourceText" }

local frame, title, bars, link, compareLine, inner
local lines = {}
local buttons = {}

local function setColor(region, color)
    region:SetTextColor(color.r, color.g, color.b)
end

local function fontString(font, color)
    local text = frame:CreateFontString(nil, "OVERLAY", font)
    text:SetJustifyH("LEFT")
    text:SetWidth(inner)
    setColor(text, color)
    return text
end

local function button(text, onClick)
    local result = ns.Skin.button(frame)
    result:SetText(text)
    result:SetSize(result:GetFontString():GetStringWidth() + 24, BUTTON_HEIGHT)
    result:SetScript("OnClick", onClick)
    buttons[#buttons + 1] = result
    return result
end

local function createLink(onClick)
    local theme = ns.Theme
    link = CreateFrame("Button", nil, frame)
    link:SetHeight(LINK_HEIGHT)
    link:SetNormalFontObject(theme.fonts.small)
    link:SetHighlightFontObject(theme.fonts.small)
    link:SetText(" ")
    link:GetFontString():SetPoint("LEFT")
    link:SetScript("OnClick", onClick)
end

function ProfileSummary.create(parent, actions)
    local theme = ns.Theme
    local pad = theme.spacing.gap
    frame = CreateFrame("Frame", nil, parent)
    frame:SetSize(parent:GetWidth(), 1)
    ns.Skin.panel(frame, { edges = "full", alpha = 0.5 })
    inner = frame:GetWidth() - 2 * pad
    title = fontString(theme.fonts.body, theme.colors.title)
    for i, field in ipairs(FIELDS) do
        lines[i] = fontString(theme.fonts.small, field == "roleText" and theme.colors.text or theme.colors.muted)
    end
    bars = ns.WeightBars.create(frame, inner)
    createLink(function()
        actions.toggle()
    end)
    compareLine = fontString(theme.fonts.small, theme.colors.muted)
    button(L.PROFILE_CHANGE, function(self)
        actions.change(self)
    end)
    button(L.PROFILE_CUSTOMIZE, function()
        actions.customize()
    end)
    button(L.PROFILE_COMPARE, function(self)
        actions.compare(self)
    end)
    return frame
end

-- Place region sous le curseur y (pixels depuis le haut du cadre) ; renvoie le nouveau y.
local function place(region, y, height)
    local pad = ns.Theme.spacing.gap
    region:ClearAllPoints()
    region:SetPoint("TOPLEFT", frame, "TOPLEFT", pad, -y)
    return y + height
end

local function placeButtons(y, editable)
    local gap = ns.Theme.spacing.gap
    local x = 0
    buttons[2]:SetShown(editable)
    for _, item in ipairs(buttons) do
        if item:IsShown() then
            local width = item:GetWidth()
            if x > 0 and x + width > inner then
                x, y = 0, y + BUTTON_HEIGHT + gap
            end
            item:ClearAllPoints()
            item:SetPoint("TOPLEFT", frame, "TOPLEFT", gap + x, -y)
            x = x + width + gap
        end
    end
    return y + BUTTON_HEIGHT
end

function ProfileSummary.render(card, expanded)
    local theme = ns.Theme
    local gap = theme.spacing.gap
    local half = gap / 2
    title:SetText(card.title)
    local y = place(title, gap, title:GetStringHeight())
    for i, field in ipairs(FIELDS) do
        local line, text = lines[i], card[field]
        line:SetShown(text ~= "")
        if text ~= "" then
            line:SetText(text)
            y = place(line, y + half, line:GetStringHeight())
        end
    end
    local rows = expanded and card.allBars or card.bars
    bars:SetShown(#rows > 0)
    if #rows > 0 then
        y = place(bars, y + gap, ns.WeightBars.render(rows))
    end
    link:SetShown(card.more > 0)
    if card.more > 0 then
        link:SetText(expanded and card.lessText or card.moreText)
        setColor(link:GetFontString(), theme.colors.instance)
        link:SetWidth(link:GetFontString():GetStringWidth() + 4)
        y = place(link, y + half, LINK_HEIGHT)
    end
    compareLine:SetShown(card.compareText ~= "")
    if card.compareText ~= "" then
        compareLine:SetText(card.compareText)
        setColor(compareLine, card.compared and theme.colors.instance or theme.colors.muted)
        y = place(compareLine, y + gap, compareLine:GetStringHeight())
    end
    y = placeButtons(y + gap, card.editable) + gap
    frame:SetHeight(y)
    return y
end
