-- Lua 5.1. Run from the addon root. No live client or saved variables required.
local addon, now, speed = {}, 10, 7
local secret = {}
function issecretvalue(v) return v == secret end
function GetTime() return now end
function GetUnitSpeed() return speed end
function addon.Get(k) return k == "watchStrip" end
function addon.TeamFocusCount(c) return c.id == 1 and 2 or 0 end
local noop = function() end
local mock = { SetText = function(self,v) self.text = v end,
    SetShown = function(self,v) self.shown = v end,
    Hide = function(self) self.shown = false end }
function mock:CreateFontString() return setmetatable({}, getmetatable(self)) end
mock.CreateTexture = mock.CreateFontString
local strip
function CreateFrame()
    strip = setmetatable({}, { __index = function(_,k) return mock[k] or noop end })
    return strip
end
assert(loadfile("RadarReadout.lua"))("GoblinEyeTargetWatch", addon)
local a = {isPlayer=true, key={id=1,label="01",trend={direction="closing",since=9}}, pinned=true,plate="nameplate1",role="Focus", range="10 yd"}
local b = {key={}, isPlayer=true, plate="nameplate2", role="Target"}
local c = {key={},plate="nameplate3"}
local ghost = {expiresAt=11, key={}, isPlayer=true}
local function behind(u) return u == "nameplate1" or u == "nameplate2" end
local function sample(live,rows)
    addon.UpdateWatch({}, live, rows, 3, now, false, behind)
    return addon.Coverage
end
local snap = sample({a,b,c,ghost}, {b,ghost,[3]=c})
assert(snap.total==3 and snap.rows==2 and snap.missing==1 and snap.behind==1 and snap.players==1)
local line = strip.lines[1].text
for _,word in ipairs({"CLOSING","PIN + FOCUS","NO ROW","7.0 yd/s","+2 allies"}) do
    assert(line:find(word,1,true), word)
end
assert(strip.lines[2].text:find("TARGET") and strip.lines[3].text=="")
speed=secret
now=13
sample({a,b},{a,b})
line=strip.lines[1].text
assert(not line:find("NO ROW") and not line:find("yd/s") and not line:find("CLOSING"))
addon.LostPin()
local replacement={key={},plate=a.plate}
sample({replacement},{replacement})
assert(strip.lines[1].text:find("Contact lost") and not strip.lines[1].text:find("01"))
now=17
sample({replacement},{replacement})
assert(not strip.shown)
addon.ResetWatch()
assert(not addon.Coverage)
print("coverage, motion, expired trends and pin loss ok")

-- Isolate the production row update from the UI so both public and protected
-- flag combinations can be exercised without a client.
local source = assert(io.open("TargetWatch.lua","r"))
local code = source:read("*a")
source:close()
local first = assert(code:find("local function updateCast(",1,true))
local last = assert(code:find("-- Power: the unit", first, true))
local flag, aim, kind, cd, paint, spoken, timerFails
local env = setmetatable({
    addon = addon, notIntProbed = {}, lastCastCallAt = {},
    exists = function(v) return v ~= nil end,
    Enum = { StatusBarTimerDirection = {}, StatusBarInterpolation = {} },
    UnitCastingDuration = function() return 1 end,
    UnitCastingInfo = function() return "Spell",nil,nil,1,nil,nil,nil,flag,100 end,
    setCastYou = function() return 0 end,
    castAtPlayer = function() return aim end,
    UnitIsUnit = function() return true end,
    publicTrue = function(x) return x == true end,
    castColor = noop, InCombatLockdown = function() return true end,
}, {__index=_G})
local fn = assert(loadstring(code:sub(first,last-1) .. "\nreturn updateCast"))
local update = setfenv(fn,env)()
addon.Probe = noop
addon.Get = function(k) return k == "kickChip" end
addon.IsKnownPlayer = function() return true end
addon.InterruptInRange = function() return true end
addon.InterruptReady = function() return cd, 2 end
addon.PaintIf = function() return paint end
addon.VoiceEvent = function(text) spoken=text end
addon.ClassifyCast = function() return kind end
local widget = getmetatable(strip)
local function region() return setmetatable({},widget) end
local r = {cast=region(),castText=region(),kick=region(),kickBar=region()}
r.kick.label=region()
r.kickBar.SetTimerDuration=function() if timerFails then error("timer refused") end end
local function check(f, ready, shown, voice)
    flag, spoken, now = f, nil, now+10
    update(r,"nameplate1",1,true)
    assert(r.kickReady == ready and r.kick.shown == shown, "kick gate failed: "..tostring(f))
    assert(spoken == voice, "incorrect speech: "..tostring(spoken))
end
kind, cd, aim, paint = "heal", "ready", false, false
check(false,true,true,"Kick heal")
check(true,false,false,nil)
check(nil,false,false,"Enemy heal")
check(secret,false,false,"Enemy heal")
paint=true
check(secret,false,true,"Enemy heal")
cd="strip"
check(false,false,true,"Enemy heal")
assert(r.kick.label.text=="CD?")
timerFails=true
check(false,false,false,"Enemy heal")
cd,kind="ready","cc"
check(false,true,true,"Enemy CC")
aim=true
check(false,true,true,"CC on you")
print("interrupt eligibility, hidden flags, refused timers and cast speech ok")

