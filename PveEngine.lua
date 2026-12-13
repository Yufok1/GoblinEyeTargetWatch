local _, addon = ...

-- Phase 2 PvE combat intelligence for WoW: Forever (9 classes, 12.x secret-value engine).
-- Every Blizzard API call is pcall + issecretvalue guarded so restricted maps degrade
-- gracefully without taint, Lua errors, or PvP side effects.

local function publicBool(v)
    return not issecretvalue(v) and v == true
end

local function publicNum(v)
    return not issecretvalue(v) and type(v) == "number" and v or nil
end

local function publicStr(v)
    return not issecretvalue(v) and type(v) == "string" and v or nil
end

local function threatSit(unit, mob)
    if type(UnitThreatSituation) ~= "function" then return nil end
    local ok, sit
    if mob then
        ok, sit = pcall(UnitThreatSituation, unit, mob)
    else
        ok, sit = pcall(UnitThreatSituation, unit)
    end
    if not ok then return nil end
    return publicNum(sit)
end

local function unitDead(unit)
    local ok, dead = pcall(UnitIsDeadOrGhost, unit)
    return ok and publicBool(dead)
end

local function unitExists(unit)
    local ok, ex = pcall(UnitExists, unit)
    return ok and publicBool(ex)
end

local function unitInCombat(unit)
    local ok, ic = pcall(UnitAffectingCombat, unit)
    return ok and publicBool(ic)
end

local function unitRole(unit)
    if type(UnitGroupRolesAssigned) ~= "function" then return nil end
    local ok, role = pcall(UnitGroupRolesAssigned, unit)
    return ok and publicStr(role) or nil
end

local function classWord(unit)
    if addon.ClassWord then
        local w = addon.ClassWord(unit)
        if w and w ~= "" then return w end
    end
    local ok, loc = pcall(UnitClass, unit)
    return ok and publicStr(loc) or "Ally"
end

-- Two-layer aggro check for a single hostile unit against the player.
-- Returns: isOnYou (boolean or nil if unavailable/secret), rawStatus (number or nil).
function addon.PveUnitAggro(unit)
    if not unit then return nil, nil end
    local sit = threatSit("player", unit)
    if sit == nil then return nil, nil end
    return sit >= 3, sit
end

-- Open-world quest & tap metadata (G2). Safe booleans; never errors or leaks secrets.
function addon.PveRowMeta(unit)
    if not unit then return false, false end
    local isQuest, isTapped = false, false
    if C_QuestLog and C_QuestLog.UnitIsRelatedToActiveQuest then
        local okQ, q = pcall(C_QuestLog.UnitIsRelatedToActiveQuest, unit)
        isQuest = okQ and publicBool(q) or false
    end
    if type(UnitIsTapDenied) == "function" then
        local okT, t = pcall(UnitIsTapDenied, unit)
        isTapped = okT and publicBool(t) or false
    end
    return isQuest, isTapped
end

-- Internal state (reset on zone change).
local inCombatSince = 0
local openerPending = false
local openerFired = false
local pullPlates = {}
local prevOnYouCount = 0
local prevPlayerSingle = 0
local prevPetSingle = 0
local petWasAlive = false
local petHad = {}
local allyInCombat = {}
local allyWasDead = {}
local allyThreatSince = {}
local allyAggroCalledAt = {}
local lastAggroAt = 0
local lastPetDownAt = 0
local lastOffPetAt = 0
local lastPulledAt = 0
local lastRoleDownAt = {}
local lastAddAt = 0
local lastTankMode = false

function addon.ResetPveState()
    inCombatSince = 0
    openerPending = false
    openerFired = false
    pullPlates = {}
    prevOnYouCount = 0
    prevPlayerSingle = 0
    prevPetSingle = 0
    petWasAlive = false
    petHad = {}
    allyInCombat = {}
    allyWasDead = {}
    allyThreatSince = {}
    allyAggroCalledAt = {}
    lastAggroAt = 0
    lastPetDownAt = 0
    lastOffPetAt = 0
    lastPulledAt = 0
    lastRoleDownAt = {}
    lastAddAt = 0
end

local function parseRangeUpper(rangeLabel)
    if type(rangeLabel) ~= "string" then return nil end
    local hi = rangeLabel:match("(%d+)%s*yd")
    if hi then return tonumber(hi) end
    local single = rangeLabel:match("^(%d+)")
    if single then return tonumber(single) end
    return nil
end

local function emitVoice(phrase, weight)
    if addon.VoiceEvent then
        addon.VoiceEvent(phrase, weight)
    end
end

-- The nameplate effects' side of a call (does nothing when they're off).
local function emitFx(name)
    if addon.Emanate and addon.Emanate.Call then addon.Emanate.Call(name) end
end

