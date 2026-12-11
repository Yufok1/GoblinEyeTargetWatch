local _, addon = ...

-- World-PvP alerts, from what WoW shows openly: a banner and sound when an
-- enemy player comes into view or vanishes close by; minimap
-- markers for bounties and rares; and a record of enemy players who killed
-- you. Alerts never add rows: the list only ever shows enemies that are there.

local white = { r = 1, g = 1, b = 1 }
local alertSound = SOUNDKIT and SOUNDKIT.RAID_WARNING or 8959
local stealthSound = SOUNDKIT and (SOUNDKIT.ALARM_CLOCK_WARNING_3 or SOUNDKIT.PVP_THROUGH_QUEUE) or 12867
local healerSound = SOUNDKIT and (SOUNDKIT.READY_CHECK or SOUNDKIT.IG_QUEST_LIST_COMPLETE) or 8960

local function settings() return GoblinEyeTargetWatchDB or {} end

local function readable(value, kind)
    return not issecretvalue(value) and value ~= nil and (not kind or type(value) == kind)
end

-- The banner: a dark band fading out at both ends, accent lines in the
-- enemy's armor color, a zoom-in when it appears and a fade when it goes.
local banner = CreateFrame("Frame", nil, UIParent)
banner:SetSize(760, 66)
banner:SetPoint("TOP", UIParent, "TOP", 0, -130)
banner:SetFrameStrata("HIGH")
banner:EnableMouse(false)
banner:Hide()
local function halves(layer, height, anchor)
    local left = banner:CreateTexture(nil, layer)
    local right = banner:CreateTexture(nil, layer)
    if height then
        left:SetHeight(height); right:SetHeight(height)
        left:SetPoint(anchor .. "LEFT"); left:SetPoint(anchor .. "RIGHT", banner, anchor)
        right:SetPoint(anchor .. "RIGHT"); right:SetPoint(anchor .. "LEFT", banner, anchor)
    else
        left:SetPoint("TOPLEFT"); left:SetPoint("BOTTOMRIGHT", banner, "BOTTOM")
        right:SetPoint("TOPRIGHT"); right:SetPoint("BOTTOMLEFT", banner, "BOTTOM")
    end
    return left, right
end
local bandLeft, bandRight = halves("BACKGROUND")
addon.Gradient(bandLeft, "HORIZONTAL", 0.01, 0.02, 0.02, 0, 0.01, 0.02, 0.02, 0.88)
addon.Gradient(bandRight, "HORIZONTAL", 0.01, 0.02, 0.02, 0.88, 0.01, 0.02, 0.02, 0)
local accents = { halves("ARTWORK", 2, "TOP") }
accents[3], accents[4] = halves("ARTWORK", 2, "BOTTOM")
for _, t in ipairs(accents) do t:SetTexture("Interface\\Buttons\\WHITE8X8") end

local pop = banner:CreateAnimationGroup()
local popScale = pop:CreateAnimation("Scale")
if popScale.SetScaleFrom then
    popScale:SetScaleFrom(1.35, 1.35)
    popScale:SetScaleTo(1, 1)
end
popScale:SetDuration(0.16)
popScale:SetSmoothing("OUT")
local popFade = pop:CreateAnimation("Alpha")
popFade:SetFromAlpha(0)
popFade:SetToAlpha(1)
popFade:SetDuration(0.12)
local fadeOut = banner:CreateAnimationGroup()
local outFade = fadeOut:CreateAnimation("Alpha")
outFade:SetFromAlpha(1)
outFade:SetToAlpha(0)
outFade:SetDuration(0.5)
fadeOut:SetScript("OnFinished", function() banner:Hide() end)

local nameText = banner:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
nameText:SetPoint("TOP", banner, "TOP", 0, -9)
nameText:SetShadowOffset(2, -2)
local classText = banner:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
classText:SetPoint("LEFT", nameText, "RIGHT", 10, 0)
classText:SetShadowOffset(2, -2)
local detailText = banner:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
detailText:SetPoint("TOP", nameText, "BOTTOM", 0, -4)
detailText:SetTextColor(1, 0.82, 0.22)
detailText:SetShadowOffset(1, -1)

