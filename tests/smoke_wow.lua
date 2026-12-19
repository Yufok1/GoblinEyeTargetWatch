-- Loads Emanate.lua against a fake WoW API and drives it: login, plates of
-- different kinds of mob appearing, moving and changing size, casts, hits,
-- GoblinEye row signals, deaths, every slash command, test mode, off/on.
-- Catches Lua errors and bad API arguments, and checks:
--   * each kind of mob gets the look that fits it
--   * the effect frames sit behind the plate (BACKGROUND, level 0) and are
--     anchored to the health bar, at the bar's scale
--   * the core is told the bar's real size and where it is
--   * nothing is ever drawn at full alpha over the bar or the name
--   * the per-frame path allocates nothing
-- Usage: lua5.1 tests/smoke_wow.lua <Emanate|GoblinEyeTargetWatch>
local ADDON = arg[1] or "Emanate"
local calls = { SetPoint = 0, SetTexCoord = 0, SetSize = 0, SetParent = 0 }
local function check(cond, msg) if not cond then error(msg, 3) end end

local Region = {}
Region.__index = Region
function Region:SetPoint(p, rel, rp, x, y)
  calls.SetPoint = calls.SetPoint + 1
  check(type(p) == "string", "SetPoint point")
  if x ~= nil then check(type(x) == "number" and x == x and type(y) == "number" and y == y, "SetPoint offsets") end
  self.anchor = rel
end
function Region:SetSize(w, h) calls.SetSize = calls.SetSize + 1; check(w > 0 and h > 0 and w < 2000, "SetSize") end
function Region:SetTexCoord(a, b, c, d)
  calls.SetTexCoord = calls.SetTexCoord + 1
  check(a >= 0 and a <= 1 and b >= 0 and b <= 1 and c >= 0 and c <= 1 and d >= 0 and d <= 1, "SetTexCoord range")
end
function Region:SetVertexColor(r, g, b) check(r >= 0 and r <= 1.001 and g >= 0 and g <= 1.001 and b >= 0 and b <= 1.001, "color") end
function Region:SetAlpha(a) if not (a >= 0 and a <= 1.001) then error("alpha " .. a, 2) end; self.alpha = a end
function Region:SetDrawLayer(l, s) check(l == "ARTWORK" and s >= -8 and s <= 7, "draw layer") end
local blends = { ADD = 0, BLEND = 0 }
local rotations = 0
function Region:SetRotation(a)
  check(type(a) == "number" and a == a and a > -10 and a < 10, "SetRotation")
  if a ~= 0 then rotations = rotations + 1 end
end
function Region:SetBlendMode(m) check(m == "ADD" or m == "BLEND", "blend"); blends[m] = blends[m] + 1 end
local texSet = {}
function Region:SetTexture(p) check(type(p) == "string", "texture path"); self.tex = p; texSet[p] = (texSet[p] or 0) + 1 end
function Region:GetTexture() return self.tex end
function Region:SetParent(p) calls.SetParent = calls.SetParent + 1; check(type(p) == "table", "SetParent"); self.parent = p end
function Region:SetFrameStrata(s) self.strata = s end
function Region:SetFrameLevel(l) self.level = l end
function Region:SetColorTexture() end
for _, m in ipairs({ "Show", "Hide", "ClearAllPoints", "RegisterEvent", "UnregisterEvent", "SetAllPoints",
  "SetWidth", "SetText" }) do Region[m] = function() end end
function Region:SetScale(s) check(s > 0, "scale"); self.scale = s end
function Region:GetScale() return self.scale or 1 end
function Region:GetEffectiveScale() return self.es or 1 end
function Region:GetCenter() return self.cx or 500, self.cy or 400 end
function Region:GetSize() return self.w or 110, self.h or 10 end
function Region:GetWidth() return 1920 end
function Region:GetHeight() return 1080 end
function Region:GetFrameStrata() return "BACKGROUND" end
function Region:GetFrameLevel() return 3 end
-- fields the fake writes are made up front, so the fake's own bookkeeping
-- doesn't show up as the addon allocating when a texture is first used
function Region:CreateTexture() return setmetatable({ anchor = false, alpha = 0, parent = false, tex = false }, Region) end
function Region:CreateFontString() return setmetatable({}, Region) end
function Region:SetScript(name, fn) self[name] = fn end
-- the probes' copy box
function Region:SetMultiLine() end
function Region:SetAutoFocus() end
function Region:SetFontObject() end
function Region:SetText(t) self.text = t end
function Region:Show() self.shown = true end
function Region:Hide() self.shown = false end
function Region:SetFocus() end
function Region:HighlightText() end

local frames = {}
function CreateFrame() local f = setmetatable({}, Region); frames[#frames + 1] = f; return f end
WorldFrame = CreateFrame()
UIParent = CreateFrame()
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) if os.getenv("VERBOSE") then print(m) end end }
SlashCmdList = {}
local now = 0
function GetTime() return now end
function debugprofilestop() return os.clock() * 1000 end
function issecretvalue(v) return v == "SECRET" end
function InCombatLockdown() return false end
function GetBuildInfo() return "1.60.1", "70938", "", 16001 end
date = os.date

