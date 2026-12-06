local _, ns = ...

-- Zeigt Symbole in der Bildschirmmitte, solange in Gruppe oder Instanz ein
-- wichtiger Buff fehlt. Ein Klick auf das Symbol führt die passende Aktion aus.
--
-- Die Symbole sind Secure Action Buttons. Diese dürfen im Kampf weder ein-/
-- ausgeblendet, verschoben noch umbelegt werden. Daher blendet ein State
-- Driver (läuft in der sicheren Umgebung) den ganzen Anker bei Kampfbeginn aus;
-- nach dem Kampf wird alles neu berechnet.

local RIGHTEOUS_FURY = 25780
local WELL_FED = 19705 -- alle Essens-Buffs heißen "Satt"/"Well Fed"

local ICON_SIZE = 40
local ICON_GAP = 8

-- Neuere Clients haben einige alte Funktionen (UnitBuff, GetSpellInfo, IsSpellKnown)
-- entfernt, daher jeweils zuerst die neue API und die alte nur als Ausweichlösung.

local function SpellName(id)
    if C_Spell and C_Spell.GetSpellName then return C_Spell.GetSpellName(id) end
    if GetSpellInfo then return (GetSpellInfo(id)) end
end

local function KnowsSpell(id)
    if IsPlayerSpell then return IsPlayerSpell(id) end
    if C_SpellBook and C_SpellBook.IsSpellKnown then return C_SpellBook.IsSpellKnown(id) end
    if IsSpellKnown then return IsSpellKnown(id) end
    return false
end

local function HasBuffNamed(name)
    if not name then return true end -- unbekannt: lieber nicht warnen
    if C_UnitAuras and C_UnitAuras.GetAuraDataBySpellName then
        return C_UnitAuras.GetAuraDataBySpellName("player", name, "HELPFUL") ~= nil
    end
    if AuraUtil and AuraUtil.FindAuraByName then
        return AuraUtil.FindAuraByName(name, "player", "HELPFUL") ~= nil
    end
    for i = 1, 40 do
        local auraName = UnitBuff("player", i)
        if not auraName then return false end
        if auraName == name then return true end
    end
    return false
end

---------------------------------------------------------------------------
-- Inventar
---------------------------------------------------------------------------

-- Temporäre Waffenbuffs (Classic): Wetzsteine, Gewichtssteine, Öle
local WEAPON_ITEMS = {
    [2862] = true, [2863] = true, [2871] = true, [7964] = true, [12404] = true, -- Wetzsteine
    [18262] = true, [23122] = true,                                           -- Elementar-, Geweihter Wetzstein
    [3239] = true, [3240] = true, [3241] = true, [7965] = true, [12643] = true, -- Gewichtssteine
    [20744] = true, [20746] = true, [20750] = true, [20749] = true, [23123] = true, -- Zauberöle
    [20745] = true, [20747] = true, [20748] = true,                           -- Manaöle
    [3824] = true, [3829] = true,                                             -- Schatten-, Frostöl
}

local scanTip
local function TooltipLines(bag, slot)
    local lines = {}
    if C_TooltipInfo and C_TooltipInfo.GetBagItem then
        local data = C_TooltipInfo.GetBagItem(bag, slot)
        for _, line in ipairs(data and data.lines or {}) do
            if line.leftText then table.insert(lines, line.leftText) end
        end
        return lines
    end
    if not scanTip then
        scanTip = CreateFrame("GameTooltip", "StrokkurQoLScanTooltip", nil, "GameTooltipTemplate")
    end
    scanTip:SetOwner(WorldFrame, "ANCHOR_NONE")
    scanTip:SetBagItem(bag, slot)
    for i = 1, scanTip:NumLines() do
        local fs = _G["StrokkurQoLScanTooltipTextLeft" .. i]
        local text = fs and fs:GetText()
        if text then table.insert(lines, text) end
    end
    scanTip:Hide()
    return lines
end

local function ItemClass(itemID)
    local getInfo = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    return select(6, getInfo(itemID))
