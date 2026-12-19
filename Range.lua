local _, addon = ...
local playerBook = Enum.SpellBookSpellBank.Player
local petBook = Enum.SpellBookSpellBank.Pet
local probes = {}

-- Seed list of class and pet interrupts (lowercase for case-insensitive match).
local knownInterrupts = {
    ["kick"] = true,
    ["pummel"] = true,
    ["shield bash"] = true,
    ["counterspell"] = true,
    ["earth shock"] = true,
    ["spell lock"] = true,
    ["wind shear"] = true,
    ["silence"] = true,
    ["silencing shot"] = true,
    ["feral charge"] = true,
}
-- Used only when nothing above is found: a warlock without a Felhunter out
-- falls back to Death Coil (Spell Lock wins whenever the Felhunter is out).
local fallbackInterrupts = {
    ["death coil"] = true,
}

addon.Interrupt = nil
local lastReadyAt = 0
local lastOwnCastSpellID = nil
local lastReadyMode = "none"
local interruptRangeProbed = {}
local interruptCdProbed = {}

local function matchesInterrupt(name, override, fallback)
    if type(name) ~= "string" or name == "" then return false end
    local low = name:lower()
    if override and override ~= "" then
        return not fallback and low == override
    end
    if fallback then return fallbackInterrupts[low] == true end
    return knownInterrupts[low] == true
end

local function scanPetInterrupt(override)
    if not (petBook and C_SpellBook and C_SpellBook.HasPetSpells) then return nil end
    local okHas, numPet = pcall(C_SpellBook.HasPetSpells)
    if not okHas or issecretvalue(numPet) or type(numPet) ~= "number" or numPet < 1 then return nil end
    for slot = 1, numPet do
        local okItem, item = pcall(C_SpellBook.GetSpellBookItemInfo, slot, petBook)
        if okItem and not issecretvalue(item) and type(item) == "table"
            and not issecretvalue(item.spellID) and item.spellID
            and not issecretvalue(item.isPassive) and not item.isPassive then
            local okInfo, info = pcall(C_Spell.GetSpellInfo, item.spellID)
            if okInfo and not issecretvalue(info) and type(info) == "table" and not issecretvalue(info.name)
                and matchesInterrupt(info.name, override) then
                return {
                    slot = slot,
                    bank = petBook,
                    bankName = "pet",
                    spellID = item.spellID,
                    name = info.name,
                }
            end
        end
    end
    return nil
end