-- A hidden color or class name goes straight to the text, unread.
local function paint(text, color)
    if not pcall(text.SetTextColor, text, color.r, color.g, color.b) then text:SetTextColor(1, 1, 1) end
end

local run = 0
local function show(unit, name, detail, sound)
    run = run + 1
    local mine = run
    local color = unit and addon.PlayerColor(unit) or white
    nameText:SetText(name)
    paint(nameText, color)
    classText:SetText("")
    if unit then
        local className = (addon.ClassLabel and addon.ClassLabel(unit)) or UnitClass(unit)
        pcall(classText.SetText, classText, className)
        paint(classText, color)
    end
    detailText:SetText(detail or "")
    -- Accent lines in the enemy's armor color; gold for markers.
    local accentColor = unit and color or { r = 1, g = 0.82, b = 0.22 }
    for _, t in ipairs(accents) do
        if not pcall(t.SetVertexColor, t, accentColor.r, accentColor.g, accentColor.b, 0.95) then
            t:SetVertexColor(1, 0.82, 0.22, 0.95)
        end
    end
    fadeOut:Stop()
    banner:Show()
    pop:Play()
    C_Timer.After(2.6, function() if run == mine then fadeOut:Play() end end)
    if PlaySound and sound and addon.Get("alertSound") then pcall(PlaySound, sound, "Master") end
end

-- An enemy player alarms again only after some time out of view (two
-- minutes by default). Right after login, a reload or a zone change, the
-- players already around are noted without an alarm.
local lastSeen, quietUntil, matchNemesis = {}, 0, {}
function addon.QuietAlarms() quietUntil = GetTime() + 3 end
addon.QuietAlarms()

function addon.MarkNemesis(names)
    if issecretvalue(names) or type(names) ~= "table" then return end
    for _, name in ipairs(names) do
        if readable(name, "string") and name ~= "" then
            local bare = name:match("^[^-]+") or name
            matchNemesis[bare] = (matchNemesis[bare] or 0) + 1
        end
    end
end

function addon.IsNemesis(name)
    if not readable(name, "string") or name == "" then return false end
    local bare = name:match("^[^-]+") or name
    return (matchNemesis[bare] or 0) > 0
end

-- Battlegrounds and arenas are full of enemy players: no player alerts there
-- unless the player turns them on.
local function playerAlertsMuted(settings)
    return settings.alarm == false or (addon.InPvpInstance() and not addon.Get("pvpAlerts"))
end

local function bannerSound(override)
    return override or alertSound
end

function addon.ShowBurstBanner(pct, ccd)
    local s = settings()
    if s.alarm == false then return end
    local label = ccd and ("BURST -%d%% (CC)"):format(pct) or ("BURST -%d%%"):format(pct)
    show(nil, label, "Heavy incoming damage", stealthSound)
end

local function arrivalThreat(p)
    if not p then return nil end
    if (p.unit and addon.IsEnemyHealer and addon.IsEnemyHealer(p.unit)) or addon.IsHealerName(p.name) then
        return "healer"
    end
    local token = p.unit and addon.KnownClass(p.unit)
    if token == "ROGUE" or token == "DRUID" then
        return "stealth"
    end
    return nil
end

local function firstName(name) return name:match("^%S+") or name end

-- A killer worth naming aloud: their damage was on your death, or they were
-- there for two or more of your deaths.
local function returning(settings, name)
    local g = name and settings.grudges and settings.grudges[name]
    return g and (g.hit or g.count >= 2)
end

