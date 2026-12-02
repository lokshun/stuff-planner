-- CONTRAT
-- Panneau d'import / export des poids, sous la liste des profils (ns.ProfileGrid) : consigne, champ, boutons
-- Importer et Fermer, message. Cadres seulement (vérifiés en jeu). Fermé par défaut, ouvert pour la session.
-- Charger après Theme.lua, Skin.lua, Profiles/ProfileIO.lua, Profiles/Manager.lua et ProfilePresenter.lua.
--   ns.ProfileImport.create(parent) -> frame (placé par l'appelant)
--   ns.ProfileImport.toggle() : ouvre (champ vide, focus) ou ferme ; ns.MainFrame.refresh
--   ns.ProfileImport.export(profile) : ouvre avec la chaîne du profil (ProfileIO.encode), sélectionnée
--   ns.ProfileImport.render() -> hauteur (0 et caché si fermé)
-- Import : ProfileIO.decode, profil personnalisé nommé (nom Pawn ou PROFILE_CUSTOM, ProfilePresenter.newName),
-- activé par Profiles.saveCustom ; erreurs localisées (ProfilePresenter.importError), PROFILE_ERR_FULL si plein.

local _, ns = ...

local L = ns.L

local ProfileImport = {}
ns.ProfileImport = ProfileImport

local HEIGHT, BUTTON_HEIGHT, BOX_HEIGHT = 112, 22, 24

local panel, box, statusText
local open = false

local function setStatus(text, color)
    statusText:SetText(text or "")
    if color then
        statusText:SetTextColor(color.r, color.g, color.b)
    end
end

local function onImport()
    local profile, code, detail = ns.ProfileIO.decode(box:GetText())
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
    box:ClearFocus()
    local ignored = ns.ProfilePresenter.ignoredText(profile.ignored)
    if ignored then
        setStatus(L.PROFILE_IMPORTED_IGNORED:format(ignored), ns.Theme.colors.warning)
    else
        setStatus(L.PROFILE_IMPORTED, ns.Theme.colors.gain)
    end
    ns.MainFrame.refresh()
end

local function button(text, onClick)
    local result = ns.Skin.button(panel)
    result:SetText(text)
    result:SetSize(result:GetFontString():GetStringWidth() + 24, BUTTON_HEIGHT)
    result:SetScript("OnClick", onClick)
    return result
end

local function setOpen(value)
    open = value
    if not open then
        box:ClearFocus()
    end
    ns.MainFrame.refresh()
end

function ProfileImport.create(parent)
    local theme = ns.Theme
    panel = CreateFrame("Frame", nil, parent)
    panel:SetHeight(HEIGHT)
    local hint = panel:CreateFontString(nil, "OVERLAY", theme.fonts.small)
    hint:SetPoint("TOPLEFT")
    hint:SetPoint("RIGHT")
    hint:SetJustifyH("LEFT")
    hint:SetText(L.PROFILE_IO_HINT)
    box = CreateFrame("EditBox", nil, panel, "InputBoxTemplate")
    box:SetPoint("TOPLEFT", hint, "BOTTOMLEFT", 6, -theme.spacing.gap)
    box:SetPoint("RIGHT", -4, 0)
    box:SetHeight(BOX_HEIGHT)
    box:SetAutoFocus(false)
    box:SetScript("OnEscapePressed", box.ClearFocus)
    box:SetScript("OnEnterPressed", onImport)
    local import = button(L.PROFILE_IMPORT, onImport)
    import:SetPoint("TOPLEFT", box, "BOTTOMLEFT", -6, -theme.spacing.gap)
    local close = button(L.PROFILE_CLOSE, function()
        setOpen(false)
    end)
    close:SetPoint("LEFT", import, "RIGHT", theme.spacing.gap, 0)
    statusText = panel:CreateFontString(nil, "OVERLAY", theme.fonts.small)
    statusText:SetPoint("TOPLEFT", import, "BOTTOMLEFT", 0, -theme.spacing.gap)
    statusText:SetPoint("RIGHT")
    statusText:SetJustifyH("LEFT")
    panel:Hide()
    return panel
end

function ProfileImport.toggle()
    if open then
        setOpen(false)
        return
    end
    box:SetText("")
    setStatus("")
    setOpen(true)
    box:SetFocus()
end

function ProfileImport.export(profile)
    if not profile then
        return
    end
    setStatus("")
    setOpen(true)
    box:SetText(ns.ProfileIO.encode(profile))
    box:SetFocus()
    box:HighlightText()
end

function ProfileImport.render()
    panel:SetShown(open)
    return open and HEIGHT or 0
end