local function emitOpener(roster, behindFn)
    local mobCount, casterCount, bossCount, behindCount = 0, 0, 0, 0
    for _, c in ipairs(roster) do
        if not c.isPlayer and not c.isMinorPet then
            local inFight = c.mobInCombat or c.targetingYou or c.targetingPet
            if inFight then
                mobCount = mobCount + 1
                if c.isBoss then bossCount = bossCount + 1 end
                if c.mobCasting then casterCount = casterCount + 1 end
                if c.plate and behindFn and behindFn(c.plate) then
                    behindCount = behindCount + 1
                end
            end
        end
    end
    if bossCount > 0 then
        if mobCount > 1 then
            emitVoice(("Boss plus %d"):format(mobCount - 1), 3.3)
        else
            emitVoice("Boss pull", 3.3)
        end
        return
    end
    -- Keep solo 1-mob open-world pulls quiet unless it's casting or behind.
    if mobCount < 2 and casterCount == 0 and behindCount == 0 then return end
    if mobCount == 0 then return end
    if behindCount > 0 then
        emitVoice(("%d mobs, off-screen"):format(mobCount), 3.3)
    elseif casterCount > 0 then
        emitVoice(("%d mobs, %d caster"):format(mobCount, casterCount), 3.3)
    else
        emitVoice(("%d mobs"):format(mobCount), 3.3)
    end
end

