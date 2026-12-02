-- CONTRAT
-- Textes de la page Profil (carte, liste, menus, éditeur). Pur : aucun appel d'API.
-- Charger après ProfilePresenter.lua.
--   ns.ProfilePagePresenter.autoLabel(profile?) -> L.PROFILE_AUTO_NAMED (nom court) | L.PROFILE_AUTO sans profil
--   cellText(profile?) -> « Agi > For » : 2 premières stats (order, sinon poids positifs décroissants),
--     L.STAT_SHORT_<clé> sinon libellé complet ; "" s'il n'y a rien
--   card(ctx) -> {title, roleText, originText, sourceText, bars, allBars, more, moreText, lessText,
--     compareText, compared, editable} ;
--     ctx = {profile?, reason = « talents » | « default » ?, manual = bool, secondary = profil comparé ?} ;
--     origine : manuel > talents > défaut ; bars = CARD_BARS (5) premières lignes à poids positif de
--     ProfilePresenter.weightRows, allBars = toutes ces lignes, more = lignes positives restantes ;
--     sourceText = L.PROFILE_SOURCE ("" sans source) ; sans profil : L.BEST_NO_PROFILE, vide
--   changeEntries(ctx) -> {{key, label}, …} : menu « Changer de profil… » ; ctx = {options =
--     ProfilePresenter.options, auto = profil automatique résolu ?, manual = bool} ; AUTO_KEY (autoLabel) en
--     tête si manual, puis les options non actives
--   customEntries(ctx) -> {{key, label}, …} : menu ⋯ d'un profil personnalisé ; ctx = {active, secondary} ;
--     use, compare | uncompare (sauf actif), puis rename, export, delete
--   editorState(ctx) -> {titleText, basedOnText, noteText, dirty, statusText, canSave, canSaveAs, canCancel,
--     confirmBack, backText} ; ctx = {base = profil de départ ?, editingID ?, name = nom du profil modifié ?,
--     saved = {order, caps} ?, draft = {order, caps}, confirming = Retour déjà cliqué ?} ;
--     titleText = PRIORITY_TITLE_EDIT (name) si editingID, sinon PRIORITY_TITLE_NEW ;
--     dirty = draft diffère de saved (ordre ou plafonds) ;
--     canSave = editingID et dirty et ordre non vide ; canSaveAs = ordre non vide ; canCancel = confirmBack =
--     dirty ; backText = L.PRIORITY_BACK_CONFIRM si confirming et dirty, sinon L.PRIORITY_BACK
--   list(grid, get, auto?) -> grid (ProfilePresenter.grid) complété : auto.text = autoLabel(auto) ; text de
--     chaque case (cellText, libellé de phase si vide) et de chaque extra (libellé), PROFILE_TAG_COMPARED si
--     comparé ; mineText = L.PROFILE_MINE ("" sans profil personnel), importText = L.PROFILE_IMPORT_OPEN
--   deleteEntries(label) -> menu de confirmation : titre PROFILE_DELETE_ASK, confirmDelete, cancel
--   views(saved?) -> key, chips : sous-onglets weights, progress, alts (ns.Chips) ; vue inconnue -> weights

local _, ns = ...

local L = ns.L

local ProfilePagePresenter = {}
ns.ProfilePagePresenter = ProfilePagePresenter

local CELL_STATS = 2
local CARD_BARS = 5

ProfilePagePresenter.AUTO_KEY = "auto"

local function weightOf(profile, key)
    return ((profile.rankWeights or profile.weights or {})[key] or 0)
end

