-- Run from the addon directory with Lua 5.1.
local addon, now, secret, tooltip = {}, 100, {}, {}
local function noop() end
addon.GateProbeSet = noop
addon.GateProbe = noop
function UnitClass() return "Warlock", "WARLOCK" end
C_Spell = { GetSpellName = function(id) return id == 172 and "Corruption" or nil end }
AuraContainerSortMethod = {ExpirationOnly = 5}
local function region()
    return {
        SetSize = function(self, w, h) self.width, self.height = w, h end,
        SetPoint = function(self, ...) self.point = {...} end,
        EnableMouse = noop,
        SetEditModePreviewEnabled = noop,
        UpdateAllAuras = function(self) self.fullUpdates = (self.fullUpdates or 0) + 1 end,
        SetFlowLayoutMaximumLineSize = function(self, size) self.maxLine = size end,
        SetAllPoints = function(self, to) self.allPoints = to or true end,
        SetColorTexture = noop,
        SetWidth = noop, SetJustifyH = noop, SetMaxLines = noop, ClearAllPoints = noop,
        SetCooldown = function(self, start, length) self.start, self.length, self.object = start, length, nil end,
        SetCooldownFromDurationObject = function(self, d) self.start, self.length, self.object = nil, nil, d end,
        Clear = function(self) self.start, self.length, self.object = nil, nil, nil end,
        SetHideCountdownNumbers = function(self, hide) self.noNumbers = hide end,
        SetReverse = function(self, reverse) self.reverse = reverse end,
        SetDrawEdge = function(self, edge) self.edge = edge end,
        SetDrawBling = function(self, bling) self.bling = bling end,
        SetUnit = function(self, unit) self.bound = unit end,
        SetAuraGroupCandidateFilters = function(self, _, filters) self.filters = filters end,
        AddAuraGroup = function(self, _, filter, options)
            self.filter, self.options, self.filters = filter, options, options.candidateFilters
            local button = region()
            button.SetIcon, button.SetSpellName = noop, noop
            button.SetDurationText = function(b, text) b.durationText = text end
            if not NO_COOLDOWN_HOOK then
                button.SetDurationCooldown = function(b, cooldown) b.cooldown = cooldown end
            end
            options.initializeFrame(button)
            self.button = button
        end,
        CreateTexture = function() return region() end,
        CreateFontString = function() return region() end,
        SetScript = function(self, event, fn) self[event] = fn end,
        RegisterUnitEvent = function(self, _, unit) self.unitEvent = unit end,
        UnregisterEvent = function(self) self.unitEvent = nil end,
        Show = function(self) self.shown = true end,
        Hide = function(self) self.shown = false end,
        SetText = function(self, text) self.text = text end,
        SetTexture = function(self, icon) self.texture = icon end,
    }
end
function CreateFrame(kind, _, _, template)
    local frame = region()
    frame.kind, frame.template = kind, template
    return frame
