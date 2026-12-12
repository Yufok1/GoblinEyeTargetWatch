-- Loads Emanate.lua against a fake WoW API and drives it: login, plates
-- appearing, casts, hits, GoblinEye row signals, deaths, every slash command,
-- test mode, off/on. Catches Lua errors and bad API arguments, and checks the
-- per-frame path allocates nothing.
-- Usage: lua5.1 tests/smoke_wow.lua <Emanate|GoblinEyeTargetWatch>
local ADDON = arg[1] or "Emanate"
local calls = { SetPoint = 0, SetTexCoord = 0, SetSize = 0 }
local function check(cond, msg) if not cond then error(msg, 3) end end

local Region = {}
Region.__index = Region
function Region:SetPoint(p, rel, rp, x, y)
  calls.SetPoint = calls.SetPoint + 1
  check(type(p) == "string", "SetPoint point")
  if x ~= nil then check(type(x) == "number" and x == x and type(y) == "number" and y == y, "SetPoint offsets") end
end
function Region:SetSize(w, h) calls.SetSize = calls.SetSize + 1; check(w > 0 and h > 0 and w < 1000, "SetSize") end
function Region:SetTexCoord(a, b, c, d)
  calls.SetTexCoord = calls.SetTexCoord + 1
  check(a >= 0 and a <= 1 and b >= 0 and b <= 1 and c >= 0 and c <= 1 and d >= 0 and d <= 1, "SetTexCoord range")
end
function Region:SetVertexColor(r, g, b) check(r >= 0 and r <= 1.001 and g >= 0 and g <= 1.001 and b >= 0 and b <= 1.001, "color") end
function Region:SetAlpha(a) if not (a >= 0 and a <= 1.001) then error("alpha "..a, 2) end end
function Region:SetDrawLayer(l, s) check(l == "ARTWORK" and s >= -8 and s <= 7, "draw layer") end
function Region:SetBlendMode(m) check(m == "ADD" or m == "BLEND", "blend") end
function Region:SetTexture(p) check(type(p) == "string", "texture path"); self.tex = p end
function Region:GetTexture() return self.tex end
for _, m in ipairs({ "Show", "Hide", "ClearAllPoints", "SetParent", "SetFrameStrata", "SetFrameLevel",
  "RegisterEvent", "UnregisterEvent" }) do Region[m] = function() end end
function Region:SetScale(s) check(s > 0, "scale"); self.scale = s end
function Region:GetScale() return self.scale or 1 end
function Region:GetEffectiveScale() return 1 end
function Region:GetCenter() return self.cx or 500, self.cy or 400 end
function Region:GetFrameStrata() return "BACKGROUND" end
function Region:GetFrameLevel() return 3 end
function Region:CreateTexture() return setmetatable({}, Region) end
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
local plates = {}
C_NamePlate = { GetNamePlateForUnit = function(u) return plates[u] end }
function UnitCanAttack(_, u) return u ~= "nameplate3" end
function UnitIsUnit(a, b) return a == "nameplate1" and b == "target" end
function UnitClassification(u) return u == "nameplate2" and "elite" or "normal" end
function UnitCreatureType(u) return u == "nameplate4" and "SECRET" or "Demon" end
function UnitIsDead(u) return u == "nameplate1" end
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
for i = 1, 6 do
  local u = "nameplate" .. i
  plates[u] = CreateFrame()
  fire("NAME_PLATE_UNIT_ADDED", u)
end
fire("NAME_PLATE_UNIT_ADDED", "SECRET")
for _ = 1, 300 do frame(1 / 60) end
fire("UNIT_SPELLCAST_START", "nameplate2")
fire("UNIT_HEALTH", "nameplate1")
fire("UNIT_HEALTH", "SECRET")
fire("PLAYER_REGEN_DISABLED")
fire("PLAYER_TARGET_CHANGED")
for k = 1, 120 do
  ns.NoteRow("nameplate1", k % 40 < 20, k > 60, false, false, k > 90, true)
  ns.NoteRow("nameplate2", false, false, k > 30, false, false, false)   -- becomes a healer
  ns.NoteRow("nameplate5", false, false, false, k > 50, false, false)   -- becomes a nemesis
  ns.NoteRow("nameplate4", "SECRET", "SECRET", "SECRET", "SECRET", "SECRET", "SECRET")
  frame(1 / 60)
end
fire("NAME_PLATE_UNIT_REMOVED", "nameplate1")   -- dies: souls burst
fire("NAME_PLATE_UNIT_REMOVED", "nameplate6")   -- leaves range
for _ = 1, 200 do frame(1 / 60) end

-- steady-state allocation check on the per-frame path
for _ = 1, 200 do frame(1 / 60) end
collectgarbage("collect"); collectgarbage("stop")
local before = collectgarbage("count")
for _ = 1, 600 do frame(1 / 60) end
local grew = collectgarbage("count") - before
collectgarbage("restart")
assert(grew < 2, string.format("per-frame path allocated %.2f KB over 600 frames", grew))

for _, c in ipairs({ "", "help", "themes", "theme rime", "theme mix", "theme auto", "theme nope",
  "intensity 4", "intensity hell", "intensity 9", "size 1.5", "size 9", "lod off", "lod on",
  "who all", "who enemies", "attach follow", "attach parent", "attach anchor", "layer front",
  "layer back", "blend add", "blend blend", "blend theme", "test", "test sigil", "test all",
  "stats", "probe", "off", "stats", "on", "toggle", "toggle", "reset", "test off", "bogus" }) do
  ns.Command(c)
  for _ = 1, 30 do frame(1 / 60) end
end
for _ = 1, 400 do frame(1 / 30) end   -- test all cycles themes
frame(0.5)                            -- a hitch: clock resets
print(string.format("smoke %s ok: %d SetPoint, %d SetTexCoord, %d SetSize calls; steady-state growth %.2f KB",
  ADDON, calls.SetPoint, calls.SetTexCoord, calls.SetSize, grew))