-- Called from TargetWatch.lua refreshBody() on every update tick.
function addon.UpdatePveCombat(roster, inPvp, tankMode, behindFn, now)
    lastTankMode = tankMode == true
    if inPvp then return end
    now = now or GetTime()
    local combat = InCombatLockdown() == true

    -- Track combat window start/end cleanly even if refresh runs before event.
    if combat and inCombatSince == 0 then
        inCombatSince = now
        openerPending = true
        openerFired = false
        pullPlates = {}
        for _, c in ipairs(roster) do
            if c.plate and not c.isPlayer and not c.isMinorPet then
                pullPlates[c.plate] = true
            end
        end
    elseif not combat and inCombatSince > 0 then
        inCombatSince = 0
        openerPending = false
        openerFired = false
        pullPlates = {}
        prevOnYouCount = 0
        petHad = {}
        allyThreatSince = {}
    end

    -- 1. Two-layer aggro snap + Pet Threat Steward + Mid-pull Adds.
    local onYouCount = 0
    local pairedAggroWorked = false
    local newPetHad = {}
    local offPetTriggered = false
    local newAddKind = nil

    for _, c in ipairs(roster) do
        if not c.isPlayer and not c.isMinorPet then
            local who = c.plate or c.unit
            local key = c.plate or c.key or who
            local aggroOnYou, plSit = addon.PveUnitAggro(who)
            if plSit ~= nil then pairedAggroWorked = true end
            local isOnYou = (aggroOnYou == true) or (c.targetingYou == true)
            if isOnYou then onYouCount = onYouCount + 1 end

            -- Pet threat steward (per-plate paired check).
            local petSit = unitExists("pet") and threatSit("pet", who) or nil
            local petTanking = (petSit ~= nil and petSit >= 3) or (petSit == nil and c.targetingPet == true)
            if petTanking and key then
                newPetHad[key] = true
            elseif key and petHad[key] and isOnYou and not tankMode and combat then
                offPetTriggered = true
            end

            -- New-mob arrival / close-spawn ambush after 3.0s into combat.
            if combat and inCombatSince > 0 and (now - inCombatSince) >= 3.0 and c.plate then
                if not pullPlates[c.plate] and (c.mobInCombat or isOnYou or petTanking) then
                    pullPlates[c.plate] = true
                    local isBehind = behindFn and behindFn(c.plate) or false
                    local upper = parseRangeUpper(c.range)
                    if isBehind then
                        newAddKind = "behind"
                    elseif upper and upper <= 8 and newAddKind ~= "behind" then
                        newAddKind = "close"
                    elseif not newAddKind then
                        newAddKind = "adds"
                    end
                end
            end
        end
    end
    petHad = newPetHad

    -- Single-token fallback for player & pet threat.
    local playerSingle = threatSit("player") or 0
    local petSingle = unitExists("pet") and (threatSit("pet") or 0) or 0

    if combat and not tankMode then
        if onYouCount >= 2 and prevOnYouCount < 2 and (now - lastAggroAt) >= 8 then
            emitVoice("Two on you", 3.45)
            lastAggroAt = now
        elseif onYouCount >= 1 and prevOnYouCount == 0 and (now - lastAggroAt) >= 8 then
            emitVoice("Aggro", 3.45)
            lastAggroAt = now
        elseif not pairedAggroWorked and playerSingle >= 3 and prevPlayerSingle < 3 and (now - lastAggroAt) >= 8 then
            emitVoice("Aggro", 3.45)
            lastAggroAt = now
        end

        if (offPetTriggered or (prevPetSingle >= 3 and petSingle < 3 and playerSingle >= 3))
            and (now - lastOffPetAt) >= 12 then
            emitVoice("Off pet", 3.35)
            lastOffPetAt = now
        end
    end
    prevOnYouCount = onYouCount
    prevPlayerSingle = playerSingle
    prevPetSingle = petSingle

    -- Pet death check (rising edge).
    if unitExists("pet") then
        local dead = unitDead("pet")
        if dead and petWasAlive and (now - lastPetDownAt) >= 12 then
            emitVoice("Pet down", 3.45)
            emitFx("fallen")
            lastPetDownAt = now
        end
        petWasAlive = not dead
    else
        petWasAlive = false
    end

    -- Mid-pull add announcement.
    if newAddKind and (now - lastAddAt) >= (newAddKind == "adds" and 12 or 10) then
        if newAddKind == "behind" then
            emitVoice("Add off-screen", 3.35)
        elseif newAddKind == "close" then
            emitVoice("Close add", 3.35)
        else
            emitVoice("Adds", 3.3)
        end
        lastAddAt = now
    end

    -- 2.5s Pull Opener (K1).
    if combat and openerPending and not openerFired and inCombatSince > 0 and (now - inCombatSince) >= 2.5 then
        openerFired = true
        openerPending = false
        emitOpener(roster, behindFn)
    end

    -- Group State & Aggro Roll Call (E3/E4 + H1).
    local inGroup = type(IsInGroup) == "function" and IsInGroup()
    local inRaid = type(IsInRaid) == "function" and IsInRaid()
    if inGroup then
        local prefix = inRaid and "raid" or "party"
        local count = inRaid and (GetNumGroupMembers and GetNumGroupMembers() or 0) or 4
        if count > 40 then count = 40 end
        for i = 1, count do
            local u = prefix .. i
            if unitExists(u) then
                local okMe, isMe = pcall(UnitIsUnit, u, "player")
                if not (okMe and publicBool(isMe)) then
                    local role = unitRole(u)
                    local ic = unitInCombat(u)
                    local dead = unitDead(u)

                    -- OOC "Pulled" cue in party when a teammate enters combat while player is OOC.
                    if not inRaid and not combat and ic and not allyInCombat[u] and (now - lastPulledAt) >= 12 then
                        emitVoice("Pulled", 3.3)
                        lastPulledAt = now
                    end
                    allyInCombat[u] = ic

                    -- Tank down / Healer down rising edge in combat.
                    if combat and dead and allyWasDead[u] == false then
                        if role == "TANK" and (now - (lastRoleDownAt.TANK or 0)) >= 15 then
                            emitVoice("Tank down", 3.45)
                            emitFx("fallen")
                            lastRoleDownAt.TANK = now
                        elseif role == "HEALER" and (now - (lastRoleDownAt.HEALER or 0)) >= 15 then
                            emitVoice("Healer down", 3.45)
                            emitFx("fallen")
                            lastRoleDownAt.HEALER = now
                        end
                    end
                    allyWasDead[u] = dead

                    -- Aggro roll call after 2.0s pull grace (non-tank in party; healer only in raid).
                    if combat and not dead and inCombatSince > 0 and (now - inCombatSince) >= 2.0 then
                        local checkRole = inRaid and (role == "HEALER") or (role ~= "TANK")
                        if checkRole then
                            local sit = threatSit(u)
                            if sit and sit >= 3 then
                                if not allyThreatSince[u] then
                                    allyThreatSince[u] = now
                                elseif (now - allyThreatSince[u]) >= 1.5 and (now - (allyAggroCalledAt[u] or 0)) >= 12 then
                                    if role == "HEALER" then
                                        emitVoice("Loose on healer", 3.45)
                                    else
                                        emitVoice(classWord(u) .. " has aggro", 3.3)
                                    end
                                    allyAggroCalledAt[u] = now
                                end
                            else
                                allyThreatSince[u] = nil
                            end
                        end
                    else
                        allyThreatSince[u] = nil
                    end
                end
            else
                allyInCombat[u] = nil
                allyWasDead[u] = nil
                allyThreatSince[u] = nil
            end
        end
    end
end

-- Event frame for instant threat-snap, pull-start, and combat-clear captions.
local pveEvents = CreateFrame("Frame")
for _, ev in ipairs({
    "PLAYER_REGEN_DISABLED",
    "PLAYER_REGEN_ENABLED",
    "UNIT_THREAT_SITUATION_UPDATE",
    "UNIT_THREAT_LIST_UPDATE",
}) do
    pcall(pveEvents.RegisterEvent, pveEvents, ev)
end