end
function GetTime() return now end
function issecretvalue(value) return value == secret end
function UnitIsUnit(a, b) return a == "raid7" and b == "player" end
function wipe(t) for k in pairs(t) do t[k] = nil end end
GameTooltip = {
    GetBottom = function() return 100 end,
    AddLine = noop,
    AddDoubleLine = function(_, name, time) tooltip[#tooltip + 1] = name .. " " .. time end,
}
UIParent = { GetHeight = function() return 1080 end }
local function aura(name, source, expires, icon, total)
    return { name = name, sourceUnit = source, expirationTime = expires, icon = icon or 10, duration = total }
end
-- Blizzard's debuff sweep over the whole icon: reversed, with an edge, and
-- never its countdown numbers.
local function isTimerSweep(sweep, icon)
    return sweep.kind == "Cooldown" and sweep.template == "CooldownFrameTemplate"
        and sweep.allPoints == icon and sweep.noNumbers == true and sweep.reverse == true
        and sweep.edge == true and sweep.bling == false
end
local auras = {
    nameplate1 = {
        aura("Frostbolt", "party1", 101), aura("Pet bite", "pet", 101),
        aura("Vehicle shot", "vehicle", 101), aura("Hidden caster", secret, 101),
        aura("Permanent", "player", 0), aura("Hidden timer", "player", secret),
        aura("Expired", "player", 99), secret,
    },
    nameplate2 = {},
}
for i = 6, 1, -1 do
    table.insert(auras.nameplate1, aura("Spell " .. i, "player", now + i, i, 10))
end
C_UnitAuras = { GetUnitAuras = function(unit, filter)
    assert(filter == "HARMFUL|PLAYER|INCLUDE_NAME_PLATE_ONLY")
    return assert(auras[unit], "restricted")
end }
assert(loadfile("CombatSpellTimers.lua"))("GoblinEyeTargetWatch", addon)
assert(loadfile("SpellTimers.lua"))("GoblinEyeTargetWatch", addon)
local row = { health = region() }
local function update(unit, key)
    addon.UpdateSpellTimers(row, unit or "nameplate1", key or "first", now)
end
update()
local strip = row.spellTimers
assert(strip.unitEvent == "nameplate1" and #strip.effects == 8)
-- Eight slots: the six timed spells soonest first, then the two without a timer.
assert(#strip.slots == 8)
-- Each sweep runs from the debuff's start to its end: the six timed spells.
for i = 1, 6 do
    local slot = strip.slots[i]
    assert(slot.icon.shown and slot.icon.texture == i)
    assert(slot.sweep.start == now + i - 10 and slot.sweep.length == 10)
end
-- No timing the game will share: a bare icon.
for i = 7, 8 do
    local slot = strip.slots[i]
    assert(slot.icon.shown and slot.icon.texture == 10 and not slot.sweep.start and not slot.sweep.object)
end
-- One line of eight 16px icons: the raid frame's bottom line, 135x16, 30px
-- down its health fill.
assert(strip.width == 135 and strip.height == 16)
assert(strip.point[1] == "TOPLEFT" and strip.point[2] == 3 and strip.point[3] == -30)
for i, slot in ipairs(strip.slots) do
    local p = slot.icon.point
    assert(p[1] == "TOPLEFT" and p[4] == (i - 1) * 17 and p[5] == 0)
    assert(slot.icon.width == 16 and slot.icon.height == 16)
    assert(isTimerSweep(slot.sweep, slot.icon) and slot.text == nil)
end
addon.AddSpellTimerDetails(row)
assert(#tooltip == 8 and tooltip[6] == "Spell 6 6s" and tooltip[8] == "Hidden timer ")
-- A tag at the line's right end (52px with its spacing) leaves room for five
-- icons, soonest first; hover still lists all eight. Without it, all eight.
row.tagWidth = 52
strip:OnEvent()
update()
for i = 1, 8 do assert(strip.slots[i].icon.shown == (i <= 5)) end
row.tagWidth = 0
strip:OnEvent()
update()
for i = 1, 8 do assert(strip.slots[i].icon.shown) end
-- Even a tag too wide for any icon leaves the first one.
row.tagWidth = 200
strip:OnEvent()
update()
assert(strip.slots[1].icon.shown and not strip.slots[2].icon.shown)
row.tagWidth = nil
strip:OnEvent()
update()
-- An unchanged debuff keeps its sweep turning instead of restarting it.
strip.slots[3].sweep.start = "running"
strip:OnEvent()
update()
assert(strip.slots[3].sweep.start == "running")
now = 101.25
update()
assert(strip.slots[1].icon.texture == 2 and strip.slots[1].sweep.start == 92 and strip.slots[1].sweep.length == 10)
-- A refresh restarts the sweep at the new length.
auras.nameplate1 = { aura("Spell 2", "player", now + 15, 2, 15) }
strip:OnEvent()
update()
assert(strip.slots[1].sweep.start == now and strip.slots[1].sweep.length == 15)
assert(not strip.slots[2].icon.shown and not strip.slots[2].sweep.start)
update("nameplate2", "second")
assert(strip.unitEvent == "nameplate2" and not strip.slots[1].icon.shown and not strip.slots[1].sweep.start)
auras.nameplate2 = { aura("New enemy", "player", now + 4, nil, 4) }
update("nameplate2", "replacement")
assert(strip.slots[1].sweep.start == now and strip.slots[1].sweep.length == 4)
auras.nameplate2 = nil
strip:OnEvent()
update("nameplate2", "replacement")
assert(#strip.effects == 0 and not strip.slots[1].icon.shown and not strip.slots[1].sweep.start)
addon.ClearSpellTimers(row)
assert(not strip.shown and not strip.unitEvent and not strip.unit)
update()
assert(strip.shown and strip.slots[1].sweep.start == now and strip.slots[1].sweep.length == 15)
-- Restricted list, readable indexed aura, aliased caster and native-only timer.
local duration = { GetRemainingDuration = function() return 9 end }
C_UnitAuras.GetUnitAuras = function() error("unavailable") end
C_UnitAuras.GetAuraDataByIndex = function(_, i)
    if i == 1 then
        local found = aura("Root", "raid7", secret, 90)
        found.auraInstanceID = 8
        return found
    end
end
C_UnitAuras.GetAuraDuration = function(_, id) assert(id == 8) return duration end
strip:OnEvent()
update()
local first = strip.slots[1]
-- WoW's own duration object drives the sweep when the times are hidden.
assert(first.icon.shown and first.icon.texture == 90 and first.sweep.object == duration and not first.sweep.start)
addon.AddSpellTimerDetails(row)
assert(tooltip[#tooltip] == "Root 9s")
-- A readable end with a hidden length also uses the duration object.
C_UnitAuras.GetAuraDataByIndex = function(_, i)
    if i == 1 then
        local found = aura("Root", "raid7", now + 9, 90, secret)
        found.auraInstanceID = 8
        return found
    end
end
first.sweep:Clear()
first.source = nil
strip:OnEvent()
update()
assert(first.sweep.object == duration and not first.sweep.start)
-- A successful cast alone must never create a timer. Require a real aura on the enemy.
C_UnitAuras.GetAuraDataByIndex = nil
C_Spell = { GetSpellName = function() return "Test spell" end }
addon.NoteTimerCast(123)
local found = aura("Test spell", "party1", now + 12, 77, 12)
found.isHarmful = true
C_UnitAuras.GetUnitAuraBySpellID = function(_, id) assert(id == 123) return found end
strip:OnEvent()
update()
assert(not first.icon.shown and not first.sweep.object and not first.sweep.start)
found.sourceUnit = "player"
strip:OnEvent()
update()
assert(first.icon.texture == 77 and first.sweep.start == now and first.sweep.length == 12)
-- If the confirmed target has readable auras, use them for its nameplate.
function UnitIsUnit(a, b) return a == "nameplate1" and b == "target" end
C_UnitAuras.GetUnitAuraBySpellID = nil
C_UnitAuras.GetUnitAuras = function(unit)
    if unit == "target" then return {found} end
    error("nameplate unreadable")
end
strip:OnEvent()
update()
assert(first.icon.shown and first.sweep.start == now and first.sweep.length == 12)
-- Direct reads denied on both the nameplate and target. The secure renderer
-- stays bound to the real enemy and only admits personal character spell IDs.
C_UnitAuras.GetUnitAuras = function() error("restricted") end
addon.NoteCombatTimerRank(6222, "Corruption")
addon.NoteCombatTimerRank(3110, "Firebolt") -- imp
strip:OnEvent()
update()
local native = assert(strip.managed).frame
assert(native.shown and native.bound == "nameplate1")
assert(native.filter == "HARMFUL|PLAYER|INCLUDE_NAME_PLATE_ONLY")
assert(native.filters.includeSpellIDs[172] and native.filters.includeSpellIDs[6222])
assert(not native.filters.includeSpellIDs[3110])
assert(native.options.maxFrameCount == 8 and native.options.sortMethod == 5)
-- Blizzard's flow layout (AnchorUtil.ApplyFlowLayout): a slot starts a new
-- line when the line so far, gaps included, plus that slot would pass the
-- maximum. Replayed with the managed display's own sizes and spacing, its eight
-- slots must land exactly where the directly read strip draws them.
do
    local opts, button = native.options.layout, native.button
    local w, h, maxLine = button.width, button.height, native.maxLine
    local x, y, lineSize, lineCross, right, bottom = 0, 0, 0, 0, 0, 0
    for i = 1, native.options.maxFrameCount do
        local nextSize = lineSize > 0 and lineSize + w or w
        if lineSize > 0 and nextSize > maxLine then
            y = y + lineCross + opts.lineSpacing
            lineSize, lineCross, nextSize = 0, 0, w
        end
        local slot = strip.slots[i].icon.point
        assert(lineSize == slot[4] and -y == slot[5], "managed slot " .. i .. " is off the strip grid")
        right = math.max(right, nextSize)
        lineSize, lineCross = nextSize + opts.elementSpacing, math.max(lineCross, h)
        bottom = y + lineCross
    end
    assert(right == strip.width and bottom == strip.height)
end
assert(native.button.width == 16 and native.button.height == 16 and native.maxLine == 135)
-- In combat WoW runs the same sweep from the debuff itself. No countdown text.
local nativeIcon = native.button.cooldown.allPoints
assert(isTimerSweep(native.button.cooldown, nativeIcon) and nativeIcon.width == 16)
assert(native.button.durationText == nil)
local oldCreate, hover = CreateFrame
function CreateFrame(kind, name, parent, template)
    local frame = oldCreate(kind, name, parent, template)
    if parent == GameTooltip then hover = frame end
    return frame
end
addon.ShowCombatTimerDetails(row)
assert(hover.shown and hover.bound == "nameplate1" and hover.options.maxFrameCount == math.huge)
-- The hover list keeps one full-width entry per line with no gap between them.
assert(hover.maxLine == 205 and hover.button.width == 205 and hover.options.layout.lineSpacing == 0)
-- Hover is the extra detail: it keeps the exact time left as text.
assert(hover.button.durationText and not hover.button.cooldown)
addon.HideCombatTimerDetails(row)
assert(not hover.shown and hover.bound == "none")
update("nameplate2", "new")
assert(native.bound == "nameplate2")
addon.ClearSpellTimers(row)
assert(not native.shown and native.bound == "none")

-- Enemy A and enemy B are already visible when the player tabs between them.
-- The native binding follows each actual plate on both the frame and hover.
local rowB = { health = region() }
local rows = { row, rowB }
addon.UpdateSpellTimers(row, "target", "A", now, "nameplate1")
addon.UpdateSpellTimers(rowB, "nameplate2", "B", now, "nameplate2")
local nativeB = rowB.spellTimers.managed.frame
assert(native.bound == "nameplate1" and nativeB.bound == "nameplate2")
addon.SpellTimerSelectionChanged(rows, "PLAYER_TARGET_CHANGED")
assert(row.spellTimers.dirty and rowB.spellTimers.dirty)
addon.UpdateSpellTimers(row, "nameplate1", "A", now, "nameplate1")
addon.UpdateSpellTimers(rowB, "target", "B", now, "nameplate2")
assert(native.bound == "nameplate1" and nativeB.bound == "nameplate2")
assert(nativeB.fullUpdates == 1)
addon.ShowCombatTimerDetails(rowB)
assert(hover.bound == "nameplate2")
addon.HideCombatTimerDetails(rowB)

-- Without a matching plate, both the row key and WoW unit token can remain
-- literally "target". One explicit refresh is required even before UNIT_AURA.
addon.UpdateSpellTimers(row, "target", "target", now)
local before = native.fullUpdates or 0
addon.SpellTimerSelectionChanged(rows, "PLAYER_TARGET_CHANGED")
addon.UpdateSpellTimers(row, "target", "target", now)
assert(native.bound == "target" and native.fullUpdates == before + 1)
addon.UpdateSpellTimers(row, "target", "target", now)
assert(native.fullUpdates == before + 1)

-- A client without the sweep hook puts WoW's countdown on the icon instead.
NO_COOLDOWN_HOOK = true
local rowC = { health = region() }
addon.UpdateSpellTimers(rowC, "nameplate3", "C", now)
local oldButton = rowC.spellTimers.managed.frame.button
assert(oldButton.durationText and oldButton.durationText.point[1] == "CENTER" and not oldButton.cooldown)
NO_COOLDOWN_HOOK = nil
print("personal spell timer tests passed")
