local _, addon = ...

-- Enemy players by armor: squishy cloth green through leather and mail to
-- plate red. NPCs use Blizzard's player-relative difficulty palette.
-- Evenly spaced hues: 120 (green), 80, 40, 0 (red).
local cloth = {r = 0.25, g = 1.00, b = 0.25}
local leather = {r = 0.70, g = 1.00, b = 0.20}
local mail = {r = 1.00, g = 0.65, b = 0.15}
local plateArmor = {r = 1.00, g = 0.20, b = 0.20}
local neutral = {r = 0.70, g = 0.74, b = 0.76}
-- An enemy player whose class no source supplies.
local hostile = {r = 1.00, g = 1.00, b = 1.00}
local armor = {
    MAGE = cloth, WARLOCK = cloth, PRIEST = cloth, ROGUE = leather, DRUID = leather,
    HUNTER = mail, SHAMAN = mail, PALADIN = plateArmor, WARRIOR = plateArmor,
}

local function readableString(value)
    return not issecretvalue(value) and type(value) == "string" and value ~= ""
end

local function classColor(token)
    if not readableString(token) then return nil end
    return armor[token]
end

-- WoW hides enemy players' classes from addons, in and out of fights. Its
-- color curve turns the hidden class number into the armor color inside the
-- game, so the row is colored without the addon reading the class.
local armorById = {
    [1] = plateArmor, [2] = plateArmor, [3] = mail, [4] = leather, [5] = cloth, [6] = plateArmor,
    [7] = mail, [8] = cloth, [9] = cloth, [10] = leather, [11] = leather, [12] = leather, [13] = mail,
}
-- The first reason the curve could not color a row, written to the color log.
local classCurve, curveProblem
do
    local function colorOf(c)
        if CreateColor then return CreateColor(c.r, c.g, c.b, 1) end
        return { r = c.r, g = c.g, b = c.b, a = 1 }
    end
    local ok, result = pcall(function()
        local c = C_CurveUtil.CreateColorCurve()
        c:SetType(Enum.LuaCurveType.Step)
        for id = 1, #armorById do c:AddPoint(id, colorOf(armorById[id])) end
        return c
    end)
    if ok and result then classCurve = result else curveProblem = "curve setup failed: " .. tostring(result) end
end
-- Set if a widget refuses a hidden color; rows then fall back to white.
local hiddenColorsRefused = false

local function curveColor(unit)
    local _, _, classID = UnitClass(unit)
    if not issecretvalue(classID) then
        if type(classID) ~= "number" then
            curveProblem = curveProblem or ("class number unavailable: " .. tostring(classID))
            return nil
        end
        return armorById[classID]
    end
    if not classCurve or hiddenColorsRefused then return nil end
    -- Two ways WoW offers to read a color from a curve.
    local ok, r, g, b = pcall(function() return classCurve:EvaluateUnpacked(classID) end)
    if not ok then
        local unpackedError = r
        local okColor, color = pcall(function() return classCurve:Evaluate(classID) end)
        if okColor and not issecretvalue(color) and color then
            ok, r, g, b = pcall(function()
                if color.GetRGB then return color:GetRGB() end
                return color.r, color.g, color.b
            end)
        end
        if not ok then
            hiddenColorsRefused = true
            curveProblem = curveProblem or ("curve refused the hidden class: " .. tostring(unpackedError))
            return nil
        end
    end
    if not issecretvalue(r) and type(r) ~= "number" then
        curveProblem = curveProblem or "curve returned no color"
        return nil
    end
    return {r = r, g = g, b = b, hidden = issecretvalue(r) or issecretvalue(g) or issecretvalue(b)}
end

-- WoW hides a player's class from addons during fights. The addon reads only
-- what WoW shows: a class read from a unit before the fight colors it during
-- the fight.
local knownClass, logged = {}, {}
addon.colorLog = {}

local function stripCrossRealm(name)
    if type(name) ~= "string" then return name end
    return (name:gsub(" %(%*%)$", ""))
end

function addon.FullPlayerName(unit)
    local first, last = UnitName(unit)
    if readableString(first) and readableString(last) then
        return stripCrossRealm(first .. " " .. last)
    end
    local ok, full = pcall(GetUnitName, unit, false)
    if ok and readableString(full) then
        full = stripCrossRealm(full)
        if full:find(" ", 1, true) then return full end
    end
end

local wipeTable = wipe or function(t) for k in pairs(t) do t[k] = nil end end
local keyCache, guidCache, keyCacheAt, keyCacheOn = {}, {}, -1, false

function addon.BeginKeyCache()
    wipeTable(keyCache)
    wipeTable(guidCache)
    keyCacheAt = GetTime()
    keyCacheOn = true
end

function addon.EndKeyCache()
    keyCacheOn = false
    wipeTable(keyCache)
    wipeTable(guidCache)
end

