local _, addon = ...
local layout = addon.TimerLayout
local visibleTimers = layout.count
local personalDebuffs = "HARMFUL|PLAYER|INCLUDE_NAME_PLATE_ONLY"
local recentCasts = {}
local formatter

-- Some contexts permit a named spell lookup while list access is restricted.
-- A cast only supplies a name to look up. It never starts a guessed timer.
function addon.NoteTimerCast(spellID)
    if issecretvalue(spellID) or type(spellID) ~= "number" then return end
    local ok, name = pcall(C_Spell.GetSpellName, spellID)
    if ok and not issecretvalue(name) and type(name) == "string" then
        recentCasts[name] = { at = GetTime(), id = spellID }
        local admitted = addon.NoteCombatTimerRank(spellID, name)
        addon.GateProbe("timer_last_player_cast", ("%d %s, native filter=%s"):format(
            spellID, name, admitted and "included" or "unlisted"))
    end
end

local function expiresFirst(a, b)
    if a.expirationTime == b.expirationTime then return a.index < b.index end
    return (a.expirationTime or math.huge) < (b.expirationTime or math.huge)
end

local function addAura(effects, unit, aura, now)
    if issecretvalue(aura) or not aura or (canaccesstable and not canaccesstable(aura)) then return end
    if issecretvalue(aura.sourceUnit) then
        addon.GateProbeSet("timer_source", "hidden")
        return
    end
    local source = aura.sourceUnit
    if source ~= "player" then
        if type(source) ~= "string" or source == "pet" or source == "vehicle" then return end
        local ok, mine = pcall(UnitIsUnit, source, "player")
        if not ok or issecretvalue(mine) or mine ~= true then return end
    end
    local expires = not issecretvalue(aura.expirationTime) and aura.expirationTime or nil
    if type(expires) ~= "number" or expires <= 0 then expires = nil end
    if expires and expires <= now then return end
    -- The sweep needs the whole length as well as the end.
    local total = not issecretvalue(aura.duration) and aura.duration or nil
    if type(total) ~= "number" or total <= 0 then total = nil end
    local duration
    if not (expires and total) and C_UnitAuras.GetAuraDuration and not issecretvalue(aura.auraInstanceID)
        and aura.auraInstanceID then
        local ok, value = pcall(C_UnitAuras.GetAuraDuration, unit, aura.auraInstanceID)
        if ok and not issecretvalue(value) then duration = value end
    end
    local icon = aura.icon
    if not issecretvalue(icon) and not icon and not issecretvalue(aura.spellId) and aura.spellId then
        icon = C_Spell.GetSpellTexture(aura.spellId)
    end
    if not issecretvalue(icon) and not icon then icon = 134400 end
    local name = aura.name
    if not issecretvalue(name) and not name then name = "Your spell" end
    effects[#effects + 1] = { name = name, icon = icon, expirationTime = expires,
        total = expires and total, duration = duration, index = #effects + 1 }
end

local function scan(strip, unit, now)
    local effects = strip.effects
    wipe(effects)
    local ok, auras = pcall(C_UnitAuras.GetUnitAuras, unit, personalDebuffs)
    local readable = ok and not issecretvalue(auras) and type(auras) == "table"
        and (not canaccesstable or canaccesstable(auras))
    if not ok then
        addon.GateProbeSet("timer_bulk_error", issecretvalue(auras) and "restricted error" or tostring(auras))
    end
    if readable then
        for _, aura in ipairs(auras) do
            if issecretvalue(aura) or (canaccesstable and not canaccesstable(aura)) then readable = false
            else addAura(effects, unit, aura, now) end
        end
    elseif C_UnitAuras.GetAuraDataByIndex then
        for i = 1, 255 do
            local valid, aura = pcall(C_UnitAuras.GetAuraDataByIndex, unit, i, personalDebuffs)
            if not valid then
                addon.GateProbeSet("timer_index_error", issecretvalue(aura) and "restricted error" or tostring(aura))
                break
            end
            if issecretvalue(aura) then break end
            readable = true
            if not aura then break end
            addAura(effects, unit, aura, now)
        end
    end
    addon.GateProbeSet("timer_list", readable and "readable" or "unavailable")
    if #effects == 0 then
        for name, cast in pairs(recentCasts) do
            if now - cast.at > 300 then recentCasts[name] = nil
            else
                local before = #effects
                if C_UnitAuras.GetAuraDataBySpellName then
                    local valid, aura = pcall(C_UnitAuras.GetAuraDataBySpellName, unit, name, personalDebuffs)
                    if valid then addAura(effects, unit, aura, now) end
                end
                if #effects == before and C_UnitAuras.GetUnitAuraBySpellID then
                    local valid, aura = pcall(C_UnitAuras.GetUnitAuraBySpellID, unit, cast.id)
                    if valid and not issecretvalue(aura) and aura and (not canaccesstable or canaccesstable(aura))
                        and not issecretvalue(aura.isHarmful) and aura.isHarmful == true then
                        addAura(effects, unit, aura, now)
                    end
                end
            end
        end
    end
    strip.readable = readable
    table.sort(effects, expiresFirst)
end

function addon.PrintTimerStatus(rows, grid)
    if not grid then print("Goblin Eye: use /gewatch layout grid to show spell icons.") return end
    local active, icons, blocked, managed = 0, 0, 0, 0
    for _, row in ipairs(rows) do
        local strip = row.spellTimers
        if strip and strip.unit and row:IsVisible() then
            active = active + 1
            icons = icons + math.min(#strip.effects, visibleTimers)
            if strip.scanFailed or not strip.readable then blocked = blocked + 1 end
            if strip.managed and strip.managed.unit then managed = managed + 1 end
        end
    end
    print(("Goblin Eye %s: %d enemy frames, %d directly read icons, %d frames using WoW's aura display, %d unavailable lists."):format(
        addon.AddonVersion(), active, icons, managed, blocked))
end

local function timeLeft(seconds)
    if seconds > 3600 then return math.ceil(seconds / 3600) .. "h" end
    if seconds > 60 then return math.ceil(seconds / 60) .. "m" end
    return math.ceil(seconds) .. "s"
end

local function secondsFormatter()
    if not formatter and C_StringUtil and C_StringUtil.CreateSecondsFormatter then
        formatter = C_StringUtil.CreateSecondsFormatter()
        formatter:SetDefaultAbbreviation(Enum.SecondsFormatterAbbreviation.OneLetter)
        formatter:SetDesiredUnitCount(1)
    end
    return formatter
end

-- Starts the sweep only when the debuff's timing changes, so a refresh
-- restarts it and a steady debuff keeps turning. An icon with no timing
-- the game will share shows bare.
local function setSweep(slot, effect)
    local sweep = slot.sweep
    local expires, total = effect and effect.expirationTime, effect and effect.total
    if expires and total then
        if slot.expires ~= expires or slot.total ~= total then
            sweep:SetCooldown(expires - total, total)
            slot.expires, slot.total, slot.source = expires, total, nil
        end
    elseif effect and effect.duration and sweep.SetCooldownFromDurationObject then
        if slot.source ~= effect.duration then
            pcall(sweep.SetCooldownFromDurationObject, sweep, effect.duration, true)
            slot.expires, slot.total, slot.source = nil, nil, effect.duration
        end
    elseif slot.expires or slot.source then
        sweep:Clear()
        slot.expires, slot.total, slot.source = nil, nil, nil
    end
end

local function createStrip(row)
    local strip = CreateFrame("Frame", nil, row.health)
    local lines = math.ceil(visibleTimers / layout.perLine)
    local height = lines * (layout.slotHeight + layout.gap) - layout.gap
    strip:SetPoint("TOPLEFT", 3, layout.top)
    strip:SetSize(layout.lineWidth, height)
    strip:EnableMouse(false)
    strip.effects, strip.slots = {}, {}
    -- Same slots as the managed display: left to right, then the next line.
    for i = 1, visibleTimers do
        local column, line = (i - 1) % layout.perLine, math.floor((i - 1) / layout.perLine)
        local icon = strip:CreateTexture(nil, "ARTWORK")
        icon:SetSize(layout.icon, layout.icon)
        icon:SetPoint("TOPLEFT", strip, "TOPLEFT", column * (layout.slotWidth + layout.gap),
            -line * (layout.slotHeight + layout.gap))
        icon:Hide()
        strip.slots[i] = { icon = icon, sweep = addon.MakeTimerSweep(strip, icon) }
    end
    strip:SetScript("OnEvent", function(self) self.dirty = true end)
    strip:SetScript("OnShow", function(self) self.dirty = true end)
    return strip
end

function addon.ClearSpellTimers(row)
    local strip = row.spellTimers
    if not strip or not strip.unit then return end
    strip:UnregisterEvent("UNIT_AURA")
    addon.UseCombatTimers(row, false)
    strip:Hide()
    wipe(strip.effects)
    strip.unit, strip.key, strip.plate = nil, nil, nil
end

function addon.UpdateSpellTimers(row, unit, key, now, plate)
    local strip = row.spellTimers
    if not strip then
        strip = createStrip(row)
        row.spellTimers = strip
    end
    if strip.unit ~= unit or strip.key ~= key or strip.plate ~= plate then
        if strip.unit ~= unit then strip:RegisterUnitEvent("UNIT_AURA", unit) end
        strip.unit, strip.key, strip.dirty = unit, key, true
        strip.plate = plate
        strip:Show()
    end
    -- The periodic reread also covers token reuse and changes in aura access.
    if strip.dirty or now >= strip.nextScan then
        local ok, err = pcall(scan, strip, unit, now)
        if not ok then addon.GateProbeSet("timer_scan_error", issecretvalue(err) and "restricted error" or tostring(err)) end
        if (not ok or #strip.effects == 0) and unit ~= "target" then
            local valid, matches = pcall(UnitIsUnit, unit, "target")
            if valid and not issecretvalue(matches) and matches == true then
                ok, err = pcall(scan, strip, "target", now)
                if not ok then addon.GateProbeSet("timer_scan_error", issecretvalue(err) and "restricted error" or tostring(err)) end
            end
        end
        strip.scanFailed = not ok
        if not ok then wipe(strip.effects) end
        strip.dirty, strip.nextScan = false, now + 1
    end
    -- A tag at the line's right end leaves the icons what is left of it
    -- (row.tagWidth, from the last update); hover still lists every debuff.
    local fit = visibleTimers
    local tagWidth = row.tagWidth or 0
    if tagWidth > 0 then
        -- At least one, so readable debuffs never hand the line to WoW's display.
        fit = math.max(1, math.min(fit, math.floor((layout.lineWidth + 4 - tagWidth) / (layout.slotWidth + layout.gap))))
    end
    local used = 0
    for _, effect in ipairs(strip.effects) do
        if used == fit then break end
        local remaining = effect.expirationTime and effect.expirationTime - now
        if not remaining or remaining > 0 then
            used = used + 1
            local slot = strip.slots[used]
            slot.icon:SetTexture(effect.icon)
            slot.icon:Show()
            setSweep(slot, effect)
        end
    end
    for i = used + 1, visibleTimers do
        strip.slots[i].icon:Hide()
        setSweep(strip.slots[i])
    end
    addon.UseCombatTimers(row, used == 0)
    local mode = used > 0 and "direct" or strip.managed and strip.managed.unit and "native" or "empty"
    if strip.lastMode ~= mode then
        strip.lastMode = mode
        addon.GateProbeSet("timer_display", mode)
    end
end

function addon.AddSpellTimerDetails(row)
    local strip = row.spellTimers
    if not strip or not strip.unit then return end
    local now, first = GetTime(), true
    for _, effect in ipairs(strip.effects) do
        local remaining = effect.expirationTime and effect.expirationTime - now
        if not remaining or remaining > 0 then
            if first then
                GameTooltip:AddLine("Your debuffs", 1, 0.82, 0)
                first = false
            end
            local label = remaining and timeLeft(remaining) or ""
            if effect.duration then
                local value = effect.duration:GetRemainingDuration()
                if issecretvalue(value) and secondsFormatter() then
                    local ok, formatted = pcall(formatter.Format, formatter, value)
                    if ok then label = formatted end
                elseif not issecretvalue(value) and type(value) == "number" and value > 0 then
                    label = timeLeft(value)
                end
            end
            GameTooltip:AddDoubleLine(effect.name, label, 1, 1, 1, 1, 1)
        end
    end
end