-- The mobs: what each plate is, and what look it should get.
local MOBS = {
  nameplate1 = { type = "Beast", family = "Wolf", want = "fang" },          -- Elder Crag Coyote
  nameplate2 = { type = "Humanoid", want = "warband" },                     -- an ogre
  nameplate3 = { type = "Demon", family = "Felhunter", want = "felfire" },
  nameplate4 = { type = "SECRET", want = "void" },                          -- unreadable: falls back
  nameplate5 = { player = true, class = "MAGE", type = "Humanoid", want = "arcane" },
  nameplate6 = { type = "Undead", want = "bone" },
  nameplate7 = { type = "Beast", family = "Spider", want = "venom" },
  nameplate8 = { type = "Mechanical", want = "circuit" },
  nameplate9 = { type = "Elemental", want = "tempest", barless = true },     -- no health bar found
}
local plates, bars = {}, {}
C_NamePlate = { GetNamePlateForUnit = function(u) return plates[u] end }
function UnitCanAttack(_, u) return u ~= "nameplate10" end
function UnitIsUnit(a, b) return (a == "nameplate1" and b == "target") or (a == "nameplate2target" and b == "player") end
function UnitClassification(u) return u == "nameplate6" and "rare" or "normal" end
function UnitCreatureType(u) return MOBS[u] and MOBS[u].type or "Beast" end
function UnitCreatureFamily(u) return MOBS[u] and MOBS[u].family end
function UnitIsPlayer(u) return MOBS[u] and MOBS[u].player or false end
function UnitClass(u) return "x", MOBS[u] and MOBS[u].class or "WARRIOR" end
function UnitIsDead(u) return u == "nameplate1" end
function UnitIsTapDenied(u) return u == "nameplate7" end
function UnitAffectingCombat() return true end

local parent = {}
for _, f in ipairs({ "Glyphs.lua", "Sprites.lua", "Shapes.lua", "Core.lua", "Themes.lua", "Emanate.lua" }) do
  assert(loadfile("Emanate/" .. f))(ADDON, parent)
end
local ns = parent.Emanate
local driver
for _, f in ipairs(frames) do if f.OnEvent then driver = f end end
local function fire(ev, a) driver.OnEvent(driver, ev, a) end
local function frame(dt) now = now + dt; if driver.OnUpdate then driver.OnUpdate(driver, dt) end end

fire("ADDON_LOADED", ADDON)
fire("PLAYER_LOGIN")
-- Off by default (asked in game, 2026-12-15): nothing runs until turned on.
do
  local first = (ADDON == "Emanate") and EmanateDB or GoblinEyeTargetWatchDB.nameplateFx
  assert(first.enabled == false and first.offByDefault == true, "effects should start off")
  assert(ns.State() == nil, "effects built while off")
end
ns.Command("on")
local sim, unitEm, emFrames, field = ns.State()
for i = 1, 10 do
  local u = "nameplate" .. i
  local plate = CreateFrame()
  local bar = CreateFrame()
  -- a near mob has a big bar, a far one a small bar
  bar.w, bar.h, bar.es = 80 + i * 10, 8 + i % 3, 0.7 + i * 0.06
  bar.cx, bar.cy = 200 + i * 120, 300 + i * 20
  if not (MOBS[u] and MOBS[u].barless) then plate.UnitFrame = { healthBar = bar } end
  plates[u], bars[u] = plate, bar
  fire("NAME_PLATE_UNIT_ADDED", u)
end
fire("NAME_PLATE_UNIT_ADDED", "SECRET")
assert(unitEm.nameplate10 == nil, "friendly mob got an effect")

-- each kind of mob gets its own look
local seen = {}
for u, m in pairs(MOBS) do
  local e = assert(unitEm[u], u .. " has no effect")
  local got = sim.eTheme[e].name
  assert(got == m.want, string.format("%s (%s/%s) got %s, wants %s", u, tostring(m.type), tostring(m.family), got, m.want))
  seen[got] = true
end
local n = 0
for _ in pairs(seen) do n = n + 1 end
assert(n == 9, "nine different mobs should get nine different looks, got " .. n)

-- critters and pets get no effect (0.65: their look went with the creatures)
for i, ct in ipairs({ "Critter", "Wild Pet", "Non-combat Pet" }) do
  local u = "nameplate" .. (20 + i)
  MOBS[u] = { type = ct }
  local plate, bar = CreateFrame(), CreateFrame()
  bar.w, bar.h, bar.es, bar.cx, bar.cy = 100, 9, 1, 300 + i * 50, 700
  plate.UnitFrame = { healthBar = bar }
  plates[u], bars[u] = plate, bar
  fire("NAME_PLATE_UNIT_ADDED", u)
  assert(unitEm[u] == nil, ct .. " got an effect")
  MOBS[u] = nil
end

