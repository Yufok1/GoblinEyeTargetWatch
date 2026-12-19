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

-- The banner: a warm black band fading out at both ends, accent lines in
-- the enemy's armor color, the name in Noir & Gold's Cinzel and the detail
-- in Spectral italic, a zoom-in when it appears and a fade when it goes.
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
addon.Noir.PaintGradient(bandLeft, "HORIZONTAL", addon.Noir.color.ink, 0, addon.Noir.color.ink, 0.9)
addon.Noir.PaintGradient(bandRight, "HORIZONTAL", addon.Noir.color.ink, 0.9, addon.Noir.color.ink, 0)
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

local noir = addon.Noir
local nameText = banner:CreateFontString(nil, "OVERLAY", noir.font.banner)
nameText:SetPoint("TOP", banner, "TOP", 0, -8)
nameText:SetShadowOffset(2, -2)
local classText = banner:CreateFontString(nil, "OVERLAY", noir.font.banner)
classText:SetPoint("LEFT", nameText, "RIGHT", 10, 0)
classText:SetShadowOffset(2, -2)
local detailText = banner:CreateFontString(nil, "OVERLAY", noir.font.bannerDetail)
detailText:SetPoint("TOP", nameText, "BOTTOM", 0, -3)
noir.Paint(detailText, "SetTextColor", noir.color.goldBright)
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
    -- Cinzel for Latin-1 names, Spectral for any other (and hidden ones).
    nameText:SetFontObject(noir.NameFont(name, "banner"))
    nameText:SetShadowOffset(2, -2)
    nameText:SetText(name)
    paint(nameText, color)
    classText:SetText("")
    if unit then
        local className = (addon.ClassLabel and addon.ClassLabel(unit)) or UnitClass(unit)
        classText:SetFontObject(noir.NameFont(className, "banner"))
        classText:SetShadowOffset(2, -2)
        pcall(classText.SetText, classText, className)
        paint(classText, color)
    end
    detailText:SetText(detail or "")
    -- Accent lines in the enemy's armor color; the look's accent for markers.
    local accent = noir.color.goldBright
    local accentColor = unit and color or { r = accent[1], g = accent[2], b = accent[3] }
    for _, t in ipairs(accents) do
        if not pcall(t.SetVertexColor, t, accentColor.r, accentColor.g, accentColor.b, 0.95) then
            t:SetVertexColor(1, 0.82, 0.22, 0.95)
        end
    end
    fadeOut:Stop()
    banner:Show()
    pop:Play()
    C_Timer.After(2.6, function() if run == mine then fadeOut:Play() end end)
    if PlaySound and sound and addon.Get("alertSound") then
        pcall(PlaySound, sound, "Master")
        -- Calls shown with speech off skip their own sound right after this one.
        addon.lastAlertSoundAt = GetTime()
    end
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
    return settings.alarm == false or addon.InPveInstance() or (addon.InPvpInstance() and not addon.Get("pvpAlerts"))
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
    if addon.InPveInstance() then return end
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
                    if p.unit and addon.Emanate and addon.Emanate.Call then addon.Emanate.Call("arrive", p.unit) end
                elseif not InCombatLockdown() then
                    local cls = p.unit and addon.ClassLabel and addon.ClassLabel(p.unit)
                    addon.VoiceEvent((cls or "Enemy") .. " nearby", 3.05)
                    if p.unit and addon.Emanate and addon.Emanate.Call then addon.Emanate.Call("arrive", p.unit) end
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
    if first.behind then parts[#parts + 1] = "off-screen" end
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
    if addon.InPveInstance() then return end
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

local seenMarker, trackedRares, markersProbed = {}, {}, 0

function addon.ResetAlertState()
    lastSeen, waveSeen, arrivals, wave = {}, {}, {}, nil
    matchNemesis, seenMarker, trackedRares = {}, {}, {}
end

-- A living enemy player close by whose nameplate dropped: likely stealth.
-- Spoken only when that enemy had you targeted in the last five seconds.
function addon.AlarmVanished(settings, name, upper, wasOnYou)
    if addon.InPveInstance() or settings.alarm == false or not addon.Get("vanish") then return end
    if wasOnYou then addon.VoiceEvent(firstName(name) .. " vanished", 3.4) end
    if playerAlertsMuted(settings) then return end
    show(nil, name, upper and ("vanished within %g yd"):format(upper) or "vanished nearby",
        wasOnYou and bannerSound() or alertSound)
end

function addon.GrudgeCount(settings, name)
    local g = name and settings.grudges and settings.grudges[name]
    return g and g.count
end

local GRUDGE_CAP = 200

-- Keep a name list at its cap by dropping the entry seen longest ago.
local function trimOldest(list, cap)
    local n, oldestKey, oldestAt = 0, nil, nil
    for k, v in pairs(list) do
        n = n + 1
        local t = (type(v) == "table" and tonumber(v.last)) or 0
        if not oldestAt or t < oldestAt then oldestKey, oldestAt = k, t end
    end
    if n > cap and oldestKey then list[oldestKey] = nil end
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
            trimOldest(settings.grudges, GRUDGE_CAP)
            print(("Goblin Eye: %s recorded at your death (%d total)."):format(name, g.count))
        end
    end
end

-- Creatures that killed you, kept apart from the player grudge list.
function addon.RecordMobGrudge(settings, name)
    if not readable(name, "string") or name == "" then return end
    settings.mobGrudges = settings.mobGrudges or {}
    local g = settings.mobGrudges[name] or { count = 0 }
    g.count, g.last = (g.count or 0) + 1, time()
    settings.mobGrudges[name] = g
    trimOldest(settings.mobGrudges, GRUDGE_CAP)
end

-- A name on the player grudge list that WoW shows as a creature moves to the
-- creature list (entries recorded before 0.58.0 could hold creatures).
function addon.MoveGrudgeToMobs(settings, name)
    local g = name and settings.grudges and settings.grudges[name]
    if not g then return end
    settings.grudges[name] = nil
    settings.mobGrudges = settings.mobGrudges or {}
    local m = settings.mobGrudges[name] or { count = 0 }
    m.count = (m.count or 0) + (g.count or 0)
    m.last = math.max(tonumber(m.last) or 0, tonumber(g.last) or 0)
    settings.mobGrudges[name] = m
    trimOldest(settings.mobGrudges, GRUDGE_CAP)
end

-- On load: names already on the creature list leave the player list, and
-- the player list is held to its cap.
function addon.CleanGrudges(settings)
    if type(settings.grudges) ~= "table" then return end
    if type(settings.mobGrudges) == "table" then
        for name in pairs(settings.mobGrudges) do
            if settings.grudges[name] then addon.MoveGrudgeToMobs(settings, name) end
        end
    end
    local n = 0
    for _ in pairs(settings.grudges) do n = n + 1 end
    while n > GRUDGE_CAP do
        trimOldest(settings.grudges, 0)
        n = n - 1
    end
end

-- After a death: the players whose damage you took in that fight, most
-- damage first, from WoW's own damage meter. Returns names, a note on what
-- the meter gave (for the probe log), each name's damage, which names are
-- creatures, each name's spells ({name, amount}) where the meter names them,
-- and the killing blow ({name, spell, overkill, pet}) when the meter shows
-- it. WoW Forever's own death recap has no events, but the meter gives
-- each spell's overkill, and only the hit that kills you has any.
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
    -- The fields of a meter spell entry, for the log: the recap's hover
    -- names each source's spells only if one of them is a readable spellID.
    pcall(function()
        local first = spells[1]
        if not readable(first, "table") then return end
        local fields = {}
        for key, value in pairs(first) do
            fields[#fields + 1] = tostring(key) .. ":" .. (issecretvalue(value) and "secret" or type(value))
        end
        table.sort(fields)
        addon.Probe("meter spell fields: " .. table.concat(fields, " "))
    end)
    local myName, myFullName = UnitName("player"), addon.FullPlayerName("player")
    local damage, order, hidden, mobs, spellsBy, named = {}, {}, 0, {}, {}, 0
    local blows, deadly = {}, 0
    local function spellName(id)
        if not (readable(id, "number") and C_Spell and C_Spell.GetSpellName) then return nil end
        local okName, name = pcall(C_Spell.GetSpellName, id)
        return okName and readable(name, "string") and name ~= "" and name or nil
    end
    for _, spell in ipairs(spells) do
        local details = readable(spell, "table") and spell.combatSpellDetails
        -- The killing blow: any spell with overkill, whoever cast it.
        if readable(spell, "table") then
            if readable(spell.isDeadly, "boolean") and spell.isDeadly then deadly = deadly + 1 end
            local over = spell.overkillAmount
            if readable(over, "number") and over > 0 then
                local who = readable(details, "table") and readable(details.unitName, "string") and details.unitName ~= ""
                    and details.unitName or (readable(spell.creatureName, "string") and spell.creatureName ~= "" and spell.creatureName)
                blows[#blows + 1] = {
                    name = who and (who:match("^[^-]+") or who) or nil, spellID = spell.spellID, overkill = over,
                    deadly = readable(spell.isDeadly, "boolean") and spell.isDeadly or false,
                    pet = readable(details, "table") and readable(details.isPet, "boolean") and details.isPet or false,
                }
            end
        end
        if not readable(details, "table") or not readable(details.isMob, "boolean")
            or not readable(details.isPet, "boolean") or not readable(details.unitName, "string")
            or not readable(spell.totalAmount, "number") then
            hidden = hidden + 1
        elseif (not details.isMob or not addon.InPvpInstance()) and not details.isPet and spell.totalAmount > 0 then
            local name = details.unitName:match("^[^-]+") or details.unitName
            if name ~= "" and name ~= myFullName and (not readable(myName, "string") or name ~= myName) then
                if not damage[name] then order[#order + 1] = name end
                damage[name] = (damage[name] or 0) + spell.totalAmount
                -- Creatures show in the recap but never on the player grudge list.
                if details.isMob then mobs[name] = true end
                -- For the recap's hover: which of their spells hit you, and how hard.
                local known = spellName(spell.spellID)
                if known then
                    local list = spellsBy[name] or {}
                    spellsBy[name] = list
                    list[#list + 1] = { name = known, amount = spell.totalAmount }
                    named = named + 1
                end
            end
        end
    end
    table.sort(order, function(a, b) return damage[a] > damage[b] end)
    local names = {}
    for i = 1, math.min(3, #order) do names[i] = order[i] end
    -- One spell with overkill is the blow; with more (two deaths in one
    -- session), only a single one marked deadly settles it.
    local blow = #blows == 1 and blows[1] or nil
    if #blows > 1 then
        for _, b in ipairs(blows) do
            if b.deadly then
                if blow then blow = nil break end
                blow = b
            end
        end
    end
    local killer = blow and blow.name and {
        name = blow.name, spell = spellName(blow.spellID), overkill = blow.overkill, pet = blow.pet, fromMeter = true,
    } or nil
    local said = killer and (killer.name .. (killer.spell and (" · " .. killer.spell) or "") .. (" (overkill %d%s)")
        :format(killer.overkill, killer.pet and ", pet" or "")) or "none"
    return names, ("meter: %d spells, %d hidden, %d named, sources %s; %d with overkill, %d deadly, blow %s"):format(
        #spells, hidden, named, #names > 0 and table.concat(names, ", ") or "none", #blows, deadly, said),
        damage, mobs, spellsBy, killer
end


-- Minimap markers: bountied players, rares and treasures, once each.
local markerTypes = Enum.VignetteType or { Normal = 0, PvPBounty = 1, Treasure = 3 }
local atlasLabels = {
    vignettekill = "rare nearby", vignettekillelite = "rare nearby",
    vignetteloot = "treasure nearby", vignettelootelite = "treasure nearby",
}
local function marker(guid)
    if not readable(guid) or not C_VignetteInfo then return end
    local ok, info = pcall(C_VignetteInfo.GetVignetteInfo, guid)
    if not ok or not readable(info, "table") then return end
    -- Check if a previously tracked Rare just died ("Rare down" quiet caption).
    if trackedRares[guid] then
        if not issecretvalue(info.isDead) and info.isDead == true then
            local rName = trackedRares[guid]
            trackedRares[guid] = nil
            if addon.ShowCaption then
                addon.ShowCaption("Rare down (" .. rName .. ")", "caution")
            end
        end
        return
    end
    if seenMarker[guid] or not readable(info.onMinimap, "boolean")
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
    if label == "rare nearby" then trackedRares[guid] = name end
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
