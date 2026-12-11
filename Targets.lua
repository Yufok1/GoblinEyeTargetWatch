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

-- The drawn rows and their secure buttons share these fixed anchors.
addon.MaxRows, addon.RowPitch, addon.PanelWidth = 20, 51, 372
addon.HeaderHeight = 48
function addon.RowPoint(index)
    return 8, -addon.HeaderHeight - 1 - (index - 1) * addon.RowPitch
end

local function makeHealButton(parent, index, x)
    local b = CreateFrame("Button", "GoblinEyeHeal" .. index, parent, "SecureActionButtonTemplate")
    b:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -4)
    b:SetSize(56, 21)
    local fill = b:CreateTexture(nil, "BACKGROUND")
    fill:SetAllPoints()
    fill:SetColorTexture(0.11, 0.24, 0.30, 1)
    local edge = b:CreateTexture(nil, "BORDER")
    edge:SetPoint("BOTTOMLEFT", 0, 0)
    edge:SetPoint("BOTTOMRIGHT", 0, 0)
    edge:SetHeight(1)
    edge:SetColorTexture(0.40, 0.85, 1.0, 0.85)
    local label = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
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
    local tfill = tb:CreateTexture(nil, "BACKGROUND")
    tfill:SetAllPoints()
    tfill:SetColorTexture(0.24, 0.17, 0.08, 1)
    local tedge = tb:CreateTexture(nil, "BORDER")
    tedge:SetPoint("BOTTOMLEFT", 0, 0)
    tedge:SetPoint("BOTTOMRIGHT", 0, 0)
    tedge:SetHeight(1)
    tedge:SetColorTexture(1.0, 0.72, 0.25, 0.9)
    local tlbl = tb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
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
    local fill = previous:CreateTexture(nil, "BACKGROUND")
    fill:SetAllPoints()
    fill:SetColorTexture(0.15, 0.21, 0.23, 1)
    local caption = previous:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    caption:SetPoint("CENTER")
    caption:SetText("Previous target")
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
    for i = 1, addon.MaxRows do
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
