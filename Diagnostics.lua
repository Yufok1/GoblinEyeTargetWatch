local addonName, addon = ...

-- Small logs saved with the settings and written on /reload or logout:
-- nameplate arrivals, this addon's errors and blocked actions, and what WoW
-- gives the newer features (minimap markers, damage meter).
local plates, errors = {}, {}
addon.probeLog = {}
addon.gateLog = {}

local function text(value)
    if issecretvalue and issecretvalue(value) then return "<secret>" end
    return tostring(value)
end

local function push(log, line, cap)
    log[#log + 1] = line
    while #log > cap do table.remove(log, 1) end
end

-- Probe and error lines are kept across reloads (dated, newest last), so a
-- battleground's answers survive a /reload afterwards.
local PROBE_CAP, ERROR_CAP = 80, 20
local function stamp() return date("%m-%d %H:%M:%S ") end
local function bodyOf(entry)
    if type(entry) ~= "string" then return "" end
    return (entry:gsub("^%d%d%-%d%d ", ""):gsub("^%d%d:%d%d:%d%d ", ""))
end

-- A repeated probe moves to the end instead of filling the log with copies.
local function pushUnique(log, line, cap)
    local body = bodyOf(line)
    for i = #log, 1, -1 do
        if bodyOf(log[i]) == body then table.remove(log, i) end
    end
    push(log, line, cap)
end

function addon.Probe(line)
    pushUnique(addon.probeLog, stamp() .. line, PROBE_CAP)
end

-- Older lines first, then this session's, trimmed to the cap.
local function seed(live, saved, cap)
    if type(saved) ~= "table" or saved == live then return end
    local merged = {}
    for _, entry in ipairs(saved) do
        if type(entry) == "string" then merged[#merged + 1] = entry end
    end
    for _, entry in ipairs(live) do merged[#merged + 1] = entry end
    while #merged > cap do table.remove(merged, 1) end
    for i = #live, 1, -1 do live[i] = nil end
    for i, entry in ipairs(merged) do live[i] = entry end
end

-- Shared addon version getter (F10): resolved lazily via pcall, fallback "?".
local cachedVersion
function addon.AddonVersion()
    if cachedVersion then return cachedVersion end
    if C_AddOns and C_AddOns.GetAddOnMetadata then
        local ok, v = pcall(C_AddOns.GetAddOnMetadata, addonName, "Version")
        if ok and type(v) == "string" and v ~= "" then
            cachedVersion = v
            return cachedVersion
        end
    end
    return "?"
end

-- Pinned overwrite-by-key gate log (never evicted by the 40-line probeLog FIFO).
-- Value format (F10): "MM-DD HH:MM:SS v<ver> <payload>".
function addon.GateProbe(key, value)
    if type(key) ~= "string" then return end
    addon.gateLog[key] = date("%m-%d %H:%M:%S ") .. "v" .. addon.AddonVersion() .. " " .. text(value)
end

-- Union-set gate probe (F9/F12): seeds from persisted gateLog[key] on first touch,
-- merges new signatures, sorts deterministically, and writes only on new sig.
local gateSets = {}
function addon.GateProbeSet(key, sig)
    if type(key) ~= "string" or type(sig) ~= "string" or sig == "" then return end
    local set = gateSets[key]
    if not set then
        set = {}
        gateSets[key] = set
        local existing = addon.gateLog[key]
        if type(existing) == "string" then
            local body = existing:match("^%S+ %S+ v%S+ (.*)$")
            if body then
                for item in (body .. " | "):gmatch("(.-) | ") do
                    if item ~= "" then set[item] = true end
                end
            end
        end
    end
    if set[sig] then return end
    set[sig] = true
    local list = {}
    for k in pairs(set) do list[#list + 1] = k end
    table.sort(list)
    addon.GateProbe(key, table.concat(list, " | "))
end

-- The tracker keys each vote by the lifetime of a nameplate contact. Reusing
-- a nameplate token or a radar slot cannot transfer votes to a new enemy.
local focusCounts, pendingFocus, teamFocus = {}, nil, nil
local focusNames, teamLines = {}, {}
local nextSample, lastLine, lastWritten = 0, nil, 0
-- Team focus log: at most this many lines, written only when something you
-- would act on changes.
local FOCUS_CAP = 300

-- Some clients answer UnitIsUnit between two different unit tokens (a
-- teammate's target and an enemy plate) with a plain false even for the same
-- player. Count how often a readable name finds a pair that UnitIsUnit missed;
-- after a few such misses with no unit match at all, stop the pairwise loops
-- until the next loading screen.
local UNIT_MISS_LIMIT = 5
local unitHits, unitMisses, unitCompareOff = 0, 0, false

-- Healer watch: two or more enemy players targeting one allied healer. WoW's
-- group role, the battleground scoreboard, or the teammate's own habit of
-- keeping teammates targeted names the healers; no setup. A call needs two
-- samples in a row and ends after two samples without it.
local pressure, pendingHealer, healerMisses = nil, nil, 0
-- Per teammate name: samples with a target, and how many of those targeted a
-- teammate. Halved at 60 so the share follows recent play.
local targetHabits = {}
-- Per enemy contact: the first name of the teammate it targets.
local enemyTargets = {}
local nearAllies

function addon.ResetTeamFocus()
    addon.ResetTargetVoice()
    focusCounts, pendingFocus, teamFocus = {}, nil, nil
    focusNames, teamLines = {}, {}
    nextSample, lastLine, lastWritten = 0, nil, 0
    pressure, pendingHealer, healerMisses = nil, nil, 0
    targetHabits, enemyTargets, nearAllies = {}, {}, nil
    unitHits, unitMisses, unitCompareOff = 0, 0, false
end

-- False once this instance has shown that UnitIsUnit cannot match a
-- teammate's or enemy's target to another unit token.
function addon.UnitCompareWorks() return not unitCompareOff end

local function noteUnitMatch(method)
    if method == "unit" then unitHits = unitHits + 1 end
end

local function noteNameMatch()
    if unitCompareOff then return end
    unitMisses = unitMisses + 1
    if unitHits == 0 and unitMisses >= UNIT_MISS_LIMIT then
        unitCompareOff = true
        addon.Probe(("unit compare off: %d name matches UnitIsUnit missed (%s)"):format(
            unitMisses, addon.InPvpInstance() and "battleground" or "world"))
    end
end

local function probeBool(fn, ...)
    local ok, value = pcall(fn, ...)
    if not ok or issecretvalue(value) then return nil end
    return value and true or false
end

local function readableString(fn, ...)
    local ok, value = pcall(fn, ...)
    if ok and not issecretvalue(value) and type(value) == "string" and value ~= "" then return value end
end

local function groupUnits()
    local raid = probeBool(IsInRaid) == true
    local ok, members = pcall(GetNumGroupMembers)
    local size = raid and (ok and not issecretvalue(members) and type(members) == "number" and members or 0) or 4
    return raid, raid and "raid" or "party", size
end

-- Once per kind of answer and place, note what WoW reveals, for the probe log.
local probed = {}
local function probeOnce(what, outcome)
    local where = addon.InPvpInstance() and "battleground" or "world"
    local key = what .. outcome .. where
    if probed[key] then return end
    probed[key] = true
    addon.Probe(("%s: %s (%s)"):format(what, outcome, where))
end

addon.ProbeOnce = probeOnce

local function answer(fn, ...)
    if type(fn) ~= "function" then return "unavailable" end
    local ok, value = pcall(fn, ...)
    if not ok then return "refused" end
    if issecretvalue(value) then return "hidden" end
    return "readable"
end

-- As answer, with the value of a readable yes/no.
local function yesNo(fn, ...)
    if type(fn) ~= "function" then return "unavailable" end
    local ok, value = pcall(fn, ...)
    if not ok then return "refused" end
    if issecretvalue(value) then return "hidden" end
    return value and "readable, yes seen" or "readable, no"
end

-- Probe: can the addon see who a mob is attacking? Mob calls ("off pet",
-- "add on you") wait for this answer in the log.
local function probeMobs(mobs)
    local fight = InCombatLockdown() and " in combat" or ""
    local pet = probeBool(UnitExists, "pet")
    for _, c in ipairs(mobs) do
        probeOnce("mob target vs you" .. fight, yesNo(UnitIsUnit, c.targetToken, "player"))
        if pet then probeOnce("mob target vs pet" .. fight, yesNo(UnitIsUnit, c.targetToken, "pet")) end
    end
    if mobs[1] then
        probeOnce("mob rank", answer(UnitClassification, mobs[1].plate))
        probeOnce("mob health", answer(UnitHealth, mobs[1].plate))
    end
end

local function habitHealer(name)
    local h = name and targetHabits[name]
    return h and h.targeted >= 15 and h.friendly / h.targeted >= 0.55
end

local function unitIndex()
    return {all = {}, byGuid = {}, unknown = {}}
end

local function indexUnit(index, entry, unit)
    index.all[#index.all + 1] = entry
    local guid = readableString(UnitGUID, unit)
    if guid then
        index.byGuid[guid] = entry
    else
        index.unknown[#index.unknown + 1] = entry
    end
    return guid
end

local function matchUnit(index, target, guid)
    if guid and index.byGuid[guid] then return index.byGuid[guid], "ID" end
    local restricted = false
    if unitCompareOff then return nil, nil, false end
    for _, entry in ipairs(guid and index.unknown or index.all) do
        local same = probeBool(UnitIsUnit, target, entry.plate or entry.unit)
        if same then return entry, "unit" end
        if same == nil then restricted = true end
    end
    return nil, nil, restricted
end

local function bareName(name)
    return name and (name:match("^[^-]+") or name)
end

local function sampleFocus(member, enemies, byName, guidOf, names, roster)
    if member.restricted then return "self check restricted" end
    local target = member.target
    local observed = probeBool(UnitExists, target)
    if observed == nil then return "target restricted" end
    if not observed then return "no visible target" end
    local guid = readableString(UnitGUID, target)
    local match, method, restricted = matchUnit(enemies, target, guid)
    noteUnitMatch(method)
    local name = member.targetName
    local named = name and byName[name]
    if not match and named and not (guid and guidOf[named])
        and probeBool(UnitIsPlayer, target) and probeBool(UnitCanAttack, "player", target) then
        match, method = named, "name"
        noteNameMatch()
    end
    if not match then
        if name and roster and roster[bareName(name)] then return "ally (" .. name .. ")" end
        local reason = restricted and "match restricted" or "outside visible enemy rows"
        return reason .. " (" .. (name or "name unavailable") .. ")"
    end
    local list = names[match.key] or {}
    list[#list + 1] = member.name or ("Group member " .. member.position)
    names[match.key] = list
    return "#" .. match.key.label .. " via " .. method
end

-- Sample each roster token once and share its observations between the focus,
-- healer, and range readouts. Readable target GUIDs avoid pairwise unit checks.
local function sampleGroup(enemies, byName, guidOf, nameOf)
    local raid, prefix, size = groupUnits()
    local members, roster, allies = {}, {}, unitIndex()
    allies.byName = {}
    local mine = nameOf("player")
    if mine then roster[mine] = true end
    for i = 1, size do
        local ally = prefix .. i
        local exists = probeBool(UnitExists, ally)
        if exists == nil then
            members[#members + 1] = {unit = ally}
        elseif exists then
            local self = raid and probeBool(UnitIsUnit, ally, "player")
            if self ~= true then
                local name = nameOf(ally)
                local member = {unit = ally, name = name, position = i, restricted = self == nil and raid}
                members[#members + 1] = member
                if not member.restricted then
                    member.target = ally .. "target"
                    member.targetName = readableString(GetUnitName, member.target, true)
                    member.guid = indexUnit(allies, member, ally)
                    if name then
                        roster[name] = true
                        -- A name shared by two teammates identifies neither.
                        if allies.byName[name] == nil then allies.byName[name] = member
                        else allies.byName[name] = false end
                    end
                end
            end
        end
    end
    local candidates = enemies.all
    if candidates[1] then probeOnce("enemy power type", answer(UnitPowerType, candidates[1].plate)) end
    if allies.all[1] then probeOnce("teammate range", answer(UnitInRange, allies.all[1].unit)) end
    local healers, best, near, rangeKnown = {}, nil, 0, true
    local assignments, names = {}, {}
    enemyTargets = {}
    if #allies.all > 0 then
        for _, c in ipairs(candidates) do
            local target = c.targetToken
            local guid = readableString(UnitGUID, target)
            local m, method = matchUnit(allies, target, guid)
            noteUnitMatch(method)
            if not m then
                -- The enemy's target by readable name: the same path that
                -- finds teammates' targets when GUIDs and UnitIsUnit say nothing.
                local named = allies.byName[bareName(readableString(GetUnitName, target, true)) or ""]
                if named and not (guid and named.guid) and probeBool(UnitIsPlayer, target) ~= false then
                    m = named
                    noteNameMatch()
                end
            end
            if m then
                m.attackers = m.attackers or {}
                m.attackers[c.key], m.count = true, (m.count or 0) + 1
                enemyTargets[c.key] = m.name and (m.name:match("^%S+") or m.name) or "ally"
            end
        end
    end
    for _, m in ipairs(members) do
        if not m.position then
            assignments[#assignments + 1] = m.unit .. "=roster restricted"
        else
            local result = sampleFocus(m, enemies, byName, guidOf, names, roster)
            local allyName = m.name or ("Group member " .. m.position)
            assignments[#assignments + 1] = m.unit .. "(" .. allyName .. ")=" .. result
            if not m.restricted then
                local target = m.targetName
                if target and m.name then
                    local h = targetHabits[m.name] or {targeted = 0, friendly = 0}
                    targetHabits[m.name] = h
                    h.targeted = h.targeted + 1
                    if roster[target:match("^[^-]+") or target] then h.friendly = h.friendly + 1 end
                    if h.targeted >= 60 then h.targeted, h.friendly = h.targeted / 2, h.friendly / 2 end
                end
                local inRange = probeBool(UnitInRange, m.unit)
                if inRange == nil then rangeKnown = false elseif inRange then near = near + 1 end
                local source = addon.HealerSource(m.unit) or (habitHealer(m.name) and "targets")
                local count = m.count or 0
                if source then
                    healers[#healers + 1] = m.unit .. " via " .. source .. (count > 0 and (" x" .. count) or "")
                    if count >= 2 and (not best or count > best.count) then
                        best = {unit = m.unit, count = count, keys = m.attackers}
                    end
                end
            end
        end
    end
    nearAllies = rangeKnown and near or nil
    if best then
        if best.unit == pendingHealer or (pressure and pressure.unit == best.unit) then pressure = best end
        pendingHealer, healerMisses = best.unit, 0
    else
        pendingHealer, healerMisses = nil, healerMisses + 1
        if healerMisses >= 2 then pressure = nil end
    end
    local note = #healers > 0 and table.concat(healers, ", ")
        or ("none (scoreboard rows with spec %d, with healing %d)"):format(addon.ScoreboardSpecs())
    return names, assignments, note
end

-- The first name of the teammate this enemy targets, if any.
function addon.AllyTargetName(key) return key and enemyTargets[key] end

-- Teammates in range (not counting you); nil when WoW does not say.
function addon.NearbyAllies() return nearAllies end

function addon.HealerPressure() return pressure end

function addon.OnHealer(key)
    return key ~= nil and pressure ~= nil and pressure.keys[key] == true
end

function addon.SampleTeamFocus(displayed, nameOf)
    if addon.InPveInstance and addon.InPveInstance() then return end
    local now = GetTime()
    if now < nextSample then return end
    if now > nextSample + 1 then pendingFocus, pendingHealer = nil, nil end
    nextSample = now + 1

    local enemies, summary, mobs = unitIndex(), {}, {}
    local byName, guidOf = {}, {}
    for i = 1, math.min(#displayed, 60) do
        local c = displayed[i]
        local player = c.plate and (c.isPlayer or probeBool(UnitIsPlayer, c.plate))
        if c.plate and not c.targetToken then c.targetToken = c.plate .. "target" end
        if player == false and #mobs < 20 then mobs[#mobs + 1] = c end
        if player then
            guidOf[c] = indexUnit(enemies, c, c.plate)
            local name = readableString(GetUnitName, c.plate, true)
            if name then
                if byName[name] == nil then byName[name] = c else byName[name] = false end
            end
        end
    end
    probeMobs(mobs)
    local names, assignments, healerNote = sampleGroup(enemies, byName, guidOf, nameOf)
    local candidates, counts, lines = enemies.all, {}, {}
    local best, high, tie = nil, 0, false
    for _, c in ipairs(candidates) do
        local n = names[c.key] and #names[c.key] or 0
        if n > 0 then counts[c.key] = n end
        summary[#summary + 1] = "#" .. c.key.label .. " " .. (c.name or "?") .. "=" .. n
        if n > 0 then
            lines[#lines + 1] = (c.name or ("Enemy #" .. c.key.label)) .. " targeted by " .. table.concat(names[c.key], ", ")
        end
        if n > high then
            best, high, tie = c.key, n, false
        elseif n > 0 and n == high then
            tie = true
        end
    end
    if high < 2 or tie then best = nil end
    teamFocus = best and best == pendingFocus and best or nil
    pendingFocus, focusCounts = best, counts
    focusNames, teamLines = names, lines
    local spoken = addon.UpdateTargetVoice(now, candidates, names, teamFocus, probeBool,
        {healer = pressure, wave = addon.CurrentWave()})
    local reason = teamFocus and ("#" .. teamFocus.label) or
        (tie and "split" or (best and "confirming" or "insufficient votes"))
    local mine = nameOf("target")
    for _, c in ipairs(candidates) do
        if probeBool(UnitIsUnit, "target", c.plate) then
            mine = "#" .. c.key.label .. " " .. (mine or "?")
            break
        end
    end
    -- Teammates: counts by outcome, and only the matched ones by name.
    local noTarget, beyond, onAllies, restricted, matched = 0, 0, 0, 0, {}
    for _, a in ipairs(assignments) do
        local result = a:match("=(.*)$") or ""
        if result:sub(1, 1) == "#" then matched[#matched + 1] = a
        elseif result == "no visible target" then noTarget = noTarget + 1
        elseif result:find("^outside visible enemy rows") then beyond = beyond + 1
        elseif result:find("^ally") then onAllies = onAllies + 1
        else restricted = restricted + 1 end
    end
    local key = ("call=%s | yours=%s | enemies: %s"):format(
        reason, mine or "unavailable", table.concat(summary, ", "))
    if pressure then key = key .. (" | on healer=%s x%d"):format(pressure.unit, pressure.count) end
    if spoken then key = key .. " | voice=" .. spoken end
    -- Only samples with enemy players in view, and only when the call, your
    -- target, the enemies in view or a spoken cue changed (or every 30 s).
    if #candidates > 0 and (key ~= lastLine or now - lastWritten >= 30) then
        local line = ("%s | teammates: %d matched, %d no target, %d beyond plates, %d on allies, %d restricted%s | healers: %s"):format(
            key, #matched, noTarget, beyond, onAllies, restricted,
            #matched > 0 and (" (" .. table.concat(matched, ", ") .. ")") or "", healerNote)
        local db = GoblinEyeTargetWatchDB
        db.teamFocusLog = db.teamFocusLog or {}
        push(db.teamFocusLog, date("%Y-%m-%d %H:%M:%S ") .. line, FOCUS_CAP)
        lastLine, lastWritten = key, now
    end
end

function addon.TeamFocusLabel(key)
    local n = focusCounts[key]
    if not n then return nil end
    local count = n .. (n == 1 and " ally" or " allies")
    if key == teamFocus then return "|cff66ffffTEAM TARGET|r · " .. count end
    return count .. " targeting"
end

-- How many allies are on this contact (0 if none): the nameplate effects
-- draw one converging stream per ally.
function addon.TeamFocusCount(key)
    return focusCounts[key] or 0
end

-- Two names fit under the enemy name in an ordinary row. Keep the full list
-- available as plain text in the private team readout.
function addon.TeamNames(key)
    local list = focusNames[key]
    if not list then return nil end
    local summary = table.concat(list, ", ", 1, math.min(2, #list))
    if #list > 2 then summary = summary .. " +" .. (#list - 2) end
    return summary
end

function addon.IsTeamFocus(key)
    return key ~= nil and key == teamFocus
end

function addon.PrintTeam()
    if #teamLines == 0 then print("Goblin Eye: no teammates matched to a visible enemy.") end
    for _, line in ipairs(teamLines) do print(line) end
end

-- Keep WoW's normal error handling; only copy this addon's own messages.
local previousHandler = geterrorhandler()
seterrorhandler(function(message, ...)
    pcall(function()
        local line = text(message)
        if line:find(addonName, 1, true) then pushUnique(errors, stamp() .. line:sub(1, 300), ERROR_CAP) end
    end)
    return previousHandler(message, ...)
end)

-- Settings left by earlier versions that nothing reads any more.
local retired = {
    "diagnostics", "hoverLog", "capabilities", "locationTest", "distanceApplied",
    "clickTargetWorks", "linkMode", "targetMode", "targetLadder", "exactStrip", "exactTrial",
}

local watcher = CreateFrame("Frame")
for _, event in ipairs({
    "ADDON_ACTION_BLOCKED", "ADDON_ACTION_FORBIDDEN", "NAME_PLATE_UNIT_ADDED", "NAME_PLATE_UNIT_REMOVED",
    "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "ADDON_LOADED", "PLAYER_PVP_KILLS_CHANGED",
    "CHAT_MSG_BG_SYSTEM_ALLIANCE", "CHAT_MSG_BG_SYSTEM_HORDE", "CHAT_MSG_BG_SYSTEM_NEUTRAL",
}) do
    pcall(watcher.RegisterEvent, watcher, event)
end
watcher:SetScript("OnEvent", function(self, event, a, b)
    if event == "ADDON_LOADED" then
        if a == addonName then
            GoblinEyeTargetWatchDB = GoblinEyeTargetWatchDB or {}
            local db = GoblinEyeTargetWatchDB
            for _, key in ipairs(retired) do db[key] = nil end
            -- F8 + F10: merge persisted same-version gateLog entries before rebinding.
            local ver = addon.AddonVersion()
            if ver ~= "?" and type(db.gateLog) == "table" then
                local needle = " v" .. ver .. " "
                for k, v in pairs(db.gateLog) do
                    if type(k) == "string" and type(v) == "string" and addon.gateLog[k] == nil then
                        if v:find(needle, 1, true) then
                            addon.gateLog[k] = v
                        end
                    end
                end
            end
            seed(errors, db.errorLog, ERROR_CAP)
            seed(addon.probeLog, db.probeLog, PROBE_CAP)
            if type(db.teamFocusLog) == "table" then
                while #db.teamFocusLog > FOCUS_CAP do table.remove(db.teamFocusLog, 1) end
            end
            db.plateLog, db.errorLog = plates, errors
            db.colorLog, db.probeLog, db.gateLog = addon.colorLog, addon.probeLog, addon.gateLog
            self:UnregisterEvent(event)
        end
    elseif event == "PLAYER_PVP_KILLS_CHANGED" then
        -- Probe: does WoW tell the addon when you score an honorable kill?
        probeOnce("honorable kill event, session stats", answer(GetPVPSessionStats))
    elseif event == "CHAT_MSG_BG_SYSTEM_ALLIANCE" or event == "CHAT_MSG_BG_SYSTEM_HORDE" or event == "CHAT_MSG_BG_SYSTEM_NEUTRAL" then
        local st = (issecretvalue and issecretvalue(a)) and "secret" or type(a)
        addon.GateProbe("G2_bg_system_msg", st .. " (" .. event .. ")")
    elseif event == "ADDON_ACTION_BLOCKED" or event == "ADDON_ACTION_FORBIDDEN" then
        if a == addonName then
            pushUnique(errors, ("%s%s %s"):format(stamp(), event, text(b)), ERROR_CAP)
        end
    else
        local entry = date("%H:%M:%S ")
        if event == "PLAYER_REGEN_DISABLED" then
            entry = entry .. "combat start"
        elseif event == "PLAYER_REGEN_ENABLED" then
            entry = entry .. "combat end"
        else
            entry = entry .. (event == "NAME_PLATE_UNIT_ADDED" and "+" or "-") .. text(a)
        end
        push(plates, entry, 60)
    end
end)