pveEvents:SetScript("OnEvent", function(_, event, unit)
    if addon.InPvpInstance and addon.InPvpInstance() then return end
    local now = GetTime()
    if event == "PLAYER_REGEN_DISABLED" then
        inCombatSince = now
        openerPending = true
        openerFired = false
        pullPlates = {}
        if addon.LastRoster then
            for _, c in ipairs(addon.LastRoster) do
                if c.plate and not c.isPlayer and not c.isMinorPet then
                    pullPlates[c.plate] = true
                end
            end
        end
    elseif event == "PLAYER_REGEN_ENABLED" then
        local hadCombat = inCombatSince > 0 and (now - inCombatSince) >= 2.0
        inCombatSince = 0
        openerPending = false
        openerFired = false
        pullPlates = {}
        prevOnYouCount = 0
        petHad = {}
        allyThreatSince = {}
        if hadCombat and addon.ShowCaption then
            C_Timer.After(0.3, function()
                if not InCombatLockdown() and not (addon.InPvpInstance and addon.InPvpInstance()) then
                    local anyFighting = false
                    if addon.LastRoster then
                        for _, c in ipairs(addon.LastRoster) do
                            if not c.isPlayer and not c.isMinorPet and c.mobInCombat then
                                anyFighting = true
                                break
                            end
                        end
                    end
                    if not anyFighting then
                        addon.ShowCaption("Clear", "caution")
                    end
                end
            end)
        end
    elseif event == "UNIT_THREAT_SITUATION_UPDATE" or event == "UNIT_THREAT_LIST_UPDATE" then
        if not InCombatLockdown() or lastTankMode then return end
        if unit and not issecretvalue(unit) and unit ~= "player" and not tostring(unit):match("^nameplate%d+$") then
            return
        end
        local sit = threatSit("player")
        if sit and sit >= 3 and prevPlayerSingle < 3 and (now - lastAggroAt) >= 8 then
            emitVoice("Aggro", 3.45)
            lastAggroAt = now
        end
        if sit ~= nil then prevPlayerSingle = sit end
    end
end)

local function shortName(unit)
    local ok, name = pcall(UnitName, unit)
    if not ok then return nil end
    local s = publicStr(name)
    if not s or s == "" then return nil end
    local bare = s:match("^[^-]+") or s
    local first = bare:match("^%S+") or bare
    if #first > 12 then first = first:sub(1, 12) end
    return first
end

local function formatAllyTarget(u, role)
    local nm = shortName(u) or (role == "TANK" and "Tank" or (role == "HEALER" and "Healer" or "Ally"))
    if role == "TANK" then
        return "|cff66ccff→ " .. nm .. "|r"
    elseif role == "HEALER" then
        return "|cff40ffa0→ " .. nm .. "|r"
    else
        return "|cffffaa44→ " .. nm .. "|r"
    end
end

-- Resolve who an enemy unit is currently targeting (works in OW, BGs, and Dungeons).
-- Layer 1: UnitIsUnit(targetToken, ally) / UnitName(targetToken).
-- Layer 2: UnitThreatSituation(ally, who) == 3 fallback (live in Forever dungeons).
function addon.ResolveEnemyTarget(who, targetToken, targetingYou, targetingPet, inPvp)
    if targetingYou then return nil end
    if targetingPet then return "|cff88ddff→ " .. (shortName("pet") or "Pet") .. "|r" end
    if not who then return nil end

    local inGroup = type(IsInGroup) == "function" and IsInGroup()
    if inGroup then
        local inRaid = type(IsInRaid) == "function" and IsInRaid()
        local prefix = inRaid and "raid" or "party"
        local count = inRaid and (GetNumGroupMembers and GetNumGroupMembers() or 0) or 4
        if count > 40 then count = 40 end

        -- Layer 1: direct target-of-target unit match against group members.
        -- Skipped once this instance has shown UnitIsUnit can't compare a
        -- target token with a group token (the name fallback below still runs).
        if targetToken and (not addon.UnitCompareWorks or addon.UnitCompareWorks()) then
            for i = 1, count do
                local u = prefix .. i
                if unitExists(u) then
                    local okSame, same = pcall(UnitIsUnit, targetToken, u)
                    if okSame and publicBool(same) then
                        return formatAllyTarget(u, unitRole(u))
                    end
                end
            end
        end

        -- Layer 2: live threat status == 3 fallback when targetToken is secret in dungeons/raids.
        if not inPvp then
            for i = 1, count do
                local u = prefix .. i
                if unitExists(u) then
                    local sit = threatSit(u, who)
                    if sit and sit >= 3 then
                        return formatAllyTarget(u, unitRole(u))
                    end
                end
            end
        end
    end

    -- Fallback: readable name on targetToken (solo, world NPCs, or ungrouped players).
    if targetToken then
        local nm = shortName(targetToken)
        if nm then
            return "|cffd9c9a3→ " .. nm .. "|r"
        end
    end
    return nil
end
