-- A snapshot of live contacts and their actual assigned rows, independent of
-- the camera and of reserved/held rows. Never infer line of sight or a route.
local _, addon = ...
local strip, lastPin, lostAt
local function createStrip(panel)
    strip = CreateFrame("Frame", nil, panel)
    strip:EnableMouse(false)
    strip:SetClampedToScreen(true)
    local fill = strip:CreateTexture(nil, "BACKGROUND")
    fill:SetAllPoints(strip)
    fill:SetColorTexture(0.02, 0.05, 0.07, 0.93)
    strip.lines = {}
    for i = 1, 3 do
        local line = strip:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        line:SetPoint("TOPLEFT", strip, "TOPLEFT", 8, -4 - (i-1)*15)
        line:SetJustifyH("LEFT")
        line:SetMaxLines(1)
        strip.lines[i] = line
    end
    strip:Hide()
end

function addon.AnchorWatch(top, width)
    if not strip or not strip:IsShown() then return end
    if strip.top ~= top then
        strip:ClearAllPoints()
        strip:SetPoint("BOTTOMLEFT", top, "TOPLEFT", 0, 2)
        strip.top = top
    end
    strip:SetWidth(width)
    for _, line in ipairs(strip.lines) do line:SetWidth(width - 16) end
end

function addon.ResetWatch()
    lastPin, lostAt, addon.Coverage = nil, nil, nil
    if strip then strip:Hide() end
end

function addon.LostPin()
    if lastPin then lostAt, lastPin = GetTime(), nil end
end

local function detail(c, label, now)
    local record = type(c.key) == "table" and c.key
    local trend = record and record.trend
    local fields = {label}
    if record and record.id then fields[#fields+1] = "#" .. record.label end
    if not c.hasRadarRow then fields[#fields+1] = "|cffffcc66NO ROW|r" end
    if c.isPlayer and record then
        local n = addon.TeamFocusCount(record)
        if n > 0 then fields[#fields+1] = "|cff75ffff+" .. n .. (n == 1 and " ally|r" or " allies|r") end
    end
    if c.range and c.range ~= "" then fields[#fields+1] = c.range end
    if trend and trend.direction and now - trend.since < 3.5 then
        fields[#fields+1] = trend.direction == "closing" and "|cffff9850CLOSING|r" or "|cff82ceffOPENING|r"
    end
    -- Only use public unit speed. Camera pan and zoom cannot imply motion.
    if GetUnitSpeed then
        local ok, speed = pcall(GetUnitSpeed, c.plate or c.unit)
        if ok and not issecretvalue(speed) and type(speed) == "number" and speed > 0 then
            fields[#fields+1] = ("%.1f yd/s"):format(speed)
        end
    end
    return table.concat(fields, "  ")
end

function addon.UpdateWatch(panel, roster, displayed, limit, now, filtered, behind)
    local enabled = addon.Get("watchStrip")
    local total, assigned, playerGaps, rearGaps = 0, 0, 0, 0
    local pin, focus, target
    for _, c in ipairs(roster) do c.hasRadarRow = false end
    for i = 1, limit do
        local c = displayed[i]
        if c and not c.expiresAt then c.hasRadarRow = true end
    end
    for _, c in ipairs(roster) do
        if not c.expiresAt then
            total = total + 1
            if c.hasRadarRow then
                assigned = assigned + 1
            else
                if c.isPlayer then playerGaps = playerGaps + 1 end
                if c.plate and behind(c.plate) then rearGaps = rearGaps + 1 end
            end
            if c.pinned then pin = c end
            if c.role == "Focus" then focus = c end
            if c.role == "Target" then target = c end
        end
    end
    addon.Coverage = { total = total, rows = assigned, missing = total-assigned,
        players = playerGaps, behind = rearGaps, filtered = filtered, time = now }
    if not enabled then
        lastPin, lostAt = nil, nil
        if strip then strip:Hide() end
        return
    end
    if not strip then createStrip(panel) end
    local n = 0
    if pin then
        lastPin, lostAt = pin.key, nil
        n = n + 1
        local title = pin == target and "PIN + TARGET" or (pin == focus and "PIN + FOCUS" or "PIN")
        strip.lines[n]:SetText(detail(pin, "|cffffd474" .. title .. "|r", now))
    elseif lostAt and now - lostAt < 4 then
        n = n + 1
        strip.lines[n]:SetText(("|cffffd474PIN|r   Contact lost  %ds"):format(math.floor(now-lostAt)))
    else
        lastPin, lostAt = nil, nil
    end
    if focus and focus ~= pin then
        n = n + 1
        strip.lines[n]:SetText(detail(focus, "|cff75ffffFOCUS|r", now))
    end
    if target and target ~= pin then
        n = n + 1
        strip.lines[n]:SetText(detail(target, "|cff9eed93TARGET|r", now))
    end
    for i = n+1, 3 do strip.lines[i]:SetText("") end
    strip:SetHeight(math.max(1,n*15+7))
    strip:SetShown(n > 0)
end

function addon.PrintCoverage()
    local c = addon.Coverage
    if not c or GetTime() - c.time > 1 then print("Goblin Eye: open the radar for a fresh count.") return end
    print(("Goblin Eye %s: %d live, %d with rows, %d without rows. Among those without rows: %d players, %d confirmed behind camera. These counts may overlap."):format(
        c.filtered and "player filter" or "radar", c.total, c.rows, c.missing, c.players, c.behind))
end
