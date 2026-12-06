local ADDON_NAME, ns = ...

local WIDTH, HEIGHT = 460, 420
local ROW_GAP = 8
local SUB_INDENT = 24

local window       -- Hauptfenster
local widgets = {} -- alle Checkboxen, zum Aktualisieren

---------------------------------------------------------------------------
-- Bausteine
---------------------------------------------------------------------------

local function SetCheckEnabled(cb, enabled)
    cb:SetEnabled(enabled)
    local c = enabled and NORMAL_FONT_COLOR or GRAY_FONT_COLOR
    cb.label:SetTextColor(c:GetRGB())
    cb.desc:SetAlpha(enabled and 1 or 0.5)
end

local function RefreshAll()
    for _, cb in ipairs(widgets) do
        if cb.Refresh then
            cb:Refresh()
        else
            cb:SetChecked(ns.Get(cb.key) and true or false)
            if cb.parentKey then
                SetCheckEnabled(cb, ns.Get(cb.parentKey) and true or false)
            end
        end
    end
end

-- Erzeugt eine Checkbox mit Titel und Beschreibung.
-- Gibt die Checkbox und die verbrauchte Höhe zurück.
local function CreateCheck(parent, x, y, def, parentKey)
    local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    cb:SetPoint("TOPLEFT", x, y)
    cb:SetSize(26, 26)
    cb.key = def.key
    cb.parentKey = parentKey

    cb.label = cb:CreateFontString(nil, "OVERLAY", parentKey and "GameFontNormal" or "GameFontNormalLarge")
    cb.label:SetPoint("LEFT", cb, "RIGHT", 4, 1)
    cb.label:SetText(def.name)

    cb.desc = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    cb.desc:SetPoint("TOPLEFT", cb.label, "BOTTOMLEFT", 0, -3)
    cb.desc:SetWidth(WIDTH - 90 - x)
    cb.desc:SetJustifyH("LEFT")
    cb.desc:SetText(def.tooltip or "")

    cb:SetScript("OnClick", function(self)
        ns.Set(self.key, self:GetChecked())
        PlaySound(self:GetChecked() and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON
            or SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF)
        RefreshAll()
    end)

    table.insert(widgets, cb)
    local height = 26 + (def.tooltip and (cb.desc:GetStringHeight() + 2) or 0)
    return cb, height
end

---------------------------------------------------------------------------
-- Item-Auswahl (Einstellung mit type = "item", Wert = Item-ID, 0 = automatisch)
---------------------------------------------------------------------------

local AUTO_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"
local ROW_HEIGHT = 20
local PICKER_WIDTH = 240

local function ItemName(id)
    if not id or id == 0 then return "Automatisch" end
    local name = C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(id)
    if not name and GetItemInfo then name = GetItemInfo(id) end
    if not name and C_Item and C_Item.RequestLoadItemDataByID then
        C_Item.RequestLoadItemDataByID(id) -- Name kommt per GET_ITEM_INFO_RECEIVED
    end
    return name or ("Item " .. id)
end

local function ItemIcon(id)
    if not id or id == 0 then return AUTO_ICON end
    local icon = C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(id)
    if not icon and GetItemIcon then icon = GetItemIcon(id) end
    return icon or AUTO_ICON
end

local function ItemText(id)
    return ("|T%s:16|t %s"):format(ItemIcon(id), ItemName(id))
end

local popup -- gemeinsame Liste für alle Auswahlfelder

local function CreatePopup()
    local p = CreateFrame("Frame", nil, window, "BackdropTemplate")
    p:SetFrameStrata("DIALOG")
    p:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 16,
        insets = { left = 4, right = 4, top = 4, bottom = 4 },
    })
    p:SetBackdropColor(0, 0, 0, 0.95)
    p:EnableMouse(true)
    p.rows = {}
    p:Hide()
    return p
end

