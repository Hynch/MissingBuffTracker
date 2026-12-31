local ADDON_NAME, ns = ...

local ROW_HEIGHT = 28
local LIST_WIDTH = 540

local panel = CreateFrame("Frame")
panel:Hide()

local function Label(parent, text, font, x, y)
    local label = parent:CreateFontString(nil, "ARTWORK", font or "GameFontHighlight")
    label:SetPoint("TOPLEFT", x, y)
    label:SetText(text)
    return label
end

local function Button(parent, text, width, onClick)
    local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    button:SetSize(width, 22)
    button:SetText(text)
    button:SetScript("OnClick", onClick)
    return button
end

local function Checkbox(text, x, y, onClick)
    local box = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
    box:SetSize(26, 26)
    box:SetPoint("TOPLEFT", x, y)
    box:SetScript("OnClick", function(self) onClick(self:GetChecked() and true or false) end)
    Label(panel, text, nil, x + 30, y - 7)
    return box
end

local function SpellBox(parent, width)
    local box = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
    box:SetSize(width, 22)
    box:SetAutoFocus(false)
    box:SetMaxLetters(60)
    box:SetScript("OnEscapePressed", box.ClearFocus)
    return box
end

---------------------------------------------------------------------------
-- Display settings
---------------------------------------------------------------------------

Label(panel, "Missing Buff Tracker", "GameFontNormalLarge", 16, -16)

local enabledBox = Checkbox("Enable alerts", 16, -44, function(value)
    ns.GetDB().enabled = value
    ns.Update()
end)

local namesBox = Checkbox("Show buff names", 180, -44, function(value)
    ns.GetDB().showNames = value
    ns.Update()
end)

local unlockBox = Checkbox("Unlock to move alerts", 360, -44, function(value)
    ns.SetUnlocked(value)
end)

Label(panel, "Icon size", nil, 20, -84)
local smaller = Button(panel, "-", 26, function() ns.SetIconSize(ns.GetDB().iconSize - 4) end)
smaller:SetPoint("TOPLEFT", 90, -79)
local sizeText = Label(panel, "40", nil, 126, -84)
local larger = Button(panel, "+", 26, function() ns.SetIconSize(ns.GetDB().iconSize + 4) end)
larger:SetPoint("TOPLEFT", 156, -79)

local reset = Button(panel, "Reset position", 120, function() ns.ResetPosition() end)
reset:SetPoint("TOPLEFT", 420, -79)

local minimapBox = Checkbox("Hide minimap button", 210, -77, function(value)
    ns.GetDB().hideMinimap = value
    ns.UpdateMinimapButton()
end)

---------------------------------------------------------------------------
-- Whitelist
---------------------------------------------------------------------------

Label(panel, "Tracked buffs", "GameFontNormal", 16, -120)
Label(panel, "Spell", nil, 20, -146)

local addBox = SpellBox(panel, 200)
addBox:SetPoint("TOPLEFT", 90, -141)

local preview = Label(panel, "", "GameFontDisable", 374, -146)

local function Add()
    local text = addBox:GetText()
    local before = #ns.GetDB().order
    ns.AddSpell(text)
    if #ns.GetDB().order > before then addBox:SetText("") end
    addBox:ClearFocus()
end

local addButton = Button(panel, "Add", 60, Add)
addButton:SetPoint("TOPLEFT", 298, -141)
addBox:SetScript("OnEnterPressed", Add)
preview:SetWidth(180)
preview:SetJustifyH("LEFT")
preview:SetWordWrap(false)

