local ADDON_NAME, ns = ...

local SPACING = 8
local MIN_SIZE, MAX_SIZE = 24, 80
local PREFIX = "|cff33ff99Missing Buff Tracker:|r "
local FALLBACK_ICON = 134400 -- question mark

local db
local inCombat = false
local unlocked = false
local icons = {}

-- ns.onMessage and ns.onChange are set by Options.lua
local function Print(msg)
    print(PREFIX .. msg)
    if ns.onMessage then ns.onMessage(msg, false) end
end

local function PrintError(msg)
    print(PREFIX .. "|cffff4040" .. msg .. "|r")
    if ns.onMessage then ns.onMessage(msg, true) end
end

local function Changed()
    if ns.onChange then ns.onChange() end
end

---------------------------------------------------------------------------
-- Spellbook
---------------------------------------------------------------------------

-- Returns a name -> { id, icon } table of every spell the player currently knows.
-- Matching by name means any rank's spell ID works.
local function GetKnownSpells()
    local known = {}
    local bank = Enum.SpellBookSpellBank.Player
    for line = 1, C_SpellBook.GetNumSpellBookSkillLines() do
        local skill = C_SpellBook.GetSpellBookSkillLineInfo(line)
        if skill then
            for slot = skill.itemIndexOffset + 1, skill.itemIndexOffset + skill.numSpellBookItems do
                local item = C_SpellBook.GetSpellBookItemInfo(slot, bank)
                -- Skips not-yet-learned (FutureSpell) and off-spec entries
                if item and item.itemType == Enum.SpellBookItemType.Spell and not item.isOffSpec then
                    known[item.name] = { id = item.spellID, icon = item.iconID or FALLBACK_ICON }
                end
            end
        end
    end
    return known
end

---------------------------------------------------------------------------
-- Alert display
---------------------------------------------------------------------------

local anchor = CreateFrame("Frame", "MissingBuffTrackerAnchor", UIParent)
anchor:SetSize(40, 40)
anchor:SetPoint("CENTER", 0, 150)
anchor:SetMovable(true)
anchor:SetClampedToScreen(true)
anchor:RegisterForDrag("LeftButton")
anchor:EnableMouse(false)
anchor:Hide()

anchor.bg = anchor:CreateTexture(nil, "BACKGROUND")
anchor.bg:SetPoint("TOPLEFT", -60, 24)
anchor.bg:SetPoint("BOTTOMRIGHT", 60, -24)
anchor.bg:SetColorTexture(0, 0.6, 1, 0.35)
anchor.bg:Hide()

anchor.label = anchor:CreateFontString(nil, "OVERLAY", "GameFontNormal")
anchor.label:SetPoint("BOTTOM", anchor, "TOP", 0, 6)
anchor.label:SetText("Drag me")
anchor.label:Hide()

anchor:SetScript("OnDragStart", anchor.StartMoving)
anchor:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local point, _, relativePoint, x, y = self:GetPoint()
    db.position = { point, relativePoint, x, y }
end)

local function ApplyPosition()
    anchor:ClearAllPoints()
    if db.position then
        local point, relativePoint, x, y = unpack(db.position)
        anchor:SetPoint(point, UIParent, relativePoint, x, y)
    else
        anchor:SetPoint("CENTER", 0, 150)
    end
end

-- Flashing: fade out and back in while the alert is visible
local FLASH_LOW_ALPHA = 0.2
local FLASH_DURATION = 0.5

local flash = anchor:CreateAnimationGroup()
flash:SetLooping("REPEAT")

local fadeOut = flash:CreateAnimation("Alpha")
fadeOut:SetOrder(1)
fadeOut:SetDuration(FLASH_DURATION)
fadeOut:SetFromAlpha(1)
fadeOut:SetToAlpha(FLASH_LOW_ALPHA)

local fadeIn = flash:CreateAnimation("Alpha")
fadeIn:SetOrder(2)
fadeIn:SetDuration(FLASH_DURATION)
fadeIn:SetFromAlpha(FLASH_LOW_ALPHA)
fadeIn:SetToAlpha(1)