end

-- Buff Food erkennt man am Tooltip: "... werdet Ihr satt ..." / "... become well fed ..."
local foodCache = {}
local function IsBuffFood(itemID, bag, slot)
    if foodCache[itemID] ~= nil then return foodCache[itemID] end
    if ItemClass(itemID) ~= 0 then -- 0 = Verbrauchbar
        foodCache[itemID] = false
        return false
    end
    local needle = SpellName(WELL_FED)
    if not needle then return false end
    needle = needle:lower()
    local lines = TooltipLines(bag, slot)
    if #lines == 0 then return false end -- Itemdaten noch nicht geladen: später erneut prüfen
    local found = false
    for _, text in ipairs(lines) do
        if text:lower():find(needle, 1, true) then found = true break end
    end
    foodCache[itemID] = found
    return found
end

-- Gibt die Gesamtanzahl und die ID des ersten passenden Items zurück
local function CountItems(matches)
    local count, firstID = 0, nil
    for bag = BACKPACK_CONTAINER, NUM_BAG_SLOTS do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and info.itemID and matches(info.itemID, bag, slot) then
                count = count + (info.stackCount or 1)
                firstID = firstID or info.itemID
            end
        end
    end
    return count, firstID
end

---------------------------------------------------------------------------
-- Prüfungen
---------------------------------------------------------------------------

local checks = {
    {
        key = "reminderRighteousFury",
        icon = "Interface\\Icons\\Spell_Holy_SealOfFury",
        label = "Zorn der Gerechtigkeit",
        relevant = function()
            local _, class = UnitClass("player")
            return class == "PALADIN" and KnowsSpell(RIGHTEOUS_FURY)
        end,
        missing = function() return not HasBuffNamed(SpellName(RIGHTEOUS_FURY)) end,
        macro = function()
            local name = SpellName(RIGHTEOUS_FURY)
            return name and ("/cast " .. name)
        end,
    },
    {
        key = "reminderFood",
        icon = "Interface\\Icons\\Spell_Misc_Food",
        label = "Buff Food",
        missing = function() return not HasBuffNamed(SpellName(WELL_FED)) end,
        items = IsBuffFood,
        itemKey = "reminderFoodItem",
        macro = function(itemID) return "/use item:" .. itemID end,
    },
    {
        key = "reminderWeapon",
        icon = "Interface\\Icons\\INV_Stone_SharpeningStone_05",
        label = "Waffenbuff",
        relevant = function() return GetInventoryItemID("player", INVSLOT_MAINHAND or 16) ~= nil end,
        missing = function() return not GetWeaponEnchantInfo() end,
        items = function(itemID) return WEAPON_ITEMS[itemID] end,
        itemKey = "reminderWeaponItem",
        macro = function(itemID) return "/use item:" .. itemID .. "\n/use 16" end, -- 16 = Haupthand
    },
}

-- Ist ein bestimmtes Item eingestellt, zählt nur dieses; sonst jedes passende
local function ItemMatcher(check)
    local chosen = check.itemKey and ns.Get(check.itemKey)
    if chosen and chosen ~= 0 then
        return function(itemID) return itemID == chosen end
    end
    return check.items
end

-- Alle passenden Item-IDs in den Taschen, für die Auswahl in den Einstellungen
local function CandidatesFor(index)
    return function()
        local check, ids, seen = checks[index], {}, {}
        CountItems(function(itemID, bag, slot)
            if not seen[itemID] and check.items(itemID, bag, slot) then
                seen[itemID] = true
                table.insert(ids, itemID)
            end
            return false
        end)
        return ids
    end
end

---------------------------------------------------------------------------
-- Anzeige
---------------------------------------------------------------------------

local anchor = CreateFrame("Frame", nil, UIParent, "SecureHandlerStateTemplate")
anchor:SetSize(1, ICON_SIZE)
anchor:SetPoint("CENTER", 0, 180)
RegisterStateDriver(anchor, "visibility", "[combat] hide; show")