-- players: { name, unit, behind, onYou } for each enemy player in view.
function addon.AlarmArrivals(settings, players)
    local now = GetTime()
    local gap = addon.Get("alarmGap")
    local first, extra = nil, 0
    local firstThreat
    local useThreat = addon.Get("threatSounds")
    for _, p in ipairs(players) do
        local before = lastSeen[p.name]
        lastSeen[p.name] = now
        if (not before or now - before > gap) and now >= quietUntil then
            local threat = useThreat and arrivalThreat(p) or nil
            if not first then
                first, firstThreat = p, threat
            else
                extra = extra + 1
                if threat and not firstThreat then
                    first, firstThreat = p, threat
                end
            end
            if settings.alarm ~= false and not addon.InPvpInstance() then
                if returning(settings, p.name) then
                    addon.VoiceEvent(firstName(p.name) .. " back", 3.3)
                elseif not InCombatLockdown() then
                    local cls = p.unit and addon.ClassLabel and addon.ClassLabel(p.unit)
                    addon.VoiceEvent((cls or "Enemy") .. " nearby", 3.05)
                end
            end
        end
    end
    if not first or playerAlertsMuted(settings) then return end
    local parts = {}
    if firstThreat == "healer" then parts[#parts + 1] = "enemy healer"
    elseif firstThreat == "stealth" then parts[#parts + 1] = "stealth class" end
    local killed = addon.GrudgeCount(settings, first.name)
    if killed then parts[#parts + 1] = ("Seen at %d of your deaths"):format(killed) end
    if first.onYou then parts[#parts + 1] = "targeting you" end
    if first.behind then parts[#parts + 1] = "behind you" end
    if extra > 0 then parts[#parts + 1] = ("+%d more"):format(extra) end
    local soundChoice = firstThreat == "healer" and healerSound
        or (firstThreat == "stealth" and stealthSound or alertSound)
    show(first.unit, first.name, table.concat(parts, " · "), bannerSound(soundChoice))
end

-- Reinforcements: three or more enemy players new to the radar within a few
-- seconds; in the open world during a fight, any one. A name counts as new
-- after half a minute out of view, so plates that flicker at the edge of
-- range never add up. Later arrivals join the open wave; it stays on screen
-- a few seconds after the last one.
local waveSeen, arrivals, wave, waveId = {}, {}, nil, 0
local waveMemory, waveWindow, waveShown, waveSize = 30, 4, 8, 3

function addon.TrackWaves(players)
    local now = GetTime()
    local fresh = 0
    for _, p in ipairs(players) do
        local before = waveSeen[p.name]
        waveSeen[p.name] = now
        if (not before or now - before > waveMemory) and now >= quietUntil then
            fresh = fresh + 1
            local lbl = p.unit and addon.ClassLabel and addon.ClassLabel(p.unit) or nil
            arrivals[#arrivals + 1] = { at = now, label = lbl }
        end
    end
    while arrivals[1] and now - arrivals[1].at > waveWindow do table.remove(arrivals, 1) end
    if wave and now - wave.last <= waveWindow then
        if fresh > 0 then wave.count, wave.last, wave.label = wave.count + fresh, now, nil end
    elseif #arrivals >= ((InCombatLockdown() and not addon.InPvpInstance()) and 1 or waveSize) then
        waveId = waveId + 1
        wave = { id = waveId, count = #arrivals, last = now, label = (#arrivals == 1) and arrivals[1].label or nil }
    end
end

-- The current wave while it is on screen, else nil.
function addon.CurrentWave()
    if wave and GetTime() - wave.last <= waveShown then return wave end
end

function addon.ResetAlertState()
    lastSeen, waveSeen, arrivals, wave = {}, {}, {}, nil
    matchNemesis = {}
end

-- A living enemy player close by whose nameplate dropped: likely stealth.
-- Spoken only when that enemy had you targeted in the last five seconds.
function addon.AlarmVanished(settings, name, upper, wasOnYou)
    if settings.alarm == false or not addon.Get("vanish") then return end
    if wasOnYou then addon.VoiceEvent(firstName(name) .. " vanished", 3.4) end
    if playerAlertsMuted(settings) then return end
    show(nil, name, upper and ("vanished within %g yd"):format(upper) or "vanished nearby",
        wasOnYou and bannerSound() or alertSound)
end

function addon.GrudgeCount(settings, name)
    local g = name and settings.grudges and settings.grudges[name]
    return g and g.count
end

-- names: enemy players who killed you. hit: names WoW's damage meter
-- confirms damaged you in that fight.
function addon.RecordGrudges(settings, names, hit)
    settings.grudges = settings.grudges or {}
    for _, rawName in ipairs(names) do
        local name = readable(rawName, "string") and (rawName:match("^[^-]+") or rawName) or nil
        if name and name ~= "" then
            local g = settings.grudges[name] or { count = 0 }
            g.count, g.last = g.count + 1, time()
            if hit and (hit[rawName] or hit[name]) then g.hit = true end
            settings.grudges[name] = g
            print(("Goblin Eye: %s recorded at your death (%d total)."):format(name, g.count))
        end
    end
end

-- After a death: the players whose damage you took in that fight, most
-- damage first, from WoW's own damage meter. Returns names, a note on what
-- the meter gave (for the probe log), and each name's damage.
function addon.MeterKillers()
    if not (C_DamageMeter and C_DamageMeter.GetCombatSessionSourceFromType and Enum.DamageMeterType) then
        return {}, "no damage meter"
    end
    local okGuid, me = pcall(UnitGUID, "player")
    local ok, source = pcall(C_DamageMeter.GetCombatSessionSourceFromType,
        Enum.DamageMeterSessionType.Current, Enum.DamageMeterType.DamageTaken, okGuid and me or nil)
    if not ok then return {}, "meter error: " .. tostring(source) end
    if not readable(source, "table") then return {}, "meter session hidden or empty" end
    local spells = source.combatSpells
    if not readable(spells, "table") then return {}, "meter spells hidden" end
    local myName, myFullName = UnitName("player"), addon.FullPlayerName("player")
    local damage, order, hidden = {}, {}, 0
    for _, spell in ipairs(spells) do
        local details = readable(spell, "table") and spell.combatSpellDetails
        if not readable(details, "table") or not readable(details.isMob, "boolean")
            or not readable(details.isPet, "boolean") or not readable(details.unitName, "string")
            or not readable(spell.totalAmount, "number") then
            hidden = hidden + 1
        elseif not details.isMob and not details.isPet and spell.totalAmount > 0 then
            local name = details.unitName:match("^[^-]+") or details.unitName
            if name ~= "" and name ~= myFullName and (not readable(myName, "string") or name ~= myName) then
                if not damage[name] then order[#order + 1] = name end
                damage[name] = (damage[name] or 0) + spell.totalAmount
            end
        end
    end
    table.sort(order, function(a, b) return damage[a] > damage[b] end)
    local names = {}
    for i = 1, math.min(3, #order) do names[i] = order[i] end
    return names, ("meter: %d spells, %d hidden, players %s"):format(#spells, hidden,
        #names > 0 and table.concat(names, ", ") or "none"), damage
end

-- G9: Probe C_DamageMeter HealingDone mid-BG (combat + OOC) to see if enemy
-- healers are readable live without relying on secret scoreboard/cast fields.
local g9LastAt, g9Best, g9TypesProbed = 0, { combat = -1, ooc = -1 }, false
function addon.ProbeMeterHealing(enemyNames)
    if not addon.GateProbe then return end
    local now = GetTime()
    if (now - g9LastAt) < 10 then return end
    g9LastAt = now
    local mode = InCombatLockdown() and "combat" or "ooc"
    if not (C_DamageMeter and Enum.DamageMeterType) then
        if g9Best[mode] < 0 then
            g9Best[mode] = 0
            addon.GateProbe("G9_meter_healing_" .. mode, "unavailable")
        end
        return
    end
    if not g9TypesProbed then
        g9TypesProbed = true
        local tkeys = {}
        for k in pairs(Enum.DamageMeterType) do tkeys[#tkeys + 1] = tostring(k) end
        table.sort(tkeys)
        addon.GateProbe("G9_meter_types", table.concat(tkeys, ","))
    end
    local healType = Enum.DamageMeterType.HealingDone or Enum.DamageMeterType.Healing
    if not healType or not C_DamageMeter.GetCombatSessionFromType then
        if g9Best[mode] < 0 then
            g9Best[mode] = 0
            addon.GateProbe("G9_meter_healing_" .. mode, "no-api-or-type")
        end
        return
    end
    local sessName, ok, session = "Overall", false, nil
    if Enum.DamageMeterSessionType and Enum.DamageMeterSessionType.Overall ~= nil then
        ok, session = pcall(C_DamageMeter.GetCombatSessionFromType, Enum.DamageMeterSessionType.Overall, healType)
    end
    if (not ok or not readable(session, "table")) and Enum.DamageMeterSessionType and Enum.DamageMeterSessionType.Current ~= nil then
        sessName = "Current"
        ok, session = pcall(C_DamageMeter.GetCombatSessionFromType, Enum.DamageMeterSessionType.Current, healType)
    end
    if not ok then
        if g9Best[mode] < 0 then
            g9Best[mode] = 0
            addon.GateProbe("G9_meter_healing_" .. mode, "err:" .. tostring(session))
        end
        return
    end
    if not readable(session, "table") then
        if g9Best[mode] < 0 then
            g9Best[mode] = 0
            addon.GateProbe("G9_meter_healing_" .. mode, "session=" .. (issecretvalue(session) and "secret" or tostring(session)))
        end
        return
    end
    local sources = session.combatSources
    if not readable(sources, "table") then
        if g9Best[mode] < 0 then
            g9Best[mode] = 0
            addon.GateProbe("G9_meter_healing_" .. mode, "sources=" .. (issecretvalue(sources) and "secret" or tostring(sources)))
        end
        return
    end
    local total, rNames, rAmt, eSeen = #sources, 0, 0, 0
    for _, s in ipairs(sources) do
        if readable(s, "table") then
            local nm = readable(s.name, "string") and (s.name:match("^[^-]+") or s.name) or nil
            if nm and nm ~= "" then
                rNames = rNames + 1
                if enemyNames and enemyNames[nm] then eSeen = eSeen + 1 end
            end
            if readable(s.totalAmount, "number") and s.totalAmount > 0 then
                rAmt = rAmt + 1
            end
        end
    end
    local score = total * 100 + rNames * 10 + eSeen
    if score > g9Best[mode] then
        g9Best[mode] = score
        addon.GateProbe("G9_meter_healing_" .. mode,
            ("sess=%s n=%d names=%d amt=%d enemySeen=%d"):format(sessName, total, rNames, rAmt, eSeen))
    end
end

-- Minimap markers: bountied players, rares and treasures, once each.
local seenMarker, markersProbed = {}, 0
local markerTypes = Enum.VignetteType or { Normal = 0, PvPBounty = 1, Treasure = 3 }
local atlasLabels = {
    vignettekill = "rare nearby", vignettekillelite = "rare nearby",
    vignetteloot = "treasure nearby", vignettelootelite = "treasure nearby",
}
local function marker(guid)
    if not readable(guid) or seenMarker[guid] or not C_VignetteInfo then return end
    local ok, info = pcall(C_VignetteInfo.GetVignetteInfo, guid)
    if not ok or not readable(info, "table") or not readable(info.onMinimap, "boolean")
        or not info.onMinimap or not readable(info.type, "number") then return end
    local kind, name = info.type, readable(info.name, "string") and info.name or "Unknown"
    if markersProbed < 6 then
        markersProbed = markersProbed + 1
        addon.Probe(("minimap marker type %s: %s"):format(tostring(kind), name))
    end
    if issecretvalue(info.isDead) or info.isDead then return end
    local label
    if kind == markerTypes.PvPBounty then
        label = "bounty nearby"
    elseif kind == markerTypes.Treasure then
        label = "treasure nearby"
    elseif kind == markerTypes.Normal and readable(info.atlasName, "string") then
        label = atlasLabels[info.atlasName:lower()]
    end
    if not label then return end
    seenMarker[guid] = true
    local s = settings()
    if s.alarm == false then return end
    if kind == markerTypes.PvPBounty then
        show(nil, name, label, alertSound)
    elseif s.rares ~= false then
        show(nil, name, label, SOUNDKIT and SOUNDKIT.MAP_PING)
    end
end

local events = CreateFrame("Frame")
for _, event in ipairs({ "VIGNETTE_MINIMAP_UPDATED", "VIGNETTES_UPDATED" }) do
    pcall(events.RegisterEvent, events, event)
end
events:SetScript("OnEvent", function(_, event, guid, onMinimap)
    if event == "VIGNETTE_MINIMAP_UPDATED" then
        if onMinimap then marker(guid) end
    elseif C_VignetteInfo and C_VignetteInfo.GetVignettes then
        local ok, guids = pcall(C_VignetteInfo.GetVignettes)
        if ok and readable(guids, "table") then
            for _, g in ipairs(guids) do marker(g) end
        end
    end
end)