local function positiveRows(profile)
    local rows = {}
    for _, row in ipairs(ns.ProfilePresenter.weightRows(profile)) do
        if weightOf(profile, row.key) > 0 then
            rows[#rows + 1] = row
        end
    end
    return rows
end

local function shortStat(key)
    return rawget(L, "STAT_SHORT_" .. key) or rawget(L, "STAT_" .. key) or key
end

function ProfilePagePresenter.autoLabel(profile)
    if not profile then
        return L.PROFILE_AUTO
    end
    return L.PROFILE_AUTO_NAMED:format(ns.ProfilePresenter.shortName(profile))
end

function ProfilePagePresenter.cellText(profile)
    if not profile then
        return ""
    end
    local keys = {}
    if profile.order then
        for i = 1, math.min(CELL_STATS, #profile.order) do
            keys[i] = profile.order[i]
        end
    else
        for _, row in ipairs(positiveRows(profile)) do
            if #keys < CELL_STATS then
                keys[#keys + 1] = row.key
            end
        end
    end
    for i, key in ipairs(keys) do
        keys[i] = shortStat(key)
    end
    return table.concat(keys, " > ")
end

local function origin(ctx)
    if ctx.manual then
        return L.PROFILE_ORIGIN_MANUAL
    end
    return ctx.reason == "talents" and L.PROFILE_ORIGIN_TALENTS or L.PROFILE_ORIGIN_DEFAULT
end

function ProfilePagePresenter.card(ctx)
    local profile = ctx.profile
    if not profile then
        return { title = L.BEST_NO_PROFILE, roleText = "", originText = "", sourceText = "", bars = {},
            allBars = {}, more = 0, moreText = "", lessText = "", compareText = "", compared = false,
            editable = false }
    end
    local rows = positiveRows(profile)
    local bars = {}
    for i = 1, math.min(CARD_BARS, #rows) do
        bars[i] = rows[i]
    end
    local more = #rows - #bars
    local secondary = ctx.secondary
    return {
        title = ns.ProfilePresenter.label(profile),
        roleText = L.PROFILE_CARD_ROLE,
        originText = origin(ctx),
        sourceText = profile.source and L.PROFILE_SOURCE:format(profile.source) or "",
        bars = bars,
        allBars = rows,
        more = more,
        moreText = more > 0 and L.PROFILE_SEE_ALL:format(more) or "",
        lessText = L.PROFILE_SEE_LESS,
        compareText = secondary and L.PROFILE_COMPARE_EXPLAIN:format(ns.ProfilePresenter.label(secondary))
            or L.PROFILE_COMPARE_OFF,
        compared = secondary ~= nil,
        editable = true,
    }
end

function ProfilePagePresenter.changeEntries(ctx)
    local entries = {}
    if ctx.manual then
        entries[1] = { key = ProfilePagePresenter.AUTO_KEY, label = ProfilePagePresenter.autoLabel(ctx.auto) }
    end
    for _, option in ipairs(ctx.options or {}) do
        if not option.active then
            entries[#entries + 1] = { key = option.id, label = option.label }
        end
    end
    return entries
end

function ProfilePagePresenter.customEntries(ctx)
    local entries = {}
    local function add(key, label)
        entries[#entries + 1] = { key = key, label = label }
    end
    if not ctx.active then
        add("use", L.MENU_PROFILE_USE)
        if ctx.secondary then
            add("uncompare", L.MENU_UNCOMPARE)
        else
            add("compare", L.MENU_COMPARE)
        end
    end
    add("rename", L.PROFILE_RENAME)
    add("export", L.PROFILE_EXPORT)
    add("delete", L.PROFILE_DELETE)
    return entries
end

local function tagged(text, secondary)
    return secondary and L.PROFILE_TAG_COMPARED:format(text) or text
end

function ProfilePagePresenter.list(grid, get, auto)
    grid.auto.text = ProfilePagePresenter.autoLabel(auto)
    local labels = {}
    for _, phase in ipairs(grid.phases) do
        labels[phase.key] = phase.label
    end
    for _, spec in ipairs(grid.specs) do
        for key, cell in pairs(spec.cells) do
            local text = ProfilePagePresenter.cellText(get(cell.id))
            cell.text = tagged(text ~= "" and text or labels[key], cell.secondary)
        end
    end
    for _, extra in ipairs(grid.extras) do
        extra.text = tagged(extra.label, extra.secondary)
    end
    grid.mineText = #grid.extras > 0 and L.PROFILE_MINE or ""
    grid.importText = L.PROFILE_IMPORT_OPEN
    return grid
end

function ProfilePagePresenter.deleteEntries(label)
    return {
        { header = true, label = L.PROFILE_DELETE_ASK:format(label) },
        { key = "confirmDelete", label = L.PROFILE_DELETE_YES },
        { key = "cancel", label = L.PROFILE_DELETE_NO },
    }
end

local function sameOrder(a, b)
    if #a ~= #b then
        return false
    end
    for i = 1, #a do
        if a[i] ~= b[i] then
            return false
        end
    end
    return true
end

local function sameCaps(a, b)
    for key, value in pairs(a) do
        if b[key] ~= value then
            return false
        end
    end
    for key in pairs(b) do
        if a[key] == nil then
            return false
        end
    end
    return true
end

function ProfilePagePresenter.editorState(ctx)
    local saved, draft = ctx.saved or {}, ctx.draft or {}
    local order = draft.order or {}
    local dirty = not (sameOrder(saved.order or {}, order) and sameCaps(saved.caps or {}, draft.caps or {}))
    return {
        titleText = ctx.editingID and L.PRIORITY_TITLE_EDIT:format(ctx.name or "") or L.PRIORITY_TITLE_NEW,
        basedOnText = ctx.base and L.PRIORITY_BASED_ON:format(ns.ProfilePresenter.label(ctx.base)) or "",
        noteText = L.PRIORITY_DEFAULTS_KEPT,
        dirty = dirty,
        statusText = dirty and L.PRIORITY_UNSAVED or "",
        canSave = ctx.editingID ~= nil and dirty and #order > 0,
        canSaveAs = #order > 0,
        canCancel = dirty,
        confirmBack = dirty,
        backText = (ctx.confirming and dirty) and L.PRIORITY_BACK_CONFIRM or L.PRIORITY_BACK,
    }
end

local VIEWS = {
    { key = "weights", label = "PROFILE_VIEW_WEIGHTS" },
    { key = "progress", label = "PROFILE_VIEW_PROGRESS" },
    { key = "alts", label = "PROFILE_VIEW_CHARACTERS" },
}

function ProfilePagePresenter.views(saved)
    local key = VIEWS[1].key
    for _, view in ipairs(VIEWS) do
        if view.key == saved then
            key = saved
        end
    end
    local chips = {}
    for index, view in ipairs(VIEWS) do
        chips[index] = { key = view.key, label = L[view.label], active = view.key == key }
    end
    return key, chips
end