-- For an ID, shows its spell. For text, suggests matching spells you know.
addBox:SetScript("OnTextChanged", function(self)
    local text = self:GetText():lower()
    local id = tonumber(text)
    if id then
        preview:SetText(id < 2147483647 and C_Spell.GetSpellName(id) or "")
        return
    end
    local matches = {}
    if #text >= 2 then
        for name in pairs(ns.GetKnownSpells()) do
            if name:lower():find(text, 1, true) then matches[#matches + 1] = name end
        end
    end
    table.sort(matches)
    preview:SetText(table.concat(matches, ", ", 1, math.min(#matches, 3)))
end)

local status = Label(panel, "", "GameFontHighlightSmall", 20, -172)
status:SetWidth(LIST_WIDTH)
status:SetJustifyH("LEFT")

local scroll = CreateFrame("ScrollFrame", nil, panel, "UIPanelScrollFrameTemplate")
scroll:SetPoint("TOPLEFT", 16, -198)
scroll:SetPoint("BOTTOMRIGHT", -32, 60)

local list = CreateFrame("Frame", nil, scroll)
list:SetSize(LIST_WIDTH, 1)
scroll:SetScrollChild(list)

local empty = Label(list, "Nothing tracked yet. Enter a spell name and click Add.", "GameFontDisable", 4, -6)

local rows = {}

local function GetRow(index)
    local row = rows[index]
    if row then return row end

    row = CreateFrame("Frame", nil, list)
    row:SetSize(LIST_WIDTH, ROW_HEIGHT)
    row:SetPoint("TOPLEFT", 0, -(index - 1) * ROW_HEIGHT)

    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(20, 20)

    row.text = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    row.text:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
    row.text:SetWidth(210)
    row.text:SetJustifyH("LEFT")
    row.text:SetWordWrap(false)

    row.remove = Button(row, "Remove", 70, function()
        if row.altName then
            ns.UnlinkSpell(tostring(row.spellID), row.altName)
        else
            ns.RemoveSpell(tostring(row.spellID))
        end
    end)
    row.remove:SetPoint("RIGHT", -4, 0)

    local function Link()
        local text = row.linkBox:GetText()
        row.linkBox:SetText("")
        row.linkBox:ClearFocus()
        ns.LinkSpell(tostring(row.spellID), text)
    end

    row.link = Button(row, "Link alternate", 100, Link)
    row.link:SetPoint("RIGHT", row.remove, "LEFT", -6, 0)

    row.linkBox = SpellBox(row, 120)
    row.linkBox:SetPoint("RIGHT", row.link, "LEFT", -6, 0)
    row.linkBox:SetScript("OnEnterPressed", Link)

    rows[index] = row
    return row
end

local function Refresh()
    local db = ns.GetDB()
    if not db or not panel:IsShown() then return end

    enabledBox:SetChecked(db.enabled)
    namesBox:SetChecked(db.showNames)
    unlockBox:SetChecked(ns.IsUnlocked())
    minimapBox:SetChecked(db.hideMinimap)
    sizeText:SetText(db.iconSize)

    local known = ns.GetKnownSpells()
    local count = 0

    local function AddRow(spellID, altName)
        count = count + 1
        local row = GetRow(count)
        local name = altName or C_Spell.GetSpellName(spellID) or "Unknown spell"
        row.spellID, row.altName = spellID, altName

        row.icon:ClearAllPoints()
        row.icon:SetPoint("LEFT", altName and 28 or 4, 0)
        -- 134400 is the question mark, for alternates the game can't look up
        row.icon:SetTexture(C_Spell.GetSpellTexture(altName or spellID) or 134400)

        local note = ""
        if not altName and not known[name] then note = " |cff888888(not known)|r" end
        row.text:SetText((altName and "or " or "") .. name .. note)

        row.remove:SetText(altName and "Unlink" or "Remove")
        row.link:SetShown(not altName)
        row.linkBox:SetShown(not altName)
        row.linkBox:SetText("")
        row:Show()
    end

    for _, spellID in ipairs(db.order) do
        AddRow(spellID)
        for _, alt in ipairs(db.links[spellID] or {}) do
            AddRow(spellID, ns.AltName(alt) or "Unknown spell")
        end
    end

    for i = count + 1, #rows do
        rows[i]:Hide()
    end
    empty:SetShown(count == 0)
    list:SetHeight(math.max(1, count * ROW_HEIGHT))
end

ns.onChange = Refresh
ns.onMessage = function(msg, isError)
    if isError then
        status:SetTextColor(1, 0.25, 0.25)
    else
        status:SetTextColor(0.2, 1, 0.6)
    end
    status:SetText(msg)
end

panel:SetScript("OnShow", function()
    status:SetText("")
    Refresh()
end)

---------------------------------------------------------------------------
-- Footer: author and version, read from the .toc so they never go out of date
---------------------------------------------------------------------------

local URL = "https://www.curseforge.com/wow/addons/hynchs-missing-buff-tracker"

local getMeta = C_AddOns.GetAddOnMetadata
local author = getMeta(ADDON_NAME, "Author") or "Hynch"
local version = getMeta(ADDON_NAME, "Version") or ""

local line = panel:CreateTexture(nil, "ARTWORK")
line:SetColorTexture(1, 1, 1, 0.12)
line:SetHeight(1)
line:SetPoint("BOTTOMLEFT", 16, 50)
line:SetPoint("BOTTOMRIGHT", -16, 50)

local by = panel:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
by:SetPoint("BOTTOMLEFT", 16, 30)
by:SetText("Created by " .. author)

local ver = panel:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
ver:SetPoint("BOTTOMLEFT", 16, 16)
ver:SetText(version ~= "" and ("v" .. version) or "")

-- WoW can't open web pages, so show a read-only box the user can copy from
if URL ~= "" then
    local linkLabel = panel:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    linkLabel:SetPoint("BOTTOMLEFT", 180, 34)
    linkLabel:SetText("CurseForge page (click, then Ctrl+C to copy):")

    local box = CreateFrame("EditBox", nil, panel, "InputBoxTemplate")
    box:SetSize(380, 20)
    box:SetPoint("BOTTOMLEFT", 186, 10)
    box:SetAutoFocus(false)
    box:SetFontObject("GameFontHighlightSmall")
    box:SetText(URL)
    box:SetCursorPosition(0)
    box:SetScript("OnTextChanged", function(self, user)
        if user then self:SetText(URL); self:HighlightText() end   -- read-only
    end)
    box:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
end

---------------------------------------------------------------------------
-- Registration
---------------------------------------------------------------------------

local category = Settings.RegisterCanvasLayoutCategory(panel, "Missing Buff Tracker")
Settings.RegisterAddOnCategory(category)

function ns.OpenOptions()
    -- The game doesn't allow addons to open this window during combat
    if InCombatLockdown() then
        print("|cff33ff99Missing Buff Tracker:|r Options can't be opened in combat.")
        return
    end
    Settings.OpenToCategory(category:GetID())
end