-- 0.74: a mob whose kind is secret when its plate comes in gets its own look
-- once the kind can be read, within 8 seconds; after that it keeps what it has
do
  local function addMob(u, m)
    MOBS[u] = m
    local plate, bar = CreateFrame(), CreateFrame()
    bar.w, bar.h, bar.es, bar.cx, bar.cy = 100, 9, 1, 900, 700
    plate.UnitFrame = { healthBar = bar }
    plates[u], bars[u] = plate, bar
    fire("NAME_PLATE_UNIT_ADDED", u)
    return assert(unitEm[u], u .. " got no effect")
  end
  local function look(u) return sim.eTheme[unitEm[u]].name end
  addMob("nameplate31", { type = "SECRET", family = "SECRET" })
  assert(look("nameplate31") == "void", "a secret mob starts on the neutral look")
  for _ = 1, 30 do frame(1 / 60) end
  MOBS.nameplate31 = { type = "Beast", family = "Boar" }
  for _ = 1, 120 do frame(1 / 60) end
  assert(look("nameplate31") == "boar", "a mob read late got " .. look("nameplate31"))
  addMob("nameplate32", { type = "SECRET", family = "SECRET" })
  for _ = 1, 9 * 60 do frame(1 / 60) end
  MOBS.nameplate32 = { type = "Beast", family = "Boar" }
  for _ = 1, 120 do frame(1 / 60) end
  assert(look("nameplate32") == "void", "a mob read after 8 s should keep its look, not flip mid-fight")
  for _, u in ipairs({ "nameplate31", "nameplate32" }) do
    fire("NAME_PLATE_UNIT_REMOVED", u)
    assert(unitEm[u] == nil, u .. " not removed")
    MOBS[u] = nil
  end
end

for _ = 1, 120 do frame(1 / 60) end

-- frames: behind the plate, anchored to the bar, at the bar's scale
assert(field.strata == "BACKGROUND" and field.level == 0, "field is not behind the plates")
for u, e in pairs(unitEm) do
  local f = emFrames[e]
  assert(f.strata == "BACKGROUND" and f.level == 0, u .. " effect is not behind the plate")
  if not MOBS[u].barless then
    assert(f.anchor == bars[u], u .. " effect is not anchored to its health bar")
    assert(math.abs(f.scale - bars[u].es) < 0.02, u .. " effect is not at the bar's scale")
    assert(math.abs(sim.eW[e] * 2 - bars[u].w) < 0.01 and math.abs(sim.eH[e] * 2 - bars[u].h) < 0.01,
      u .. " core was not told the bar's size")
    assert(math.abs(sim.eCX[e] - bars[u].cx * bars[u].es) < 0.01, u .. " core has the wrong bar position")
  else
    assert(f.anchor == plates[u], u .. " barless effect should sit on the plate")
  end
end

-- the bar moves and grows (the mob walks toward you): the core follows
bars.nameplate2.cx, bars.nameplate2.w, bars.nameplate2.es = 900, 140, 1.1
for _ = 1, 30 do frame(1 / 60) end
local e2 = unitEm.nameplate2
assert(math.abs(sim.eW[e2] - 70) < 0.01 and math.abs(emFrames[e2].scale - 1.1) < 0.02, "bar growth not followed")

-- far zoom: everything is drawn bigger, by the camera distance, or by the bar
-- being small on screen, whichever is bigger
local function settle() for _ = 1, 150 do frame(1 / 60) end end
local function near(a, b, what) assert(math.abs(a - b) < 0.03, string.format("%s: x%.3f, wants x%.3f", what, a, b)) end
local e8 = unitEm.nameplate8                       -- 160 wide at 1.18: 189 on screen
local e1v = unitEm.nameplate1                      -- 90 wide at 0.76: 68 on screen
settle()
near(sim.eView[e8], 1, "no camera reading, a big bar")
near(sim.eView[e1v], 90 / (90 * 0.76), "a small bar is drawn as if 90 wide")
function GetCameraZoom() return 36 end
settle()
-- modest: (yards / 18) ^ 0.4, at most x1.5 (asked in game: zooming out made
-- it far too big); x1.36 at 39 yards, the farthest zoom in a 16001 probe
local at36 = (36 / 18) ^ 0.4
near(sim.eView[e8], at36, "camera 36 yards out")
near(sim.eView[e1v], at36, "camera 36 yards out, small bar")
assert(sim.eG[e8] > at36 * 0.99 * sim.eW[e8] / ns.Core.REF_W, "the view reaches the core's sizes")
function GetCameraZoom() return 39 end
settle()
near(sim.eView[e8], (39 / 18) ^ 0.4, "camera 39 yards out")
function GetCameraZoom() return 200 end
settle()
near(sim.eView[e8], 1.5, "never more than x1.5 at 100%")
-- zooming out: the size follows the camera every frame, in step with the
-- plate, and never goes past where it ends up
local zoomPeak, zoomEnd = 0, (39 / 18) ^ 0.4
for k = 0, 60 do
  local z = 15 + 24 * k / 60
  GetCameraZoom = function() return z end
  frame(1 / 60)
  if sim.eView[e8] > zoomPeak then zoomPeak = sim.eView[e8] end
  assert(math.abs(sim.eView[e8] - math.max(1, (z / 18) ^ 0.4)) < 0.001, "size lags or leads the camera")
