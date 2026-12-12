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
function Region:SetBlendMode(m) check(m == "ADD" or m == "BLEND", "blend") end
function Region:SetTexture(p) check(type(p) == "string", "texture path"); self.tex = p end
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
for _, f in ipairs({ "Glyphs.lua", "Core.lua", "Themes.lua", "Emanate.lua" }) do
  assert(loadfile("Emanate/" .. f))(ADDON, parent)
end
local ns = parent.Emanate
local driver
for _, f in ipairs(frames) do if f.OnEvent then driver = f end end
local function fire(ev, a) driver.OnEvent(driver, ev, a) end
local function frame(dt) now = now + dt; if driver.OnUpdate then driver.OnUpdate(driver, dt) end end

fire("ADDON_LOADED", ADDON)
fire("PLAYER_LOGIN")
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
local at36 = (36 / 18) ^ 0.85
near(sim.eView[e8], at36, "camera 36 yards out")
near(sim.eView[e1v], at36, "camera 36 yards out, small bar")
assert(sim.eG[e8] > at36 * 0.99 * sim.eW[e8] / ns.Core.REF_W, "the view reaches the core's sizes")
function GetCameraZoom() return "SECRET" end       -- unreadable: the max zoom setting stands in
C_CVar = { GetCVar = function(k) return k == "cameraDistanceMaxZoomFactor" and "1.9" or nil end }
settle()
near(sim.eView[e8], (1.9 * 15 / 18) ^ 0.85, "max zoom setting 1.9")
ns.Command("zoom 2"); settle(); near(sim.eView[e8], 2, "zoom 2")
ns.Command("zoom off"); settle(); near(sim.eView[e8], 1, "zoom off")
near(sim.eView[e1v], 90 / (90 * 0.76), "zoom off still keeps small bars readable")
ns.Command("zoom auto")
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
    false, 0, true, false, false, true, true, "opening")
  ns.NoteRow("nameplate5", k > 20, "cc", true, true, true, false, false, false,
    k > 50, 0, false, false, false, true, false, nil)
  ns.NoteRow("nameplate4", "SECRET", "SECRET", "SECRET", "SECRET", "SECRET", "SECRET", "SECRET",
    "SECRET", "SECRET", "SECRET", "SECRET", "SECRET", "SECRET", "SECRET", "SECRET", "SECRET")
  frame(1 / 60)
end
local e1, e3, e5 = unitEm.nameplate1, unitEm.nameplate3, unitEm.nameplate5
assert(sim.tTeam[e1] == 2 and sim.tQuest[e1] == 1 and sim.tKick[e1] == 1 and sim.tTrend[e1] == 1, "GoblinEye row signals lost")
assert(sim.tHealer[e3] == 1 and sim.tOom[e3] == 1 and sim.tOnPet[e3] == 1 and sim.tRare[e3] == 1, "healer row signals lost")
assert(sim.eCastKind[e3] == 3 and sim.eCastKind[e5] == 5, "cast kinds not passed (heal, can't be kicked)")
assert(sim.tNemesis[e5] == 1, "nemesis not passed")
assert(sim.tNemesis[unitEm.nameplate4] == 0 and sim.tTeam[unitEm.nameplate4] == 0, "secret values must count as off")
fire("UNIT_SPELLCAST_INTERRUPTED", "nameplate5")
assert(sim.eCastKind[e5] == 0, "interrupted cast still showing")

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

for _, c in ipairs({ "", "help", "themes", "theme rime", "theme mix", "theme auto", "theme nope",
  "intensity 4", "intensity hell", "intensity 9", "size 1.5", "size 9", "size 0.5",
  "who all", "who enemies", "zoom 2", "zoom 9", "zoom off", "zoom auto", "test", "test sigil", "test story", "test story bone", "test all",
  "stats", "probe", "off", "stats", "on", "toggle", "toggle", "reset", "test off", "bogus" }) do
  ns.Command(c)
  for _ = 1, 30 do frame(1 / 60) end
end
ns.Command("test story")
for _ = 1, 700 do frame(1 / 60) end    -- the whole story, past the loop
for _ = 1, 400 do frame(1 / 30) end   -- test all cycles looks
frame(0.5)                            -- a hitch: clock resets
print(string.format("smoke %s ok: 9 mobs got 9 looks; %d SetPoint, %d SetTexCoord, %d SetSize, %d SetParent calls; steady-state growth %.2f KB",
  ADDON, calls.SetPoint, calls.SetTexCoord, calls.SetSize, calls.SetParent, grew))