local function unitKeys(unit)
    local useCache = keyCacheOn and keyCacheAt == GetTime() and readableString(unit)
    if useCache then
        local cached = keyCache[unit]
        if cached then return cached, guidCache[unit] or nil end
    end
    local keys = {}
    local ok, guid = pcall(UnitGUID, unit)
    local validGuid = ok and readableString(guid) and guid or nil
    if validGuid then keys[#keys+1] = validGuid end
    local full = addon.FullPlayerName(unit)
    if full then keys[#keys+1] = full end
    local okRealm, withRealm = pcall(GetUnitName, unit, true)
    if okRealm and readableString(withRealm) then
        withRealm = stripCrossRealm(withRealm)
        if withRealm ~= full then keys[#keys+1] = withRealm end
    end
    if useCache then
        keyCache[unit] = keys
        guidCache[unit] = validGuid or false
    end
    return keys, validGuid
end

local function state(value)
    if issecretvalue(value) then return "secret" end
    return tostring(value)
end

-- Battlegrounds and arenas: WoW hides every enemy player's class there, even
-- out of combat, and refuses the color curve. The scoreboard still lists each
-- player's class. It only colors rows the radar already shows; it never adds
-- one. Rebuilt per instance, so nothing carries over into the open world.
local scoreByKey, scoreByFirst, healerByKey = {}, {}, {}
-- How many scoreboard rows gave a spec name and a healing number, for the log.
local scoreSpecs, scoreHealing = 0, 0
local inPvpInstance = false

-- Healer specs, by the name the scoreboard shows. WoW's class data gives each
-- spec's role in the client's language; English names are the fallback.
local englishHealers = {Restoration = true, Holy = true, Discipline = true, Mistweaver = true, Preservation = true}
local specRoles = {}
local function healerSpec(token, spec)
    if not readableString(spec) or not readableString(token) then return false end
    local key = token .. "|" .. spec
    if specRoles[key] == nil then
        local found = englishHealers[spec] == true
        pcall(function()
            for classID = 1, GetNumClasses() do
                local _, classToken = GetClassInfo(classID)
                if classToken == token then
                    for i = 1, GetNumSpecializationsForClassID(classID) do
                        local _, name, _, _, role = GetSpecializationInfoForClassID(classID, i)
                        if name == spec then found = role == "HEALER" end
                    end
                end
            end
        end)
        specRoles[key] = found
    end
    return specRoles[key]
end

local function count(value)
    if not issecretvalue(value) and type(value) == "number" then return value end
end

-- GetBattlefieldScore returns name first; the class token is one of the rest,
-- followed by damage and healing done. A spec name may be a later text value.
local function scoreRow(ok, name, ...)
    if not ok then return end
    local token, at, healer
    for k = 1, select("#", ...) do
        local value = select(k, ...)
        if not token and classColor(value) then token, at = value, k end
    end
    if not token then return end
    for k = 1, select("#", ...) do
        if healerSpec(token, select(k, ...)) then healer = true end
    end
    return name, token, healer, count((select(at + 1, ...))), count((select(at + 2, ...)))
end

-- Once per match, what the scoreboard offers: field names and kinds only.
local scoreProbed = false
local function probeScore(info, ...)
    if scoreProbed then return end
    scoreProbed = true
    local parts = {}
    if type(info) == "table" then
        for key, value in pairs(info) do
            local kind = issecretvalue(value) and "secret" or type(value)
            if not issecretvalue(value) and (key == "talentSpec" or key == "roleAssigned") then
                kind = kind .. "=" .. tostring(value)
            end
            parts[#parts + 1] = tostring(key) .. ":" .. kind
        end
        table.sort(parts)
    else
        for k = 1, select("#", ...) do
            local value = select(k, ...)
            parts[#parts + 1] = issecretvalue(value) and "secret" or type(value)
        end
    end
    addon.Probe("scoreboard row: " .. (#parts > 0 and table.concat(parts, " ") or "empty"))
    if type(info) == "table" and not issecretvalue(info.stats) and type(info.stats) == "table" then
        local sp = {}
        for idx, st in ipairs(info.stats) do
            if not issecretvalue(st) and type(st) == "table" then
                local nm = not issecretvalue(st.name) and tostring(st.name) or "secret"
                local pv = issecretvalue(st.pvpStatValue) and "secret" or type(st.pvpStatValue)
                sp[#sp + 1] = ("%d:%s(%s)"):format(idx, nm, pv)
            end
        end
        local statLine = #sp > 0 and table.concat(sp, ", ") or "empty"
        addon.Probe("scoreboard stats: " .. statLine)
        if addon.GateProbe then addon.GateProbe("G4_scoreboard_stats", statLine) end
    end
end

-- Healers: the listed spec where WoW gives one, else the numbers. Someone
-- whose healing is at least one and a half times their damage, and at least
-- a quarter of the match's top healing, is healing for their team.
local function learnScoreboard()
    if not GetNumBattlefieldScores then return end
    local okCount, total = pcall(GetNumBattlefieldScores)
    if not okCount or issecretvalue(total) or type(total) ~= "number" or total < 1 then return end
    local rows, topHealing, specs = {}, 0, 0
    for i = 1, total do
        local r = {}
        if C_PvP and C_PvP.GetScoreInfo then
            local ok, info = pcall(C_PvP.GetScoreInfo, i)
            if ok and not issecretvalue(info) and type(info) == "table" then
                probeScore(info)
                r.name, r.guid, r.token = info.name, info.guid, info.classToken
                r.damage, r.healing = count(info.damageDone), count(info.healingDone)
                if readableString(info.talentSpec) then specs = specs + 1 end
                r.spec = healerSpec(r.token, info.talentSpec)
            end
        end
        if not classColor(r.token) and GetBattlefieldScore then
            local results = {pcall(GetBattlefieldScore, i)}
            if results[1] then probeScore(nil, unpack(results, 2)) end
            r.name, r.token, r.spec, r.damage, r.healing = scoreRow(unpack(results))
        end
        if classColor(r.token) then
            rows[#rows + 1] = r
            if r.healing and r.healing > topHealing then topHealing = r.healing end
        end
    end
    local byKey, byFirst, healers = {}, {}, {}
    for _, r in ipairs(rows) do
        local token, name, guid = r.token, r.name, r.guid
        local healer = r.spec or (r.healing and r.healing > 0 and r.healing >= 1.5 * (r.damage or 0)
            and r.healing >= topHealing / 4) or false
        if readableString(guid) then
            byKey[guid] = token
            if healer then healers[guid] = true end
        end
        if addon.GateProbeSet then
            if issecretvalue(name) then
                addon.GateProbeSet("G7_name_forms", "board=secret")
            elseif type(name) == "string" and name ~= "" then
                local hasSpace = name:find(" ", 1, true) ~= nil
                local hasDash = name:find("-", 1, true) ~= nil
                local bKind = (hasSpace and hasDash) and "spacedash"
                    or (hasDash and "dash")
                    or (hasSpace and "space")
                    or "word"
                addon.GateProbeSet("G7_name_forms", "board=" .. bKind)
            end
        end
        if readableString(name) then
            local bare = name:match("^[^-]+") or name
            byKey[name], byKey[bare] = token, token
            if healer then healers[name], healers[bare] = true, true end
            -- A first name identifies a player only when nobody else in
            -- the match with that first name has a different class.
            local first = bare:match("^%S+")
            if first then
                if byFirst[first] == nil then byFirst[first] = token
                elseif byFirst[first] ~= token then byFirst[first] = false end
            end
        end
    end
    if next(byKey) then
        scoreByKey, scoreByFirst, healerByKey, scoreSpecs = byKey, byFirst, healers, specs
        scoreHealing = 0
        for _, r in ipairs(rows) do
            if r.healing then scoreHealing = scoreHealing + 1 end
        end
        if addon.GateProbe then
            local g4b = ("specRows=%d/%d healRows=%d/%d"):format(specs, #rows, scoreHealing, #rows)
            if addon._lastG4b ~= g4b then
                addon._lastG4b = g4b
                addon.GateProbe("G4b_scoreboard_spec", g4b)
            end
        end
    end
end

-- Is this group member a healer? WoW's group role first, else the spec the
-- battleground scoreboard lists. Returns where the answer came from.
-- S1 + B1/B5/B13/B14: Heal-Cast Time Enemy Healer Engine + BG Power Disqualification.
-- Tracks decaying heal-cast seconds per enemy player (h = h * 0.5^((now-t)/30) + dt,
-- dt uses elapsed gap when <= 0.6s, else 0.25s). Active at h >= 4s, sticky for match at h >= 8s.
-- Bear/Cat Druids (Rage/Energy) are disqualified unless actively heal-casting.
local bgNonHealers, bgPowerProbed = {}, {}
local healScore, healLastAt, healSampleAt, healSticky, healPeak = {}, {}, {}, {}, {}
local g6MaxH, g6Sticky, g6StickyVsBoard, g6Displaced, g6LastWrite = 0, 0, 0, 0, 0
local g6GapHits, g6GapOk, g6Dirty, g6Seeded = 0, 0, false, false
local g6PersistedMaxH, g6PersistedSticky, g6PersistedStickyVsBoard, g6PersistedDisplaced = 0, 0, 0, 0
local g6PersistedGapHits, g6PersistedGapOk = 0, 0
local healerCapableClass = {
    PRIEST = true, PALADIN = true, SHAMAN = true, DRUID = true,
}
function addon.IsHealerCapableClass(unit)
    local token = unit and addon.KnownClass(unit)
    return readableString(token) and healerCapableClass[token] == true or false
end
local nonHealerPower = {
    [1] = true, -- Rage (Bear Form)
    [3] = true, -- Energy (Cat Form)
}

local function seedG6()
    if g6Seeded then return end
    g6Seeded = true
    local existing = addon.gateLog and addon.gateLog.G6_heal_engine
    if type(existing) ~= "string" then return end
    local mh = tonumber(existing:match("maxH=([%d%.]+)"))
    local st = tonumber(existing:match("sticky=(%d+)"))
    local sb = tonumber(existing:match("stickyVsBoard=(%d+)"))
    local dp = tonumber(existing:match("displaced=(%d+)"))
    local gh, go = existing:match("gap=(%d+)/(%d+)")
    if mh and mh > g6PersistedMaxH then g6PersistedMaxH = mh end
    if st and st > g6PersistedSticky then g6PersistedSticky = st end
    if sb and sb > g6PersistedStickyVsBoard then g6PersistedStickyVsBoard = sb end
    if dp and dp > g6PersistedDisplaced then g6PersistedDisplaced = dp end
    gh, go = tonumber(gh), tonumber(go)
    if gh and go then
        g6PersistedGapHits, g6PersistedGapOk = gh, go
    end
end

local function flushG6(now, force)
    if not addon.GateProbe then return end
    seedG6()
    if not force and (now - g6LastWrite) < 1 then
        g6Dirty = true
        return
    end
    g6Dirty = false
    g6LastWrite = now
    local outMaxH = math.max(g6PersistedMaxH, g6MaxH)
    local outSticky = math.max(g6PersistedSticky, g6Sticky)
    local outStickyVsBoard = math.max(g6PersistedStickyVsBoard, g6StickyVsBoard)
    local outDisplaced = math.max(g6PersistedDisplaced, g6Displaced)
    local outGapHits, outGapOk = g6PersistedGapHits, g6PersistedGapOk
    if (g6GapHits + g6GapOk) > (g6PersistedGapHits + g6PersistedGapOk) then
        outGapHits, outGapOk = g6GapHits, g6GapOk
    end
    if outMaxH == 0 and outSticky == 0 and outStickyVsBoard == 0 and outDisplaced == 0
        and outGapHits == 0 and outGapOk == 0 then
        return
    end
    g6PersistedMaxH, g6PersistedSticky = outMaxH, outSticky
    g6PersistedStickyVsBoard, g6PersistedDisplaced = outStickyVsBoard, outDisplaced
    g6PersistedGapHits, g6PersistedGapOk = outGapHits, outGapOk
    addon.GateProbe("G6_heal_engine", ("maxH=%.1f sticky=%d stickyVsBoard=%d displaced=%d gap=%d/%d"):format(
        outMaxH, outSticky, outStickyVsBoard, outDisplaced, outGapHits, outGapOk))
end

function addon.NoteHealDisplaced()
    g6Displaced = g6Displaced + 1
    flushG6(GetTime(), true)
end

function addon.ResetBGHealers()
    if g6Dirty then flushG6(GetTime(), true) end
    bgNonHealers, bgPowerProbed = {}, {}
    healScore, healLastAt, healSampleAt, healSticky, healPeak = {}, {}, {}, {}, {}
    g6MaxH, g6Sticky, g6StickyVsBoard, g6Displaced = 0, 0, 0, 0
    g6GapHits, g6GapOk, g6LastWrite, g6Dirty = 0, 0, 0, false
end

local function currentHealScore(key, now)
    local h = healScore[key]
    if not h then return 0 end
    local prev = healLastAt[key] or now
    local decayed = h * (0.5 ^ (math.max(0, now - prev) / 30))
    if decayed < 0.5 and now - (healSampleAt[key] or 0) > 5 then
        healScore[key], healLastAt[key], healSampleAt[key] = nil, nil, nil
        return 0
    end
    healScore[key], healLastAt[key] = decayed, now
    return decayed
end

-- Called ONLY when ClassifyCast returns "heal" on a healer-capable player.
function addon.ObserveHealCast(unit)
    if not unit then return end
    local token = addon.KnownClass(unit)
    if not readableString(token) or not healerCapableClass[token] then return end
    local keys = unitKeys(unit)
    if #keys == 0 then return end
    local now = GetTime()
    local wasSticky, onBoard = false, false
    for _, k in ipairs(keys) do
        if healSticky[k] then wasSticky = true end
        if healerByKey[k] then onBoard = true end
    end
    local becameSticky, maxUnitH, gapCounted = false, 0, false
    local changed = false
    for _, k in ipairs(keys) do
        local prevSample = healSampleAt[k]
        local gap = prevSample and (now - prevSample)
        if gap ~= nil and not gapCounted then
            gapCounted = true
            if gap > 0.6 then g6GapHits = g6GapHits + 1 else g6GapOk = g6GapOk + 1 end
            changed = true
        end
        local dt = (gap == nil or gap > 0.6) and 0.25 or math.max(0, gap)
        local h = currentHealScore(k, now) + dt
        healScore[k], healLastAt[k], healSampleAt[k] = h, now, now
        if h > (healPeak[k] or 0) then healPeak[k] = h end
        if h > maxUnitH then maxUnitH = h end
        if inPvpInstance and h >= 8 then
            healSticky[k] = true
            becameSticky = true
        end
        if h >= 4 then bgNonHealers[k] = nil end
    end
    if maxUnitH > g6MaxH then g6MaxH = maxUnitH; changed = true end
    if becameSticky and not wasSticky then
        g6Sticky = g6Sticky + 1
        if onBoard then g6StickyVsBoard = g6StickyVsBoard + 1 end
        changed = true
    end
    if changed then flushG6(now, false) end
end

function addon.ObserveUnitPower(unit)
    if not inPvpInstance or not unit then return end
    local token = addon.KnownClass(unit)
    if not readableString(token) then return end
    local okP, pType = pcall(UnitPowerType, unit)
    if not okP or issecretvalue(pType) or type(pType) ~= "number" then return end

    local pKey = token .. ":" .. tostring(pType)
    if not bgPowerProbed[pKey] then
        bgPowerProbed[pKey] = true
        local okM, maxM = pcall(UnitPowerMax, unit, 0)
        local mStr = (not okM) and "refused" or (issecretvalue(maxM) and "secret" or tostring(maxM))
        local verdict = nonHealerPower[pType] and "disqualified" or (healerCapableClass[token] and "mana-capable" or "dps-only")
        if addon.GateProbe then
            addon.GateProbe("G1_power_" .. pKey, ("%s type=%d manaMax=%s verdict=%s (combat=%s)"):format(
                token, pType, mStr, verdict, tostring(InCombatLockdown())))
        end
    end

    if not healerCapableClass[token] then return end
    if nonHealerPower[pType] then
        local keys = unitKeys(unit)
        for _, k in ipairs(keys) do
            bgNonHealers[k] = true
        end
    elseif pType == 0 and next(bgNonHealers) then
        local keys = unitKeys(unit)
        for _, k in ipairs(keys) do
            bgNonHealers[k] = nil
        end
    end
end

function addon.HealerSource(unit)
    local keys = unitKeys(unit)
    local now = GetTime()
    local healActive = false
    for _, key in ipairs(keys) do
        if currentHealScore(key, now) >= 4 then
            healActive = true
            break
        end
    end
    if next(healerByKey) then
        for _, key in ipairs(keys) do
            if healerByKey[key] then return "scoreboard" end
        end
    end
    if inPvpInstance and not healActive then
        for _, key in ipairs(keys) do
            if bgNonHealers[key] then return nil end
        end
    end
    if healActive then return "healtime" end
    if inPvpInstance then
        for _, key in ipairs(keys) do
            if healSticky[key] then return "healtime" end
        end
    end
    local ok, role = pcall(UnitGroupRolesAssigned, unit)
    if ok and readableString(role) and role == "HEALER" then return "role" end
end

function addon.IsEnemyHealer(unit)
    local src = unit and addon.HealerSource(unit)
    return src == "scoreboard" or src == "healtime" or src == "role"
end

function addon.IsBoardHealerName(name)
    if not readableString(name) then return false end
    local bare = name:match("^[^-]+") or name
    return healerByKey[name] == true or healerByKey[bare] == true
end

function addon.EnemyHealerPeak(name)
    if not readableString(name) then return 0 end
    local bare = name:match("^[^-]+") or name
    return math.max(healPeak[name] or 0, healPeak[bare] or 0)
end

-- Shared secret-safe player check: never uses scoreByFirst or empty tables,
-- and never overrides a readable false from UnitIsPlayer.
function addon.IsKnownPlayer(unit)
    if not unit then return false end
    local ok, isPlayer = pcall(UnitIsPlayer, unit)
    if ok and not issecretvalue(isPlayer) then return isPlayer == true end
    local keys, guid = unitKeys(unit)
    if guid and guid:match("^Player%-") then return true end
    for _, key in ipairs(keys) do
        if knownClass[key] or scoreByKey[key] then return true end
    end
    return false
end

function addon.IsHealerName(name)
    if not readableString(name) then return false end
    local bare = name:match("^[^-]+") or name
    if healerByKey[name] == true or healerByKey[bare] == true then return true end
    if inPvpInstance and not bgNonHealers[name] and not bgNonHealers[bare] then
        return healSticky[name] == true or healSticky[bare] == true
    end
    return false
end

function addon.OnScoreboardName(name)
    if not readableString(name) or not next(scoreByKey) then return true end
    local bare = name:match("^[^-]+") or name
    return scoreByKey[name] ~= nil or scoreByKey[bare] ~= nil
end

function addon.HasScoreboard()
    return next(scoreByKey) ~= nil
end

function addon.ScoreboardHasName(name)
    if not readableString(name) or not next(scoreByKey) then return false end
    local bare = name:match("^[^-]+") or name
    return scoreByKey[name] ~= nil or scoreByKey[bare] ~= nil
end

function addon.ScoreboardSpecs() return scoreSpecs, scoreHealing end

local function scoreboardClass(unit, keys)
    if not next(scoreByKey) then return nil end
    for _, key in ipairs(keys) do
        if scoreByKey[key] then return scoreByKey[key] end
    end
    local first = UnitName(unit)
    if readableString(first) then
        first = first:match("^%S+")
        if first and scoreByFirst[first] then return scoreByFirst[first] end
    end
end

local function requestScores()
    if inPvpInstance and RequestBattlefieldScoreData then pcall(RequestBattlefieldScoreData) end
end

local scoreEvents = CreateFrame("Frame")
scoreEvents:RegisterEvent("PLAYER_ENTERING_WORLD")
pcall(scoreEvents.RegisterEvent, scoreEvents, "UPDATE_BATTLEFIELD_SCORE")
scoreEvents:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_ENTERING_WORLD" then
        local kind = IsInInstance and select(2, IsInInstance())
        inPvpInstance = readableString(kind) and (kind == "pvp" or kind == "arena") or false
        scoreByKey, scoreByFirst, healerByKey, scoreSpecs, scoreHealing = {}, {}, {}, 0, 0
        scoreProbed = false
        requestScores()
    elseif inPvpInstance then
        pcall(learnScoreboard)
    end
end)
-- Players join and leave mid-match: refresh the roster every 15 seconds.
if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(15, requestScores) end

-- The class WoW shows, else one read earlier from the same GUID or full
-- name, else the scoreboard inside a battleground or arena.
local function observedClass(unit, keys, classFile)
    if classColor(classFile) then return classFile, "class", true end
    for _, key in ipairs(keys) do
        if knownClass[key] then return knownClass[key], "known identity" end
    end
    local token = scoreboardClass(unit, keys)
    if token then return token, "scoreboard" end
end

local function resolvePlayerColor(unit, keys, classFile)
    local token, source, readable = observedClass(unit, keys, classFile)
    if token then
        -- Only a class read from the unit itself is remembered.
        if readable then
            for _, key in ipairs(keys) do knownClass[key] = token end
        end
        return armor[token], source
    end
    local color = curveColor(unit)
    if color then return color, color.hidden and "curve (hidden class)" or "class ID" end
    return hostile, "white (class unknown)"
end

local function note(unit, keys, isPlayer, classFile, source)
    local log = addon.colorLog
    if curveProblem and not logged["(curve problem)"] then
        logged["(curve problem)"] = true
        log[#log+1] = date("%H:%M:%S") .. " " .. curveProblem
    end
    local key = keys[#keys] or unit
    if logged[key] == source then return end
    logged[key] = source
    log[#log+1] = ("%s %s player=%s class=%s combat=%s color=%s"):format(
        date("%H:%M:%S"), keys[#keys] or "(name hidden)", state(isPlayer), state(classFile),
        tostring(InCombatLockdown()), source)
    while #log > 60 do table.remove(log, 1) end
end

local function tint(unit, classFile, player)
    if not unit then return neutral end
    local isPlayer = UnitIsPlayer(unit)
    if player or issecretvalue(isPlayer) then
        local keys, guid = unitKeys(unit)
        -- A readable player GUID (or a cached exact identity) can also
        -- identify a player when the unit's player flag is unavailable.
        local identified = player or (guid and guid:match("^Player%-"))
        if not identified then
            for _, key in ipairs(keys) do
                if knownClass[key] or scoreByKey[key] then identified = true; break end
            end
        end
        if identified then
            local color, source = resolvePlayerColor(unit, keys, classFile)
            note(unit, keys, isPlayer, classFile, source)
            return color
        end
    end
    local ok, difficulty = pcall(C_PlayerInfo.GetContentDifficultyCreatureForPlayer, unit)
    if ok and not issecretvalue(difficulty) and difficulty ~= nil then
        return DifficultyUtil.GetDifficultyColor(difficulty)
    end
    return neutral
end

-- Armor helpers for sorting, the summary line and alerts.
local rankOf = { MAGE = 1, WARLOCK = 1, PRIEST = 1, ROGUE = 2, DRUID = 2, HUNTER = 3, SHAMAN = 3, PALADIN = 4, WARRIOR = 4 }
local byRank = { cloth, leather, mail, plateArmor, hostile }

function addon.ArmorColor(token) return classColor(token) end
function addon.ArmorRank(token) return readableString(token) and rankOf[token] or nil end
function addon.RankColor(rank) return byRank[rank] or hostile end

-- An enemy player's armor color for alerts; may be a hidden (secret) color.
function addon.PlayerColor(unit)
    local _, classFile = UnitClass(unit)
    local color = resolvePlayerColor(unit, unitKeys(unit), classFile)
    return color
end

-- A player's class as WoW shows it now, as read before the fight, or from
-- the scoreboard inside a battleground or arena.
function addon.KnownClass(unit)
    local keys = unitKeys(unit)
    local _, classFile = UnitClass(unit)
    if classColor(classFile) then
        for _, key in ipairs(keys) do knownClass[key] = classFile end
        return classFile
    end
    for _, key in ipairs(keys) do
        if knownClass[key] then return knownClass[key] end
    end
    return scoreboardClass(unit, keys)
end

-- In battlegrounds the class is the word worth hearing ("Rogue on you");
-- elsewhere the voice uses the first name.
-- Localized class name anywhere (open world and PvP instances).
function addon.ClassLabel(unit)
    if not unit then return nil end
    local token = addon.KnownClass(unit)
    local names = LOCALIZED_CLASS_NAMES_MALE
    local word = readableString(token) and type(names) == "table" and names[token]
    return readableString(word) and word or nil
end

function addon.ClassWord(unit)
    if not inPvpInstance or not unit then return nil end
    return addon.ClassLabel(unit)
end

-- Visual helpers shared by the window, world markers and alerts. Everything is
-- drawn from WoW's plain white texture, so no file can be missing.
local WHITE = "Interface\\Buttons\\WHITE8X8"

-- Two-color gradient where the client supports it, a flat color otherwise.
local function gradient(tex, orientation, r1, g1, b1, a1, r2, g2, b2, a2)
    tex:SetTexture(WHITE)
    if CreateColor and tex.SetGradient and pcall(tex.SetGradient, tex, orientation,
        CreateColor(r1, g1, b1, a1), CreateColor(r2, g2, b2, a2)) then
        return
    end
    tex:SetColorTexture(r1, g1, b1, math.max(a1, a2))
end
addon.Gradient = gradient

-- A looping alpha pulse on a frame or texture.
local function pulse(region, from, to, seconds)
    local group = region:CreateAnimationGroup()
    group:SetLooping("BOUNCE")
    local a = group:CreateAnimation("Alpha")
    a:SetFromAlpha(from)
    a:SetToAlpha(to)
    a:SetDuration(seconds)
    a:SetSmoothing("IN_OUT")
    return group
end
addon.Pulse = pulse

-- Secret-safe alpha painting: lets WoW drive a widget's alpha directly from
-- a hidden boolean without the addon ever reading it. Uses its own refusal
-- flag so it never trips hiddenColorsRefused.
local secretAlphaRefusedFrame, secretAlphaRefusedText = false, false
local secretAlphaProbedFrame, secretAlphaProbedText = false, false
function addon.PaintIf(region, raw, alphaTrue, alphaFalse)
    if not region or (not issecretvalue(raw) and raw == nil)
        or type(region.SetAlphaFromBoolean) ~= "function" then
        return false
    end
    local isText = region.GetObjectType and region:GetObjectType() == "FontString"
    if (isText and secretAlphaRefusedText) or (not isText and secretAlphaRefusedFrame) then
        return false
    end
    local ok = pcall(region.SetAlphaFromBoolean, region, raw, alphaTrue or 1, alphaFalse or 0)
    if isText then
        if not secretAlphaProbedText then
            secretAlphaProbedText = true
            addon.Probe(("secret alpha (text): %s (combat=%s)"):format(
                ok and "accepted" or "refused", tostring(InCombatLockdown())))
        end
        if not ok then secretAlphaRefusedText = true; return false end
    else
        if not secretAlphaProbedFrame then
            secretAlphaProbedFrame = true
            addon.Probe(("secret alpha (frame): %s (combat=%s)"):format(
                ok and "accepted" or "refused", tostring(InCombatLockdown())))
        end
        if not ok then secretAlphaRefusedFrame = true; return false end
    end
    return true
end

function addon.SecretAlphaState()
    local f = secretAlphaRefusedFrame and "refused" or (secretAlphaProbedFrame and "ok" or "?")
    local t = secretAlphaRefusedText and "refused" or (secretAlphaProbedText and "ok" or "?")
    return ("frame=%s/text=%s"):format(f, t)
end

-- World plate numbers: each listed enemy's row number above its nameplate.
local canvas = CreateFrame("Frame", nil, UIParent)
canvas:SetAllPoints(UIParent)
canvas:SetFrameStrata("HIGH")
canvas:EnableMouse(false)
local markers, markerPool = {}, {}

local function newMarker()
    local m = CreateFrame("Frame", nil, canvas)
    m:SetSize(52, 22)
    m:EnableMouse(false)
    -- Soft multi-layer radial aura anchored around the mob's nameplate (no box borders).
    local aura = CreateFrame("Frame", nil, canvas)
    aura:SetSize(170, 78)
    aura:EnableMouse(false)
    aura:Hide()
    aura.rings = {}
    local ringSpecs = {
        { w = 170, h = 78, a = 0.11 },
        { w = 136, h = 60, a = 0.16 },
        { w = 104, h = 44, a = 0.22 },
        { w = 74,  h = 30, a = 0.28 },
    }
    for idx, sp in ipairs(ringSpecs) do
        local tex = aura:CreateTexture(nil, "BACKGROUND", nil, idx - 1)
        tex:SetPoint("CENTER")
        tex:SetSize(sp.w, sp.h)
        tex:SetColorTexture(1, 1, 1, sp.a)
        tex:SetBlendMode("ADD")
        if aura.CreateMaskTexture then
            local mask = aura:CreateMaskTexture()
            mask:SetPoint("CENTER")
            mask:SetSize(sp.w, sp.h)
            if not pcall(mask.SetTexture, mask, "Interface\\CHARACTERFRAME\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE") then
                pcall(mask.SetTexture, mask, "Interface\\CHARACTERFRAME\\TempPortraitAlphaMask")
            end
            tex:AddMaskTexture(mask)
        end
        aura.rings[idx] = { tex = tex, a = sp.a }
    end
    m.aura = aura
    -- Solid colored pill behind the #NN overhead badge.
    m.pillBorder = m:CreateTexture(nil, "BACKGROUND")
    m.pillBorder:SetAllPoints()
    m.pillBorder:SetColorTexture(0, 0, 0, 0.9)
    m.pillBorder:Hide()
    m.pill = m:CreateTexture(nil, "BORDER")
    m.pill:SetPoint("TOPLEFT", 2, -2)
    m.pill:SetPoint("BOTTOMRIGHT", -2, 2)
    m.pill:SetColorTexture(1, 1, 1, 0.95)
    m.pill:Hide()
    m.text = m:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    m.text:SetPoint("CENTER")
    local font, size = m.text:GetFont()
    if font then m.text:SetFont(font, size, "OUTLINE") end
    m.text:SetShadowOffset(1, -1)
    m.team = m:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    m.team:SetPoint("BOTTOM", m.text, "TOP")
    m.team:SetShadowOffset(1, -1)
    m.cue = m:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    m.cue:SetPoint("LEFT", m.text, "RIGHT", 3, 0)
    local cfont, csize = m.cue:GetFont()
    if cfont then m.cue:SetFont(cfont, csize, "OUTLINE") end
    m.cue:SetShadowOffset(1, -1)
    m.you = m:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    m.you:SetPoint("RIGHT", m.text, "LEFT", -3, 0)
    if cfont then m.you:SetFont(cfont, csize, "OUTLINE") end
    m.you:SetShadowOffset(1, -1)
    m.you:SetText("|cffff3830YOU|r")
    m.you:Hide()
    m.kick = m:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    m.kick:SetPoint("BOTTOM", m.team, "TOP", 0, 1)
    if cfont then m.kick:SetFont(cfont, csize, "OUTLINE") end
    m.kick:SetShadowOffset(1, -1)
    m.kick:SetText("|cffffb830KICK|r")
    m.kick:Hide()
    m.castYou = m:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    m.castYou:SetPoint("LEFT", m.kick, "RIGHT", 3, 0)
    if cfont then m.castYou:SetFont(cfont, csize, "OUTLINE") end
    m.castYou:SetShadowOffset(1, -1)
    m.castYou:SetText("|cffff3830!!YOU|r")
    m.castYou:Hide()
    return m
end

-- Hover lock-on: while the mouse is over a row, that enemy's nameplate gets
-- targeting brackets that snap in and pulse, a radar ping rippling outward
-- and a bouncing arrow, so you can see which enemy the row is.
local lockColor = { 1, 0.88, 0.25 }
local lock = CreateFrame("Frame", nil, canvas)
lock:EnableMouse(false)
lock:Hide()

local function glowBar(parent, alpha)
    local t = parent:CreateTexture(nil, "OVERLAY")
    t:SetColorTexture(lockColor[1], lockColor[2], lockColor[3], alpha or 1)
    t:SetBlendMode("ADD")
    return t
end

local function outline(parent, thickness, alpha)
    local top, bottom, left, right = glowBar(parent, alpha), glowBar(parent, alpha), glowBar(parent, alpha), glowBar(parent, alpha)
    top:SetPoint("TOPLEFT"); top:SetPoint("TOPRIGHT"); top:SetHeight(thickness)
    bottom:SetPoint("BOTTOMLEFT"); bottom:SetPoint("BOTTOMRIGHT"); bottom:SetHeight(thickness)
    left:SetPoint("TOPLEFT"); left:SetPoint("BOTTOMLEFT"); left:SetWidth(thickness)
    right:SetPoint("TOPRIGHT"); right:SetPoint("BOTTOMRIGHT"); right:SetWidth(thickness)
end

-- Corner brackets over a faint fill.
local brackets = CreateFrame("Frame", nil, lock)
brackets:SetAllPoints()
for _, corner in ipairs({ "TOPLEFT", "TOPRIGHT", "BOTTOMLEFT", "BOTTOMRIGHT" }) do
    local across, down = glowBar(brackets), glowBar(brackets)
    across:SetSize(16, 3)
    across:SetPoint(corner)
    down:SetSize(3, 16)
    down:SetPoint(corner)
end
local fill = brackets:CreateTexture(nil, "BACKGROUND")
fill:SetPoint("TOPLEFT", 3, -3)
fill:SetPoint("BOTTOMRIGHT", -3, 3)
fill:SetColorTexture(lockColor[1], lockColor[2], lockColor[3], 0.10)
fill:SetBlendMode("ADD")
local bracketPulse = pulse(brackets, 1, 0.45, 0.45)

-- Snap-in: the brackets start wide and close in on the plate.
local snap = lock:CreateAnimationGroup()
local snapScale = snap:CreateAnimation("Scale")
if snapScale.SetScaleFrom then
    snapScale:SetScaleFrom(1.8, 1.8)
    snapScale:SetScaleTo(1, 1)
end
snapScale:SetDuration(0.18)
snapScale:SetSmoothing("OUT")
local snapFade = snap:CreateAnimation("Alpha")
snapFade:SetFromAlpha(0)
snapFade:SetToAlpha(1)
snapFade:SetDuration(0.12)

-- Radar ping: a thin outline that grows and fades, again and again.
local ping = CreateFrame("Frame", nil, lock)
ping:SetAllPoints()
outline(ping, 1, 0.9)
local ripple = ping:CreateAnimationGroup()
ripple:SetLooping("REPEAT")
local grow = ripple:CreateAnimation("Scale")
if grow.SetScaleFrom then
    grow:SetScaleFrom(1, 1)
    grow:SetScaleTo(2, 2)
end
grow:SetDuration(0.9)
local vanish = ripple:CreateAnimation("Alpha")
vanish:SetFromAlpha(0.9)
vanish:SetToAlpha(0)
vanish:SetDuration(0.9)

-- Bouncing arrow above the plate.
local arrow = lock:CreateTexture(nil, "OVERLAY")
arrow:SetTexture("Interface\\Buttons\\UI-MicroStream-Yellow")
arrow:SetSize(42, 42)
arrow:SetPoint("BOTTOM", lock, "TOP", 0, 24)
local bounce = arrow:CreateAnimationGroup()
bounce:SetLooping("BOUNCE")
local move = bounce:CreateAnimation("Translation")
move:SetOffset(0, -12)
move:SetDuration(0.32)
move:SetSmoothing("IN_OUT")

local lockToken
local function stopLock()
    snap:Stop(); bracketPulse:Stop(); ripple:Stop(); bounce:Stop()
    pcall(lock.Hide, lock)
end

-- Show the lock-on on token's nameplate, or hide it (nil). Anchoring is
-- guarded: a nameplate may refuse it. The "Hovering a row" option picks the
-- full effect, brackets only, or nothing.
function addon.HighlightPlate(token)
    lockToken = token
    stopLock()
    local effect = addon.Get("hoverFx")
    if not token or effect == "off" then return end
    local plate = C_NamePlate.GetNamePlateForUnit(token)
    if not plate or plate:IsForbidden() then return end
    plate = plate.UnitFrame or plate
    pcall(lock.ClearAllPoints, lock)
    if pcall(lock.SetPoint, lock, "TOPLEFT", plate, "TOPLEFT", -8, 8)
        and pcall(lock.SetPoint, lock, "BOTTOMRIGHT", plate, "BOTTOMRIGHT", 8, -8) then
        local quiet = addon.InPvpInstance()
        local full = effect ~= "simple" and not quiet
        ping:SetShown(full)
        arrow:SetShown(full)
        pcall(lock.Show, lock)
        if not quiet then snap:Play(); bracketPulse:Play() end
        if full then ripple:Play(); bounce:Play() end
    end
end

local function releaseMarker(token)
    local m = markers[token]
    if not m then return end
    markers[token] = nil
    m.plate, m.probed = nil, nil
    if m.aura then pcall(m.aura.Hide, m.aura); pcall(m.aura.ClearAllPoints, m.aura) end
    if m.pill then m.pill:Hide() end
    if m.pillBorder then m.pillBorder:Hide() end
    if m.you then m.you:SetAlpha(1); m.you:Hide() end
    if m.kick then m.kick:SetAlpha(1); m.kick:Hide() end
    if m.castYou then m.castYou:SetAlpha(1); m.castYou:Hide() end
    pcall(m.Hide, m)
    pcall(m.ClearAllPoints, m)
    markerPool[#markerPool + 1] = m
end

function addon.UnmarkPlate(token)
    if token == lockToken then addon.HighlightPlate(nil) end
    releaseMarker(token)
end

-- Probe: for the first few plates each session, log what WoW lets the addon
-- read about a plate on screen: our marker's screen position (direction from
-- your view), the plate's scale (distance) and alpha (line of sight).
local platesProbed = 0
local function readout(frame, method)
    local ok, a, b = pcall(frame[method], frame)
    if not ok then return "refused" end
    local function one(v)
        if issecretvalue(v) then return "hidden" end
        if type(v) == "number" then return ("%.2f"):format(v) end
        return tostring(v)
    end
    return b ~= nil and (one(a) .. "," .. one(b)) or one(a)
end
local function probePlate(token, plate, m)
    if platesProbed >= 8 or m.probed or not addon.Probe then return end
    m.probed = true
    platesProbed = platesProbed + 1
    addon.Probe(("plate %s: markerCenter=%s plateScale=%s plateEffScale=%s plateAlpha=%s plateEffAlpha=%s"):format(
        token, readout(m, "GetCenter"), readout(plate, "GetScale"), readout(plate, "GetEffectiveScale"),
        readout(plate, "GetAlpha"), readout(plate, "GetEffectiveAlpha")))
end

-- Anchoring is guarded: a nameplate may refuse it.
function addon.MarkPlate(token, label, color, isTarget, hovered, team, cue, badges)
    -- Numbers switched off: drop the marker but keep any hover lock-on.
    if not addon.Get("plateNumbers") then
        releaseMarker(token)
        return
    end
    local plate = C_NamePlate.GetNamePlateForUnit(token)
    if plate and plate:IsForbidden() then plate = nil end
    if not plate then
        addon.UnmarkPlate(token)
        return
    end
    plate = plate.UnitFrame or plate
    local m = markers[token]
    if not m then
        m = table.remove(markerPool) or newMarker()
        markers[token] = m
    end
    if m.plate ~= plate then
        m.plate, m.probed = plate, nil
        pcall(m.Hide, m)
        pcall(m.ClearAllPoints, m)
        if pcall(m.SetPoint, m, "BOTTOM", plate, "TOP", 0, 2) then pcall(m.Show, m) end
    else
        -- Anchored since the last refresh, so WoW has placed it on screen.
        probePlate(token, plate, m)
    end
    color = color or neutral
    m.text:SetText(label or "")
    m.team:SetText(team or "")
    m.cue:SetText(cue or "")
    local r, g, b = color.r, color.g, color.b
    if color.isPack and m.pill and m.pillBorder then
        m.pill:SetColorTexture(r, g, b, 0.96)
        if isTarget then
            m.pillBorder:SetColorTexture(1, 0.86, 0.18, 1)
        else
            m.pillBorder:SetColorTexture(0, 0, 0, 0.92)
        end
        m.pillBorder:Show()
        m.pill:Show()
        local lum = 0.299 * r + 0.587 * g + 0.114 * b
        if lum > 0.55 then
            m.text:SetTextColor(0.05, 0.05, 0.05)
        else
            m.text:SetTextColor(1, 1, 1)
        end
        if m.aura then
            pcall(m.aura.ClearAllPoints, m.aura)
            if pcall(m.aura.SetPoint, m.aura, "CENTER", plate, "CENTER", 0, 0) then
                local boost = isTarget and 1.35 or 1.0
                for _, ring in ipairs(m.aura.rings) do
                    ring.tex:SetColorTexture(r, g, b, math.min(0.65, ring.a * boost))
                end
                pcall(m.aura.Show, m.aura)
            end
        end
    else
        if m.aura then pcall(m.aura.Hide, m.aura) end
        if m.pill then m.pill:Hide() end
        if m.pillBorder then m.pillBorder:Hide() end
        if isTarget then r, g, b = 1, 0.82, 0.22 end
        if not pcall(m.text.SetTextColor, m.text, r, g, b) then m.text:SetTextColor(1, 1, 1) end
    end
    if m.you then
        if badges and badges.youRawSet and addon.PaintIf(m.you, badges.youRaw, 1, 0) then
            m.you:Show()
        else
            m.you:SetAlpha(1)
            m.you:Hide()
        end
    end
    if m.kick then
        if badges and badges.kickReady then
            if badges.kickNotIntSecret and addon.PaintIf(m.kick, badges.kickNotIntRaw, 0, 1) then
                m.kick:Show()
            elseif not badges.kickNotIntSecret then
                m.kick:SetAlpha(1)
                m.kick:Show()
            else
                m.kick:SetAlpha(1)
                m.kick:Hide()
            end
        else
            m.kick:SetAlpha(1)
            m.kick:Hide()
        end
    end
    if m.castYou then
        if badges and badges.castYouOn then
            m.castYou:SetAlpha(1)
            m.castYou:Show()
        elseif badges and badges.castYouSecret and addon.PaintIf(m.castYou, badges.castYouRaw, 1, 0) then
            m.castYou:Show()
        else
            m.castYou:SetAlpha(1)
            m.castYou:Hide()
        end
    end
    pcall(m.SetScale, m, hovered and not addon.InPvpInstance() and 1.6 or (isTarget and 1.15 or 0.8))
end

-- Remove markers for every token not in keep (nil keeps none).
function addon.UnmarkOthers(keep)
    for token in pairs(markers) do
        if not (keep and keep[token]) then addon.UnmarkPlate(token) end
    end
end

-- WoW's nameplates show enemy player names white in every style but Legacy,
-- though their names over their heads are red. Paint them red after WoW
-- names a plate. No WoW setting changes, so without the addon names are as
-- before.
local function redName(frame)
    if not addon.Get("redPlateNames") then return end
    local unit = frame.unit
    if not readableString(unit) or not unit:match("^nameplate%d+$") then return end
    if frame:IsForbidden() or not frame.name then return end
    local player, enemy = UnitIsPlayer(unit), UnitIsEnemy("player", unit)
    if issecretvalue(player) or issecretvalue(enemy) then return end
    if player and enemy then frame.name:SetVertexColor(1, 0, 0) end
end

local namesHooked = false
local function hookNames()
    if namesHooked or not (hooksecurefunc and CompactUnitFrame_UpdateName) then return end
    namesHooked = true
    hooksecurefunc("CompactUnitFrame_UpdateName", function(frame) pcall(redName, frame) end)
end
hookNames()
if not namesHooked then
    local loader = CreateFrame("Frame")
    loader:RegisterEvent("PLAYER_LOGIN")
    loader:SetScript("OnEvent", function(self, event)
        self:UnregisterEvent(event)
        hookNames()
    end)
end

-- Turning the option on recolors plates already on screen; turning it off
-- shows as WoW renames each plate.
function addon.RecolorPlateNames()
    if not (C_NamePlate and C_NamePlate.GetNamePlates) then return end
    local ok, plates = pcall(C_NamePlate.GetNamePlates)
    if not ok or type(plates) ~= "table" then return end
    for _, plate in ipairs(plates) do
        if plate and not plate:IsForbidden() and plate.UnitFrame then pcall(redName, plate.UnitFrame) end
    end
end

-- Rows are dark glass: a vertical gradient, an armor-colored edge on the
-- left, and an armor-colored glow across the row on hover. A hidden (secret)
-- color goes straight to the widgets with no math on it.
local function applyColor(row, r, g, b, emphasis, hidden)
    if hidden then
        local base = emphasis and 0.10 or 0.06
        gradient(row.surface, "VERTICAL", base * 0.6, base * 0.75, base * 0.8, 0.94, base, base + 0.02, base + 0.03, 0.94)
        row.health:SetStatusBarColor(r, g, b)
        row.glow:SetColorTexture(r, g, b, 0.22)
    else
        local isPack = row.color and row.color.isPack
        local wash = isPack and (emphasis and 0.44 or 0.30) or (emphasis and 0.10 or 0)
        gradient(row.surface, "VERTICAL",
            0.035 + r*wash, 0.045 + g*wash, 0.05 + b*wash, 0.96,
            0.075 + r*wash, 0.095 + g*wash, 0.105 + b*wash, 0.96)
        row.health:SetStatusBarColor(r*0.92, g*0.92, b*0.92)
        gradient(row.glow, "HORIZONTAL", r, g, b, 0.45, r, g, b, 0)
    end
    row.armorEdge:SetColorTexture(r, g, b, 1)
    local isPack = row.color and row.color.isPack
    if row.isCurrent then
        if isPack then
            gradient(row.surface, "VERTICAL",
                0.18 + r*0.38, 0.12 + g*0.38, 0.04 + b*0.38, 1,
                0.28 + r*0.44, 0.18 + g*0.44, 0.06 + b*0.44, 1)
            row.cast:SetStatusBarColor(0.45, 0.22, 0.055)
            row.key:SetTextColor(r, g, b)
            row.name:SetTextColor(1, 1, 1)
            row.identity:SetTextColor(1, 0.92, 0.72)
            return
        end
        gradient(row.surface, "VERTICAL", 0.30, 0.15, 0.025, 1, 0.43, 0.23, 0.035, 1)
        row.cast:SetStatusBarColor(0.45, 0.22, 0.055)
        r, g, b = 1, 1, 1
    else
        row.cast:SetStatusBarColor(0.85, 0.45, 0.12)
    end
    row.key:SetTextColor(r, g, b)
    row.name:SetTextColor(r, g, b)
    row.identity:SetTextColor(r, g, b)
end

-- Hover: the glow pulses. Your target: a steady glow. Otherwise none.
local function showGlow(row)
    if row.isCurrent then
        row.glowPulse:Stop()
        row.glow:Hide()
    elseif row.hovered then
        row.glow:SetAlpha(1)
        row.glow:Show()
        if addon.InPvpInstance() then row.glowPulse:Stop() else row.glowPulse:Play() end
    elseif row.selected then
        row.glowPulse:Stop()
        row.glow:SetAlpha(0.55)
        row.glow:Show()
    else
        row.glowPulse:Stop()
        row.glow:Hide()
    end
end

local function style(row)
    local c = row.color
    if not c then return end
    local emphasis = row.selected or row.hovered
    if c.hidden then
        if not pcall(applyColor, row, c.r, c.g, c.b, emphasis, true) then
            if not hiddenColorsRefused then
                local log = addon.colorLog
                log[#log+1] = date("%H:%M:%S") .. " WoW refused hidden colors; rows fall back to white"
            end
            hiddenColorsRefused = true
            row.color = hostile
            applyColor(row, hostile.r, hostile.g, hostile.b, emphasis, false)
        end
    else
        applyColor(row, c.r, c.g, c.b, emphasis, false)
    end
    showGlow(row)
end

-- The row's number, its glowing edge and hover glow, and the hover lock-on.
local hoveredRow
function addon.CreateLink(row)
    row.key = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    row.key:SetPoint("TOPLEFT", 7, -5)
    row.key:SetWidth(23)
    row.key:SetJustifyH("CENTER")
    row.key:SetShadowColor(0, 0, 0, 1)
    row.key:SetShadowOffset(1, -1)
    row.armorEdge = row:CreateTexture(nil, "ARTWORK")
    row.armorEdge:SetPoint("TOPLEFT", row.surface, "TOPLEFT", 2, 0)
    row.armorEdge:SetPoint("BOTTOMLEFT", row.surface, "BOTTOMLEFT", 2, 0)
    row.armorEdge:SetWidth(3)
    row.armorEdge:SetColorTexture(0.3, 0.35, 0.36, 1)
    row.glow = row:CreateTexture(nil, "BORDER")
    row.glow:SetAllPoints()
    row.glow:SetBlendMode("ADD")
    row.glow:Hide()
    row.glowPulse = pulse(row.glow, 1, 0.35, 0.55)
    row.sheen = row:CreateTexture(nil, "BORDER")
    row.sheen:SetPoint("TOPLEFT", 3, 0)
    row.sheen:SetPoint("TOPRIGHT")
    row.sheen:SetHeight(1)
    row.sheen:SetColorTexture(1, 1, 1, 0.08)
    row:SetScript("OnEnter", function(self)
        if not self.shownUnit or not self:IsVisible() then return end
        hoveredRow = self
        self.hovered = true
        style(self)
        addon.HighlightPlate(self.plateToken)
    end)
    row:SetScript("OnLeave", function(self)
        self.hovered = false
        style(self)
        if hoveredRow == self then
            hoveredRow = nil
            addon.HighlightPlate(nil)
        end
    end)
end

-- Forget a row's contact so its next paint starts fresh.
function addon.ClearLink(row)
    if hoveredRow == row then
        hoveredRow = nil
        addon.HighlightPlate(nil)
    end
    row.glowPulse:Stop()
    row.glow:Hide()
    row.hovered, row.shownUnit, row.plateToken, row.color = false, nil, nil, nil
end

-- HSV gradient color codification for same-name mob packs (packSize >= 2).
-- Each mob name hashes to a high-contrast base hue (avoiding red aggro clashes),
-- and each copy (1..N, ordered stably by #NN id) steps clearly in Hue, Saturation,
-- and Value so identical mobs are unmistakable at a glance on both rows and plates.
local packBaseHues = { 185, 48, 128, 282, 332, 212 }
local packColorCache = {}

local function hsvToRgb(h, s, v)
    h = h % 360
    local c = v * s
    local x = c * (1 - math.abs(((h / 60) % 2) - 1))
    local m = v - c
    local r, g, b
    if h < 60 then r, g, b = c, x, 0
    elseif h < 120 then r, g, b = x, c, 0
    elseif h < 180 then r, g, b = 0, c, x
    elseif h < 240 then r, g, b = 0, x, c
    elseif h < 300 then r, g, b = x, 0, c
    else r, g, b = c, 0, x end
    return r + m, g + m, b + m
end

-- Fixed 6-step HSV ramp (never divides by pack total, so a mob's color NEVER
-- changes when other copies enter or leave nameplate range).
local packSteps = {
    { dh = 0,  s = 0.52, v = 1.00 },
    { dh = 18, s = 0.72, v = 0.94 },
    { dh = 36, s = 0.88, v = 0.86 },
    { dh = 54, s = 0.95, v = 0.74 },
    { dh = 72, s = 0.82, v = 0.62 },
    { dh = 90, s = 0.96, v = 0.52 },
}

function addon.PackGradientColor(name, slot)
    if not readableString(name) or not slot then return nil end
    local stepIdx = ((slot - 1) % #packSteps) + 1
    local cacheKey = name .. "|" .. stepIdx
    local cached = packColorCache[cacheKey]
    if cached then return cached end
    local hash = 0
    for i = 1, #name do
        hash = (hash * 31 + name:byte(i)) % 997
    end
    local baseHue = packBaseHues[(hash % #packBaseHues) + 1]
    local st = packSteps[stepIdx]
    local r, g, b = hsvToRgb((baseHue + st.dh) % 360, st.s, st.v)
    local col = { r = r, g = g, b = b, isPack = true }
    packColorCache[cacheKey] = col
    return col
end

-- Color a row for its contact and set its number.
function addon.PaintLink(row, unit, plateToken, classFile, player, selected, tag, current, packColor)
    local color = packColor or tint(unit, classFile, player)
    selected = selected == true
    local repaint = row.color ~= color or row.selected ~= selected or row.player ~= player
        or row.plateToken ~= plateToken or row.isCurrent ~= current
    if row.tag ~= tag then
        row.tag = tag
        row.key:SetText(tag)
    end
    -- The list re-sorts while you hover; the highlight follows the row's enemy.
    if row.hovered and row.plateToken ~= plateToken then addon.HighlightPlate(plateToken) end
    row.plateToken = plateToken
    row.color, row.selected, row.player = color, selected, player
    row.isCurrent = current
    if repaint then style(row) end
end