local function GetRow(i)
    local row = popup.rows[i]
    if row then return row end
    row = CreateFrame("Button", nil, popup)
    row:SetSize(PICKER_WIDTH - 12, ROW_HEIGHT)
    row:SetPoint("TOPLEFT", 6, -6 - (i - 1) * ROW_HEIGHT)
    row:SetNormalFontObject("GameFontHighlightSmall")
    row:SetDisabledFontObject("GameFontDisableSmall")
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    row:SetText(" ")
    row:GetFontString():ClearAllPoints()
    row:GetFontString():SetPoint("LEFT", 4, 0)
    row:SetScript("OnClick", function(self)
        ns.Set(popup.owner.key, self.id)
        PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
        popup:Hide()
        RefreshAll()
    end)
    popup.rows[i] = row
    return row
end

local function OpenPicker(owner)
    popup = popup or CreatePopup()
    if popup:IsShown() and popup.owner == owner then popup:Hide() return end
    popup.owner = owner

    -- Automatisch, alles Passende aus den Taschen, und die aktuelle Wahl
    local ids, seen = { 0 }, { [0] = true }
    for _, id in ipairs(owner.def.candidates and owner.def.candidates() or {}) do
        if not seen[id] then seen[id] = true table.insert(ids, id) end
    end
    local current = ns.Get(owner.key) or 0
    if not seen[current] then table.insert(ids, current) end

    local n = #ids
    for i, id in ipairs(ids) do
        local row = GetRow(i)
        row.id = id
        row:SetText(ItemText(id) .. (id == current and "  |TInterface\\RaidFrame\\ReadyCheck-Ready:14|t" or ""))
        row:Enable()
        row:Show()
    end
    if n == 1 then -- nur "Automatisch": Hinweis anzeigen
        n = 2
        local row = GetRow(2)
        row:SetText("Keine passenden Items in den Taschen")
        row:Disable()
        row:Show()
    end
    for i = n + 1, #popup.rows do popup.rows[i]:Hide() end

    popup:SetSize(PICKER_WIDTH, n * ROW_HEIGHT + 12)
    popup:ClearAllPoints()
    popup:SetPoint("TOPLEFT", owner, "BOTTOMLEFT", 0, -2)
    popup:Show()
end

-- Erzeugt ein Auswahlfeld mit Beschriftung links und Knopf rechts.
local function CreateItemPicker(parent, x, y, def)
    local label = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    label:SetPoint("TOPLEFT", x + 30, y - 5)
    label:SetText(def.name)

    local btn = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    btn:SetSize(PICKER_WIDTH, 24)
    btn:SetPoint("TOPLEFT", x + 130, y)
    btn.key = def.key
    btn.def = def
    btn:GetFontString():SetJustifyH("LEFT")
    btn:GetFontString():ClearAllPoints()
    btn:GetFontString():SetPoint("LEFT", 8, 0)
    btn:GetFontString():SetPoint("RIGHT", -8, 0)
    btn:SetScript("OnClick", OpenPicker)

    function btn:Refresh()
        self:SetText(ItemText(ns.Get(self.key) or 0))
        local enabled = (not def.dependsOn or ns.Get(def.dependsOn)) and true or false
        self:SetEnabled(enabled)
        local c = enabled and NORMAL_FONT_COLOR or GRAY_FONT_COLOR
        label:SetTextColor(c:GetRGB())
    end

    table.insert(widgets, btn)
    return btn, 24
end

-- Itemnamen werden teils erst nachgeladen
local itemInfoWatcher = CreateFrame("Frame")
itemInfoWatcher:RegisterEvent("GET_ITEM_INFO_RECEIVED")
itemInfoWatcher:SetScript("OnEvent", function()
    if window and window:IsShown() then RefreshAll() end
end)

---------------------------------------------------------------------------
-- Fenster
---------------------------------------------------------------------------

