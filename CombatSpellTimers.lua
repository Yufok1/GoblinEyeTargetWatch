local _, addon = ...

-- PLAYER also includes pets and vehicles. In restricted combat, allow only
-- these character spell families and ranks from this character's spellbook or casts.
-- WoW still requires an active matching debuff on the actual row unit.
local families = {
    WARLOCK = {172, 348, 980, 18265, 702, 704, 1490, 1714, 17862, 603, 18223, 5782, 5484, 6789, 710, 689, 1120},
    PRIEST = {589, 2944, 15407, 8122, 9484, 15286, 15487},
    MAGE = {116, 122, 118, 11113, 2120, 120, 12654, 12826},
    DRUID = {8921, 339, 1822, 1079, 770, 5211, 2637, 9005, 99},
    ROGUE = {703, 1943, 408, 1833, 6770, 1776, 2094, 8647},
    WARRIOR = {772, 1715, 7386, 6343, 1160, 5246, 12294, 7922},
    HUNTER = {1978, 3034, 3043, 1130, 5116, 19503, 19386, 2974, 1513},
    SHAMAN = {8050, 8056, 8042, 17364},
    PALADIN = {853, 20066, 10326, 20184, 20185, 20186, 21183},
}
-- The timer line is a raid frame's bottom line, 135x16 and 30px under the top
-- of its health fill; both views share it, and a tag can sit at its right end.
-- Time left is a clockwise sweep over each icon, as on Blizzard's own debuff
-- icons, with no countdown text, so each icon takes its whole slot.
-- 8 slots x 16 + 7 gaps = 135 wide: one line.
local timerLayout = { count = 8, perLine = 8, slotWidth = 16, slotHeight = 16, icon = 16, gap = 1, top = -30 }
timerLayout.lineWidth = timerLayout.perLine * (timerLayout.slotWidth + timerLayout.gap) - timerLayout.gap
addon.TimerLayout = timerLayout

-- Blizzard's target-frame debuff sweep (TargetFrameAuraButton.xml): reversed,
-- so the dark part grows clockwise as the debuff runs out, with a bright edge.
-- Its countdown numbers stay off even when the game's cooldown-number
-- option is on: the sweep alone shows the time.
function addon.MakeTimerSweep(parent, over)
    local sweep = CreateFrame("Cooldown", nil, parent, "CooldownFrameTemplate")
    sweep:SetAllPoints(over)
    sweep:EnableMouse(false)
    if sweep.SetHideCountdownNumbers then sweep:SetHideCountdownNumbers(true) end
    if sweep.SetReverse then sweep:SetReverse(true) end
    if sweep.SetDrawEdge then sweep:SetDrawEdge(true) end
    if sweep.SetDrawBling then sweep:SetDrawBling(false) end
    return sweep
end
local allowed, familyNames, revision = {}, {}, 0
local details, detailRow
local selectionRevision = 0

-- "target" and "focus" can point to a new enemy without their token changing.
-- Selecting a plated enemy can also change which of its unit aliases is usable.
function addon.SpellTimerSelectionChanged(rows, event)
    selectionRevision = selectionRevision + 1
    for _, row in ipairs(rows) do
        if row.spellTimers and row.spellTimers.unit then row.spellTimers.dirty = true end
    end
    addon.GateProbe("timer_last_selection", event .. " #" .. selectionRevision)
end

local function log(key, message)
    addon.GateProbeSet("timer_" .. key, message)
end

local function learnFamilies()
    if revision > 0 then return end
    local _, class = UnitClass("player")
    if issecretvalue(class) or not families[class] then return end
    for _, id in ipairs(families[class]) do
        local name = C_Spell.GetSpellName(id)
        if not issecretvalue(name) and name then familyNames[name], allowed[id] = true, true end
    end
    if next(familyNames) then revision = 1 end
end

function addon.NoteCombatTimerRank(id, name)
    learnFamilies()
    if familyNames[name] and not allowed[id] then
        allowed[id] = true
        revision = revision + 1
    end
    return allowed[id] == true
end

local function initialize(button, detailed)
    button:EnableMouse(false)
    if detailed then button:SetSize(205, 18)
    else button:SetSize(timerLayout.slotWidth, timerLayout.slotHeight) end
    local icon = button:CreateTexture(nil, "ARTWORK")
    local iconSize = detailed and 15 or timerLayout.icon
    icon:SetSize(iconSize, iconSize)
    button:SetIcon(icon)
    -- The hover list is the extra detail: spell names and exact time left.
    if detailed then
        icon:SetPoint("LEFT", 3, 0)
        local name = button:CreateFontString(nil, "OVERLAY", (addon.Noir and addon.Noir.font.text or "GameFontHighlightSmall"))
        name:SetPoint("LEFT", icon, "RIGHT", 4, 0)
        name:SetWidth(142)
        name:SetJustifyH("LEFT")
        name:SetMaxLines(1)
        button:SetSpellName(name)
        local timer = button:CreateFontString(nil, "OVERLAY", (addon.Noir and addon.Noir.font.text or "GameFontHighlightSmall"))
        timer:SetPoint("RIGHT", -4, 0)
        button:SetDurationText(timer, {})
        return
    end
    icon:SetPoint("TOPLEFT")
    -- WoW feeds the sweep the debuff's own duration, also while combat
    -- hides the aura from addons. A client without that hook gets the
    -- countdown on the icon instead.
    if button.SetDurationCooldown then
        button:SetDurationCooldown(addon.MakeTimerSweep(button, icon))
    else
        local timer = button:CreateFontString(nil, "OVERLAY", (addon.Noir and addon.Noir.font.text or "GameFontHighlightSmall"))
        timer:SetPoint("CENTER", icon)
        button:SetDurationText(timer, {})
    end