end
assert(zoomPeak <= zoomEnd + 0.001, "zooming out overshot")
function GetCameraZoom() return "SECRET" end       -- unreadable: the max zoom setting stands in
C_CVar = { GetCVar = function(k) return k == "cameraDistanceMaxZoomFactor" and "1.9" or nil end }
settle()
near(sim.eView[e8], (1.9 * 15 / 18) ^ 0.4, "max zoom setting 1.9")
GetCameraZoom, C_CVar = nil, nil
function GetCVar() error("broken") end
settle()
near(sim.eView[e8], 1, "nothing readable: drawn at the bar's size")
GetCVar = nil

fire("UNIT_SPELLCAST_START", "nameplate2")
fire("UNIT_HEALTH", "nameplate1")
fire("UNIT_HEALTH", "SECRET")
fire("UNIT_SPELLCAST_START", "SECRET")
fire("PLAYER_REGEN_DISABLED")
fire("PLAYER_TARGET_CHANGED")
assert(sim.tTarget[unitEm.nameplate1] == 1, "target not seen")
assert(sim.tOnYou[unitEm.nameplate2] == 1, "a mob looking at you not seen")
assert(sim.tTapped[unitEm.nameplate7] == 1, "tapped mob not seen")
for k = 1, 120 do
  ns.NoteRow("nameplate1", k % 40 < 20, "lethal", false, k > 60, true, false, false, false,
    false, 2, false, true, k > 90, true, false, k > 50 and "closing" or nil)
  ns.NoteRow("nameplate3", true, "heal", false, false, false, true, k > 30, k > 80,
    false, 0, true, false, false, true, true, "opening", nil, nil, nil, k > 40)
  ns.NoteRow("nameplate5", k > 20, "cc", true, true, true, false, false, false,
    k > 50, 0, false, false, false, true, false, nil)
  ns.NoteRow("nameplate4", "SECRET", "SECRET", "SECRET", "SECRET", "SECRET", "SECRET", "SECRET",
    "SECRET", "SECRET", "SECRET", "SECRET", "SECRET", "SECRET", "SECRET", "SECRET", "SECRET")
  frame(1 / 60)
end
local e1, e3, e5 = unitEm.nameplate1, unitEm.nameplate3, unitEm.nameplate5
assert(sim.tTeam[e1] == 2 and sim.tQuest[e1] == 1 and sim.tKick[e1] == 1 and sim.tTrend[e1] == 1, "GoblinEye row signals lost")
assert(sim.tHealer[e3] == 1 and sim.tOom[e3] == 1 and sim.tOnPet[e3] == 1 and sim.tRare[e3] == 1, "healer row signals lost")
assert(sim.tOnHealer[e3] == 1, "on your healer not passed")
assert(sim.eCastKind[e3] == 3 and sim.eCastKind[e5] == 5, "cast kinds not passed (heal, can't be kicked)")
assert(sim.tNemesis[e5] == 1, "nemesis not passed")
assert(sim.tNemesis[unitEm.nameplate4] == 0 and sim.tTeam[unitEm.nameplate4] == 0, "secret values must count as off")
fire("UNIT_SPELLCAST_INTERRUPTED", "nameplate5")
assert(sim.eCastKind[e5] == 0, "interrupted cast still showing")

-- Goblin Eye's range band: a mob 40 to 60 yards out reaches less; no band, full size
for _ = 1, 3 do ns.NoteRow("nameplate3", false, nil, false, false, false, false, false, false,
  false, 0, false, false, false, false, false, nil, 40, 60) end
near(sim.eRange[e3], 0.75, "40-60 yards")
ns.NoteRow("nameplate3", false, nil, false, false, false, false, false, false,
  false, 0, false, false, false, false, false, nil, "SECRET", nil)
near(sim.eRange[e3], 1, "a secret range band counts as near")

-- you standing still: only when nothing says you move, turn or look around,
-- and your facing can be read; then a lone mob's bar moving is the mob, not you
local facing, moving = 1.0, false
function IsPlayerMoving() return moving end
function GetPlayerFacing() return facing end
local speeds = { player = 0, nameplate3 = 7, nameplate2 = "SECRET" }
function GetUnitSpeed(u) return speeds[u] end
for _ = 1, 40 do frame(1 / 60) end
assert(sim.selfStill == true, "standing still not seen")
fire("PLAYER_STARTED_TURNING"); frame(1 / 60)
assert(sim.selfStill == false, "turning not seen")
fire("PLAYER_STOPPED_TURNING"); for _ = 1, 40 do frame(1 / 60) end
assert(sim.selfStill == true, "stopped turning not seen")
facing = 1.2; frame(1 / 60)
assert(sim.selfStill == false, "a mouse turn not seen")
for _ = 1, 40 do frame(1 / 60) end
moving = true; frame(1 / 60)
assert(sim.selfStill == false, "moving not seen")
moving = false; for _ = 1, 40 do frame(1 / 60) end
facing = "SECRET"; frame(1 / 60)
assert(sim.selfStill == false, "unreadable facing must not count as still")
facing = 1.2; for _ = 1, 40 do frame(1 / 60) end
assert(sim.selfStill == true)
assert(sim.eMobSpeed[e3] == 7 and sim.eMobSpeed[unitEm.nameplate2] == -1, "mob speeds: read, and secret as unknown")
GetPlayerFacing, IsPlayerMoving = nil, nil
frame(1 / 60)
assert(sim.selfStill == false, "nothing readable: not still")

