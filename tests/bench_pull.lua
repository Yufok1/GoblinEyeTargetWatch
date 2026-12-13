-- A busy pull, measured: 16 enemy plates with "who" on every enemy (a pack of
-- eight wolves standing together, eight other mobs), one of them your target,
-- two of them on you, all in combat, plates drifting as the camera moves.
-- Runs 20 seconds of game at 60 fps and prints, per frame:
--   ms         Emanate's own time (os.clock; slower than the game's Lua, so
--              compare runs with each other, not with the in-game number)
--   shown      glyph textures on screen
--   calls      texture calls made (SetPoint + SetSize + SetTexCoord +
--              SetVertexColor + SetAlpha + Show/Hide), the part that costs
--              in the game
--   particles  live particles in the core
-- Usage: lua5.1 tests/bench_pull.lua [characters|mixed|glow] [plates]
local STYLE = arg[1] or "mixed"
local NPLATES = tonumber(arg[2]) or 16
local ADDON = "GoblinEyeTargetWatch"
local calls = 0
local Region = {}
Region.__index = Region
local function count() calls = calls + 1 end
for _, m in ipairs({ "SetPoint", "SetSize", "SetTexCoord", "SetVertexColor", "SetAlpha" }) do Region[m] = count end
function Region:Show() calls = calls + 1; self.shown = true end
function Region:Hide() calls = calls + 1; self.shown = false end
for _, m in ipairs({ "SetDrawLayer", "SetRotation", "SetBlendMode", "SetTexture", "SetParent", "SetFrameStrata",
  "SetFrameLevel", "SetColorTexture", "ClearAllPoints", "RegisterEvent", "UnregisterEvent", "SetAllPoints",
  "SetWidth", "SetText", "SetMultiLine", "SetAutoFocus", "SetFontObject", "SetFocus", "HighlightText" }) do
  Region[m] = function() end