function addon.RefreshRangeProbes()
    local newProbes = {}
    local seenSpells, seenYards = {}, {}
    local override = addon.Get and addon.Get("kickSpell") or ""
    if type(override) == "string" then
        override = override:match("^%s*(.-)%s*$"):lower()
    else
        override = ""
    end
    local foundInterrupt, foundFallback = nil, nil
    local okLines, numLines = pcall(C_SpellBook.GetNumSpellBookSkillLines)
    if okLines and not issecretvalue(numLines) and type(numLines) == "number" then
        for skill = 1, numLines do
            local okLine, line = pcall(C_SpellBook.GetSpellBookSkillLineInfo, skill)
            if okLine and not issecretvalue(line) and type(line) == "table"
                and not issecretvalue(line.itemIndexOffset) and type(line.itemIndexOffset) == "number"
                and not issecretvalue(line.numSpellBookItems) and type(line.numSpellBookItems) == "number" then
                for slot = line.itemIndexOffset + 1, line.itemIndexOffset + line.numSpellBookItems do
                    local okItem, item = pcall(C_SpellBook.GetSpellBookItemInfo, slot, playerBook)
                    if okItem and not issecretvalue(item) and type(item) == "table"
                        and not issecretvalue(item.itemType) and item.itemType == Enum.SpellBookItemType.Spell
                        and not issecretvalue(item.spellID) and type(item.spellID) == "number"
                        and not issecretvalue(item.isPassive) and not item.isPassive
                        and not issecretvalue(item.isOffSpec) and not item.isOffSpec then
                        local okInfo, info = pcall(C_Spell.GetSpellInfo, item.spellID)
                        if okInfo and not issecretvalue(info) and type(info) == "table"
                            and not issecretvalue(info.name) and info.name then
                            addon.NoteCombatTimerRank(item.spellID, info.name)
                        end
                        local okLow, lowRank = pcall(C_SpellBook.IsSpellBookItemLowRank, slot, playerBook)
                        local isLow = okLow and not issecretvalue(lowRank) and lowRank == true
                        if not foundInterrupt and not isLow and okInfo and not issecretvalue(info)
                            and type(info) == "table" and not issecretvalue(info.name)
                            and matchesInterrupt(info.name, override) then
                            foundInterrupt = {
                                slot = slot,
                                bank = playerBook,
                                bankName = "player",
                                spellID = item.spellID,
                                name = info.name,
                            }
                        end
                        if not foundFallback and not isLow and okInfo and not issecretvalue(info)
                            and type(info) == "table" and not issecretvalue(info.name)
                            and matchesInterrupt(info.name, override, true) then
                            foundFallback = {
                                slot = slot,
                                bank = playerBook,
                                bankName = "player",
                                spellID = item.spellID,
                                name = info.name,
                            }
                        end
                        local okHarm, harmful = pcall(C_SpellBook.IsSpellBookItemHarmful, slot, playerBook)
                        if not seenSpells[item.spellID] and not isLow
                            and okHarm and not issecretvalue(harmful) and harmful == true then
                            seenSpells[item.spellID] = true
                            if okInfo and not issecretvalue(info) and type(info) == "table"
                                and not issecretvalue(info.minRange) and info.minRange == 0
                                and not issecretvalue(info.maxRange) and type(info.maxRange) == "number"
                                and info.maxRange > 0 and not seenYards[info.maxRange] then
                                seenYards[info.maxRange] = true
                                newProbes[#newProbes + 1] = { yards = info.maxRange, slot = slot }
                            end
                        end
                    end
                end
            end
        end
    end

    if #newProbes > 0 then probes = newProbes end
    if not foundInterrupt then
        foundInterrupt = scanPetInterrupt(override) or foundFallback
    end
    addon.Interrupt = foundInterrupt
    if foundInterrupt then
        addon.ProbeOnce("interrupt spell", ("%s (%s bank, id=%d)"):format(
            foundInterrupt.name, foundInterrupt.bankName, foundInterrupt.spellID))
    end
end

function addon.NoteOwnCast(spellID)
    if not issecretvalue(spellID) and type(spellID) == "number" then
        lastOwnCastSpellID = spellID
    end
end

-- Returns true, false, or nil (unknown/secret).
function addon.InterruptInRange(unit)
    local intr = addon.Interrupt
    if not intr or not unit then return nil end
    local ok, answer = pcall(C_SpellBook.IsSpellBookItemInRange, intr.slot, intr.bank, unit)
    local outcome
    if not ok then
        outcome = "refused"
    elseif issecretvalue(answer) then
        outcome = "hidden"
    else
        outcome = tostring(answer)
    end
    if not interruptRangeProbed[outcome] then
        interruptRangeProbed[outcome] = true
        addon.Probe(("kick range (%s): %s (combat=%s)"):format(
            intr.name, outcome, tostring(InCombatLockdown())))
    end
    if ok and not issecretvalue(answer) then
        return answer == true
    end
    return nil
end

-- Returns state ("ready", "cooldown", "strip", "unknown") and optional DurationObject.
-- Uses C2 bounded GCD hold when isActive is readable, and falls back to a
-- secret-safe DurationObject strip when isActive is unavailable or secret.
function addon.InterruptReady()
    local intr = addon.Interrupt
    if not intr then
        lastReadyMode = "none"
        return "unknown", nil
    end
    local now = GetTime()
    if C_Spell and C_Spell.GetSpellCooldown then
        local ok, info = pcall(C_Spell.GetSpellCooldown, intr.spellID)
        if ok and not issecretvalue(info) and type(info) == "table" and not issecretvalue(info.isActive) and type(info.isActive) == "boolean" then
            if not interruptCdProbed["isActive"] then
                interruptCdProbed["isActive"] = true
                addon.Probe(("kick cd (%s): isActive readable (combat=%s)"):format(
                    intr.name, tostring(InCombatLockdown())))
            end
            lastReadyMode = "isActive"
            if info.isActive == false then
                lastReadyAt = now
                return "ready", nil
            end
            local onGcd = not issecretvalue(info.isOnGCD) and info.isOnGCD == true
            if onGcd and lastOwnCastSpellID ~= intr.spellID and (now - lastReadyAt) <= 2 then
                return "ready", nil
            end
            return "cooldown", nil
        end
    end
    if C_Spell and C_Spell.GetSpellCooldownDuration then
        local ok, dur = pcall(C_Spell.GetSpellCooldownDuration, intr.spellID)
        if ok and (issecretvalue(dur) or dur ~= nil) then
            if not interruptCdProbed["strip"] then
                interruptCdProbed["strip"] = true
                addon.Probe(("kick cd (%s): duration strip fallback (combat=%s)"):format(
                    intr.name, tostring(InCombatLockdown())))
            end
            lastReadyMode = "strip"
            return "strip", dur
        end
    end
    if not interruptCdProbed["unavailable"] then
        interruptCdProbed["unavailable"] = true
        addon.Probe(("kick cd (%s): unavailable (combat=%s)"):format(
            intr.name, tostring(InCombatLockdown())))
    end
    lastReadyMode = "unavailable"
    return "unknown", nil
end

function addon.InterruptStatus()
    local intr = addon.Interrupt
    if not intr then return "none" end
    return ("%s [%s, mode=%s]"):format(intr.name, intr.bankName, lastReadyMode)
end

-- Your longest range check in yards, or nil before the spells are read. An
-- enemy whose lower bound reaches it is out of reach of every spell.
function addon.LongestRange()
    local longest
    for _, probe in ipairs(probes) do
        if not longest or probe.yards > longest then longest = probe.yards end
    end
    return longest
end

-- Returns label, lower, upper.
function addon.UnitRangeLabel(unit)
    local lower, upper, conflict
    for _, probe in ipairs(probes) do
        local okAns, answer = pcall(C_SpellBook.IsSpellBookItemInRange, probe.slot, playerBook, unit)
        if okAns and not issecretvalue(answer) then
            if answer == true then
                upper = math.min(upper or probe.yards, probe.yards)
            elseif answer == false then
                lower = math.max(lower or probe.yards, probe.yards)
            end
        end
        if lower and upper and lower >= upper then
            conflict = true
            break
        end
    end

    if conflict then
        return "Range unknown"
    elseif lower and upper then
        return ("~%g–%g yd"):format(lower, upper), lower, upper
    elseif upper then
        return ("≤ %g yd"):format(upper), nil, upper
    elseif lower then
        return ("> %g yd"):format(lower), lower, nil
    end
    return "Range unknown"
end

-- Priority #1 (B6/B7/B8/B12): Classify enemy casts into "cc", "heal", "lethal", or nil.
-- Uses readable Classic/Forever base spellIDs first (locale-proof), then localized spell names.
-- Falls back to isHealer ONLY when spellName is secret or nil (never overrides a known DPS/CC cast).
local castKindByID = {}
local castKindByName = {}
do
    local seed = {
        cc = {
            118, 12824, 12825, 12826, 28271, 28272, -- Polymorph variants
            5782, 6213, 6215,                       -- Fear
            5484, 17928,                            -- Howl of Terror
            605, 10911, 10912,                      -- Mind Control
            6358,                                   -- Seduction
            339, 1062, 5195, 5196, 9852, 9853,      -- Entangling Roots
            2637, 18657, 18658,                     -- Hibernate
            9484, 9485, 10955,                      -- Shackle Undead
            710, 18647,                             -- Banish
            2878, 5627, 10326,                      -- Turn Undead
            1513, 14326, 14327,                     -- Scare Beast
        },
        heal = {
            2061, 9472, 9473, 9474, 10915, 10916, 10917, -- Flash Heal
            2060, 10963, 10964, 10965, 25314,            -- Greater Heal
            2054, 2055, 6063, 6064,                      -- Heal
            2050, 2052, 2053,                            -- Lesser Heal
            596, 996, 10960, 10961, 25316,               -- Prayer of Healing
            635, 639, 647, 1026, 1042, 3472, 10328, 10329, 25292, -- Holy Light
            19750, 19939, 19940, 19941, 19942, 19943,    -- Flash of Light
            331, 332, 547, 913, 939, 959, 8005, 10395, 10396, 25357, -- Healing Wave
            8004, 8008, 8010, 10466, 10467, 10468,       -- Lesser Healing Wave
            1064, 10622, 10623,                          -- Chain Heal
            5185, 5186, 5187, 5188, 5189, 6778, 8903, 9758, 9888, 9889, 25297, -- Healing Touch
            8936, 8938, 8939, 8940, 8941, 9750, 9856, 9857, 9858, -- Regrowth
            740, 8918, 9862, 9863,                       -- Tranquility
        },
        lethal = {
            19434, 20900, 20901, 20902, 20903, 20904,    -- Aimed Shot
            11366, 12505, 12522, 12523, 12524, 12525, 12526, 18809, -- Pyroblast
            6353, 17924,                                 -- Soul Fire
            686, 695, 705, 1088, 1106, 7641, 11659, 11660, 11661, 25307, -- Shadow Bolt
            8092, 8102, 8103, 8104, 8105, 8106, 10945, 10946, 10947, -- Mind Blast
            421, 930, 2860, 10605,                       -- Chain Lightning
            2912, 8949, 8950, 8951, 9875, 9876, 25298,   -- Starfire
            116, 205, 837, 7322, 8406, 8407, 8408, 10179, 10180, 10181, 25304, -- Frostbolt
            133, 143, 145, 3140, 8400, 8401, 8402, 10148, 10149, 10150, 10151, 25306, -- Fireball
        },
    }
    local fallbackNames = {
        cc = { "polymorph", "fear", "howl of terror", "mind control", "seduction",
               "entangling roots", "hibernate", "shackle undead", "banish", "turn undead",
               "scare beast", "repentance" },
        heal = { "flash heal", "greater heal", "heal", "lesser heal", "prayer of healing",
                 "holy light", "flash of light", "healing wave", "lesser healing wave",
                 "chain heal", "healing touch", "regrowth", "tranquility" },
        lethal = { "aimed shot", "pyroblast", "soul fire", "shadow bolt", "mind blast",
                   "chain lightning", "starfire", "frostbolt", "fireball" },
    }
    for kind, ids in pairs(seed) do
        for _, id in ipairs(ids) do
            castKindByID[id] = kind
            if C_Spell and C_Spell.GetSpellInfo then
                local ok, info = pcall(C_Spell.GetSpellInfo, id)
                if ok and not issecretvalue(info) and type(info) == "table"
                    and not issecretvalue(info.name) and type(info.name) == "string" and info.name ~= "" then
                    castKindByName[info.name:lower()] = kind
                end
            end
        end
    end
    for kind, names in pairs(fallbackNames) do
        for _, nm in ipairs(names) do
            if not castKindByName[nm] then castKindByName[nm] = kind end
        end
    end
end

function addon.ClassifyCast(spellId, spellName, isHealer)
    if not issecretvalue(spellId) and type(spellId) == "number" then
        local byId = castKindByID[spellId]
        if byId then return byId end
    end
    if not issecretvalue(spellName) and type(spellName) == "string" and spellName ~= "" then
        local lower = spellName:lower()
        local byName = castKindByName[lower]
        if byName then return byName end
        if lower:find("polymorph", 1, true) then return "cc" end
        return nil
    end
    -- Only fall back to isHealer when spellName is secret or missing.
    if isHealer then return "heal" end
    return nil
end