-- the bar's position unreadable (as on 16001: GetCenter on a nameplate bar
-- errors): our own frame, anchored on the bar, stands in; then the plate;
-- with none, motion runs on the mob's own speed and a hard stop still bursts
local bar3, plate3, f3 = bars.nameplate3, plates.nameplate3, emFrames[e3]
bar3.GetCenter = function() error("secret position") end
frame(1 / 60)
assert(sim.eWorld[e3], "own frame should stand in for the bar")
f3.GetCenter = function() error("secret position") end
plate3.cx, plate3.cy = 640, 410
frame(1 / 60)
assert(sim.eWorld[e3] and math.abs(sim.eCX[e3] - 640) < 1, "the plate should stand in last")
plate3.GetCenter = function() error("secret position") end
speeds.nameplate3 = 7
for _ = 1, 40 do frame(1 / 60) end
assert(not sim.eWorld[e3] and sim.eSpeed[e3] > 100, "running read from the mob's speed")
speeds.nameplate3 = 0
local burst = false
for _ = 1, 30 do frame(1 / 60); if sim.eSquash[e3] > 0.3 then burst = true end end
assert(burst, "a hard stop with no position should still burst")
bar3.GetCenter, f3.GetCenter, plate3.GetCenter = nil, nil, nil
for _ = 1, 10 do frame(1 / 60) end
assert(sim.eWorld[e3], "position back")

-- figures are drawn solid, from the dark-halo atlas, with glow auto; fire,
-- sparks and rain glow (0.65: flames drawn solid looked muddy)
local solidTex = 0
for p, n in pairs(texSet) do if p:find("_solid$") then solidTex = solidTex + n end end
assert(solidTex > 0, "no glyph drawn from the solid atlas")
assert(blends.ADD > 0, "nothing glows")
do
  local K = ns.Core.K
  local flameSolid, figSolid = 0, 0
  local textures = select(5, ns.State())
  for i = 1, sim.cap do
    if sim.pAlive[i] and sim.pVis[i] and sim.pKind[i] == K.CELL and sim.pInst[i] > 0 and not sim.pSolid[i] then
      local isFig = sim.iType[sim.pInst[i]] == ns.Core.I.FIG
      local t = textures[i]
      if t and t.tex then
        local solid = t.tex:find("_solid$") ~= nil
        if isFig and solid then figSolid = figSolid + 1 end
        if not isFig and solid then flameSolid = flameSolid + 1 end
      end
    end
  end
  assert(flameSolid == 0, flameSolid .. " flame or tendril glyphs drawn solid in front of the bar")
end

-- an enemy player whose class can't be read gets a look anyway, and its own
-- class look once the class can be read (Goblin Eye's class finder inside
-- Goblin Eye, UnitClass on its own); the finder failing is no harm
MOBS.nameplate11 = { player = true, class = "SECRET", type = "Humanoid" }
local known = nil
if ADDON ~= "Emanate" then
  parent.KnownClass = function(u)
    if u == "nameplate11" then
      if known == "boom" then error("finder broke") end
      return known
    end
    return select(2, UnitClass(u))
  end
end
do
  local plate, bar = CreateFrame(), CreateFrame()
  bar.w, bar.h, bar.es, bar.cx, bar.cy = 100, 9, 1, 700, 500
  plate.UnitFrame = { healthBar = bar }
  plates.nameplate11, bars.nameplate11 = plate, bar
end
fire("NAME_PLATE_UNIT_ADDED", "nameplate11")
local guess = sim.eTheme[unitEm.nameplate11].name
assert(guess ~= "radiant", "class can't be read yet")
known = "boom"; for _ = 1, 30 do frame(1 / 60) end
assert(sim.eTheme[unitEm.nameplate11].name == guess, "a broken class finder changed the look")
known, MOBS.nameplate11.class = "PRIEST", "PRIEST"
for _ = 1, 30 do frame(1 / 60) end
assert(sim.eTheme[unitEm.nameplate11].name == "radiant", "class seen later: look not re-picked")
local again = unitEm.nameplate11
for _ = 1, 30 do frame(1 / 60) end
assert(unitEm.nameplate11 == again, "re-picked more than once")

-- nothing at full alpha over the bar or the name
local over = 0
for i = 1, sim.cap do
  if sim.pAlive[i] and sim.pVis[i] and sim.pA[i] > ns.Core.CLEAR_ALPHA + 0.001
    and ns.Core.inClearZone(sim, i, sim.pEm[i]) then over = over + 1 end
end
assert(over == 0, over .. " glyphs drawn bright over the bar or the name")

fire("NAME_PLATE_UNIT_REMOVED", "nameplate1")   -- dies: comes apart where it stood
fire("NAME_PLATE_UNIT_REMOVED", "nameplate6")   -- leaves range
assert(emFrames[e1].anchor == field, "a dead mob's effect should stay where it was")
for _ = 1, 200 do frame(1 / 60) end

