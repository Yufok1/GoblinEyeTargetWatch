local _, addon = ...
local slots = {}
local header
local actionsFrame
local healButtons = {}
local tankButton

-- Keybind labels for Bindings.xml.
BINDING_HEADER_GOBLINEYE_HEADER = "Goblin Eye Enemy Radar"
_G["BINDING_NAME_CLICK GoblinEyeHeal1:LeftButton"] = "Target Enemy Healer 1"
_G["BINDING_NAME_CLICK GoblinEyeHeal2:LeftButton"] = "Target Enemy Healer 2"
_G["BINDING_NAME_CLICK GoblinEyeTank:LeftButton"] = "Target Tank's Target"
_G["BINDING_NAME_GOBLINEYE_SAY_RADAR"] = "Speak Radar Summary"

-- Pet and party targets are left out: they nearly always point at a mob
-- that already has its own nameplate row, and a secure button cannot be
-- hidden as a duplicate during combat, so they showed as phantom rows.
local references = {"focus"}
for i = 1, 5 do
    references[#references + 1] = "boss" .. i
    references[#references + 1] = "arena" .. i
end
function addon.EachReference()
    local index = 0
    return function()
        index = index + 1
        return references[index]
    end
end

-- The drawn rows and their secure buttons share these anchors. Two layouts:
-- "list", one full-width row per enemy, and "grid", small cells side by side
-- like raid frames. The layout changes only outside combat, when the secure
-- buttons can move with the rows.
-- MaxSlots rows and buttons are made: enough for every enemy in the biggest
-- battlegrounds, 40 a side (asked in game, 2026-12-15). The grid uses them
-- all; 40 full-width rows would never fit a screen, so the list keeps 14.
-- MaxRows is how many the current layout uses.
addon.MaxSlots, addon.MaxRows, addon.HeaderHeight = 40, 14, 48
local listRows = 14
local geo = {}
addon.Geometry = geo
-- Three lines a cell, none kept empty for something that may come: name;
-- who it's on and range, or the cast while there is one; debuffs and a tag.
local gridCellWidth, gridCellHeight, gridGap = 144, 52, 2

-- Returns true when anything changed.
function addon.SetGeometry(grid, columns)
    grid = grid and true or false
    columns = grid and math.max(2, math.min(5, math.floor(tonumber(columns) or 3))) or 1
    if geo.set and geo.grid == grid and geo.cols == columns then return false end
    geo.set, geo.grid, geo.cols = true, grid, columns
    if grid then
        geo.cellWidth, geo.cellHeight = gridCellWidth, gridCellHeight
        geo.pitchX, geo.pitchY = gridCellWidth + gridGap, gridCellHeight + gridGap
        geo.width = 16 + (columns - 1) * geo.pitchX + gridCellWidth
    else
        geo.cellWidth, geo.cellHeight = 384, 55
        geo.pitchX, geo.pitchY = 0, 58
        geo.width = 400
    end
    addon.MaxRows = grid and addon.MaxSlots or listRows
    addon.PanelWidth, addon.RowPitch = geo.width, geo.pitchY
    return true
end
addon.SetGeometry(false)

-- Grid cells fill left to right, then the next line down.
function addon.RowPoint(index)
    local column, line = (index - 1) % geo.cols, math.floor((index - 1) / geo.cols)
    return 8 + column * geo.pitchX, -addon.HeaderHeight - 1 - line * geo.pitchY
end

-- Noir & Gold's header buttons: a gold-ruled plate, faintly gilded when it
-- acts (edge and wash alphas).
local function stylePlate(button, edge, washAlpha)
    local noir = addon.Noir
    local fill = button:CreateTexture(nil, "BACKGROUND")
    fill:SetAllPoints()
    noir.Paint(fill, "SetColorTexture", noir.color.gold, washAlpha)
    local back = button:CreateTexture(nil, "BACKGROUND", nil, -1)
    back:SetAllPoints()
    noir.Paint(back, "SetColorTexture", noir.color.ink, 0.85)
    noir.Border(button, 0, noir.color.gold, edge, "BORDER")
    return fill
end

local function makeHealButton(parent, index, x)
    local b = CreateFrame("Button", "GoblinEyeHeal" .. index, parent, "SecureActionButtonTemplate")
    b:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -4)
    b:SetSize(56, 21)
    stylePlate(b, 0.55, 0.08)
    local label = b:CreateFontString(nil, "OVERLAY", addon.Noir.font.button)
    label:SetPoint("LEFT", 3, 0)
    label:SetPoint("RIGHT", -3, 0)
    label:SetJustifyH("CENTER")
    label:SetMaxLines(1)
    label:SetText("H" .. index)
    b.label = label
    b.slotIndex = index
    b:SetAttribute("type1", "macro")
    b:SetAttribute("macrotext1", "")
    b:RegisterForClicks("AnyUp", "AnyDown")
    b:HookScript("PreClick", function(self, _, down)
        if addon.NoteHealPreClick then addon.NoteHealPreClick(self, down) end
    end)
    b:HookScript("PostClick", function(self, _, down)
        if addon.NoteHealPostClick then addon.NoteHealPostClick(self, down) end
    end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText(("Enemy Healer %d: %s"):format(index, self.healerName or "Unassigned"))
        local key = GetBindingKey and GetBindingKey("CLICK GoblinEyeHeal" .. index .. ":LeftButton")
        if key and key ~= "" then
            GameTooltip:AddLine("Keybind: " .. key, 0.55, 1, 0.38)
        else
            GameTooltip:AddLine("Bind in Key Bindings → AddOns → Goblin Eye, or /click GoblinEyeHeal" .. index, 0.8, 0.85, 0.85, true)
        end
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    b:Hide()
    return b
end

local buttonWidth = 0
local previousButton

-- Size and place the header, its buttons and the row buttons for the
-- current layout. Outside combat only: they are secure.
function addon.LayoutTargets()
    if not header or InCombatLockdown() then return end
    local width, grid = addon.PanelWidth, geo.grid
    header:SetSize(width, addon.HeaderHeight)
    actionsFrame:SetSize(width, addon.HeaderHeight)
    -- The grid's header is narrower: shorter buttons, moved in from the title.
    local healX, healWidth, healStep = 152, 56, 60
    if grid then healX, healWidth, healStep = 112, 48, 52 end
    for i, b in ipairs(healButtons) do
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", actionsFrame, "TOPLEFT", healX + (i - 1) * healStep, -4)
        b:SetWidth(healWidth)
    end
    if tankButton then
        tankButton:ClearAllPoints()
        tankButton:SetPoint("TOPLEFT", actionsFrame, "TOPLEFT", healX, -4)
    end
    if previousButton then
        previousButton:SetWidth(grid and 64 or 92)
        previousButton.caption:SetText(grid and "Last target" or "Previous target")
    end
    buttonWidth = geo.cellWidth
    for i, b in ipairs(slots) do
        b:SetSize(geo.cellWidth, geo.cellHeight)
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", header, "TOPLEFT", addon.RowPoint(i))
        -- The hit area depends on the width: set it again on the next sync.
        if b.acceptsClicks ~= nil then
            local clickable = b.acceptsClicks
            b.acceptsClicks = nil
            addon.SetTargetClickable(b, clickable)
        end
    end
end

function addon.InitTargets(anchor, width, height, onClick, beforeClick)
    if header or InCombatLockdown() then return end
    buttonWidth = width
    header = CreateFrame("Frame", nil, anchor, "SecureHandlerBaseTemplate")
    header:SetPoint("TOPLEFT", anchor, "TOPLEFT")
    header:SetSize(addon.PanelWidth, addon.HeaderHeight)
    header:SetFrameStrata("HIGH")
    header:EnableMouse(false)
    header:Hide()

    -- Dedicated parent for Enemy Healer Hotkeys: never hidden in radar-only view.
    actionsFrame = CreateFrame("Frame", "GoblinEyeActions", anchor)
    actionsFrame:SetPoint("TOPLEFT", anchor, "TOPLEFT")
    actionsFrame:SetSize(addon.PanelWidth, addon.HeaderHeight)
    actionsFrame:SetFrameStrata("HIGH")
    actionsFrame:EnableMouse(false)
    healButtons[1] = makeHealButton(actionsFrame, 1, 152)
    healButtons[2] = makeHealButton(actionsFrame, 2, 212)

    local tb = CreateFrame("Button", "GoblinEyeTank", actionsFrame, "SecureActionButtonTemplate")
    tb:SetPoint("TOPLEFT", actionsFrame, "TOPLEFT", 152, -4)
    tb:SetSize(82, 21)
    stylePlate(tb, 0.55, 0.08)
    local tlbl = tb:CreateFontString(nil, "OVERLAY", addon.Noir.font.button)
    tlbl:SetPoint("LEFT", 3, 0)
    tlbl:SetPoint("RIGHT", -3, 0)
    tlbl:SetJustifyH("CENTER")
    tlbl:SetMaxLines(1)
    tlbl:SetText("Tank target")
    tb.label = tlbl
    tb:SetAttribute("type1", "macro")
    tb:SetAttribute("macrotext1", "")
    tb:RegisterForClicks("AnyUp", "AnyDown")
    tb:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText("Target Tank's Target")
        GameTooltip:AddLine("Selects your group tank's current hostile target (works in combat).", 1, 1, 1, true)
        local key = GetBindingKey and GetBindingKey("CLICK GoblinEyeTank:LeftButton")
        if key and key ~= "" then
            GameTooltip:AddLine("Keybind: " .. key, 0.55, 1, 0.38)
        else
            GameTooltip:AddLine("Bind in Key Bindings → AddOns → Goblin Eye, or /click GoblinEyeTank", 0.8, 0.85, 0.85, true)
        end
        GameTooltip:Show()
    end)
    tb:SetScript("OnLeave", function() GameTooltip:Hide() end)
    tb:Hide()
    tankButton = tb

    local previous = CreateFrame("Button", nil, header, "SecureActionButtonTemplate")
    previous:SetPoint("TOPRIGHT", -8, -4)
    previous:SetSize(92, 21)
    stylePlate(previous, 0.25, 0)
    local caption = previous:CreateFontString(nil, "OVERLAY", addon.Noir.font.buttonItalic)
    caption:SetPoint("CENTER")
    addon.Noir.Paint(caption, "SetTextColor", addon.Noir.color.ivoryDim)
    caption:SetText("Previous target")
    previous.caption = caption
    previousButton = previous
    previous:SetAttribute("type1", "macro")
    previous:SetAttribute("macrotext1", "/targetlasttarget")
    previous:RegisterForClicks("LeftButtonUp", "LeftButtonDown")
    previous.isPrevious = true
    previous:HookScript("PreClick", beforeClick)
    previous:HookScript("PostClick", onClick)
    previous:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText("Return to previous target")
        GameTooltip:AddLine("Select the last unit you targeted, including one behind you.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    previous:SetScript("OnLeave", function() GameTooltip:Hide() end)
    for i = 1, addon.MaxSlots do
        local b = CreateFrame("Button", nil, header, "SecureActionButtonTemplate,SecureHandlerStateTemplate")
        b:SetSize(width, height)
        b:SetPoint("TOPLEFT", header, "TOPLEFT", addon.RowPoint(i))
        b.individual = true
        b:SetAttribute("type1", "macro")
        b:SetAttribute("_onstate-enemy", [[
            if newstate == "yes" then self:Show() else self:Hide() end
        ]])
        -- Secure buttons act only on the click edge that matches WoW's
        -- ActionButtonUseKeyDown setting, so both edges must be registered.
        -- PostClick handlers below act once, on release.
        b:RegisterForClicks("AnyUp", "AnyDown")
        b:HookScript("PreClick", beforeClick)
        b:HookScript("PostClick", onClick)
        b:SetMouseMotionEnabled(false)
        b:Hide()
        slots[i] = b
    end
    addon.LayoutTargets()
end

-- Outside combat only. A ready row is laid out by a state driver only while
-- you are in combat, so it never shows between fights. It starts invisible;
-- the addon reveals it when a mob with its name appears.
function addon.SetSpareSlot(button)
    if InCombatLockdown() or button.spareDriver then return end
    button:Hide()
    button:SetAttribute("state-enemy", "no")
    RegisterStateDriver(button, "enemy", "[combat] yes; no")
    button.spareDriver = true
end

function addon.SetTargetSlot(button, active)
    if InCombatLockdown() then return end
    if button.spareDriver then
        UnregisterStateDriver(button, "enemy")
        button.spareDriver = nil
    end
    if button:IsShown() ~= active then button:SetShown(active) end
end

function addon.ShowTargets(enabled)
    if header and not InCombatLockdown() then
        header:SetShown(enabled)
    end
end

function addon.ShowActions(enabled)
    if actionsFrame and not InCombatLockdown() then
        actionsFrame:SetShown(enabled)
    end
end

function addon.GetHealButtons()
    if #healButtons > 0 then return healButtons end
end

function addon.GetTankButton()
    return tankButton
end

-- A prepared button takes clicks across the whole row.
function addon.SetTargetClickable(button, clickable)
    if InCombatLockdown() or button.acceptsClicks == clickable then return end
    button:SetHitRectInsets(0, clickable and 0 or buttonWidth, 0, 0)
    button.acceptsClicks = clickable
end

function addon.GetTargets()
    if header and header:IsShown() then return slots end
end