end

local function make(parent, detailed)
    local container = CreateFrame("AuraContainer", nil, parent, "CustomAuraContainerTemplate")
    container:Hide()
    container:EnableMouse(false)
    container:SetEditModePreviewEnabled(false)
    if detailed then
        container:SetFlowLayoutMaximumLineSize(205)
        local bg = container:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        if addon.Noir then
            addon.Noir.Paint(bg, "SetColorTexture", addon.Noir.color.ink, 0.97)
        else
            bg:SetColorTexture(0.055, 0.043, 0.031, 0.97)
        end
    else
        -- Wraps after perLine slots: the flow layout counts the gaps between them.
        container:SetFlowLayoutMaximumLineSize(timerLayout.lineWidth)
        container:SetPoint("TOPLEFT", parent, "TOPLEFT")
    end
    container:AddAuraGroup("own", "HARMFUL|PLAYER|INCLUDE_NAME_PLATE_ONLY", {
        maxFrameCount = detailed and math.huge or timerLayout.count,
        candidateFilters = { includeSpellIDs = allowed },
        sortMethod = AuraContainerSortMethod.ExpirationOnly,
        layout = { elementSpacing = 1, lineSpacing = detailed and 0 or timerLayout.gap },
        initializeFrame = function(button) initialize(button, detailed) end,
    })
    return { frame = container, revision = revision }
end

local function bind(display, unit, key)
    local frame = display.frame
    if unit then
        if display.revision ~= revision then
            frame:SetAuraGroupCandidateFilters("own", { includeSpellIDs = allowed })
            display.revision = revision
        end
        if unit ~= display.unit then frame:SetUnit(unit)
        elseif key ~= display.key or display.selectionRevision ~= selectionRevision then
            frame:UpdateAllAuras()
        end
        frame:Show()
    elseif display.unit then
        frame:Hide()
        frame:SetUnit("none")
    end
    display.unit, display.key = unit, key
    display.selectionRevision = selectionRevision
end

function addon.HideCombatTimerDetails(row)
    if detailRow == row then
        detailRow = nil
        bind(details, nil)
    end
end

function addon.ShowCombatTimerDetails(row)
    local strip = row.spellTimers
    if not (strip and strip.managed and strip.managed.unit) then
        addon.HideCombatTimerDetails(row)
        return
    end
    if not details then details = make(GameTooltip, true) end
    if detailRow ~= row then
        details.frame:ClearAllPoints()
        local bottom = GameTooltip:GetBottom()
        if bottom and bottom < UIParent:GetHeight() / 2 then
            details.frame:SetPoint("BOTTOMLEFT", GameTooltip, "TOPLEFT")
        else
            details.frame:SetPoint("TOPLEFT", GameTooltip, "BOTTOMLEFT")
        end
        detailRow = row
    end
    bind(details, strip.managed.unit, strip.key)
end

function addon.UseCombatTimers(row, enabled)
    local strip = row.spellTimers
    if not enabled then
        if strip.managed then bind(strip.managed, nil) end
        addon.HideCombatTimerDetails(row)
        return
    end
    learnFamilies()
    if revision == 0 or strip.managedFailed then return end
    if not strip.managed then
        local ok, result = pcall(make, strip, false)
        if not ok then
            strip.managedFailed = true
            log("widget_error", issecretvalue(result) and "restricted error" or tostring(result))
            return
        end
        strip.managed = result
        log("widget", "created")
    end
    local rendererUnit = strip.plate or strip.unit
    local changedSelection = strip.managed.selectionRevision ~= selectionRevision
    local ok, err = pcall(bind, strip.managed, rendererUnit, strip.key)
    if not ok then
        strip.managed.frame:Hide()
        strip.managed.unit = nil
        strip.managedFailed = true
        log("widget_error", issecretvalue(err) and "restricted error" or tostring(err))
    elseif strip.unit == "target" and (changedSelection or strip.loggedSelection ~= selectionRevision) then
        addon.GateProbe("timer_selected_binding", ("selection=%d, renderer=%s"):format(selectionRevision, rendererUnit))
        strip.loggedSelection = selectionRevision
    end
end