local function GetIcon(index)
    local frame = icons[index]
    if frame then return frame end

    frame = CreateFrame("Frame", nil, anchor)

    frame.texture = frame:CreateTexture(nil, "ARTWORK")
    frame.texture:SetAllPoints()
    frame.texture:SetTexCoord(0.08, 0.92, 0.08, 0.92)

    frame.text = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    frame.text:SetPoint("TOP", frame, "BOTTOM", 0, -3)
    frame.text:SetTextColor(1, 0.25, 0.25)

    icons[index] = frame
    return frame
end

local function ShowAlerts(missing)
    local size = db.iconSize
    local total = #missing * size + (#missing - 1) * SPACING
    for i, buff in ipairs(missing) do
        local frame = GetIcon(i)
        frame:SetSize(size, size)
        frame.text:SetWidth(size + SPACING)
        frame.text:SetShown(db.showNames)
        frame:ClearAllPoints()
        frame:SetPoint("LEFT", anchor, "CENTER", -total / 2 + (i - 1) * (size + SPACING), 0)
        frame.texture:SetTexture(buff.icon)
        frame.text:SetText(buff.name)
        frame:Show()
    end
    for i = #missing + 1, #icons do
        icons[i]:Hide()
    end
end

---------------------------------------------------------------------------
-- Tracking
---------------------------------------------------------------------------

-- Lowercased names of the player's buffs, so typed names ignore capitalization
local function GetBuffNames()
    local buffs = {}
    for i = 1, 255 do
        local aura = C_UnitAuras.GetAuraDataByIndex("player", i, "HELPFUL")
        if not aura then break end
        buffs[aura.name:lower()] = true
    end
    return buffs
end

-- An alternate is stored as a spell name, or as an ID from older versions
local function AltName(alt)
    if type(alt) == "number" then return C_Spell.GetSpellName(alt) end
    return alt
end

-- True if the buff itself or any linked alternate is on the player
local function IsSatisfied(spellID, name, buffs)
    if buffs[name:lower()] then return true end
    for _, alt in ipairs(db.links[spellID] or {}) do
        local altName = AltName(alt)
        if altName and buffs[altName:lower()] then return true end
    end
    return false
end

local function CanCheck()
    if inCombat or UnitIsDeadOrGhost("player") then return false end
    -- The client can also hide aura data outside combat (encounters, PvP
    -- matches). Stay quiet then instead of reporting false "missing" buffs.
    if C_Secrets and C_Secrets.ShouldAurasBeSecret() then return false end
    return true
end