-- steady-state allocation check on the per-frame path
for _ = 1, 200 do frame(1 / 60) end
collectgarbage("collect"); collectgarbage("stop")
local before = collectgarbage("count")
for k = 1, 600 do
  bars.nameplate3.cx = 600 + 200 * math.sin(k / 30)          -- a mob running about
  frame(1 / 60)
end
local grew = collectgarbage("count") - before
collectgarbage("restart")
assert(grew < 2, string.format("per-frame path allocated %.2f KB over 600 frames", grew))

-- the settings: six of them (asked in game, 2026-12-12: the sixteen
-- sliders were "out of control"): quiet, on/off, size, brightness, who, and (asked
-- later the same day: "every one with the settings to choose") the style.
-- Saved under a fresh key; the old "emanate" key isn't brought back.
local Core = ns.Core
local saved = (ADDON == "Emanate") and EmanateDB or GoblinEyeTargetWatchDB.nameplateFx
if ADDON ~= "Emanate" then assert(GoblinEyeTargetWatchDB.emanate == nil, "the old emanate key came back") end
assert(type(saved) == "table")
assert(#ns.SETTINGS == 2, "two sliders: size and brightness")
local keys = {}
for k in pairs(saved) do if k ~= "probes" then keys[#keys + 1] = k end end
table.sort(keys)
assert(table.concat(keys, ",") == "brightness,enabled,offByDefault,quiet,size,style,who", "saved settings: " .. table.concat(keys, ","))
for _, st in ipairs(ns.SETTINGS) do
  assert(st.low <= st.default and st.default <= st.high and st.label and st.tip, st.key .. " spec")
  assert(ns.Get(st.key) == st.default, st.key .. " doesn't start at its default")
end
assert(sim.mult == Core.INTENSITY[3].mult, "intensity is fixed at 3")
ns.Command("size 150"); assert(saved.size == 1.5 and sim.eReach[unitEm.nameplate3] == 1.5, "size 150 (a %)")
ns.Command("size 9"); assert(saved.size == 1.5, "out of range size taken")
ns.Command("bright 140%"); assert(saved.brightness == 1.4 and sim.brightK == 1.4, "bright 140%")
ns.Command("brightness 2"); assert(saved.brightness == 2, "brightness 2")
for _, st in ipairs(ns.SETTINGS) do                      -- every one, through the API, both ends
  assert(ns.Set(st.key, st.high) == st.high and ns.Get(st.key) == st.high, st.key .. " high")
end
for _ = 1, 120 do frame(1 / 60) end                     -- everything at the top: no bad API values
for _, st in ipairs(ns.SETTINGS) do
  assert(ns.Set(st.key, st.low) == st.low, st.key .. " low")
  assert(ns.Set(st.key, 0 / 0) == nil and ns.Set(st.key, "x") == nil and ns.Get(st.key) == st.low, st.key .. " junk")
end
for _ = 1, 120 do frame(1 / 60) end
-- the old commands are gone, and change nothing
for _, c in ipairs({ "set density 150%", "intensity 4", "theme rime", "glow off", "zoom 2", "params" }) do
  ns.Command(c)
end
assert(sim.densK == 1 and sim.mult == Core.INTENSITY[3].mult, "an old command still changes something")
-- style: characters, mixed or glow, each drawn with good API values; strokes
-- turn, and in characters nothing is turned or drawn from the stroke files
assert(saved.style == "mixed", "style default")
assert(ns.Set("style", "x") == nil and ns.Set("style", nil) == nil and saved.style == "mixed")
for _, st in ipairs({ "characters", "glow", "mixed" }) do
  ns.Command("style " .. st); assert(saved.style == st, "style " .. st)
  assert(sim.strokes == (st ~= "characters"), st .. ": strokes on the core")
  rotations = 0
  for _ = 1, 240 do frame(1 / 60) end
  if st == "characters" then assert(rotations == 0, "characters: something turned")
  else assert(rotations > 0, st .. ": no stroke was turned") end
end
local usedStroke = false
for path in pairs(texSet) do if path:find("\\strokes\\line") then usedStroke = true end end
assert(usedStroke, "no stroke file was used")
-- who: every enemy, or only your target; the effect follows the target
assert(ns.Set("who", "all") == nil and ns.Set("who", "x") == nil)
ns.Command("who target"); assert(saved.who == "target")
for _ = 1, 10 do frame(1 / 60) end
local live = 0
for _ in pairs(unitEm) do live = live + 1 end
assert(live == 1 and unitEm.nameplate1, "who target: only the target (nameplate1) keeps an effect, got " .. live)
local oldIsUnit = UnitIsUnit
UnitIsUnit = function(a, b) return (a == "nameplate5" and b == "target") end
fire("PLAYER_TARGET_CHANGED")
for _ = 1, 10 do frame(1 / 60) end
assert(unitEm.nameplate5 and not unitEm.nameplate1, "the effect didn't follow the new target")
UnitIsUnit = function(a, b) return a == "SECRET" or b == "SECRET" end   -- unreadable: nothing
fire("PLAYER_TARGET_CHANGED")
assert(next(unitEm) == nil, "an unreadable target got an effect")
UnitIsUnit = oldIsUnit
ns.Command("who enemies"); assert(saved.who == "enemies")
for _ = 1, 10 do frame(1 / 60) end
assert(unitEm.nameplate3 and unitEm.nameplate5, "who enemies: every enemy again")
-- saved values are applied when it starts again (as after a /reload)
ns.Set("brightness", 1.6)
ns.Command("off"); sim:setParam("brightness", 1); ns.Command("on")
assert(sim.brightK == 1.6, "saved brightness not applied on start")
-- and with settings away from the defaults the per-frame path still allocates nothing
for _ = 1, 200 do frame(1 / 60) end
collectgarbage("collect"); collectgarbage("stop")
local before2 = collectgarbage("count")
for k = 1, 600 do bars.nameplate3.cx = 600 + 200 * math.sin(k / 30); frame(1 / 60) end
local grew2 = collectgarbage("count") - before2
collectgarbage("restart")
assert(grew2 < 2, string.format("with settings changed, per-frame path allocated %.2f KB", grew2))
-- reset: every setting back to the look as designed
ns.Command("reset")
for _, st in ipairs(ns.SETTINGS) do assert(ns.Get(st.key) == st.default, st.key .. " not reset") end
for key, p in pairs(Core.PARAMS) do assert(sim:getParam(key) == p[1], key .. " not reset in the core") end
assert(saved.who == "enemies" and saved.enabled == true and saved.style == "mixed")

for _, c in ipairs({ "", "help", "size 1.5", "size 9", "size 0.5", "bright 120", "bright x",
  "who target", "who enemies", "who all", "style glow", "style", "style characters", "style mixed", "test", "test rime", "test story", "test story bone", "test all",
  "stats", "probes", "off", "stats", "on", "toggle", "toggle", "reset", "test off", "bogus" }) do
  ns.Command(c)
  for _ = 1, 30 do frame(1 / 60) end
end
ns.Command("test story")
for _ = 1, 700 do frame(1 / 60) end    -- the whole story, past the loop
for _ = 1, 400 do frame(1 / 30) end   -- test all cycles looks
frame(0.5)                            -- a hitch: clock resets
-- the probes: all at once, saved, shown to copy; the watch records 20 seconds
ns.Command("test off"); ns.Command("on")
ns.Command("probes watch")
for _ = 1, 1300 do frame(1 / 60) end
ns.Command("probes")
assert(type(saved.probes) == "table" and #saved.probes.lines >= 25, "probes not saved")
assert(#saved.probes.watch >= 78 and #saved.probes.watch <= 84, "watch: four lines a second for 20 s, got " .. #saved.probes.watch)
local shown
for _, f in ipairs(frames) do if f.text and f.text:find("Goblin Eye fx probes", 1, true) then shown = f.text end end
assert(shown and shown:find("blend ALPHAKEY", 1, true) and shown:find("move events seen", 1, true), "copy box missing results")
for line in shown:gmatch("[^\n]+") do assert(#line < 255, "a probe line is too long to paste: " .. line) end
-- Practice has no connection to live spells. Use the simulated clock and
-- deliberately respond correctly, then try an early tap and combat entry.
do
  ns.Command("quiet on")
  assert(saved.quiet and sim.signalsOnly)
  ns.Command("practice rime")
  assert(ns.drill and ns.drill.phase == "waiting")
  for i=1,2100 do
    frame(1/60)
    if not ns.drill then break end
    if ns.drill.phase == "cast" and not ns.drill.blocked then
      ns.PracticeTap()
      ns.PracticeTap()
    end
  end
  assert(not ns.drill and ns.lastDrill:find("6/6 correct",1,true), ns.lastDrill)
  ns.Command("practice")
  ns.PracticeTap()
  assert(ns.drill.phase == "feedback" and ns.drill.hits == 0)
  fire("PLAYER_REGEN_DISABLED")
  assert(not ns.drill, "combat must stop practice")
  fire("PLAYER_REGEN_ENABLED")
  ns.Command("quiet off")
  assert(not sim.signalsOnly)
end

-- GoblinEye's options page: the Nameplate effects section, against a fake
-- Settings API that keeps what the page registers
local pageNote = ""
if ADDON ~= "Emanate" then
  local reg, inits = {}, {}
  local layout = { AddInitializer = function(_, init) inits[#inits + 1] = init end }
  local function container()
    local c = { d = {} }
    function c:Add(v, t) self.d[#self.d + 1] = { value = v, text = t } end
    function c:GetData() return self.d end
    return c
  end
  Settings = {
    VarType = { Boolean = "boolean", Number = "number", String = "string" },
    RegisterVerticalLayoutCategory = function(name) return { name = name, GetID = function() return 1 end }, layout end,
    RegisterProxySetting = function(_, var, vt, label, default, get, set)
      assert(default ~= nil, var .. " has no default")
      local st = { var = var, vt = vt, label = label, default = default, get = get, set = set }
      function st:SetValue(v) self.set(v) end
      function st:GetValue() return self.get() end
      reg[var] = st
      return st
    end,
    SetOnValueChangedCallback = function() end,
    CreateCheckbox = function(_, st) st.kind = "checkbox" end,
    CreateDropdown = function(_, st, fn) st.kind, st.choices = "dropdown", fn() end,
    CreateControlTextContainer = container,
    CreateSliderOptions = function(lo, hi, step)
      return { lo = lo, hi = hi, step = step, SetLabelFormatter = function(self, _, f) self.fmt = f end }
    end,
    CreateSlider = function(_, st, opts) st.kind, st.opts = "slider", opts end,
    RegisterAddOnCategory = function() end,
    OpenToCategory = function() return true end,
  }
  MinimalSliderWithSteppersMixin = { Label = { Right = 1 } }
  CreateSettingsListSectionHeaderInitializer = function(t) return { header = t } end
  CreateSettingsButtonInitializer = function(label, caption, onClick) return { label = label, caption = caption, click = onClick } end
  local printed = print
  print = function() end
  assert(loadfile("Options.lua"))(ADDON, parent)
  parent.OpenOptions()
  local sawHeader, reset = false, nil
  for _, init in ipairs(inits) do
    if init.header == "Nameplate effects" then sawHeader = true end
    if init.label == "Nameplate effects" and init.caption == "Reset" then reset = init.click end
  end
  assert(sawHeader and reset, "no Nameplate effects section with a Reset button")
  local function S(key) return assert(reg["GOBLIN_EYE_FX_" .. key:upper()], "no control for " .. key) end
  -- five controls and nothing else (asked in game, 2026-12-12)
  local fxControls = {}
  for var in pairs(reg) do if var:find("^GOBLIN_EYE_FX_") then fxControls[#fxControls + 1] = var end end
  table.sort(fxControls)
  assert(table.concat(fxControls, ",") == "GOBLIN_EYE_FX_BRIGHTNESS,GOBLIN_EYE_FX_ENABLED,GOBLIN_EYE_FX_QUIET,GOBLIN_EYE_FX_SIZE,GOBLIN_EYE_FX_STYLE,GOBLIN_EYE_FX_WHO",
    "options: " .. table.concat(fxControls, ","))
  local sliders = 0
  for _, st in ipairs(ns.SETTINGS) do
    local c = S(st.key)
    assert(c.kind == "slider" and c.vt == "number", st.key .. " is not a slider")
    assert(c.default == c:GetValue(), st.key .. ": the page's default isn't the current value")
    assert(c.opts.lo == math.floor(st.low * st.scale + 0.5) and c.opts.hi == math.floor(st.high * st.scale + 0.5))
    c:SetValue(c.opts.hi)
    assert(math.abs(ns.Get(st.key) - st.high) < 1e-9, st.key .. ": slider doesn't reach the setting")
    assert(type(c.opts.fmt(c.opts.hi)) == "string")
    sliders = sliders + 1
  end
  assert(S("size").opts.fmt(150) == "150%")
  S("brightness"):SetValue(150); assert(sim.brightK == 1.5 and saved.brightness == 1.5, "brightness slider not live and saved")
  ns.Command("size 80%"); assert(S("size"):GetValue() == 80, "slash and page disagree")
  assert(S("enabled").kind == "checkbox" and S("who").kind == "dropdown" and #S("who").choices == 2)
  S("who"):SetValue("target"); assert(saved.who == "target")
  S("quiet"):SetValue(true); assert(sim.signalsOnly and saved.quiet)
  S("quiet"):SetValue(false); assert(not sim.signalsOnly and not saved.quiet)
  assert(S("style").kind == "dropdown" and #S("style").choices == 3 and S("style"):GetValue() == "mixed")
  S("style"):SetValue("glow"); assert(saved.style == "glow" and sim.strokes, "style dropdown not live and saved")
  S("enabled"):SetValue(false); assert(saved.enabled == false)
  S("enabled"):SetValue(true); assert(saved.enabled == true)
  reset()
  for _, st in ipairs(ns.SETTINGS) do
    assert(S(st.key):GetValue() == S(st.key).default, st.key .. " not back to default after Reset")
  end
  assert(saved.who == "enemies" and saved.size == 1 and saved.brightness == 1 and saved.style == "mixed")
  -- the page's own Defaults button: every control set to its default
  S("size"):SetValue(200)
  for _, st in pairs(reg) do if st.var:find("^GOBLIN_EYE_FX_") then st:SetValue(st.default) end end
  for key, p in pairs(Core.PARAMS) do assert(sim:getParam(key) == p[1], key .. " not default after Defaults") end
  assert(saved.size == 1)
  for _ = 1, 60 do frame(1 / 60) end
  print = printed
  pageNote = string.format("; options page: on/off, %d sliders, who", sliders)
end

print(string.format("smoke %s ok: 9 mobs got 9 looks; %d SetPoint, %d SetTexCoord, %d SetSize, %d SetParent calls; steady-state growth %.2f KB",
  ADDON, calls.SetPoint, calls.SetTexCoord, calls.SetSize, calls.SetParent, grew) .. pageNote)