local function BuildWindow()
    local f = CreateFrame("Frame", "StrokkurQoLSettingsFrame", UIParent, "BasicFrameTemplateWithInset")
    f:SetSize(WIDTH, HEIGHT)
    f:SetPoint("CENTER")
    f:SetFrameStrata("HIGH")
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:SetScript("OnShow", RefreshAll)
    f:Hide()
    tinsert(UISpecialFrames, f:GetName()) -- mit ESC schließen

    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.title:SetPoint("TOP", 0, -5)
    f.title:SetText("StrokkurQoL – Einstellungen")

    -- Scrollbereich für die Module
    local scroll = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 12, -32)
    scroll:SetPoint("BOTTOMRIGHT", -32, 44)

    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(WIDTH - 50, 1)
    scroll:SetScrollChild(content)

    local y = -4
    for i, mod in ipairs(ns.modules) do
        if i > 1 then
            local line = content:CreateTexture(nil, "ARTWORK")
            line:SetColorTexture(1, 1, 1, 0.12)
            line:SetHeight(1)
            line:SetPoint("TOPLEFT", 4, y - 2)
            line:SetPoint("TOPRIGHT", -4, y - 2)
            y = y - ROW_GAP
        end

        local _, h = CreateCheck(content, 4, y, mod)
        y = y - h - ROW_GAP

        for _, opt in ipairs(mod.options or {}) do
            local _, sh
            if opt.type == "item" then
                _, sh = CreateItemPicker(content, 4 + SUB_INDENT, y, opt)
            else
                _, sh = CreateCheck(content, 4 + SUB_INDENT, y, opt, mod.key)
            end
            y = y - sh - ROW_GAP
        end
    end
    content:SetHeight(-y)

    -- Untere Leiste
    local reset = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    reset:SetSize(140, 24)
    reset:SetPoint("BOTTOMLEFT", 12, 12)
    reset:SetText("Standardwerte")
    reset:SetScript("OnClick", function()
        ns.ResetToDefaults()
        RefreshAll()
        ns.Print("Einstellungen zurückgesetzt.")
    end)

    local close = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    close:SetSize(100, 24)
    close:SetPoint("BOTTOMRIGHT", -12, 12)
    close:SetText(CLOSE)
    close:SetScript("OnClick", function() f:Hide() end)

    local version = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    version:SetPoint("BOTTOM", 0, 18)
    version:SetText("v" .. (C_AddOns.GetAddOnMetadata(ADDON_NAME, "Version") or "?"))

    return f
end

function ns.ToggleSettings()
    window = window or BuildWindow()
    window:SetShown(not window:IsShown())
end

---------------------------------------------------------------------------
-- Einstiegspunkte: Blizzard-Optionen, Addon-Compartment, Slash-Befehl
---------------------------------------------------------------------------

function ns.InitOptions()
    -- Kleine Seite in Esc > Optionen > AddOns, die auf das eigene Fenster verweist
    local panel = CreateFrame("Frame")
    local text = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
    text:SetPoint("TOPLEFT", 16, -16)
    text:SetText("StrokkurQoL")

    local btn = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    btn:SetSize(200, 26)
    btn:SetPoint("TOPLEFT", text, "BOTTOMLEFT", 0, -12)
    btn:SetText("Einstellungen öffnen")
    btn:SetScript("OnClick", function()
        HideUIPanel(SettingsPanel)
        ns.ToggleSettings()
    end)

    local category = Settings.RegisterCanvasLayoutCategory(panel, "StrokkurQoL")
    Settings.RegisterAddOnCategory(category)
end

-- In der TOC als AddonCompartmentFunc eingetragen (Addon-Knopf an der Minimap)
function StrokkurQoL_OnAddonCompartmentClick()
    ns.ToggleSettings()
end

SLASH_STROKKURQOL1 = "/sqol"
SlashCmdList.STROKKURQOL = function(msg)
    if strtrim(msg or ""):lower() == "debug" and ns.DebugReminders then
        ns.DebugReminders()
        return
    end
    ns.ToggleSettings()
end