local function ShowTooltip(self)
    if not self.tip then return end
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:SetText(self.tip, 1, 1, 1)
    GameTooltip:Show()
end

for _, check in ipairs(checks) do
    local b = CreateFrame("Button", nil, anchor, "SecureActionButtonTemplate")
    b:SetSize(ICON_SIZE, ICON_SIZE)
    -- Beide Richtungen registrieren; das Template löst je nach CVar
    -- ActionButtonUseKeyDown nur bei einer davon aus.
    b:RegisterForClicks("AnyUp", "AnyDown")
    b:SetAttribute("type", "macro")
    b:SetScript("OnEnter", ShowTooltip)
    b:SetScript("OnLeave", GameTooltip_Hide)
    b.highlight = b:CreateTexture(nil, "HIGHLIGHT")
    b.highlight:SetAllPoints()
    b.highlight:SetColorTexture(1, 1, 1, 0.2)
    b.tex = b:CreateTexture(nil, "ARTWORK")
    b.tex:SetAllPoints()
    b.tex:SetTexture(check.icon)
    b.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    b.count = b:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    b.count:SetPoint("BOTTOMRIGHT", -2, 2)
    b:Hide()
    check.button = b
end

local function ShouldCheck()
    if not ns.Get("reminders") then return false end
    if UnitIsDeadOrGhost("player") then return false end
    if ns.Get("reminderAlways") then return true end
    if ns.Get("reminderInGroup") and IsInGroup() then return true end
    if ns.Get("reminderInInstance") and IsInInstance() then return true end
    return false
end

local function DoUpdate()
    -- Im Kampf ist alles ausgeblendet; PLAYER_REGEN_ENABLED holt das Update nach
    if InCombatLockdown() then return end
    local shown = {}
    local active = ShouldCheck()
    for _, check in ipairs(checks) do
        local show = (active and ns.Get(check.key)
            and (not check.relevant or check.relevant())
            and check.missing()) and true or false
        local b = check.button

        local count, itemID
        if show and check.items then count, itemID = CountItems(ItemMatcher(check)) end
        if show then
            -- Mit Item: Anzahl anzeigen. Ohne Item: grau/rot, du musst nachkaufen.
            b.tex:SetDesaturated(count == 0)
            if count == 0 then b.tex:SetVertexColor(1, 0.35, 0.35) else b.tex:SetVertexColor(1, 1, 1) end
            b.count:SetText(count and count > 0 and count or "")
        end

        b:SetShown(show)
        if show then table.insert(shown, b) end
        local macro
        if show and (not check.items or itemID) then macro = check.macro(itemID) end
        b:SetAttribute("macrotext", macro)
        if macro then
            local what = itemID and (C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(itemID))
            b.tip = check.label .. "\n|cff00ff00Klicken: " .. (what or "ausführen") .. "|r"
        else
            b.tip = check.label .. (show and check.items and "\n|cffff4040Nicht in den Taschen|r" or "")
        end
    end

    local total = #shown * ICON_SIZE + math.max(#shown - 1, 0) * ICON_GAP
    for i, b in ipairs(shown) do
        b:ClearAllPoints()
        b:SetPoint("LEFT", anchor, "CENTER", -total / 2 + (i - 1) * (ICON_SIZE + ICON_GAP), 0)
    end
end

-- Fehler einmalig im Chat melden statt stillschweigend nichts anzuzeigen
local errorReported = false
local function Update()
    local ok, err = pcall(DoUpdate)
    if not ok and not errorReported then
        errorReported = true
        ns.Print("Fehler in den Buff-Erinnerungen:", err)
    end
end