local function Update()
    if not db then return end

    if inCombat then
        flash:Stop()
        anchor:Hide()
        return
    end

    local missing = {}
    if db.enabled and CanCheck() then
        local known = GetKnownSpells()
        local seen = {}
        local buffs = GetBuffNames()
        for _, spellID in ipairs(db.order) do
            local name = C_Spell.GetSpellName(spellID)
            -- Spells you no longer know are ignored until you relearn them
            if name and known[name] and not seen[name] then
                seen[name] = true
                if not IsSatisfied(spellID, name, buffs) then
                    missing[#missing + 1] = { name = name, icon = known[name].icon }
                end
            end
        end
    end

    ShowAlerts(missing)
    anchor:SetShown(unlocked or #missing > 0)

    -- Hold steady while unlocked so it's easy to drag
    if unlocked or #missing == 0 then
        flash:Stop()
    elseif not flash:IsPlaying() then
        flash:Play()
    end
end

---------------------------------------------------------------------------
-- Whitelist commands
---------------------------------------------------------------------------

local function ParseSpellID(text)
    local id = tonumber(text)
    if id and id > 0 and id < 2147483647 and id == math.floor(id) then
        return id
    end
end

local function Trim(text)
    return (text or ""):match("^%s*(.-)%s*$")
end

-- Case-insensitive search of the spellbook. Returns the proper name and info.
local function FindKnownByName(text)
    local wanted = text:lower()
    for name, info in pairs(GetKnownSpells()) do
        if name:lower() == wanted then return name, info end
    end
end

local function AddSpell(input)
    local text = Trim(input)
    if text == "" then
        PrintError("Enter a spell name or spell ID.")
        return
    end

    local spellID, name = ParseSpellID(text), nil
    if spellID then
        name = C_Spell.GetSpellName(spellID)
        if not name then
            PrintError("Spell ID " .. spellID .. " does not match any spell in your spellbook.")
            return
        end
        if not GetKnownSpells()[name] then
            PrintError(("Spell ID %d (%s) is not a spell you currently know in your spellbook."):format(spellID, name))
            return
        end
    else
        local info
        name, info = FindKnownByName(text)
        if not name then
            PrintError(('"%s" is not a spell you currently know in your spellbook.'):format(text))
            return
        end
        spellID = info.id
    end

    for _, existing in ipairs(db.order) do
        if C_Spell.GetSpellName(existing) == name then
            PrintError(name .. " is already on the whitelist.")
            return
        end
    end

    table.insert(db.order, spellID)
    Print(("Now tracking %s (ID %d)."):format(name, spellID))
    Update()
    Changed()
end

-- Finds a whitelist entry by name or by the ID of any rank
local function FindEntry(text)
    local spellID = ParseSpellID(text)
    local wanted = spellID and C_Spell.GetSpellName(spellID) or text
    wanted = wanted:lower()
    for i, existing in ipairs(db.order) do
        local name = C_Spell.GetSpellName(existing)
        if existing == spellID or (name and name:lower() == wanted) then
            return i, existing, name or ("spell " .. existing)
        end
    end
end

local function FindLink(links, altName)
    local wanted = altName:lower()
    for i, alt in ipairs(links) do
        local name = AltName(alt)
        if name and name:lower() == wanted then return i end
    end
end

-- Returns the entry's ID and name, plus the alternate's name
local function ParseLink(entryText, altText, command)
    entryText, altText = Trim(entryText), Trim(altText)
    if entryText == "" or altText == "" then
        PrintError("Usage: /mbt " .. command .. " <tracked buff> = <alternate buff>")
        return
    end
    local _, entryID, name = FindEntry(entryText)
    if not entryID then
        PrintError(entryText .. " is not on the whitelist. Add it first.")
        return
    end

    local altID = ParseSpellID(altText)
    if altID then
        altText = C_Spell.GetSpellName(altID)
        if not altText then
            PrintError("Spell ID " .. altID .. " does not match any spell.")
            return
        end
    else
        -- Use the game's capitalization when it can tell us
        altText = FindKnownByName(altText) or C_Spell.GetSpellName(altText) or altText
    end
    return entryID, name, altText
end

-- Alternates don't need to be in your spellbook, since another player
-- may be the one who casts them. That also means their names can't be checked.
local function LinkSpell(entryText, altText)
    local entryID, name, altName = ParseLink(entryText, altText, "link")
    if not entryID then return end

    if altName:lower() == name:lower() then
        PrintError(name .. " is already counted. All ranks match by name.")
        return
    end
    local links = db.links[entryID] or {}
    if FindLink(links, altName) then
        PrintError(altName .. " is already linked to " .. name .. ".")
        return
    end
    table.insert(links, altName)
    db.links[entryID] = links
    Print(("%s now also satisfies %s."):format(altName, name))
    Update()
    Changed()
end

local function UnlinkSpell(entryText, altText)
    local entryID, name, altName = ParseLink(entryText, altText, "unlink")
    if not entryID then return end

    local links = db.links[entryID] or {}
    local index = FindLink(links, altName)
    if not index then
        PrintError(altName .. " is not linked to " .. name .. ".")
        return
    end
    table.remove(links, index)
    if #links == 0 then db.links[entryID] = nil end
    Print(("Unlinked %s from %s."):format(altName, name))
    Update()
    Changed()
end

local function RemoveSpell(input)
    local text = Trim(input)
    if text == "" then
        PrintError("Usage: /mbt remove <spell name or ID>")
        return
    end
    local index, entryID, name = FindEntry(text)
    if not index then
        PrintError(text .. " is not on the whitelist.")
        return
    end
    table.remove(db.order, index)
    db.links[entryID] = nil
    Print("Removed " .. name .. ".")
    Update()
    Changed()
end

local function ListSpells()
    if #db.order == 0 then
        Print("The whitelist is empty. Add a buff with /mbt add <spell name>.")
        return
    end
    local known = GetKnownSpells()
    Print("Tracked buffs:")
    for _, spellID in ipairs(db.order) do
        local name = C_Spell.GetSpellName(spellID) or "Unknown spell"
        local note = known[name] and "" or " |cff888888(not currently known)|r"
        print(("  %d - %s%s"):format(spellID, name, note))
        for _, alt in ipairs(db.links[spellID] or {}) do
            print("      or " .. (AltName(alt) or "Unknown spell"))
        end
    end
end

local function SetUnlocked(value)
    unlocked = value
    anchor:EnableMouse(value)
    anchor.bg:SetShown(value)
    anchor.label:SetShown(value)
    -- Sit above the options window while unlocked so it can be dragged
    anchor:SetFrameStrata(value and "DIALOG" or "MEDIUM")
    if not value then anchor:StopMovingOrSizing() end
    Update()
    Changed()
end

local function ResetPosition()
    db.position = nil
    ApplyPosition()
    Print("Alert position reset.")
end

ns.AddSpell, ns.RemoveSpell = AddSpell, RemoveSpell
ns.LinkSpell, ns.UnlinkSpell = LinkSpell, UnlinkSpell
ns.SetUnlocked, ns.ResetPosition = SetUnlocked, ResetPosition
ns.GetKnownSpells, ns.Update = GetKnownSpells, Update
ns.AltName = AltName
ns.IsUnlocked = function() return unlocked end
ns.GetDB = function() return db end
ns.SetIconSize = function(size)
    db.iconSize = math.max(MIN_SIZE, math.min(MAX_SIZE, size))
    Update()
    Changed()
end

-- "A = B" for names; two bare IDs also work
local function SplitPair(text)
    local first, second = text:match("^(.-)=(.*)$")
    if not first then
        first, second = text:match("^(%d+)%s+(%d+)$")
    end
    return first, second
end

SLASH_MISSINGBUFFTRACKER1 = "/mbt"
SLASH_MISSINGBUFFTRACKER2 = "/missingbuff"
SlashCmdList.MISSINGBUFFTRACKER = function(input)
    if not db then return end
    local command, rest = (input or ""):match("^%s*(%S*)%s*(.-)%s*$")
    command = command:lower()

    if command == "add" then
        AddSpell(rest)
    elseif command == "remove" then
        RemoveSpell(rest)
    elseif command == "link" then
        LinkSpell(SplitPair(rest))
    elseif command == "unlink" then
        UnlinkSpell(SplitPair(rest))
    elseif command == "list" then
        ListSpells()
    elseif command == "unlock" then
        SetUnlocked(true)
        Print("Alerts unlocked. Drag the blue box, then type /mbt lock.")
    elseif command == "lock" then
        SetUnlocked(false)
        Print("Alerts locked.")
    elseif command == "reset" then
        ResetPosition()
    elseif command == "" or command == "options" then
        ns.OpenOptions()
    else
        Print("Commands:")
        print("  /mbt (opens the options panel)")
        print("  /mbt add <spell name or ID>")
        print("  /mbt remove <spell name or ID>")
        print("  /mbt link <tracked buff> = <alternate buff>")
        print("  /mbt unlink <tracked buff> = <alternate buff>")
        print("  /mbt list")
        print("  /mbt unlock | lock | reset")
    end
end

---------------------------------------------------------------------------
-- Minimap button and addon compartment
---------------------------------------------------------------------------

do -- keeps these locals separate from the rest of the file
    local ICON = "Interface\\Icons\\Spell_Holy_WordFortitude"

    local button = CreateFrame("Button", "MissingBuffTrackerMinimapButton", Minimap)
    button:SetSize(31, 31)
    button:SetFrameStrata("MEDIUM")
    button:SetFrameLevel(8)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:RegisterForDrag("LeftButton")

    local border = button:CreateTexture(nil, "OVERLAY")
    border:SetSize(53, 53)
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetPoint("TOPLEFT")

    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetSize(20, 20)
    icon:SetPoint("CENTER", 0, 1)
    icon:SetTexture(ICON)

    button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    local function Position()
        local angle = math.rad(ns.GetDB().minimapAngle)
        local radius = (Minimap:GetWidth() / 2) + 5
        button:ClearAllPoints()
        button:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
    end

    function ns.UpdateMinimapButton()
        local db = ns.GetDB()
        if not db then return end
        if db.hideMinimap then
            button:Hide()
        else
            Position()
            button:Show()
        end
    end

    button:SetScript("OnDragStart", function(self)
        self:SetScript("OnUpdate", function()
            local mx, my = Minimap:GetCenter()
            local cx, cy = GetCursorPosition()
            local scale = Minimap:GetEffectiveScale()
            ns.GetDB().minimapAngle = math.deg(math.atan2(cy / scale - my, cx / scale - mx))
            Position()
        end)
    end)
    button:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)

    local function Click(mouseButton)
        if mouseButton == "RightButton" then
            ns.SetUnlocked(not ns.IsUnlocked())
        else
            ns.OpenOptions()
        end
    end
    button:SetScript("OnClick", function(_, mouseButton) Click(mouseButton) end)

    local function ShowTooltip(owner, canDrag)
        GameTooltip:SetOwner(owner, "ANCHOR_LEFT")
        GameTooltip:AddLine("Missing Buff Tracker")
        GameTooltip:AddLine("Left-click: open options", 1, 1, 1)
        GameTooltip:AddLine("Right-click: lock / unlock alerts", 1, 1, 1)
        if canDrag then GameTooltip:AddLine("Drag: move this button", 1, 1, 1) end
        GameTooltip:Show()
    end
    button:SetScript("OnEnter", function(self) ShowTooltip(self, true) end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)

    -- Addon compartment (global functions referenced by the .toc)
    function MissingBuffTracker_OnAddonCompartmentClick(_, mouseButton)
        Click(mouseButton)
    end

    function MissingBuffTracker_OnAddonCompartmentEnter(_, menuButtonFrame)
        ShowTooltip(menuButtonFrame or UIParent)
    end

    function MissingBuffTracker_OnAddonCompartmentLeave()
        GameTooltip:Hide()
    end
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("PLAYER_REGEN_DISABLED")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:RegisterEvent("SPELLS_CHANGED")
events:RegisterEvent("PLAYER_DEAD")
events:RegisterEvent("PLAYER_ALIVE")
events:RegisterEvent("PLAYER_UNGHOST")
events:RegisterEvent("ENCOUNTER_END")
events:RegisterUnitEvent("UNIT_AURA", "player")

events:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 ~= ADDON_NAME then return end
        MissingBuffTrackerDB = MissingBuffTrackerDB or {}
        db = MissingBuffTrackerDB
        db.order = db.order or {}
        db.links = db.links or {}
        if db.enabled == nil then db.enabled = true end
        if db.showNames == nil then db.showNames = true end
        db.iconSize = db.iconSize or 40
        db.minimapAngle = db.minimapAngle or 215
        ApplyPosition()
        ns.UpdateMinimapButton()
        return
    elseif event == "PLAYER_REGEN_DISABLED" then
        inCombat = true
        if unlocked then SetUnlocked(false) end
    elseif event == "PLAYER_REGEN_ENABLED" then
        inCombat = false
    elseif event == "PLAYER_ENTERING_WORLD" then
        inCombat = InCombatLockdown() or UnitAffectingCombat("player")
    end
    Update()
    if event == "SPELLS_CHANGED" then Changed() end
end)
