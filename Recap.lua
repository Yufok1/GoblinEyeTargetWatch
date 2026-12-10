local _, addon = ...

-- Death recap: one small card when there is a known killer or PvP evidence. Who struck
-- last (when WoW's death recap says), whose damage you took (WoW's damage
-- meter), who had you targeted, and how long the fight lasted. It closes on
-- a click, when you are alive again, or when the next fight starts.

local WHITE = "Interface\\Buttons\\WHITE8X8"
local fightStart, diedAt, lastRecap = nil, nil, 0

local function readable(value, kind)
    return not issecretvalue(value) and value ~= nil and (not kind or type(value) == kind)
end

local function kind(value)
    if issecretvalue(value) then return "hidden" end
    if value == nil then return "none" end
    return type(value)
end

local function short(n)
    if n >= 1e6 then return ("%.1fm"):format(n / 1e6) end
    if n >= 1e3 then return ("%.1fk"):format(n / 1e3) end
    return ("%d"):format(n)
end

local card = CreateFrame("Button", "GoblinEyeDeathRecap", UIParent, "BackdropTemplate")
card:SetSize(320, 30)
card:SetFrameStrata("HIGH")
card:SetClampedToScreen(true)
card:SetBackdrop({bgFile = WHITE, edgeFile = WHITE, edgeSize = 1})
card:SetBackdropColor(0.02, 0.03, 0.035, 0.94)
card:SetBackdropBorderColor(0.18, 0.55, 0.38, 0.9)
card:RegisterForClicks("AnyUp")
card:SetScript("OnClick", function(self) self:Hide() end)
card:Hide()

local function label(font, width, align)
    local text = card:CreateFontString(nil, "OVERLAY", font)
    text:SetWidth(width)
    text:SetJustifyH(align)
    text:SetMaxLines(1)
    text:SetShadowColor(0, 0, 0, 1)
    text:SetShadowOffset(1, -1)
    return text
end
local title = label("GameFontNormal", 150, "LEFT")
title:SetPoint("TOPLEFT", 10, -7)
title:SetText("DEATH RECAP")
title:SetTextColor(0.55, 1, 0.38)
local length = label("GameFontHighlightSmall", 140, "RIGHT")
length:SetPoint("TOPRIGHT", -10, -8)
length:SetTextColor(0.6, 0.66, 0.68)
local lines = {}
for i = 1, 3 do
    lines[i] = label("GameFontHighlightSmall", 300, "LEFT")
    lines[i]:SetPoint("TOPLEFT", 10, -10 - i * 15)
end

-- WoW's own death recap, newest recap first: its newest event is the
-- killing blow. Returns the killer (or nil) and a note for the probe log.
local function recapKiller()
    local api = C_DeathRecap
    if not (api and api.HasRecapEvents and api.GetRecapEvents) then return nil, "no death recap API" end
    local id, misses = nil, 0
    for i = lastRecap + 1, lastRecap + 200 do
        local ok, has = pcall(api.HasRecapEvents, i)
        if ok and readable(has) and has then
            id, misses = i, 0
        else
            misses = misses + 1
            if id and misses >= 5 then break end
        end
    end
    if not id then return nil, "no recap events" end
    lastRecap = id
    local ok, events = pcall(api.GetRecapEvents, id)
    if not ok then return nil, ("recap %d refused"):format(id) end
    if not readable(events, "table") then return nil, ("recap %d %s"):format(id, kind(events)) end
    local event = events[1]
    if not readable(event, "table") then return nil, ("recap %d: newest event %s"):format(id, kind(event)) end
    local note = ("recap %d: %d events, source %s, spell %s, amount %s"):format(
        id, #events, kind(event.sourceName), kind(event.spellName), kind(event.amount))
    if readable(event.sourceName, "string") and event.sourceName ~= "" then
        local bare = event.sourceName:match("^[^-]+") or event.sourceName
        return {
            name = bare,
            spell = readable(event.spellName, "string") and event.spellName or nil,
            amount = readable(event.amount, "number") and event.amount or nil,
        }, note
    end
    return nil, note
end

local function place()
    card:ClearAllPoints()
    local radar = GoblinEyeTargetWatchFrame
    if radar and radar:IsShown() then
        card:SetPoint("TOPLEFT", radar, "TOPRIGHT", 6, 0)
    else
        card:SetPoint("CENTER", UIParent, "CENTER", 0, 160)
    end
end

-- targeting: enemy players that had you targeted as you died. hitters and
-- damage: the meter's players, most damage first, with amounts.
function addon.FetchRecapKiller()
    return recapKiller()
end

function addon.ShowRecap(targeting, hitters, damage, preKiller, preNote)
    local killer, note
    if preNote ~= nil then
        killer, note = preKiller, preNote
    else
        killer, note = recapKiller()
    end
    addon.Probe("death recap: " .. note)
    if not addon.Get("recap") or (not killer and #targeting == 0 and #hitters == 0) then return end
    local shown = {}
    if killer then
        local blow = killer.name
        if killer.spell then blow = blow .. " · " .. killer.spell end
        if killer.amount then blow = blow .. " " .. short(killer.amount) end
        shown[#shown + 1] = "|cffffa040Killing blow|r  " .. blow
    end
    if #hitters > 0 then
        local parts = {}
        for _, name in ipairs(hitters) do
            local amount = damage and damage[name]
            parts[#parts + 1] = (name:match("^%S+") or name) .. (amount and (" " .. short(amount)) or "")
        end
        shown[#shown + 1] = "|cffffa040Damage taken|r  " .. table.concat(parts, " · ")
    end
    if #targeting > 0 then
        shown[#shown + 1] = "|cffffa040Targeting you|r  " .. table.concat(targeting, ", ")
    end
    for i, text in ipairs(lines) do
        text:SetText(shown[i] or "")
        text:SetShown(shown[i] ~= nil)
    end
    local seconds = fightStart and diedAt and diedAt >= fightStart and diedAt - fightStart
    length:SetText(seconds and ("%d:%02d fight"):format(math.floor(seconds / 60), math.floor(seconds % 60)) or "")
    card:SetHeight(30 + #shown * 15)
    place()
    card:Show()
end

local events = CreateFrame("Frame")
for _, event in ipairs({"PLAYER_REGEN_DISABLED", "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST", "PLAYER_ENTERING_WORLD"}) do
    pcall(events.RegisterEvent, events, event)
end
events:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_REGEN_DISABLED" then
        fightStart = GetTime()
        card:Hide()
    elseif event == "PLAYER_DEAD" then
        diedAt = GetTime()
    elseif event == "PLAYER_ALIVE" then
        -- Releasing to a graveyard also fires this; the card stays for ghosts.
        local ok, ghost = pcall(UnitIsGhost, "player")
        if not (ok and readable(ghost) and ghost) then card:Hide() end
    else
        card:Hide()
    end
end)