end
function Region:SetScale(s) self.scale = s end
function Region:GetScale() return self.scale or 1 end
function Region:GetEffectiveScale() return self.es or 1 end
function Region:GetCenter() return self.cx or 500, self.cy or 400 end
function Region:GetSize() return self.w or 110, self.h or 10 end
function Region:GetWidth() return 1920 end
function Region:GetHeight() return 1080 end
function Region:GetFrameStrata() return "BACKGROUND" end
function Region:GetFrameLevel() return 3 end
function Region:CreateTexture() return setmetatable({ shown = false }, Region) end
function Region:CreateFontString() return setmetatable({}, Region) end
function Region:SetScript(name, fn) self[name] = fn end
local frames = {}
function CreateFrame() local f = setmetatable({}, Region); frames[#frames + 1] = f; return f end
WorldFrame = CreateFrame()
UIParent = CreateFrame()
DEFAULT_CHAT_FRAME = { AddMessage = function() end }
SlashCmdList = {}
local now = 0
function GetTime() return now end
function debugprofilestop() return os.clock() * 1000 end
function issecretvalue() return false end
function InCombatLockdown() return false end
function GetBuildInfo() return "1.60.1", "70938", "", 16001 end
function GetCameraZoom() return 22 end
date = os.date
math.randomseed(7)

-- the pull: 1-8 a wolf pack in a tight knot, 9-16 a mixed crowd
local KINDS = {
  { "Humanoid" }, { "Demon", "Felhunter" }, { "Undead" }, { "Beast", "Spider" },
  { "Mechanical" }, { "Elemental" }, { "Dragonkin" }, { "Humanoid" },
}
local MOBS, plates, bars = {}, {}, {}
for i = 1, NPLATES do
  local u = "nameplate" .. i
  if i <= 8 then MOBS[u] = { type = "Beast", family = "Wolf" }
  else local k = KINDS[(i - 9) % #KINDS + 1]; MOBS[u] = { type = k[1], family = k[2] } end
end
C_NamePlate = { GetNamePlateForUnit = function(u) return plates[u] end }
function UnitCanAttack() return true end
-- two of them on you; ONYOU=n puts n of them on you (a solo pull)
local ONYOU = { nameplate3target = true, nameplate11target = true }
for i = 1, tonumber(os.getenv("ONYOU") or 0) do ONYOU["nameplate" .. (i * 2) .. "target"] = true end
function UnitIsUnit(a, b)
  if b == "target" then return a == "nameplate1" end
  if b == "player" then return ONYOU[a] or false end
  return a == b
end
function UnitClassification() return "normal" end
function UnitCreatureType(u) return MOBS[u] and MOBS[u].type or "Beast" end
function UnitCreatureFamily(u) return MOBS[u] and MOBS[u].family end
function UnitIsPlayer() return false end
function UnitClass() return "x", "WARRIOR" end
function UnitIsDead() return false end
function UnitIsTapDenied() return false end
function UnitAffectingCombat() return true end
function GetUnitSpeed() return 0 end

local parent = {}
for _, f in ipairs({ "Glyphs.lua", "Sprites.lua", "Shapes.lua", "Core.lua", "Themes.lua", "Emanate.lua" }) do
  assert(loadfile("Emanate/" .. f))(ADDON, parent)
end
local ns = parent.Emanate
local driver
for _, f in ipairs(frames) do if f.OnEvent then driver = f end end
local function fire(ev, a) driver.OnEvent(driver, ev, a) end
fire("ADDON_LOADED", ADDON)
fire("PLAYER_LOGIN")
assert(ns.Set("style", STYLE), "style " .. STYLE)
assert(ns.Set("who", "enemies"))
local sim, unitEm, _, _, textures = ns.State()

for i = 1, NPLATES do
  local u = "nameplate" .. i
  local plate, bar = CreateFrame(), CreateFrame()
  bar.w, bar.h, bar.es = 110, 10, 0.8 + (i % 5) * 0.06
  if i <= 8 then
    -- the pack: plates a little apart, overlapping
    bar.bx, bar.by = 560 + (i - 1) % 4 * 70, 420 + math.floor((i - 1) / 4) * 26
  else
    bar.bx, bar.by = 180 + (i - 9) * 150, 620 + (i % 3) * 60
  end
  bar.cx, bar.cy = bar.bx, bar.by
  plate.UnitFrame = { healthBar = bar }
  plates[u], bars[u] = plate, bar
  fire("NAME_PLATE_UNIT_ADDED", u)
end
fire("PLAYER_REGEN_DISABLED")

local FRAMES, WARM = 1200, 120
local sumMs, peakMs, sumShown, sumCalls, sumLive = 0, 0, 0, 0, 0
local dt = 1 / 60
for f = 1, FRAMES + WARM do
  now = now + dt
  -- the camera turns: every plate drifts, the pack wobbles
  for i = 1, NPLATES do
    local b = bars["nameplate" .. i]
    b.cx = b.bx + math.sin(now * 0.7 + i) * 30
    b.cy = b.by + math.cos(now * 0.5 + i * 0.3) * 8
  end
  -- a cast every few seconds on one of the crowd, a hit on the target
  if f % 240 == 0 and ns.NoteRow then
    ns.NoteRow("nameplate10", true, "heal", false, false, false, false, true)
  elseif f % 240 == 120 and ns.NoteRow then
    ns.NoteRow("nameplate10", false, nil, false, false, false, false, true)
  end
  calls = 0
  local t0 = os.clock()
  driver.OnUpdate(driver, dt)
  local ms = (os.clock() - t0) * 1000
  if f > WARM then
    sumMs = sumMs + ms
    if ms > peakMs then peakMs = ms end
    sumCalls = sumCalls + calls
    local shown = 0
    for i = 1, #textures do if textures[i].shown then shown = shown + 1 end end
    sumShown = sumShown + shown
    local live = 0
    for i = 1, sim.cap do if sim.pAlive[i] then live = live + 1 end end
    sumLive = sumLive + live
  end
end
print(string.format("%-10s %2d plates  ms %.2f avg %.2f peak  shown %.0f  calls %.0f  particles %.0f",
  STYLE, NPLATES, sumMs / FRAMES, peakMs, sumShown / FRAMES, sumCalls / FRAMES, sumLive / FRAMES))
if os.getenv("DETAIL") then
  local byE, byL = {}, {}
  for i = 1, sim.cap do
    if sim.pAlive[i] then
      local e, l = sim.pEm[i], sim.pLayer[i]
      byE[e] = (byE[e] or 0) + 1
      local c = l <= 16 and "look" or (l <= 24 and "signal" or (l <= 47 and "reaction" or "quiet"))
      byE[e .. c] = (byE[e .. c] or 0) + 1
      byE[e .. ":" .. l] = (byE[e .. ":" .. l] or 0) + 1
      byL[c] = (byL[c] or 0) + 1
    end
  end
  for e = 1, sim.maxEm do
    if sim.eState[e] ~= 0 then
      print(e, sim.eTheme[e].name, "tier", sim.eTier[e], "follow", sim.eFollow and sim.eFollow[e], "n", byE[e] or 0, "look", byE[e .. "look"] or 0, "sig", byE[e .. "signal"] or 0,
        "react", byE[e .. "reaction"] or 0, "quiet", byE[e .. "quiet"] or 0)
      if os.getenv("DETAIL") == "2" then
        for l = 1, 52 do if byE[e .. ":" .. l] then io.write(" L", l, "=", byE[e .. ":" .. l]) end end
        print()
      end
    end
  end
  for k, v in pairs(byL) do print(k, v) end
end