-- /sqol debug: zeigt den Zustand jeder Prüfung im Chat
function ns.DebugReminders()
    local function S(v) return v and "|cff00ff00ja|r" or "|cffff4040nein|r" end
    ns.Print("Aktiv:", S(ns.Get("reminders")), "| Prüfung läuft:", S(ShouldCheck()),
        "| Gruppe:", S(IsInGroup()), "| Instanz:", S(IsInInstance()))
    ns.Print("Namen:", tostring(SpellName(RIGHTEOUS_FURY)), "/", tostring(SpellName(WELL_FED)))
    for _, check in ipairs(checks) do
        local okR, relevant = pcall(function() return not check.relevant or check.relevant() end)
        local okM, missing = pcall(check.missing)
        local okC, count = true, "-"
        if check.items then okC, count = pcall(CountItems, ItemMatcher(check)) end
        ns.Print(check.label .. ":", "an", S(ns.Get(check.key)),
            "| relevant", okR and S(relevant) or ("FEHLER " .. tostring(relevant)),
            "| fehlt", okM and S(missing) or ("FEHLER " .. tostring(missing)),
            "| in Taschen", okC and tostring(count) or ("FEHLER " .. tostring(count)))
    end
    Update()
end

-- Temporäre Waffenbuffs laufen ohne verlässliches Event aus, daher zusätzlich ein Timer
local ticker

local function Apply()
    if ns.Get("reminders") then
        ticker = ticker or C_Timer.NewTicker(5, Update)
    elseif ticker then
        ticker:Cancel()
        ticker = nil
    end
    Update()
end

local function OnPlayerUnit(unit)
    if unit == "player" then Update() end
end

ns.RegisterModule({
    key = "reminders",
    name = "Buff-Erinnerungen",
    tooltip = "Zeigt in Gruppe und/oder Instanz (siehe unten) ein Symbol in der Bildschirmmitte, solange ein Buff fehlt. Klick führt die Aktion aus. Graues Symbol: passendes Item nicht in den Taschen.",
    default = true,
    options = {
        {
            key = "reminderRighteousFury",
            name = "Zorn der Gerechtigkeit",
            tooltip = "Nur für Paladine, die den Zauber kennen.",
            default = true,
        },
        {
            key = "reminderFood",
            name = "Buff Food",
            tooltip = "Warnt, wenn der Buff \"Satt\" fehlt.",
            default = true,
        },
        {
            key = "reminderFoodItem",
            type = "item",
            name = "Essen",
            dependsOn = "reminderFood",
            candidates = CandidatesFor(2),
            default = 0, -- 0 = automatisch
        },
        {
            key = "reminderWeapon",
            name = "Waffenbuff",
            tooltip = "Warnt, wenn die Haupthand keinen temporären Buff hat (Wetzstein, Gewichtsstein, Öl, ...).",
            default = true,
        },
        {
            key = "reminderWeaponItem",
            type = "item",
            name = "Waffenbuff",
            dependsOn = "reminderWeapon",
            candidates = CandidatesFor(3),
            default = 0, -- 0 = automatisch
        },
        {
            key = "reminderInGroup",
            name = "In Gruppe anzeigen",
            tooltip = "Erinnern, sobald du in einer Gruppe oder einem Raid bist.",
            default = true,
        },
        {
            key = "reminderInInstance",
            name = "In Instanz anzeigen",
            tooltip = "Erinnern, sobald du in einer Instanz bist (auch solo).",
            default = true,
        },
        {
            key = "reminderAlways",
            name = "Immer anzeigen",
            tooltip = "Auch solo in der offenen Welt erinnern (z. B. zum Testen).",
            default = false,
        },
    },
    events = {
        UNIT_AURA = OnPlayerUnit,
        UNIT_INVENTORY_CHANGED = OnPlayerUnit,
        PLAYER_EQUIPMENT_CHANGED = Update,
        BAG_UPDATE_DELAYED = Update,
        PLAYER_REGEN_ENABLED = Update, -- im Kampf aufgeschobene Änderungen nachholen
        PLAYER_ENTERING_WORLD = Update,
        ZONE_CHANGED_NEW_AREA = Update,
        GROUP_ROSTER_UPDATE = Update,
        SPELLS_CHANGED = Update,
        PLAYER_DEAD = Update,
        PLAYER_ALIVE = Update,
        PLAYER_UNGHOST = Update,
    },
    apply = Apply,
})
