-- Emanate core: the effect simulation. Pure Lua 5.1, no WoW API calls, so it
-- runs and is unit-tested outside the game (tests/test_core.lua).
--
-- What it draws: things made of characters climbing, crawling and burning out
-- of the mob's health bar. Hands claw up out of it, the damned rise screaming
-- and come apart into rain, spiders run along its top, tentacles curl out of
-- its edges, tongues of fire lick up from it, wings beat from its ends. Every
-- glyph belongs to one of those, to a trail of rain, or to a deliberate signal
-- shape (the reticle on your target, a cast gathering in). Nothing is filler.
--
-- Space. The WoW layer says where the bar is each frame (setAnchor): its
-- centre on the screen, its half width and height, and its scale. Local units
-- are the bar's own pixels, origin at its centre, y up, so everything is sized
-- to the bar on screen (a big bar on a near ogre, a small one far away).
-- Figures live in 3D around the bar: z > 0 is toward you, z < 0 behind it.
-- They are drawn with perspective whose vanishing point is the bar: things
-- behind are smaller, dimmer and crowd toward it; things in front are bigger.
-- What has left the bar (rain, embers, dissolving figures, footprints) is put
-- on a fixed full-screen field, so it stays where it was let go and a moving
-- mob leaves a wake. If the bar can't be read, everything stays local.
--
-- Nothing is ever drawn over the name or the health numbers: the WoW layer
-- puts all of it behind the plate, and any glyph that passes over the bar or
-- the name above it is dimmed to CLEAR_ALPHA here, whatever the theme says.
--
-- Everything is preallocated. A tick allocates no tables, strings or closures.

local _, parent = ...
parent = parent or {}
parent.Emanate = parent.Emanate or {}
local ns = parent.Emanate

local floor, sin, cos, sqrt, pi, exp = math.floor, math.sin, math.cos, math.sqrt, math.pi, math.exp
local TWO_PI = pi * 2

local Core = {}
ns.Core = Core

-- The browser rain's stepped trail fade (trails/rain-trail-lengths.js).
local FADE = { 1, .68, .45, .29, .18, .105, .06, .032 }
Core.FADE = FADE

-- Particle kinds.
local K_MOVER, K_TRAIL, K_HEAD, K_CELL, K_CRAWL, K_BRACKET = 1, 2, 3, 4, 5, 6
Core.K = { MOVER = 1, TRAIL = 2, HEAD = 3, CELL = 4, CRAWL = 5, BRACKET = 6 }

-- Instance kinds: a figure, a tongue of flame, a tentacle.
local I_FIG, I_FLAME, I_TENDRIL = 1, 2, 3
Core.I = { FIG = 1, FLAME = 2, TENDRIL = 3 }
local MAXC = 192                    -- cells per instance
Core.MAXC = MAXC

local E_FREE, E_LIVE, E_RELEASE = 0, 1, 2
local TIER_LIGHT, TIER_FULL = 1, 2
Core.TIER_LIGHT, Core.TIER_FULL = TIER_LIGHT, TIER_FULL

-- Many plates at once (0.72, asked in game: every enemy on, "not busy not
-- cluttered not chaotic, not distracting from the fight", and no lag). Since
-- 0.73.1 ("it still looks busy with only two mobs") only your target wears
-- the full look; every other mob, the ones on you too, wears its look's quiet
-- form, which is cheap and calm, and a pack of the same kind standing
-- together shares one quiet form while the rest carry a faint mark. The
-- call-outs still play on every plate, one at a time (see RANK below), edged
-- red when they're aimed at you.
local FEW, FULL_MAX = 0, 1        -- no plate is full for being one of few; only your target
local QUIET_QUOTA = 260
-- a quiet glyph is only moved when it has moved this far (pixels)
local EPS_FULL, EPS_QUIET = 0.4, 1.2
local TIER_EVERY = 0.25
-- The call-outs' slots. While one of them plays on a plate, the plate's own
-- look hands off to it (0.72, picked in game: "Hand off"): its pieces fly into
-- the call-out's shape, the call-out plays in the look's own colours, and the
-- look comes back after.
local REACT_FIRST, REACT_LAST = 25, 48
-- One call-out at a time on a plate (0.73.1), and the system still does its
-- job: nothing is dropped or held back. A more urgent call cuts in at once;
-- the others wait their turn and play right after, the urgent ones cutting
-- the one before them short so they follow straight on.
local QUEUE = 6
local CUT_NOW, CUT_SOON = 0.12, 0.35   -- seconds left to a call-out that's cut short
local SHOWN = 0.4                      -- a call-out always gets this long on the plate
local RANK = {
  aggro = 5, castYou = 5, rend = 5, onYou = 5,
  broken = 4.5,                        -- kicked: the splinters take over from the blade
  onPet = 4, onHealer = 4, kick = 4,
  loose = 3, totem = 3, vortex = 3, bind = 3, bloom = 3, drained = 3, team = 3,
  add = 3, arrive = 3, fallen = 3, nemesis = 3,
  healer = 2, combat = 2, rare = 2, quest = 2, tapped = 2,
}
Core.RANK = RANK
local HAND_LIFE = 0.32             -- seconds the pieces take to fly in
Core.REACT_FIRST, Core.REACT_LAST = REACT_FIRST, REACT_LAST
Core.FEW, Core.FULL_MAX, Core.QUIET_QUOTA = FEW, FULL_MAX, QUIET_QUOTA

-- Slots: a look's own layers 1-16, the signal effects 17-24 (SL_* below),
-- the call-outs' figures 25-47, the quiet form 49-51
Core.MAX_LAYERS = 52
Core.SIGNAL_LAYER_LAST = 24

Core.CAST = { NONE = 0, PLAIN = 1, CC = 2, HEAL = 3, LETHAL = 4, SHIELDED = 5 }
local EV_HIT, EV_CAST_DONE, EV_CAST_BROKEN, EV_COMBAT, EV_ACQUIRED, EV_BEAT = 1, 2, 3, 4, 5, 6
Core.EV = { HIT = 1, CAST_DONE = 2, CAST_BROKEN = 3, COMBAT = 4, ACQUIRED = 5, BEAT = 6 }

-- Theme lengths are written for a bar this wide (half width) and scale with
-- the real bar.
local REF_W = 55
Core.REF_W = REF_W

-- Perspective: scale = 1 / (1 - z * PERSP). The camera looks down a little
-- (pitch), so things toward you sit lower and things behind sit higher, at
-- every height: y moves by -z * LIFT, and only VP of the scale spreads y
-- (x spreads by the full scale). LIFT is the figures' pitch gain; rings set
-- their own tilt from their art (see orbit).
local PERSP, LIFT, VP = 0.3, 9, 0.25
local Z_MIN, Z_MAX = -1.8, 1.6
-- Behind this depth a glyph is drawn solid (blended) instead of glowing
-- (added), so what's behind reads darker and what's in front covers it.
local SOLID_Z = -0.15
-- colour is pushed this much past the palettes: strong, rich colour, not pastel
local VIVID = 1.4
Core.SOLID_Z = SOLID_Z

-- The clear zone: the bar and the name above it.
local CLEAR_ALPHA = 0.16
-- a call-out's figures may take this many cells past their plate's share
local REACT_OVER = 384
local NAME_ROOM = 16
Core.CLEAR_ALPHA, Core.NAME_ROOM = CLEAR_ALPHA, NAME_ROOM
local spawn = {}                  -- spawners by layer type, filled in further down

---------------------------------------------------------------------------
-- Random numbers: Park-Miller, exact in doubles.
---------------------------------------------------------------------------
local function rnd(sim)
  local s = (sim.seed * 16807) % 2147483647
  sim.seed = s
  return (s - 1) / 2147483646
end
Core.rnd = rnd

local function smooth(t)
  if t <= 0 then return 0 elseif t >= 1 then return 1 end
  return t * t * (3 - 2 * t)
end

---------------------------------------------------------------------------
-- Colour ramps: flat arrays {t, r, g, b, t, r, g, b, ...}.
---------------------------------------------------------------------------
local function rampColor(ramp, t)
  local n = #ramp
  if t <= ramp[1] then return ramp[2], ramp[3], ramp[4] end
  local i = 5
  while i <= n do
    local t1 = ramp[i]
    if t <= t1 then
      local t0 = ramp[i - 4]
      local f = (t - t0) / (t1 - t0)
      return ramp[i - 3] + (ramp[i + 1] - ramp[i - 3]) * f,
             ramp[i - 2] + (ramp[i + 2] - ramp[i - 2]) * f,
             ramp[i - 1] + (ramp[i + 3] - ramp[i - 1]) * f
    end
    i = i + 4
  end
  return ramp[n - 2], ramp[n - 1], ramp[n]
end
Core.rampColor = rampColor

---------------------------------------------------------------------------
-- Simulation object.
---------------------------------------------------------------------------
local Sim = {}
Sim.__index = Sim
Core.Sim = Sim

local PARTICLE_FIELDS = {
  "pAlive", "pEm", "pKind", "pLayer", "pInst", "pX", "pY", "pZ", "pVX", "pVY", "pAY",
  "pDrag", "pSize", "pSize0", "pDepth", "pAge", "pLife", "pGlyph", "pFlip", "pR", "pG",
  "pB", "pA", "pABase", "pFlick", "pPh", "pU", "pW", "pSet", "pRamp", "pSpeed", "pAcc",
  "pSteps", "pStep", "pVis", "pCurl", "pWorld", "pTint", "pLevel", "pTrail", "pPitch",
  "pSentX", "pSentY", "pSentS", "pRawR", "pRawG", "pRawB", "pRawA", "pSolid",
  "pSpr", "pAng", "pBase",
  "dNew", "dPos", "dGlyph", "dColor", "dAlpha", "dVis", "dMark",
}

local INSTANCE_FIELDS = {
  "iAlive", "iEm", "iLayer", "iType", "iFig", "iN", "iX", "iY", "iZ", "iVX", "iVY", "iVZ",
  "iAge", "iLife", "iPh", "iPh2", "iMirror", "iScale", "iState", "iA", "iB", "iC", "iD",
  "iNX", "iNY", "iFrame", "iSlot", "iFade", "iCut",
}

local EMITTER_FIELDS = {
  "eState", "eTheme", "eTier", "eUsed", "eQuota", "eTime", "eBoost", "eEnergy",
  "eDrift", "eNod",
  "eCX", "eCY", "eW", "eH", "eKW", "eWorld", "eReach", "eView", "eG", "eSeen",
  "eVX", "eVY", "eSpeed", "ePeak", "eLX", "eLY", "eOVX", "eOVY", "ePrevX", "ePrevY",
  "eSquash", "eShake", "eStride", "eFoot", "eDirX", "eDirY",
  "sTarget", "tTarget", "sOnYou", "tOnYou", "sOnPet", "tOnPet", "sHealer", "tHealer",
  "sOom", "tOom", "sNemesis", "tNemesis", "sTeam", "tTeam", "sLoose", "tLoose",
  "sQuest", "tQuest", "sTapped", "tTapped", "sKick", "tKick", "sCombat", "tCombat",
  "sCast", "tCast", "sTrend", "tTrend", "sRare", "tRare", "tTotem", "tOnHealer",
  "eCastKind", "eCastRamp", "eCastSet", "eLooseSide", "eBeat", "eSnap", "eDread", "eMend", "eMark", "eAcquire", "eRecoil",
  "eTintR", "eTintG", "eTintB", "eTintA", "eMobSpeed", "eRange", "eWait",
  "eFollow", "eEps", "eReact", "eHand", "eRank", "eCall", "eCallAt",
}

local SLOTS = 8
local FIG_POOL = 48                -- figures alive at once, all plates together

function Core.new(cap, maxEmitters, seed, maxInstances)
  local sim = setmetatable({}, Sim)
  sim.cap = cap
  sim.limit = cap
  sim.maxEm = maxEmitters
  sim.maxInst = maxInstances or floor(cap / 6)
  sim.seed = (seed and seed > 0 and seed < 2147483647) and floor(seed) or 12345
  for _, f in ipairs(PARTICLE_FIELDS) do sim[f] = {} end
  for i = 1, cap do
    for _, f in ipairs(PARTICLE_FIELDS) do sim[f][i] = 0 end
    sim.pAlive[i], sim.pFlip[i], sim.pVis[i], sim.pWorld[i], sim.pSolid[i] = false, false, true, false, false
    sim.dNew[i], sim.dPos[i], sim.dGlyph[i], sim.dColor[i], sim.dAlpha[i], sim.dMark[i] =
      false, false, false, false, false, false
  end
  sim.free, sim.freeTop = {}, cap
  for i = 1, cap do sim.free[i] = cap - i + 1 end
  sim.used = 0
  sim.changed, sim.nChanged = {}, 0
  for i = 1, cap do sim.changed[i] = 0 end

  for _, f in ipairs(INSTANCE_FIELDS) do sim[f] = {} end
  sim.iCell = {}
  for n = 1, sim.maxInst do
    for _, f in ipairs(INSTANCE_FIELDS) do sim[f][n] = 0 end
    sim.iAlive[n], sim.iFig[n], sim.iMirror[n] = false, false, false
  end
  for k = 1, sim.maxInst * MAXC do sim.iCell[k] = 0 end
  sim.ifree, sim.ifreeTop = {}, sim.maxInst
  for n = 1, sim.maxInst do sim.ifree[n] = sim.maxInst - n + 1 end
  sim.instUsed = 0
  -- figures made fresh for every spawn (Shapes.lua): a fixed pool of them,
  -- plus the one being made, so nothing is allocated while playing
  local Shapes = ns.Shapes
  sim.figPool, sim.figFree, sim.figFreeTop = {}, {}, 0
  if Shapes then
    local nPool = sim.maxInst < FIG_POOL and sim.maxInst or FIG_POOL
    for k = 1, nPool do
      local f = Shapes.newFigure()
      f.poolSlot = k
      sim.figPool[k] = f
      sim.figFree[k] = nPool - k + 1
    end
    sim.figFreeTop = nPool
    sim.figScratch = Shapes.newFigure()
    sim.figScratch.poolSlot = 0
  end

  for _, f in ipairs(EMITTER_FIELDS) do sim[f] = {} end
  -- where each emitter's recent figures came out of the bar, so the next one
  -- comes out somewhere else and every figure can be read
  sim.slotX, sim.slotT = {}, {}
  for k = 1, maxEmitters * SLOTS do sim.slotX[k], sim.slotT[k] = 0, -1 end
  sim.freed, sim.nFreed = {}, 0
  for e = 1, maxEmitters do
    for _, f in ipairs(EMITTER_FIELDS) do sim[f][e] = 0 end
    sim.eState[e], sim.eTheme[e], sim.eWorld[e] = E_FREE, false, false
    sim.eCastRamp[e], sim.eCastSet[e] = false, false
    sim.freed[e] = 0
  end
  local slots = maxEmitters * Core.MAX_LAYERS
  sim.eAcc, sim.eCount, sim.eInst, sim.eRot = {}, {}, {}, {}
  for k = 1, slots do sim.eAcc[k], sim.eCount[k], sim.eInst[k], sim.eRot[k] = 0, 0, 0, 0 end

  sim.mult = 1
  sim.baseQuota, sim.quota = 1000, 1000
  for _, p in pairs(Core.PARAMS) do sim[p[4]] = p[1] end
  sim.persp, sim.lift = PERSP * sim.depthK, LIFT * sim.depthK * sim.tiltK
  sim.time = 0
  sim.fightSince = 0
  sim.tierT = 0
  sim.lastInst = 0
  -- call-outs waiting their turn on each plate: QUEUE of them, by name
  sim.qName, sim.qRank, sim.qAt = {}, {}, {}
  for k = 1, maxEmitters * QUEUE do sim.qName[k], sim.qRank[k], sim.qAt[k] = 0, 0, 0 end
  sim.tierWant = {}
  for e = 1, maxEmitters do sim.tierWant[e] = TIER_FULL end
  sim.youX, sim.youY = 0, -400
  sim.camVX, sim.camVY, sim.camN = 0, 0, 0
  -- Whether you (the player) are standing still. With fewer than 3 plates
  -- the camera's motion can't be told from a mob's, so when you might be
  -- moving or turning, a plate's motion on screen is trusted only if the
  -- mob's own speed says it moves. The addon sets this from the game.
  sim.selfStill = true
  sim.fx = false
  return sim
end

---------------------------------------------------------------------------
-- Change tracking.
---------------------------------------------------------------------------
local function mark(sim, i)
  if not sim.dMark[i] then
    sim.dMark[i] = true
    local n = sim.nChanged + 1
    sim.nChanged = n
    sim.changed[n] = i
  end
end

function Sim:clearChanged()
  local changed = self.changed
  local dNew, dPos, dGlyph, dColor, dAlpha, dVis, dMark =
    self.dNew, self.dPos, self.dGlyph, self.dColor, self.dAlpha, self.dVis, self.dMark
  for n = 1, self.nChanged do
    local i = changed[n]
    dNew[i], dPos[i], dGlyph[i], dColor[i], dAlpha[i], dVis[i], dMark[i] =
      false, false, false, false, false, 0, false
  end
  self.nChanged = 0
  self.nFreed = 0
end

-- Display position (what the renderer draws).
local function showAt(sim, i, x, y, size)
  local dx, dy, ds = x - sim.pSentX[i], y - sim.pSentY[i], size - sim.pSentS[i]
  local eps = sim.eEps[sim.pEm[i]]
  if dx > eps or dx < -eps or dy > eps or dy < -eps or ds > eps or ds < -eps then
    sim.pSentX[i], sim.pSentY[i], sim.pSentS[i] = x, y, size
    sim.dPos[i] = true
    mark(sim, i)
  end
end

local function setGlyph(sim, i, g)
  if sim.pGlyph[i] ~= g then
    sim.pGlyph[i] = g
    sim.dGlyph[i] = true
    mark(sim, i)
  end
end

local function setFlip(sim, i, f)
  if sim.pFlip[i] ~= f then
    sim.pFlip[i] = f
    sim.dGlyph[i] = true
    mark(sim, i)
  end
end

-- A stroke of light (the glow styles): sprite spr (Sprites.lua's
-- STROKE_NAMES), turned by ang. spr 0: a glyph again.
local function setStroke(sim, i, spr, ang)
  local d = ang - sim.pAng[i]
  if sim.pSpr[i] ~= spr or d > 0.01 or d < -0.01 then
    sim.pSpr[i], sim.pAng[i] = spr, ang
    sim.dGlyph[i] = true
    mark(sim, i)
  end
end

-- A stroke that comes apart becomes a glyph-sized bit of light again.
local function unstroke(sim, i)
  if sim.pSpr[i] ~= 0 then
    setStroke(sim, i, 0, 0)
    if sim.pBase[i] > 0 then sim.pSentS[i] = sim.pBase[i] end
    sim.dPos[i] = true
  end
end

-- Colour, with the emitter's tint (on you burns red, a nemesis crimson) and
-- greyed out for a mob someone else has tapped.
local function setColor(sim, i, r, g, b)
  -- kept as asked for, so a settings change can redraw it at once
  sim.pRawR[i], sim.pRawG[i], sim.pRawB[i] = r, g, b
  local e = sim.pEm[i]
  local ta = sim.eTintA[e] * sim.pTint[i]
  if ta > 0.001 then
    r = r + (sim.eTintR[e] - r) * ta
    g = g + (sim.eTintG[e] - g) * ta
    b = b + (sim.eTintB[e] - b) * ta
  end
  local grey = sim.sTapped[e]
  if grey > 0.01 then
    local l = (r * 0.3 + g * 0.59 + b * 0.11) * 0.8
    local k = grey * 0.8
    r, g, b = r + (l - r) * k, g + (l - g) * k, b + (l - b) * k
  end
  local sat, br = sim.satK * VIVID, sim.brightK
  if sat ~= 1 then
    local l = r * 0.3 + g * 0.59 + b * 0.11
    r, g, b = l + (r - l) * sat, l + (g - l) * sat, l + (b - l) * sat
    if r < 0 then r = 0 end
    if g < 0 then g = 0 end
    if b < 0 then b = 0 end
  end
  if br ~= 1 then r, g, b = r * br, g * br, b * br end
  if sat ~= 1 or br ~= 1 then
    if r > 1 then r = 1 end
    if g > 1 then g = 1 end
    if b > 1 then b = 1 end
  end
  local dr, dg, db = r - sim.pR[i], g - sim.pG[i], b - sim.pB[i]
  if dr > 0.02 or dr < -0.02 or dg > 0.02 or dg < -0.02 or db > 0.02 or db < -0.02 then
    sim.pR[i], sim.pG[i], sim.pB[i] = r, g, b
    sim.dColor[i] = true
    mark(sim, i)
  end
end

local function inClearZone(sim, i, e)
  local x, y, s = sim.pSentX[i], sim.pSentY[i], sim.pSentS[i]
  if sim.pWorld[i] then
    local k = sim.eKW[e]
    if k <= 0 then return false end
    x, y, s = (x - sim.eCX[e]) / k, (y - sim.eCY[e]) / k, s / k
  end
  -- a glyph counts as over the text when its edge is, not just its centre,
  -- so big glyphs (far zoom) stay off the name and numbers too
  -- a stroke of light reaches out to near its quad's edge (0.45 of its side)
  local m = s * (sim.pSpr[i] > 0 and 0.45 or 0.3)
  local w, h = sim.eW[e] + 3 + m, sim.eH[e]
  return x > -w and x < w and y > -h - 3 - m and y < h + NAME_ROOM + m
end
Core.inClearZone = inClearZone

-- Alpha, always passed through the clear zone. A theme can't get round this:
-- it's applied here, after every layer has chosen its alpha.
local function setAlpha(sim, i, a)
  sim.pRawA[i] = a
  a = a * sim.alphaK
  if a > 1 then a = 1 elseif a < 0 then a = 0 end
  if a > 0 and inClearZone(sim, i, sim.pEm[i]) then a = a * sim.clearA end
  local d = a - sim.pA[i]
  if d > 0.012 or d < -0.012 or (a == 0 and sim.pA[i] ~= 0) then
    sim.pA[i] = a
    sim.dAlpha[i] = true
    mark(sim, i)
  end
end

-- Settings: knobs the options panel and slash commands turn. Each is a
-- multiplier (1 = the look as designed) except textDim, the alpha glyphs are
-- kept to over the name and health numbers. { default, low, high, field }
--   density    how much of everything        figures    how many figures climb out
--   speed      how fast everything animates  depth      perspective, parallax, fade behind
--   opacity    how see-through               brightness colour gain
--   saturation 0 grey .. 2 vivid             trails     how long rain trails last
--   movement   lean, footprints, impact      signals    every reaction to the game
Core.PARAMS = {
  density = { 1, 0.25, 3, "densK" }, figures = { 1, 0, 3, "figK" }, speed = { 1, 0.25, 3, "speedK" },
  depth = { 1, 0, 2, "depthK" }, opacity = { 1, 0.1, 1, "alphaK" }, brightness = { 1, 0.5, 2, "brightK" },
  saturation = { 1, 0, 2, "satK" }, trails = { 1, 0.25, 3, "trailK" }, movement = { 1, 0, 3, "moveK" },
  signals = { 1, 0, 3, "sigK" }, textDim = { CLEAR_ALPHA, 0, 0.4, "clearA" },
  tilt = { 1, 0, 2, "tiltK" }, distance = { 1, 0, 2, "rangeK" },
}

local function effectiveQuota(sim)
  local q = floor(sim.baseQuota * sim.densK)
  if q > sim.limit then q = sim.limit end
  return q
end

local function quotaFor(sim, e)
  if sim.eTier[e] == TIER_LIGHT then return QUIET_QUOTA < sim.quota and QUIET_QUOTA or sim.quota end
  return sim.quota
end

-- Set one knob; returns the value used (clamped), or nil for an unknown key
-- or a value that isn't a number.
function Sim:setParam(key, v)
  local p = Core.PARAMS[key]
  if not p or type(v) ~= "number" or v ~= v then return nil end
  if v < p[2] then v = p[2] elseif v > p[3] then v = p[3] end
  self[p[4]] = v
  if key == "opacity" or key == "textDim" then
    for i = 1, self.cap do
      if self.pAlive[i] and self.pR[i] >= 0 then setAlpha(self, i, self.pRawA[i]) end
    end
  elseif key == "brightness" or key == "saturation" then
    for i = 1, self.cap do
      if self.pAlive[i] and self.pR[i] >= 0 then setColor(self, i, self.pRawR[i], self.pRawG[i], self.pRawB[i]) end
    end
  elseif key == "depth" or key == "tilt" then
    self.persp, self.lift = PERSP * self.depthK, LIFT * self.depthK * self.tiltK
  elseif key == "density" then
    self.quota = effectiveQuota(self)
    for e = 1, self.maxEm do
      if self.eState[e] ~= E_FREE then self.eQuota[e] = quotaFor(self, e) end
    end
  end
  return v
end

function Sim:getParam(key)
  local p = Core.PARAMS[key]
  return p and self[p[4]]
end

-- Intensity: how much of each thing there is. 4 is the default: everything.
local INTENSITY = {
  { mult = 0.45, quota = 260 },
  { mult = 0.7, quota = 480 },
  { mult = 1.0, quota = 800 },
  { mult = 1.4, quota = 1400 },
}
Core.INTENSITY = INTENSITY

function Sim:setIntensity(level)
  local p = INTENSITY[level] or INTENSITY[4]
  self.mult = p.mult
  self.baseQuota = p.quota
  self.quota = effectiveQuota(self)
  for e = 1, self.maxEm do
    if self.eState[e] ~= E_FREE then self.eQuota[e] = quotaFor(self, e) end
  end
end

local function setVis(sim, i, v)
  if sim.pVis[i] ~= v then
    sim.pVis[i] = v
    sim.dVis[i] = v and 1 or 2
    mark(sim, i)
  end
end

---------------------------------------------------------------------------
-- Particle allocation.
---------------------------------------------------------------------------
local function alloc(sim, e, kind, layer, over)
  if sim.freeTop == 0 or sim.used >= sim.limit then return nil end
  if sim.eUsed[e] >= sim.eQuota[e] + (over or 0) then return nil end
  local i = sim.free[sim.freeTop]
  sim.freeTop = sim.freeTop - 1
  sim.used = sim.used + 1
  sim.eUsed[e] = sim.eUsed[e] + 1
  local slot = (e - 1) * Core.MAX_LAYERS + layer
  sim.eCount[slot] = sim.eCount[slot] + 1
  sim.pAlive[i], sim.pEm[i], sim.pKind[i], sim.pLayer[i], sim.pInst[i] = true, e, kind, layer, 0
  sim.pAge[i], sim.pLife[i], sim.pVX[i], sim.pVY[i], sim.pAY[i], sim.pDrag[i] = 0, 1, 0, 0, 0, 0
  sim.pZ[i], sim.pDepth[i], sim.pFlick[i], sim.pPh[i], sim.pU[i], sim.pW[i] = 0, 0, 0, 0, 0, 0
  sim.pSet[i], sim.pRamp[i], sim.pSpeed[i], sim.pAcc[i], sim.pSteps[i], sim.pStep[i] = 0, 0, 0, 0, 0, 0
  sim.pCurl[i], sim.pTrail[i], sim.pPitch[i], sim.pLevel[i] = 0, 0, 0, 0
  sim.pFlip[i], sim.pWorld[i], sim.pTint[i], sim.pSolid[i] = false, false, 1, false
  sim.pR[i], sim.pG[i], sim.pB[i], sim.pA[i], sim.pABase[i] = -1, -1, -1, 0, 1
  sim.pSentX[i], sim.pSentY[i], sim.pSentS[i] = 0, 0, 0
  sim.pSpr[i], sim.pAng[i], sim.pBase[i] = 0, 0, 0
  sim.pVis[i] = true
  sim.dNew[i], sim.dPos[i], sim.dGlyph[i], sim.dColor[i], sim.dAlpha[i] = true, true, true, true, true
  sim.dVis[i] = 0
  mark(sim, i)
  return i
end

local function kill(sim, i)
  if not sim.pAlive[i] then return end
  local e = sim.pEm[i]
  sim.pAlive[i] = false
  sim.used = sim.used - 1
  sim.eUsed[e] = sim.eUsed[e] - 1
  local slot = (e - 1) * Core.MAX_LAYERS + sim.pLayer[i]
  sim.eCount[slot] = sim.eCount[slot] - 1
  sim.freeTop = sim.freeTop + 1
  sim.free[sim.freeTop] = i
  sim.dNew[i] = false
  mark(sim, i)
end
Core.kill = kill

local function pick(sim, set)
  return set[floor(rnd(sim) * #set) + 1]
end

-- Common birth for a particle at (x, y) with a size, glyph and colour.
local function born(sim, i, x, y, size, glyph, r, g, b, a)
  sim.pX[i], sim.pY[i], sim.pSize[i], sim.pSize0[i] = x, y, size, size
  sim.pSentX[i], sim.pSentY[i], sim.pSentS[i] = x, y, size
  sim.pGlyph[i] = glyph
  sim.pABase[i] = a
  setColor(sim, i, r, g, b)
  setAlpha(sim, i, a)
end

-- Move a just-born local particle onto the world field (when the bar can be
-- read). Its position, velocity and size are converted.
local INHERIT = 0.6
local function toWorld(sim, i, e)
  if not sim.eWorld[e] then return end
  local k = sim.eKW[e]
  sim.pWorld[i] = true
  local x = sim.eCX[e] + sim.pSentX[i] * k
  local y = sim.eCY[e] + sim.pSentY[i] * k
  sim.pX[i], sim.pY[i] = x, y
  sim.pSentX[i], sim.pSentY[i] = x, y
  -- it keeps going the way the mob was going when it came off
  local inh = INHERIT * sim.moveK
  sim.pVX[i] = sim.pVX[i] * k + sim.eVX[e] * inh
  sim.pVY[i] = sim.pVY[i] * k + sim.eVY[e] * inh
  sim.pAY[i] = sim.pAY[i] * k
  local s = sim.pSentS[i] * k
  sim.pSize[i], sim.pSize0[i], sim.pSentS[i] = s, s, s
  setAlpha(sim, i, sim.pABase[i])
end

---------------------------------------------------------------------------
-- The bar's rectangle. perimeter(s): s in 0..1 runs along the bottom, up the
-- right end, back along the top, down the left end. Returns x, y and the
-- outward normal.
---------------------------------------------------------------------------
local function perimeter(w, h, s)
  local P = 4 * w + 4 * h
  local d = (s % 1) * P
  if d < 2 * w then return -w + d, -h, 0, -1 end
  d = d - 2 * w
  if d < 2 * h then return w, -h + d, 1, 0 end
  d = d - 2 * h
  if d < 2 * w then return w - d, h, 0, 1 end
  d = d - 2 * w
  return -w, h - d, -1, 0
end
Core.perimeter = perimeter

-- A point on the bar. edge: 0 anywhere on the outline, 1 top, 2 bottom,
-- 3 ends, 4 top or ends, 5 the face. Returns x, y, nx, ny (local).
local function barPoint(sim, e, edge)
  local w, h = sim.eW[e], sim.eH[e]
  if edge == 1 then
    return (rnd(sim) * 2 - 1) * w, h, 0, 1
  elseif edge == 2 then
    return (rnd(sim) * 2 - 1) * w, -h, 0, -1
  elseif edge == 3 then
    local side = rnd(sim) < 0.5 and -1 or 1
    return side * w, (rnd(sim) * 2 - 1) * h, side, 0
  elseif edge == 4 then
    if rnd(sim) < 0.72 then return (rnd(sim) * 2 - 1) * w, h, 0, 1 end
    local side = rnd(sim) < 0.5 and -1 or 1
    return side * w, (rnd(sim) * 2 - 1) * h, side, 0
  elseif edge == 5 then
    return (rnd(sim) * 2 - 1) * w, (rnd(sim) * 2 - 1) * h, 0, 1
  end
  return perimeter(w, h, rnd(sim))
end
Core.barPoint = barPoint

-- Perspective about the bar. Returns display x, y and the scale.
local function project(sim, x, y, z)
  if z < Z_MIN then z = Z_MIN elseif z > Z_MAX then z = Z_MAX end
  local d = z * sim.persp
  if d > 0.75 then d = 0.75 end
  local s = 1 / (1 - d)
  return x * s, y + y * (s - 1) * VP - z * sim.lift, s
end
Core.project = project

-- How bright something is at depth z: behind the bar is dimmer.
local function depthAlpha(sim, z)
  local f = (z + 1.4) / 2.6
  if f < 0 then f = 0 elseif f > 1 then f = 1 end
  local a = 1 - 0.4 * (1 - f) * sim.depthK
  if a < 0.15 then a = 0.15 end
  return a
end
Core.depthAlpha = depthAlpha

-- Far things are cooler as well as dimmer: colour drifts toward a night blue
-- behind the bar (aerial perspective).
local FAR_R, FAR_G, FAR_B = 0.22, 0.27, 0.42
local function coolDepth(sim, r, g, b, z)
  if z >= 0 then return r, g, b end
  local k = -z * 0.3 * sim.depthK
  if k > 0.25 then k = 0.25 end
  return r + (FAR_R - r) * k, g + (FAR_G - g) * k, b + (FAR_B - b) * k
end
Core.coolDepth = coolDepth

-- Draw sublevel from depth (-8 far behind .. 7 in front).
local function levelFor(z)
  local l = floor(z * 4)
  if l < -8 then l = -8 elseif l > 7 then l = 7 end
  return l
end
Core.levelFor = levelFor

-- Where a glyph is in depth now: its draw level and whether it's drawn solid
-- (behind) or glowing (in front) follow it as it moves.
local function setDepth(sim, i, z)
  sim.pZ[i] = z
  local lv = levelFor(z)
  local solid = z < SOLID_Z and sim.depthK > 0
  if lv ~= sim.pLevel[i] or solid ~= sim.pSolid[i] then
    sim.pLevel[i], sim.pSolid[i] = lv, solid
    mark(sim, i)
  end
end

-- Show an attached glyph: lean with the bar's lag (taller things lean more,
-- things in front swing more: parallax), squash after an impact, shake when
-- hit, then perspective.
local function attachedShow(sim, i, e, x, y, z, size)
  local h = sim.eH[e]
  local lean = (y - h) / (sim.eW[e] * 0.9)
  if lean < 0 then lean = 0 elseif lean > 1.5 then lean = 1.5 end
  local par = 1 + z * 0.5 * sim.depthK
  local sq = sim.eSquash[e]
  local lx = sim.eLX[e] * (0.25 + lean) * par
  local ly = sim.eLY[e] * (0.25 + lean) * par
  local ax = x * (1 + sq * 0.22)
  local ay = h + (y - h) * (1 - sq * 0.3)
  local px, py, s = project(sim, ax, ay, z)
  px, py = px + lx, py + ly
  local sh = sim.eShake[e]
  if sh > 0.03 then
    px = px + (rnd(sim) - 0.5) * 7 * sh
    py = py + (rnd(sim) - 0.5) * 5 * sh
  end
  showAt(sim, i, px, py, size * s)
  setDepth(sim, i, z)
  return s
end

-- Show one cell of a figure. A figure is drawn whole at its depth: its
-- anchor (ax, ay) is already on screen, and the cell's offset from it
-- (ox, oy) grows with the figure's scale s, so near figures are bigger in
-- both directions, not stretched. Lean, squash and shake as above.
-- Which stroke sprite draws a piece len long and th thick, and the side of
-- its square quad (the sprites, Sprites.lua: kinds of piece, each at a few
-- ratios of length to thickness).
local RATIOS = ns.STROKE_RATIOS
local NR = RATIOS and #RATIOS or 0
local RATIO_CUT = {}
for j = 1, NR - 1 do RATIO_CUT[j] = sqrt(RATIOS[j] * RATIOS[j + 1]) end
local STROKE_LEN = ns.STROKE_LEN or 0.9
local SPR_ORB = NR * 4 + 1
local SEG_ORB = 5
local function strokeSprite(kind, len, th)
  if th < 0.1 then th = 0.1 end
  local L = len + th * 0.25                -- pieces overlap a little at the joints
  if kind == SEG_ORB then return SPR_ORB, (L > th and L or th) * 1.2 end
  -- a piece shorter than its first ratio is drawn at that ratio, a touch long
  if L < th * RATIOS[1] then L = th * RATIOS[1] end
  local r = L / th
  local j = 1
  while j < NR and r > RATIO_CUT[j] do j = j + 1 end
  return (kind - 1) * NR + j, L / STROKE_LEN
end
Core.strokeSprite = strokeSprite

local function figureShow(sim, i, e, ax, ay, s, ox, oy, z, size)
  local h = sim.eH[e]
  local x, y = ax + ox * s, ay + oy * s
  local lean = (y - h) / (sim.eW[e] * 0.9)
  if lean < 0 then lean = 0 elseif lean > 1.5 then lean = 1.5 end
  local par = 1 + z * 0.5 * sim.depthK
  local sq = sim.eSquash[e]
  local px = x * (1 + sq * 0.22) + sim.eLX[e] * (0.25 + lean) * par
  local py = h + (y - h) * (1 - sq * 0.3) + sim.eLY[e] * (0.25 + lean) * par
  local sh = sim.eShake[e]
  if sh > 0.03 then
    px = px + (rnd(sim) - 0.5) * 7 * sh
    py = py + (rnd(sim) - 0.5) * 5 * sh
  end
  showAt(sim, i, px, py, size * s)
  setDepth(sim, i, z)
end

-- The scale of something at depth z (as project gives it).
local function depthScale(sim, z)
  if z < Z_MIN then z = Z_MIN elseif z > Z_MAX then z = Z_MAX end
  local d = z * sim.persp
  if d > 0.75 then d = 0.75 end
  return 1 / (1 - d)
end

---------------------------------------------------------------------------
-- Instances (figures, flames, tentacles): each owns up to MAXC cells.
---------------------------------------------------------------------------
local function ialloc(sim, e, typ, layer)
  if sim.ifreeTop == 0 then return nil end
  local n = sim.ifree[sim.ifreeTop]
  sim.ifreeTop = sim.ifreeTop - 1
  sim.instUsed = sim.instUsed + 1
  sim.iAlive[n], sim.iEm[n], sim.iLayer[n], sim.iType[n], sim.iFig[n] = true, e, layer, typ, false
  sim.iN[n], sim.iX[n], sim.iY[n], sim.iZ[n], sim.iVX[n], sim.iVY[n], sim.iVZ[n] = 0, 0, 0, 0, 0, 0, 0
  sim.iAge[n], sim.iLife[n], sim.iPh[n], sim.iPh2[n], sim.iMirror[n], sim.iScale[n] = 0, 1, 0, 0, false, 1
  sim.iState[n], sim.iA[n], sim.iB[n], sim.iC[n], sim.iD[n], sim.iNX[n], sim.iNY[n] = 0, 0, 0, 0, 0, 0, 0
  sim.iFrame[n], sim.iSlot[n], sim.iFade[n], sim.iCut[n] = 0, 0, 0, 0
  local slot = (e - 1) * Core.MAX_LAYERS + layer
  sim.eInst[slot] = sim.eInst[slot] + 1
  if layer >= REACT_FIRST and layer <= REACT_LAST then sim.eReact[e] = sim.eReact[e] + 1 end
  return n
end

local function ifree(sim, n)
  if not sim.iAlive[n] then return end
  sim.iAlive[n] = false
  sim.instUsed = sim.instUsed - 1
  local e = sim.iEm[n]
  local layer = sim.iLayer[n]
  local slot = (e - 1) * Core.MAX_LAYERS + layer
  sim.eInst[slot] = sim.eInst[slot] - 1
  if layer >= REACT_FIRST and layer <= REACT_LAST then sim.eReact[e] = sim.eReact[e] - 1 end
  sim.ifreeTop = sim.ifreeTop + 1
  sim.ifree[sim.ifreeTop] = n
  -- a made figure goes back to the pool
  local fig = sim.iFig[n]
  if fig and fig.poolSlot and fig.poolSlot > 0 then
    sim.figFreeTop = sim.figFreeTop + 1
    sim.figFree[sim.figFreeTop] = fig.poolSlot
  end
  sim.iFig[n] = false
end

-- Give an instance c cells. All or nothing: a figure is never drawn with
-- parts missing.
-- over: how far past its plate's share it may go (a call-out may, briefly)
local function icells(sim, n, e, layer, c, over)
  if c > MAXC or sim.freeTop < c or sim.used + c > sim.limit or sim.eUsed[e] + c > sim.eQuota[e] + (over or 0) then
    return false
  end
  local base = (n - 1) * MAXC
  for k = 1, c do
    local i = alloc(sim, e, K_CELL, layer, over)
    sim.pInst[i] = n
    -- a cell gets its colour when it is first drawn; until then it's black
    sim.pR[i], sim.pG[i], sim.pB[i] = 0, 0, 0
    sim.iCell[base + k] = i
  end
  sim.iN[n] = c
  return true
end

-- Turn one cell into rain: a short stream that leaves the figure and keeps
-- going, stamping glyphs that fade in eight steps.
local function cellToRain(sim, i, e, dx, dy, steps, set, ramp)
  unstroke(sim, i)
  sim.pKind[i] = K_HEAD
  sim.pInst[i] = 0
  local d = sqrt(dx * dx + dy * dy)
  if d < 0.001 then dx, dy, d = 0, 1, 1 end
  sim.pVX[i], sim.pVY[i] = dx / d, dy / d
  sim.pSpeed[i] = 16 + rnd(sim) * 10
  sim.pSteps[i] = steps
  sim.pStep[i], sim.pAcc[i] = 0, rnd(sim)
  sim.pSet[i], sim.pRamp[i] = set, ramp
  sim.pTrail[i], sim.pPitch[i] = 0.55 * sim.trailK, 0.95
  sim.pDepth[i], sim.pCurl[i] = 0.2, 0
  sim.pSize0[i] = sim.pSentS[i]
  sim.pABase[i] = sim.pA[i] > 0.05 and sim.pA[i] or 0.5
  setVis(sim, i, true)
  if sim.eWorld[e] and not sim.pWorld[i] then
    local k = sim.eKW[e]
    sim.pWorld[i] = true
    local x, y = sim.eCX[e] + sim.pSentX[i] * k, sim.eCY[e] + sim.pSentY[i] * k
    sim.pX[i], sim.pY[i], sim.pSentX[i], sim.pSentY[i] = x, y, x, y
    sim.pSize0[i] = sim.pSentS[i] * k
    sim.pSentS[i] = sim.pSize0[i]
  else
    sim.pX[i], sim.pY[i] = sim.pSentX[i], sim.pSentY[i]
  end
  sim.pSize[i] = sim.pSize0[i]
end

-- Turn one cell into a free mover (an ember, a chip, a falling bit).
local function cellToMover(sim, i, e, vx, vy, ay, drag, life, set, ramp)
  unstroke(sim, i)
  sim.pKind[i] = K_MOVER
  sim.pInst[i] = 0
  sim.pVX[i], sim.pVY[i], sim.pAY[i], sim.pDrag[i] = vx, vy, ay, drag
  sim.pAge[i], sim.pLife[i] = 0, life
  sim.pSet[i], sim.pRamp[i] = set, ramp
  sim.pDepth[i], sim.pCurl[i], sim.pFlick[i] = 0, 0, 0.3
  sim.pABase[i] = sim.pA[i] > 0.05 and sim.pA[i] or 0.5
  sim.pX[i], sim.pY[i] = sim.pSentX[i], sim.pSentY[i]
  sim.pSize0[i] = sim.pSentS[i]
  setVis(sim, i, true)
  if sim.eWorld[e] then
    sim.pWorld[i] = false
    toWorld(sim, i, e)
  end
end

-- An instance ends: its cells go as rain, as embers, sink away, or just go.
-- how: 0 vanish, 1 rain (upward and out), 2 embers, 3 fall
local function idissolve(sim, n, how)
  local e = sim.iEm[n]
  local theme = sim.eTheme[e]
  local L = theme.byLayer[sim.iLayer[n]]
  local base = (n - 1) * MAXC
  local cx, cy = sim.iX[n], sim.iY[n]
  for k = 1, sim.iN[n] do
    local i = sim.iCell[base + k]
    if sim.pAlive[i] and sim.pInst[i] == n then
      if how == 0 or not sim.pVis[i] or sim.pA[i] < 0.03 then
        kill(sim, i)
      elseif how == 1 then
        local dx = sim.pSentX[i] - cx
        local dy = (sim.pSentY[i] - cy) + 18
        local steps = 3 + floor(rnd(sim) * 5)
        cellToRain(sim, i, e, dx * 0.4 + (rnd(sim) - 0.5) * 8, dy + 10, steps,
          (L and L.rainSet) or theme.rainSet, (L and L.rainRamp) or theme.rainRamp)
      elseif how == 2 then
        local g = sim.eG[e]
        cellToMover(sim, i, e, (rnd(sim) - 0.5) * 40 * g, (20 + rnd(sim) * 50) * g, 0, 0.8,
          0.5 + rnd(sim) * 0.6, theme.emberSet, theme.emberRamp)
      else
        local g = sim.eG[e]
        cellToMover(sim, i, e, (rnd(sim) - 0.5) * 20 * g, -10 * g, -160 * g, 0.4,
          0.6 + rnd(sim) * 0.4, theme.rainSet, theme.rainRamp)
      end
    end
  end
  sim.iN[n] = 0
  ifree(sim, n)
end
Core.idissolve = idissolve

---------------------------------------------------------------------------
-- Emitters.
---------------------------------------------------------------------------
function Sim:addEmitter(theme, tier, boost)
  for e = 1, self.maxEm do
    if self.eState[e] == E_FREE then
      for _, f in ipairs(EMITTER_FIELDS) do
        if f ~= "eState" then self[f][e] = 0 end
      end
      self.eState[e] = E_LIVE
      self.eTheme[e] = theme
      self.eTier[e] = tier or TIER_FULL
      self.eQuota[e] = quotaFor(self, e)
      self.eEps[e] = self.eTier[e] == TIER_LIGHT and EPS_QUIET or EPS_FULL
      self.eFollow[e] = 0
      for k = (e - 1) * QUEUE + 1, e * QUEUE do self.qName[k], self.qRank[k] = 0, 0 end
      self.eTime[e] = rnd(self) * 10
      self.eBoost[e] = boost or 1
      self.eDrift[e] = 0.8 + rnd(self) * 0.4
      self.eNod[e] = rnd(self) - 0.5
      self.eW[e], self.eH[e], self.eKW[e], self.eReach[e], self.eG[e] = REF_W, 5, 1, 1, 1
      self.eView[e], self.eRange[e], self.eMobSpeed[e] = 1, 1, -1
      self.eWorld[e] = false
      self.eCastRamp[e], self.eCastSet[e] = false, false
      self.eLooseSide[e] = rnd(self) < 0.5 and -1 or 1
      self.eBeat[e] = 0.4 + rnd(self)
      self.eStride[e] = 0
      for k = (e - 1) * SLOTS + 1, e * SLOTS do self.slotT[k] = -1 end
      local base = (e - 1) * Core.MAX_LAYERS
      -- (the quiet form's slots take the phases of the look's first slots,
      -- so each look's random stream is what it was before they came)
      for l = 1, Core.MAX_LAYERS do
        if l <= 48 then
          self.eAcc[base + l] = rnd(self)
          self.eRot[base + l] = rnd(self) * TWO_PI
        else
          self.eAcc[base + l] = self.eAcc[base + l - 48]
          self.eRot[base + l] = self.eRot[base + l - 48]
        end
        self.eCount[base + l], self.eInst[base + l] = 0, 0
      end
      return e
    end
  end
  return nil
end

-- Full or quiet. Going quiet, the look's standing pieces (wings, gears) fold
-- away; what is already out finishes its turn.
function Sim:setTier(e, tier)
  if self.eState[e] ~= E_LIVE or self.eTier[e] == tier then return end
  self.eTier[e] = tier
  self.eQuota[e] = quotaFor(self, e)
  self.eEps[e] = tier == TIER_LIGHT and EPS_QUIET or EPS_FULL
  if tier == TIER_LIGHT then
    local layers = self.eTheme[e].layers
    local nl = #layers
    for n = 1, self.maxInst do
      if self.iAlive[n] and self.iEm[n] == e then
        local li = self.iLayer[n]
        if li <= nl and layers[li].persistent then idissolve(self, n, 2) end
      end
    end
  else
    self.eFollow[e] = 0
  end
end

-- Who gets the full look, and which quiet mobs stand together with their own
-- kind. Run a few times a second; allocates nothing.
function Sim:_tiers()
  -- Only your target wears the full look (0.73.1: "it still looks busy with
  -- only two mobs"). The rest, the ones on you too, wear the quiet one; the
  -- call-outs still play on them, edged red when they're aimed at you.
  local want = self.tierWant
  for e = 1, self.maxEm do
    want[e] = TIER_LIGHT
    if self.eState[e] == E_LIVE and self.tTarget[e] > 0.5 then want[e] = TIER_FULL end
  end
  for e = 1, self.maxEm do
    if self.eState[e] == E_LIVE then self:setTier(e, want[e]) end
  end
  -- packs: a quiet mob near a quiet one of the same look follows it
  for e = 1, self.maxEm do
    local lead = 0
    if self.eState[e] == E_LIVE and self.eTier[e] == TIER_LIGHT and self.eWorld[e] then
      local th = self.eTheme[e]
      local we = self.eW[e] * self.eKW[e]
      for j = 1, e - 1 do
        if lead == 0 and self.eState[j] == E_LIVE and self.eTier[j] == TIER_LIGHT and self.eFollow[j] == 0
          and self.eWorld[j] and self.eTheme[j] == th then
          local reach = we + self.eW[j] * self.eKW[j]
          local dx, dy = self.eCX[e] - self.eCX[j], self.eCY[e] - self.eCY[j]
          if dx < reach * 1.25 and dx > -reach * 1.25 and dy < reach * 0.6 and dy > -reach * 0.6 then lead = j end
        end
      end
    end
    self.eFollow[e] = lead
  end
end

function Sim:setBoost(e, boost)
  if self.eState[e] ~= E_FREE then self.eBoost[e] = boost end
end

function Sim:pulse(e, amount)
  if self.eState[e] ~= E_LIVE then return end
  local v = self.eEnergy[e] + amount
  if v > 2 then v = 2 end
  self.eEnergy[e] = v
end

function Sim:emitterAlive(e)
  return self.eState[e] ~= E_FREE
end

-- Where the bar is this frame. cx, cy: its centre on the world field. kw:
-- world units per local unit. w, h: half width and height in local units.
-- ok false: the position couldn't be read (no wake; everything stays local).
function Sim:setAnchor(e, cx, cy, kw, w, h, ok)
  if self.eState[e] == E_FREE then return end
  if w and w > 4 and w < 400 then self.eW[e] = w end
  if h and h > 1 and h < 60 then self.eH[e] = h end
  if ok and kw and kw > 0 then
    self.eKW[e] = kw
    self.eCX[e], self.eCY[e] = cx, cy
    self.eWorld[e] = true
  else
    self.eWorld[e] = false
  end
  self.eG[e] = self.eW[e] / REF_W * self.eReach[e] * self.eView[e] * self.eRange[e]
end

-- How far the effect reaches out of the bar (distance and the size setting).
Core.REACH_MIN, Core.REACH_MAX = 0.25, 3
function Sim:setReach(e, m)
  if self.eState[e] == E_FREE then return end
  if not m or m ~= m or m < Core.REACH_MIN then m = Core.REACH_MIN elseif m > Core.REACH_MAX then m = Core.REACH_MAX end
  self.eReach[e] = m
  self.eG[e] = self.eW[e] / REF_W * m * self.eView[e] * self.eRange[e]
end

-- How much bigger to draw for the view: the camera zoomed far out, or a bar
-- too small on screen for the figures to read. 1 = sized to the bar alone.
-- Everything scales: glyphs, figures and how far they reach; they're still
-- born on the bar.
Core.VIEW_MIN, Core.VIEW_MAX = 1, 4
function Sim:setView(e, v)
  if self.eState[e] == E_FREE then return end
  if not v or v ~= v or v < 1 then v = 1 elseif v > 4 then v = 4 end
  self.eView[e] = v
  self.eG[e] = self.eW[e] / REF_W * self.eReach[e] * v * self.eRange[e]
end

-- How far the mob is: 1 near, less for far mobs (from Core.rangeFactor), so
-- a crowd at a distance stays quiet and the mobs near you have the room.
function Sim:setRange(e, f)
  if self.eState[e] == E_FREE then return end
  if not f or f ~= f or f < 0.4 then f = (f and f == f) and 0.4 or 1 elseif f > 1.2 then f = 1.2 end
  self.eRange[e] = f
  self.eG[e] = self.eW[e] / REF_W * self.eReach[e] * self.eView[e] * f
end

-- A range band (lower and upper yards, either may be nil) to a size factor:
-- full size up to 10 yards, then down to 1 - 0.25 * k at 40 yards and past.
function Core.rangeFactor(lower, upper, k)
  local d
  if lower and upper then d = (lower + upper) * 0.5
  elseif upper then d = upper
  elseif lower then d = lower * 1.15
  else return 1 end
  if type(d) ~= "number" or d ~= d then return 1 end
  local t = (d - 10) / 30
  if t <= 0 then return 1 elseif t > 1 then t = 1 end
  local f = 1 - t * 0.25 * (k or 1)
  if f < 0.4 then f = 0.4 end
  return f
end

-- You: standing still or not (see Core.new).
function Sim:setSelfStill(still) self.selfStill = still and true or false end

-- The mob's own speed (yards a second) when the game gives it; -1 unknown.
function Sim:setMobSpeed(e, v)
  if self.eState[e] == E_FREE then return end
  if type(v) ~= "number" or v ~= v or v < 0 then v = -1 end
  self.eMobSpeed[e] = v
end

function Sim:setYou(x, y) self.youX, self.youY = x, y end

-- GoblinEye's per-row signals, as plain numbers 0..1 (team: ally count).
-- A call-out: plays the theme's reaction of that name on the plate (see
-- Themes.REACTIONS). n figures, or the reaction's own count.
-- Every call-out on this plate ends within `left` seconds.
function Sim:_cut(e, left)
  for n = 1, self.maxInst do
    local li = self.iLayer[n]
    if self.iAlive[n] and self.iEm[n] == e and li >= REACT_FIRST and li <= REACT_LAST then
      self.iCut[n] = 1
      if self.iLife[n] - self.iAge[n] > left then self.iAge[n] = self.iLife[n] - left end
    end
  end
end

local function enqueue(sim, e, name, rank)
  local base = (e - 1) * QUEUE
  local free, low = 0, 0
  for k = base + 1, base + QUEUE do
    if sim.qName[k] == name and name ~= "team" then return end
    if sim.qName[k] == 0 then
      if free == 0 then free = k end
    elseif low == 0 or sim.qRank[k] < sim.qRank[low] then
      low = k
    end
  end
  -- full: the least urgent one waiting makes room (with six places, only in
  -- a storm of calls on one plate)
  if free == 0 then
    if sim.qRank[low] >= rank then return end
    free = low
  end
  sim.qName[free], sim.qRank[free], sim.qAt[free] = name, rank, sim.time
end

function Sim:react(e, name, n)
  if self.eState[e] ~= E_LIVE or self.sigK <= 0 or self.figK <= 0 then return false end
  local rs = self.eTheme[e].reactions
  local r = rs and rs[name]
  if not r then return false end
  local rank = RANK[name] or 3
  if self.eReact[e] > 0 then
    local cur, played = self.eRank[e], self.time - self.eCallAt[e]
    if rank > cur or (rank == cur and rank >= 4 and played >= SHOWN) then
      -- more urgent, or a fresh warning over one already seen: it cuts in
      -- now. A warning cut before it was seen comes back right after, and
      -- so does a kick blade that can still be kicked.
      if cur >= 4 then
        if played < SHOWN then enqueue(self, e, self.eCall[e], cur) end
        for m = 1, self.maxInst do
          if self.iAlive[m] and self.iEm[m] == e and self.iLayer[m] == rs.kick.li and self.iCut[m] == 0 then
            enqueue(self, e, "kick", RANK.kick)
          end
        end
      end
      self:_cut(e, CUT_NOW)
    else
      enqueue(self, e, name, rank)
      -- it plays right after: the one on the plate makes way once it has
      -- been seen, unless it's a warning and this is only news
      if rank >= 4 or cur < 4 then
        local left = SHOWN - played
        self:_cut(e, left > CUT_SOON and left or CUT_SOON)
      end
      return true
    end
  end
  local made = false
  for _ = 1, n or r.count or 1 do
    if not spawn.figure(self, e, r.L, r.li) then break end
    if not made then self:_handOff(e, self.lastInst) end
    made = true
  end
  if made then self.eRank[e], self.eCall[e], self.eCallAt[e] = rank, name, self.time end
  return made
end

-- The next call-out waiting on this plate, once the last one is done: the
-- most urgent first, the oldest first among equals.
function Sim:_nextCall(e)
  local base = (e - 1) * QUEUE
  while true do
    local best = 0
    for k = base + 1, base + QUEUE do
      if self.qName[k] ~= 0 and (best == 0 or self.qRank[k] > self.qRank[best]
          or (self.qRank[k] == self.qRank[best] and self.qAt[k] < self.qAt[best])) then
        best = k
      end
    end
    if best == 0 then return end
    local name, rank, at = self.qName[best], self.qRank[best], self.qAt[best]
    self.qName[best], self.qRank[best] = 0, 0
    -- a kick blade with nothing left to kick has nothing to say, and a call
    -- held up for seconds (calls turned off) is old news
    if not (name == "kick" and (self.tKick[e] < 0.5 or self.tCast[e] < 0.5)) and self.time - at < 4 then
      if self:react(e, name) then return end
      if self.sigK > 0 and self.figK > 0 then
        -- no room for it this frame: it keeps its place and tries again
        self.qName[best], self.qRank[best] = name, rank
        return
      end
    end
  end
end

-- One glyph of the look flies to (tx, ty) in the bar's space, fading as it
-- arrives, keeping its colour.
local function gatherTo(sim, i, e, tx, ty, life)
  unstroke(sim, i)
  local x, y = sim.pSentX[i], sim.pSentY[i]
  if sim.pWorld[i] then
    local k = sim.eKW[e]
    tx, ty = sim.eCX[e] + tx * k, sim.eCY[e] + ty * k
  end
  sim.pKind[i], sim.pInst[i] = K_MOVER, 0
  sim.pX[i], sim.pY[i] = x, y
  sim.pVX[i], sim.pVY[i] = (tx - x) / life, (ty - y) / life
  sim.pAY[i], sim.pDrag[i] = 0, 0
  sim.pAge[i], sim.pLife[i] = 0, life * (0.85 + rnd(sim) * 0.3)
  sim.pRamp[i], sim.pSet[i] = 0, 0
  sim.pDepth[i], sim.pCurl[i], sim.pFlick[i], sim.pU[i] = -0.4, 0, 0, 0
  sim.pABase[i] = sim.pA[i] > 0.1 and sim.pA[i] or 0.6
  sim.pSize0[i] = sim.pSentS[i]
  setVis(sim, i, true)
end

local function lookLayer(li) return li <= 16 or li > REACT_LAST end

-- The hand-off: everything of the look on this plate flies into call-out n.
function Sim:_handOff(e, n)
  if not n or not self.iAlive[n] then return end
  local L = self.eTheme[e].byLayer[self.iLayer[n]]
  local fig = self.iFig[n]
  local s = self.iScale[n]
  local tx, ty = self.iX[n], self.iY[n]
  if L.motion == "claw" or L.motion == "lunge" then
    ty = self.eH[e] + NAME_ROOM + s + (fig and fig.h * s * 0.45 or 0)
  end
  local spread = (fig and fig.w * s * 0.3 or 8)
  for i = 1, self.cap do
    if self.pAlive[i] and self.pEm[i] == e and lookLayer(self.pLayer[i]) and self.pKind[i] ~= K_BRACKET then
      if self.pVis[i] and self.pA[i] > 0.03 then
        gatherTo(self, i, e, tx + (rnd(self) - 0.5) * spread, ty + (rnd(self) - 0.5) * spread * 0.6, HAND_LIFE)
      else
        kill(self, i)
      end
    end
  end
  for m = 1, self.maxInst do
    if self.iAlive[m] and self.iEm[m] == e and lookLayer(self.iLayer[m]) then
      self.iN[m] = 0
      ifree(self, m)
    end
  end
  self.eHand[e] = 1
end

function Sim:setSignals(e, target, onYou, onPet, healer, oom, nemesis, team, loose, quest,
                        tapped, kick, combat, rare, totem, onHealer)
  if self.eState[e] ~= E_LIVE then return end
  totem = totem or 0
  onHealer = onHealer or 0
  if target > 0.5 and self.tTarget[e] < 0.5 then self:event(e, EV_ACQUIRED) end
  if combat > 0.5 and self.tCombat[e] < 0.5 then self:event(e, EV_COMBAT) end
  -- the calls that start now: it turns on you, it can be kicked, a nemesis
  if onYou > 0.5 and self.tOnYou[e] < 0.5 then
    self:react(e, "aggro")
    self.eShake[e] = 1
    self.eSnap[e] = 1.4 + rnd(self) * 0.6
  end
  if kick > 0.5 and self.tKick[e] < 0.5 and self.tCast[e] > 0.5 then self:react(e, "kick") end
  if healer > 0.5 and oom < 0.5 and (self.tHealer[e] < 0.5 or self.tOom[e] > 0.5) then
    self:react(e, "healer")
    self.eMend[e] = 6 + rnd(self) * 2
  end
  if healer > 0.5 and oom > 0.5 and self.tOom[e] < 0.5 then
    -- out of mana: its light breaks
    local hr = self.eTheme[e].reactions
    hr = hr and hr.healer
    if hr then
      for n = 1, self.maxInst do
        if self.iAlive[n] and self.iEm[n] == e and self.iLayer[n] == hr.li and self.iAge[n] < self.iLife[n] * 0.9 then
          self.iAge[n] = self.iLife[n] * 0.9
        end
      end
    end
    self:react(e, "drained")
  end
  if loose > 0.5 and self.tLoose[e] < 0.5 then self:react(e, "loose") end
  if onPet > 0.5 and self.tOnPet[e] < 0.5 then self:react(e, "onPet") end
  -- going for your healer: a rake off the bar, edged in caution yellow
  if onHealer > 0.5 and self.tOnHealer[e] < 0.5 and onYou < 0.5 then self:react(e, "onHealer") end
  -- more of your side piling onto it: spears close in, once per newcomer
  if team > self.tTeam[e] + 0.5 then self:react(e, "team") end
  if combat > 0.5 and self.tCombat[e] < 0.5 then
    -- one that joins a fight you're already in comes through a rift; the
    -- rest square up; a boss spreads its wings again as the pull starts
    if self.fightSince > 0 and self.time - self.fightSince > 2.5 then self:react(e, "add")
    else self:react(e, "combat") end
    if rare > 0.5 and self.tRare[e] > 0.5 then self:react(e, "rare") end
  end
  if quest > 0.5 and self.tQuest[e] < 0.5 then self:react(e, "quest") end
  if rare > 0.5 and self.tRare[e] < 0.5 then self:react(e, "rare") end
  if tapped > 0.5 and self.tTapped[e] < 0.5 then self:react(e, "tapped") end
  if totem > 0.5 and self.tTotem[e] < 0.5 then
    self:react(e, "totem")
    self.eMark[e] = 3 + rnd(self)
  end
  if nemesis > 0.5 and self.tNemesis[e] < 0.5 then
    self:react(e, "nemesis")
    self.eDread[e] = 4 + rnd(self) * 2
  end
  self.tTarget[e], self.tOnYou[e], self.tOnPet[e] = target, onYou, onPet
  self.tHealer[e], self.tOom[e], self.tNemesis[e] = healer, oom, nemesis
  self.tTeam[e], self.tLoose[e], self.tQuest[e] = team, loose, quest
  self.tTapped[e], self.tKick[e], self.tCombat[e], self.tRare[e] = tapped, kick, combat, rare
  self.tTotem[e], self.tOnHealer[e] = totem, onHealer
end

-- -1 the gap is opening, 0, 1 the mob is closing on you.
function Sim:setTrend(e, t)
  if self.eState[e] == E_LIVE then self.tTrend[e] = t end
end

-- You're in a fight (or not): from when, so a mob joining late reads as an add.
function Sim:setFighting(on)
  if on then
    if self.fightSince <= 0 then self.fightSince = self.time end
  else
    self.fightSince = 0
  end
end

-- A call for every plate at once: the ones on you ("onYou", or the ones
-- fighting if none is on you), or every one fighting ("combat").
function Sim:shout(name, who)
  local n = 0
  for pass = 1, 2 do
    for e = 1, self.maxEm do
      if self.eState[e] == E_LIVE then
        local hit
        if who == "onYou" and pass == 1 then hit = self.tOnYou[e] > 0.5
        else hit = self.tCombat[e] > 0.5 end
        if hit and self:react(e, name) then n = n + 1 end
      end
    end
    if n > 0 or who ~= "onYou" then break end
  end
  return n
end

-- the figure a cast puts up as it starts, by kind
local CAST_REACT = { [2] = "bind", [3] = "bloom", [4] = "vortex" }

-- Cast state: a kind from Core.CAST (0 = not casting).
function Sim:setCast(e, kind)
  if self.eState[e] ~= E_LIVE then return end
  if kind ~= 0 and kind ~= self.eCastKind[e] and CAST_REACT[kind] then self:react(e, CAST_REACT[kind]) end
  local fx = self.fx
  if kind ~= 0 and fx then
    self.eCastRamp[e] = fx.castRamp[kind] or fx.castRamp[1]
    self.eCastSet[e] = fx.castSet[kind] or fx.castSet[1]
  end
  self.tCast[e] = (kind ~= 0) and 1 or 0
  self.eCastKind[e] = kind
end

---------------------------------------------------------------------------
-- Free movers born on the bar (sparks, chips, crosses). Lengths are local
-- and scaled by the bar. Returns the slot or nil.
---------------------------------------------------------------------------
local function sprayOne(sim, e, layer, edge, speed, up, set, ramp, size, life, gravity, drag, depth, curl)
  local i = alloc(sim, e, K_MOVER, layer)
  if not i then return nil end
  local g = sim.eG[e]
  local x, y, nx, ny = barPoint(sim, e, edge)
  local s = speed * g * (0.6 + rnd(sim) * 0.8)
  local ja = (rnd(sim) - 0.5) * 1.1
  local cj, sj = cos(ja), sin(ja)
  local dx, dy = nx * cj - ny * sj, nx * sj + ny * cj
  local r, gg, b = rampColor(ramp, 0)
  born(sim, i, x, y, size * g * (0.8 + rnd(sim) * 0.4), pick(sim, set), r, gg, b, 1)
  sim.pVX[i], sim.pVY[i] = dx * s, dy * s + up * g
  sim.pAY[i], sim.pDrag[i] = gravity * g, drag
  sim.pLife[i] = life * (0.7 + rnd(sim) * 0.6)
  sim.pDepth[i], sim.pCurl[i] = depth, curl
  sim.pFlick[i] = 0.25
  sim.pSet[i], sim.pRamp[i] = set, ramp
  toWorld(sim, i, e)
  return i
end
Core.sprayOne = sprayOne

-- One rain head fired from a point (local) in a direction, with depth.
local function rainFrom(sim, e, layer, x, y, dx, dy, set, ramp, size, steps, rate, trail, depth, curl, zig, hr, hg, hb)
  local i = alloc(sim, e, K_HEAD, layer)
  if not i then return nil end
  local d = sqrt(dx * dx + dy * dy)
  if d < 0.001 then dx, dy, d = 0, 1, 1 end
  born(sim, i, x, y, size * sim.eG[e], pick(sim, set), hr, hg, hb, 1)
  sim.pVX[i], sim.pVY[i] = dx / d, dy / d
  sim.pSpeed[i] = rate * (0.8 + rnd(sim) * 0.4)
  sim.pSteps[i] = steps
  sim.pSet[i], sim.pRamp[i] = set, ramp
  sim.pTrail[i], sim.pPitch[i] = trail * sim.trailK, 0.95
  sim.pDepth[i], sim.pCurl[i] = depth, curl
  sim.pU[i] = zig
  sim.pABase[i] = 1
  toWorld(sim, i, e)
  return i
end

---------------------------------------------------------------------------
-- Events.
---------------------------------------------------------------------------
function Sim:event(e, ev)
  if self.eState[e] ~= E_LIVE then return end
  local fx = self.fx
  if not fx then return end
  local L = Core.SIGNAL_LAYER_LAST
  local th = self.eTheme[e]
  if self.sigK <= 0 then return end
  local mult = self.mult * self.densK * self.sigK
  if ev == EV_HIT then
    -- Chips knocked off the bar, and every figure flinches.
    self.eShake[e] = 1
    for _ = 1, floor(6 + 6 * mult) do
      if not sprayOne(self, e, L, 0, 90, 30, th.emberSet, th.emberRamp, 12, 0.7, -260, 0.6, 0.2, 0) then break end
    end
  elseif ev == EV_CAST_DONE then
    -- The gathered charge goes off: a blast out of the whole outline, and a
    -- volley of rain at you if the cast was aimed at you.
    local ramp = self.eCastRamp[e] or fx.castRamp[1]
    local set = self.eCastSet[e] or fx.castSet[1]
    local n = floor(30 * mult)
    local w, h, g = self.eW[e], self.eH[e], self.eG[e]
    for k = 1, n do
      local i = alloc(self, e, K_MOVER, L)
      if not i then break end
      local x, y, nx, ny = perimeter(w, h, (k - 0.5) / n)
      local r, gg, b = rampColor(ramp, 0)
      born(self, i, x, y, 14 * g, pick(self, set), r, gg, b, 1)
      local s = (190 + rnd(self) * 60) * g
      self.pVX[i], self.pVY[i] = (nx + x / w * 0.5) * s, (ny + y / (h * 4)) * s
      self.pDrag[i], self.pLife[i] = 2.6, 0.6
      self.pSet[i], self.pRamp[i] = set, ramp
      toWorld(self, i, e)
    end
    self:_releaseCharge(e, 1)
    if self.sOnYou[e] > 0.4 then
      -- the cast was at you: it flies out of the bar at you
      self:react(e, "castYou")
    end
    self.eEnergy[e] = 2
    self.tCast[e], self.eCastKind[e] = 0, 0
  elseif ev == EV_CAST_BROKEN then
    -- Interrupted: the charge dies and drops off the bar, grey, and the
    -- figures recoil back into the bar.
    self:_releaseCharge(e, -1)
    -- the kick blade breaks: it goes, and the cast shatters into splinters
    local kr = th.reactions and th.reactions.kick
    if kr then
      for n = 1, self.maxInst do
        if self.iAlive[n] and self.iEm[n] == e and self.iLayer[n] == kr.li and self.iAge[n] < self.iLife[n] * 0.9 then
          self.iAge[n] = self.iLife[n] * 0.9
        end
      end
    end
    self:react(e, "broken")
    for _ = 1, floor(10 * mult) do
      if not sprayOne(self, e, L, 2, 30, -20, fx.castSet[1], fx.fizzleRamp, 13, 0.9, -200, 0.4, 0, 0) then break end
    end
    self.sCast[e], self.tCast[e], self.eCastKind[e] = 0, 0, 0
    self.eRecoil[e] = 1
  elseif ev == EV_COMBAT then
    -- Combat starts: a shock ring leaves the bar's whole outline at once.
    local n = floor(34 * mult)
    local w, h, g = self.eW[e], self.eH[e], self.eG[e]
    for k = 1, n do
      local i = alloc(self, e, K_MOVER, L)
      if not i then break end
      local x, y, nx, ny = perimeter(w, h, (k - 0.5) / n)
      local r, gg, b = rampColor(th.emberRamp, 0)
      born(self, i, x, y, 13 * g, pick(self, th.emberSet), r, gg, b, 1)
      local s = 170 * g
      self.pVX[i], self.pVY[i] = (nx + x / w * 0.6) * s, ny * s
      self.pDrag[i], self.pLife[i] = 3.2, 0.55
      self.pSet[i], self.pRamp[i] = th.emberSet, th.emberRamp
      toWorld(self, i, e)
    end
    self.eEnergy[e] = 1.5
  elseif ev == EV_ACQUIRED then
    self.eAcquire[e] = 1
  elseif ev == EV_BEAT then
    -- Nemesis heartbeat: a crimson ring thrown off the outline.
    local n = floor(18 * mult)
    local w, h, g = self.eW[e], self.eH[e], self.eG[e]
    for k = 1, n do
      local i = alloc(self, e, K_MOVER, L)
      if not i then break end
      local x, y, nx, ny = perimeter(w, h, (k - 0.5) / n + rnd(self) * 0.02)
      local r, gg, b = rampColor(fx.beatRamp, 0)
      born(self, i, x, y, 12 * g, pick(self, fx.beatSet), r, gg, b, 0.9)
      local s = 110 * g
      self.pVX[i], self.pVY[i] = (nx + x / w * 0.4) * s, ny * s
      self.pDrag[i], self.pLife[i] = 3.5, 0.45
      self.pSet[i], self.pRamp[i] = fx.beatSet, fx.beatRamp
      self.pTint[i] = 0
      toWorld(self, i, e)
    end
    self.eSquash[e] = 0.5
  end
end

-- Charge glyphs (gathering in for a cast) blast out (dir 1) or drop dead.
function Sim:_releaseCharge(e, dir)
  local fx = self.fx
  for i = 1, self.cap do
    if self.pAlive[i] and self.pEm[i] == e and self.pKind[i] == K_MOVER and self.pU[i] == 2 then
      self.pU[i] = 0
      local g = self.eG[e]
      local k = self.pWorld[i] and self.eKW[e] or 1
      if dir > 0 then
        local x, y = self.pSentX[i], self.pSentY[i]
        if self.pWorld[i] then x, y = x - self.eCX[e], y - self.eCY[e] end
        local d = sqrt(x * x + y * y)
        if d < 0.01 then d = 1 end
        local s = (160 + rnd(self) * 60) * g * k
        self.pVX[i], self.pVY[i] = x / d * s, y / d * s
        self.pDrag[i] = 2.4
        self.pLife[i] = self.pAge[i] + 0.5
      else
        self.pVX[i], self.pVY[i] = self.pVX[i] * 0.15, 0
        self.pAY[i] = -220 * g * k
        self.pRamp[i] = fx.fizzleRamp
        self.pLife[i] = self.pAge[i] + 0.8
      end
    end
  end
end

-- dramatic: true for a death, false for leaving range.
function Sim:release(e, dramatic)
  if self.eState[e] ~= E_LIVE then return end
  self.eState[e] = E_RELEASE
  local theme = self.eTheme[e]
  for n = 1, self.maxInst do
    if self.iAlive[n] and self.iEm[n] == e then
      idissolve(self, n, dramatic and 1 or 0)
    end
  end
  for i = 1, self.cap do
    if self.pAlive[i] and self.pEm[i] == e then
      local k = self.pKind[i]
      if k == K_CRAWL or k == K_BRACKET then
        kill(self, i)
      elseif not dramatic and (k == K_MOVER) and self.pLife[i] - self.pAge[i] > 0.35 then
        self.pLife[i] = self.pAge[i] + 0.35
      end
    end
  end
  if dramatic then
    -- The soul goes: columns of the theme's rain rise off the whole bar.
    local w, h = self.eW[e], self.eH[e]
    local n = floor(22 * self.mult * self.densK)
    for k = 1, n do
      local x = ((k - 0.5) / n * 2 - 1) * w
      local hr, hg, hb = rampColor(theme.rainRamp, 0)
      if not rainFrom(self, e, Core.SIGNAL_LAYER_LAST, x, h, (rnd(self) - 0.5) * 0.25, 1, theme.rainSet,
        theme.rainRamp, 13, 8 + floor(rnd(self) * 10), 20, 1.2, 0.4, 0, 0, hr, hg, hb) then break end
    end
  end
  if self.eUsed[e] == 0 then self:_freeEmitter(e) end
end

function Sim:_freeEmitter(e)
  self.eState[e] = E_FREE
  self.eTheme[e] = false
  self.nFreed = self.nFreed + 1
  self.freed[self.nFreed] = e
end

function Sim:removeNow(e)
  if self.eState[e] == E_FREE then return end
  for n = 1, self.maxInst do
    if self.iAlive[n] and self.iEm[n] == e then idissolve(self, n, 0) end
  end
  for i = 1, self.cap do
    if self.pAlive[i] and self.pEm[i] == e then kill(self, i) end
  end
  self:_freeEmitter(e)
end

---------------------------------------------------------------------------
-- Spawners, one per layer type. L is a compiled layer (Themes.lua).
---------------------------------------------------------------------------
-- (spawn itself is declared at the top: Sim:react uses it too)
Core.spawn = spawn

-- Pick a depth for a new thing: anywhere between the layer's z0 and z1,
-- pushed toward you while the mob closes on you.
local function pickZ(sim, e, L)
  local z = L.z0 + rnd(sim) * (L.z1 - L.z0) + sim.sTrend[e] * 0.35 + sim.sTarget[e] * 0.15
  if z < Z_MIN then z = Z_MIN elseif z > Z_MAX then z = Z_MAX end
  return z
end

-- A place along the bar for a new figure, away from the figures already
-- climbing out of it. Returns x and how much room there was (local units).
local function pickX(sim, e, spread, gap)
  local base = (e - 1) * SLOTS
  local now = sim.eTime[e]
  local bestX, bestD = 0, -1
  for _ = 1, 5 do
    local x = (rnd(sim) * 2 - 1) * spread
    local d = 1e9
    for k = 1, SLOTS do
      if sim.slotT[base + k] > now then
        local dd = x - sim.slotX[base + k]
        if dd < 0 then dd = -dd end
        if dd < d then d = dd end
      end
    end
    if d > bestD then bestD, bestX = d, x end
    if d >= gap then break end
  end
  return bestX, bestD
end
Core.pickX = pickX

local function holdX(sim, e, x, hold)
  local base = (e - 1) * SLOTS
  local kk, tmin = 1, 1e18
  for k = 1, SLOTS do
    if sim.slotT[base + k] < tmin then tmin, kk = sim.slotT[base + k], k end
  end
  sim.slotX[base + kk], sim.slotT[base + kk] = x, sim.eTime[e] + hold
end

-- Figures. Motions:
--  claw   climbs up out of the top edge, reaches, grasps, then sinks back
--         or comes apart into rain
--  rise   climbs out and keeps rising, swaying, then comes apart into rain
--  crawl  comes over one end of the bar and runs along its top to the other
--  orbit  circles the bar in depth (in front, then behind)
--  lunge  comes out of the bar straight at you, growing, then breaks
--  hang   drops down out of the bottom edge and swings
--  attach fixed to the bar (wings on its ends, fangs on its edges), alive
spawn.figure = function(sim, e, L, li, slot)
  sim.noRoom = false
  local kinds = L.kinds
  local fig
  if kinds then
    -- a new one every time: its own proportions, curl, lean and side
    if sim.figFreeTop == 0 then return false end
    fig = ns.Shapes.make(kinds[floor(rnd(sim) * #kinds) + 1], sim.figScratch, L.pal, rnd, sim,
      L.shapeSize)
    if not fig then return false end
  else
    local figs = L.figures
    fig = figs[floor(rnd(sim) * #figs) + 1]
  end
  local g = sim.eG[e]
  local w, h = sim.eW[e], sim.eH[e]
  local scale = L.size * g * (L.sizeVar > 0 and (1 - L.sizeVar + rnd(sim) * 2 * L.sizeVar) or 1)
  local motion = L.motion
  local figW = fig.w * scale * 0.56
  -- figures that climb out of the bar need a clear place on it: look first,
  -- so a figure with no room waits its turn (see tick) instead of being made
  -- and thrown away
  local roomX
  if motion == "claw" or motion == "rise" or motion == "lunge" then
    local spread = (w - figW * 0.3) * L.spread
    -- the figures setting above 1 lets them crowd closer, so more fit on a bar
    local crowd = sim.figK > 1 and sim.figK or 1
    local x, room = pickX(sim, e, spread, figW * 0.9 / crowd)
    -- a call-out doesn't wait its turn: it comes out where there's most room
    if room < figW * 0.6 / crowd and not L.react then sim.noRoom = true return false end
    roomX = x
  end
  local n = ialloc(sim, e, I_FIG, li)
  if not n then return false end
  -- as many particles as its cells or its strokes, whichever it has more of
  local need = fig.ns and fig.ns > fig.n and fig.ns or fig.n
  if not icells(sim, n, e, li, need, L.react and REACT_OVER or 0) then ifree(sim, n) return false end
  if kinds then
    -- the made figure takes a pool slot; that slot's old table is the next
    -- one to be made into
    local slot = sim.figFree[sim.figFreeTop]
    sim.figFreeTop = sim.figFreeTop - 1
    local old = sim.figPool[slot]
    sim.figPool[slot], sim.figScratch = fig, old
    fig.poolSlot, old.poolSlot = slot, 0
  end
  sim.iFig[n] = fig
  sim.iScale[n] = scale
  sim.iPh[n] = rnd(sim) * 100
  sim.iPh2[n] = rnd(sim) * TWO_PI
  sim.iLife[n] = L.life * (0.75 + rnd(sim) * 0.5)
  sim.iMirror[n] = L.mirror and rnd(sim) < 0.5
  sim.iZ[n] = pickZ(sim, e, L)
  if roomX then
    local x = roomX
    local crowd = sim.figK > 1 and sim.figK or 1
    holdX(sim, e, x, sim.iLife[n] * 0.6 / crowd)
    sim.iX[n] = x
    sim.iY[n] = h - fig.h * scale * 0.9            -- bottom row, starts inside the bar
    sim.iA[n] = L.reach * g * (0.7 + rnd(sim) * 0.6)  -- how far it climbs
    sim.iVX[n] = (rnd(sim) - 0.5) * L.drift * g
  elseif motion == "crawl" then
    local side = rnd(sim) < 0.5 and -1 or 1
    sim.iX[n] = side * (w + figW * 0.5)
    sim.iY[n] = h + NAME_ROOM + (L.lift or 0) * g   -- the rail above the name (see _updateFigure)
    sim.iVX[n] = -side * L.speed * g * (0.75 + rnd(sim) * 0.5)
    sim.iMirror[n] = (side > 0) ~= (L.facing < 0)
    sim.iLife[n] = (2 * w + figW) / (L.speed * g) * 1.2
  elseif motion == "orbit" then
    sim.iA[n] = rnd(sim) * TWO_PI                 -- angle
    sim.iB[n] = (L.radius * g) * (0.85 + rnd(sim) * 0.3)
    sim.iC[n] = (L.spin) * (rnd(sim) < 0.5 and -1 or 1) * (0.8 + rnd(sim) * 0.4)
    sim.iY[n] = h + L.height * g * (0.6 + rnd(sim) * 0.8)
  elseif motion == "flash" then
    -- appears beside the bar (above it or off an end) and plays once
    if rnd(sim) < L.endShare then
      local side = rnd(sim) < 0.5 and -1 or 1
      sim.iX[n] = side * (w + figW * 0.45 + rnd(sim) * L.reach * g * 0.12)   -- touching the end
      sim.iY[n] = -fig.h * scale * 0.45 + (rnd(sim) - 0.3) * L.reach * g * 0.6
      sim.iMirror[n] = (side < 0) ~= (L.facing < 0)
    else
      sim.iX[n] = (rnd(sim) * 2 - 1) * w * L.spread
      sim.iY[n] = h + NAME_ROOM + rnd(sim) * L.reach * g
    end
    -- pieces flung apart: each flies out from the middle, to each side in turn
    if L.fling then
      sim.flingSide = -(sim.flingSide or 1)
      -- a loose mob's goes the way it's running
      local side = L.toLoose and sim.eLooseSide[e] or sim.flingSide
      if side == 0 then side = sim.flingSide end
      local x = sim.iX[n]
      if x < 0 then x = -x end
      sim.iX[n] = x * side
      sim.iVX[n] = L.fling * g * side * (0.7 + rnd(sim) * 0.6)
      if L.toLoose then sim.iMirror[n] = (side < 0) ~= (L.facing < 0) end
    end
  elseif motion == "hang" then
    local spread = (w - figW * 0.3) * L.spread
    sim.iX[n] = (rnd(sim) * 2 - 1) * spread
    sim.iY[n] = -h + 0                              -- top row, starts inside
    sim.iA[n] = L.reach * g * (0.7 + rnd(sim) * 0.6)
  elseif motion == "attach" then
    sim.iSlot[n] = slot or 1
    local anchors = L.anchors
    local a = anchors[((sim.iSlot[n] - 1) % #anchors) + 1]
    -- an anchor: {x along the bar -1..1, edge 1 top 2 bottom 3 end, mirror}
    sim.iX[n] = a[1] * w
    sim.iB[n] = a[1]
    sim.iA[n] = a[2]
    sim.iMirror[n] = a[3] or false
    sim.iZ[n] = a[4] or 0
    sim.iLife[n] = 1e9
  end
  -- place cells now so nothing flashes at the origin
  local base = (n - 1) * MAXC
  local tint = L.tint
  for k = 1, fig.n do
    local i = sim.iCell[base + k]
    sim.pTint[i] = tint
    sim.pRamp[i] = L.ramp or 0
    sim.pLevel[i] = levelFor(sim.iZ[n])
    sim.pSentS[i], sim.pSize0[i] = scale, scale
    sim.pVis[i] = false
    sim.dVis[i] = 2
    sim.pGlyph[i] = fig.frames[1][k] > 0 and fig.frames[1][k] or fig.any[k]
    sim.pFlip[i] = sim.iMirror[n]
  end
  sim:_updateFigure(n, e, 0)
  sim.lastInst = n
  return true
end

-- Flames: a tongue of fire standing on the bar's top edge (or its ends),
-- wide at the base and narrowing to a licking tip, that grows, sways, flickers
-- and dies, throwing embers off its tip.
spawn.flame = function(sim, e, L, li)
  local n = ialloc(sim, e, I_FLAME, li)
  if not n then return false end
  local hc = L.h0 + floor(rnd(sim) * (L.h1 - L.h0 + 1))
  local bw = L.w0 + floor(rnd(sim) * (L.w1 - L.w0 + 1))
  -- count cells: a triangle of rows, bw wide at the base, 1 at the tip
  local c = 0
  for r = 0, hc - 1 do
    local f = r / (hc - 1 > 0 and hc - 1 or 1)
    local wr = floor(bw * (1 - f) ^ 0.8 + 0.5)
    if wr < 1 then wr = 1 end
    c = c + wr
  end
  if c > MAXC then c = MAXC end
  if not icells(sim, n, e, li, c) then ifree(sim, n) return false end
  local g = sim.eG[e]
  local w, h = sim.eW[e], sim.eH[e]
  local x, y, nx, ny = barPoint(sim, e, L.edge)
  sim.iX[n], sim.iY[n], sim.iNX[n], sim.iNY[n] = x, y, nx, ny
  sim.iZ[n] = pickZ(sim, e, L)
  sim.iScale[n] = L.size * g * (0.85 + rnd(sim) * 0.3)
  sim.iLife[n] = L.life * (0.7 + rnd(sim) * 0.6)
  sim.iPh[n], sim.iPh2[n] = rnd(sim) * TWO_PI, rnd(sim) * TWO_PI
  sim.iA[n] = hc
  sim.iB[n] = (0.7 + rnd(sim) * 0.6) * L.sway * g
  local base = (n - 1) * MAXC
  local k = 0
  for r = 0, hc - 1 do
    local f = r / (hc - 1 > 0 and hc - 1 or 1)
    local wr = floor(bw * (1 - f) ^ 0.8 + 0.5)
    if wr < 1 then wr = 1 end
    for col = 1, wr do
      k = k + 1
      if k > c then break end
      local i = sim.iCell[base + k]
      sim.pU[i] = f                                  -- height fraction
      sim.pPh[i] = (col - (wr + 1) / 2)              -- column offset
      sim.pW[i] = r
      sim.pRamp[i] = L.ramp
      sim.pTint[i] = L.tint
      sim.pFlick[i] = L.flick
      sim.pLevel[i] = levelFor(sim.iZ[n])
      sim.pVis[i] = false
      sim.dVis[i] = 2
      sim.pGlyph[i] = pick(sim, f < 0.34 and L.baseSet or (f < 0.7 and L.midSet or L.tipSet))
      sim.pSentS[i], sim.pSize0[i] = sim.iScale[n], sim.iScale[n]
    end
  end
  sim:_updateFlame(n, e, 0)
  return true
end

-- Tentacles (or vines, roots, chains): a chain of glyphs that grows out of the
-- bar's edge and curls, waving, then pulls back in.
spawn.tendril = function(sim, e, L, li)
  local n = ialloc(sim, e, I_TENDRIL, li)
  if not n then return false end
  local len = L.len0 + floor(rnd(sim) * (L.len1 - L.len0 + 1))
  if not icells(sim, n, e, li, len) then ifree(sim, n) return false end
  local g = sim.eG[e]
  local x, y, nx, ny = barPoint(sim, e, L.edge)
  sim.iX[n], sim.iY[n], sim.iNX[n], sim.iNY[n] = x, y, nx, ny
  sim.iZ[n] = pickZ(sim, e, L)
  sim.iVZ[n] = (rnd(sim) - 0.5) * L.zcurl
  sim.iScale[n] = L.size * g * (0.85 + rnd(sim) * 0.3)
  sim.iLife[n] = L.life * (0.7 + rnd(sim) * 0.6)
  sim.iPh[n], sim.iPh2[n] = rnd(sim) * TWO_PI, rnd(sim) * TWO_PI
  -- heading: out of the edge, bent toward up a little, with its own curl
  sim.iA[n] = math.atan2(ny + L.up, nx) + (rnd(sim) - 0.5) * L.spread
  sim.iB[n] = L.curl * (rnd(sim) < 0.5 and -1 or 1) * (0.6 + rnd(sim) * 0.8)
  sim.iC[n] = len
  local base = (n - 1) * MAXC
  for k = 1, len do
    local i = sim.iCell[base + k]
    local f = (k - 1) / (len - 1 > 0 and len - 1 or 1)
    sim.pU[i] = f
    sim.pW[i] = k
    sim.pRamp[i] = L.ramp
    sim.pTint[i] = L.tint
    sim.pLevel[i] = levelFor(sim.iZ[n])
    sim.pVis[i] = false
    sim.dVis[i] = 2
    if k == len then
      sim.pGlyph[i] = pick(sim, L.tipSet)
    elseif L.pattern then
      local p = L.pattern
      sim.pGlyph[i] = p[((k - 1) % #p) + 1]
    else
      sim.pGlyph[i] = pick(sim, L.set)
    end
    sim.pSentS[i], sim.pSize0[i] = sim.iScale[n] * (1 - f * L.taper), sim.iScale[n] * (1 - f * L.taper)
  end
  sim:_updateTendril(n, e, 0)
  return true
end

-- Rain: Matrix streams fired out of the bar in every direction, in depth
-- (toward you they grow, away they shrink). Only the head moves; it leaves
-- glyphs that fade in eight steps where they were stamped.
spawn.rain = function(sim, e, L, li)
  local x, y, nx, ny = barPoint(sim, e, L.edge)
  local ja = (rnd(sim) - 0.5) * L.spread
  local cj, sj = cos(ja), sin(ja)
  local dx, dy = nx * cj - ny * sj, nx * sj + ny * cj
  dx = dx + (x / sim.eW[e]) * L.fan
  dy = dy + L.up
  local depth = L.z0 + rnd(sim) * (L.z1 - L.z0) + sim.sTrend[e] * 0.5
  local steps = floor(L.steps * (0.6 + rnd(sim) * 0.8))
  local curl = L.curl * ((x < 0) and 1 or -1) * (dy > 0 and 1 or -1) * (0.6 + rnd(sim) * 0.8)
  local i = rainFrom(sim, e, li, x, y, dx, dy, L.set, L.ramp, L.size, steps,
    L.rate2 * (1 + sim.sCombat[e] * 0.3), L.trail, depth, curl, L.zig, L.headR, L.headG, L.headB)
  if i and L.instant then
    -- a bolt: the whole forked path at once
    local guard = 0
    while sim.pAlive[i] and sim.pKind[i] == K_HEAD and guard < 40 do
      guard = guard + 1
      sim:_stepHead(i, e)
    end
  end
  return i ~= nil
end

---------------------------------------------------------------------------
-- Instance updates.
---------------------------------------------------------------------------

-- Frame of a figure at this moment.
local function figFrame(sim, n, L, t)
  local fig = sim.iFig[n]
  local nf = fig.nf
  if nf <= 1 then return 1 end
  local rate = L.anim * (1 + sim.eEnergy[sim.iEm[n]] * 0.5 + sim.sCombat[sim.iEm[n]] * 0.5)
  if L.once then
    -- plays through once while it stands at full height, then holds its last
    local q = (t / sim.iLife[n] - 0.25) / 0.4
    local k = 1 + floor(q * nf)
    if k < 1 then k = 1 elseif k > nf then k = nf end
    return k
  end
  local f = floor(t * rate + sim.iPh[n])
  if L.pingpong and nf > 2 then
    local p = f % (2 * nf - 2)
    if p >= nf then p = 2 * nf - 2 - p end
    return p + 1
  end
  return (f % nf) + 1
end

-- The glow styles draw a shape's strokes, not its cells (Emanate.lua picks
-- the style; only possible when the stroke sprites loaded).
function Sim:setStrokes(on)
  self.strokes = (on and NR > 0) and true or false
end

function Sim:_updateFigure(n, e, dt)
  local L = self.eTheme[e].byLayer[self.iLayer[n]]
  local fig = self.iFig[n]
  local age = self.iAge[n] + dt
  local life = self.iLife[n]
  -- a call-out that lasts as long as its call (the kick blade: while it
  -- can still be kicked) holds at its height until the call ends
  if L.hold and age > life * 0.4 and self.tKick[e] > 0.5 and self.tCast[e] > 0.5 and self.iCut[n] == 0 then
    age = life * 0.4
  end
  self.iAge[n] = age
  local f = age / life
  local w, h, g = self.eW[e], self.eH[e], self.eG[e]
  local scale = self.iScale[n]
  local motion = L.motion
  local bx, by, z = self.iX[n], self.iY[n], self.iZ[n]
  local clipLow, clipHigh = -1e9, 1e9
  local fade = 1
  local frame
  local recoil = self.eRecoil[e]
  local figH = fig.h * scale * 0.9
  -- orbit and lunge place the figure on screen themselves (ax, ay at scale
  -- s); the rest are placed in the bar's space and projected
  local ax, ay, s
  local centred = false
  local form = false
  if motion == "claw" and L.form then
    -- made from the light: its glyphs stream up out of the bar and gather
    -- into the shape clear above the name, it holds there alive, then
    -- bursts apart
    form = true
    by = h + NAME_ROOM + scale + self.iA[n] * (1 - recoil)
    bx = bx + self.iVX[n] * dt
    self.iX[n] = bx
    clipLow = h
    frame = f < 0.3 and 1 or figFrame(self, n, L, age)
    if f > 0.85 then fade = 1 - (f - 0.85) / 0.15 * 0.5 end
    if f >= 1 then
      idissolve(self, n, L.dissolve == "rain" and 1 or 2)
      return
    end
  elseif motion == "claw" then
    -- up out of the bar (25%), reach and grasp (50%), back down (25%)
    local up = smooth(f / 0.25) - smooth((f - 0.75) / 0.25)
    up = up * (1 - recoil)
    -- it climbs clear of the name: under the name it would only be faded out
    by = h - figH + (figH + NAME_ROOM + scale + self.iA[n]) * up
    bx = bx + self.iVX[n] * dt
    self.iX[n] = bx
    clipLow = h
    if f < 0.25 then frame = 1
    elseif f > 0.75 then frame = 1
    else frame = figFrame(self, n, L, age) end
    if f >= 1 then
      idissolve(self, n, (L.dissolve == "rain" and rnd(self) < 0.6) and 1 or 0)
      return
    end
  elseif motion == "rise" then
    local up = smooth(f / 0.2)
    by = h - figH + (figH + NAME_ROOM + scale + self.iA[n]) * up + (f > 0.2 and (f - 0.2) * L.vy * g * life or 0)
    bx = bx + (self.iVX[n] + sin(age * L.swayRate + self.iPh2[n]) * L.sway * g) * dt
    self.iX[n] = bx
    z = z + L.vz * dt
    self.iZ[n] = z
    clipLow = h
    frame = f < 0.15 and 1 or figFrame(self, n, L, age)
    if f > 0.85 then fade = 1 - (f - 0.85) / 0.15 * 0.4 end
    if f >= 1 then idissolve(self, n, 1) return end
  elseif motion == "crawl" then
    bx = bx + self.iVX[n] * dt * (1 + self.eEnergy[e] * 0.5)
    self.iX[n] = bx
    -- it runs along a rail clear above the name, never through it: a piece
    -- nearer you is drawn lower (see project), so it runs that much higher
    by = h + NAME_ROOM + scale * 0.6 + (L.lift or 0) * g + (z > 0 and z * self.lift or 0)
      + math.abs(sin(age * L.anim * pi)) * L.hop * g
    clipLow = h
    frame = figFrame(self, n, L, age)
    -- leaving the bar's far end: done
    if (self.iVX[n] > 0 and bx > w + fig.w * scale * 0.4) or (self.iVX[n] < 0 and bx < -w - fig.w * scale * 0.4)
       or f >= 1 then
      idissolve(self, n, L.dissolve == "fall" and 3 or 1)
      return
    end
    fade = smooth(age / 0.25)
  elseif motion == "orbit" then
    local a = self.iA[n] + self.iC[n] * dt * (1 + self.eEnergy[e] * 0.4 + self.sCast[e])
    self.iA[n] = a
    local R = self.iB[n] * (1 - self.sTarget[e] * 0.12 - self.sCast[e] * 0.3)
    -- The ring is laid out from the figure's own size, so it goes round the
    -- bar and the name without crossing them: a rounded square (|x/A|^4 +
    -- |y/B|^4 = 1) wide enough to clear the bar's ends, tall enough that
    -- where it passes over the bar it is above the name, and where it passes
    -- in front it is below the bar. A ground ring stays below the bar.
    local s0 = depthScale(self, L.depth)
    local pitchX, pitchY = scale * 0.56, scale * 0.9
    local fw = ((fig.w - 1) * 0.5 * pitchX + scale * 0.5) * s0
    local fh = ((fig.h - 1) * 0.5 * pitchY + scale * 0.5) * s0
    local bob = L.bob * g
    local m = scale * s0 * 0.3 + 2 + bob
    local ca, sa = cos(a), sin(a)
    z = sa * L.depth
    s = depthScale(self, z)
    local qx = ca < 0 and -sqrt(-ca) or sqrt(ca)
    local qy = sa < 0 and -sqrt(-sa) or sqrt(sa)
    local A
    if L.ground then
      A = w + R
      local B = A * 0.2
      local yc = -h - 3 - m - fh - B
      ay = yc - B * qy
    else
      local wx = w + 3 + fw + m
      A = w + R
      if A < wx * 1.2 then A = wx * 1.2 end
      local r = wx / A
      local k = (1 - r * r * r * r) ^ 0.25
      if sa > 0 then ay = -(h + 3 + fh + m) / k * qy
      else ay = -(h + NAME_ROOM + fh + m) / k * qy end
    end
    ax = A * qx
    ay = ay + sin(age * 1.7 + self.iPh2[n]) * bob
    centred = true
    frame = figFrame(self, n, L, age)
    -- facing: it faces the way it travels
    local dir = -sin(a) * self.iC[n]
    local m = dir < 0
    if L.facing < 0 then m = not m end
    if m ~= self.iMirror[n] then
      self.iMirror[n] = m
    end
    fade = smooth(age / 0.4) * (1 - smooth((f - 0.85) / 0.15))
    if f >= 1 then idissolve(self, n, 1) return end
  elseif motion == "lunge" then
    -- climbs out until it's clear above the name, and only then comes at
    -- you, so what's nearest (the teeth) is never in the faded zone
    local up = smooth(f / 0.2)
    z = self.iZ[n] + smooth((f - 0.2) / 0.8) * L.toward
    if z < Z_MIN then z = Z_MIN elseif z > Z_MAX then z = Z_MAX end
    s = depthScale(self, z)
    local start = h - figH
    local clear = h + NAME_ROOM + scale * s * 0.3 + 3 + self.iA[n] * 0.4
    ay = start + (clear - start) * up
    ax = bx * s
    clipLow = h
    local p = (f - 0.2) / 0.8
    if p < 0 then frame = 1 else
      frame = floor(p * fig.nf * 0.999) + 1
    end
    if f > 0.8 then fade = 1 - (f - 0.8) / 0.2 end
    if f >= 1 then idissolve(self, n, 2) return end
  elseif motion == "flash" then
    if L.loop then frame = figFrame(self, n, L, age)
    else frame = floor(f * fig.nf * 0.999) + 1 end
    by = by + L.vy * g * f * life
    if self.iVX[n] ~= 0 then
      bx = bx + self.iVX[n] * dt
      self.iX[n] = bx
    end
    fade = smooth(f / 0.12) * (1 - smooth((f - 0.75) / 0.25))
    if f >= 1 then idissolve(self, n, L.dissolve == "rain" and 1 or (L.dissolve == "embers" and 2 or 0)) return end
  elseif motion == "hang" then
    local down = smooth(f / 0.3) - smooth((f - 0.7) / 0.3)
    -- it drops from inside the bar until the whole figure hangs clear below
    -- it (and below the faded strip under the bar), then draws back up
    by = -h + figH - (2 * figH + 3 + scale * 0.5 + self.iA[n]) * down
    bx = bx + sin(age * L.swayRate + self.iPh2[n]) * L.sway * g * dt
    self.iX[n] = bx
    clipHigh = -h
    frame = figFrame(self, n, L, age)
    if f >= 1 then idissolve(self, n, L.dissolve == "rain" and 1 or 0) return end
  else -- attach
    local edge = self.iA[n]
    -- follows the bar as it grows and shrinks; on an end it sits just off it
    local ax = self.iB[n]
    bx = ax * w
    if edge == 3 then bx = bx + (ax < 0 and -1 or 1) * (fig.w * scale * 0.28 + 2 * g) end
    self.iX[n] = bx
    if edge == 1 then by = h + (L.lift or 0) * g
    elseif edge == 2 then by = -h - figH - (L.lift or 0) * g
    else by = -figH * 0.5 + (L.lift or 0) * g end
    frame = figFrame(self, n, L, age)
    fade = smooth(age / 0.5)
  end
  if z < Z_MIN then z = Z_MIN elseif z > Z_MAX then z = Z_MAX end
  self.iFrame[n] = frame
  local onScreen = ax ~= nil
  if not onScreen then ax, ay, s = project(self, bx, by, z) end
  -- draw the cells
  local cells = fig.frames[frame]
  local mirror = self.iMirror[n]
  local pitchX, pitchY = scale * 0.56, scale * 0.9
  local cols, rows = fig.w, fig.h
  local oy0 = centred and (rows - 1) * 0.5 * pitchY or 0
  local base = (n - 1) * MAXC
  local da = depthAlpha(self, z) * L.alpha * fade
  local energy = self.eEnergy[e] + self.sCombat[e] * 0.3
  local flick = L.flick
  local burn = (1 - fade) * 0.35
  if self.strokes and fig.ns and fig.ns > 0 then
    -- the glow styles: the shape's own strokes, each a sprite of light
    local sn = fig.sn[frame]
    -- above the bar, lifted so no stroke reaches down onto the name
    local lift = clipLow == h and fig.slift or 0
    local sx, sy, sl, sa, sw, sk = fig.sx[frame], fig.sy[frame], fig.sl[frame], fig.sa[frame],
      fig.sw[frame], fig.sk[frame]
    for k = 1, self.iN[n] do
      local i = self.iCell[base + k]
      if self.pAlive[i] and self.pInst[i] == n then
        if k > sn then
          setVis(self, i, false)
        else
          local ox, oy = sx[k] * scale, (sy[k] - 0.45 + lift) * scale - oy0
          local ang = sa[k]
          if mirror then ox, ang = -ox, pi - ang end
          local len, th = sl[k] * scale, sw[k] * scale
          local gather = 0
          if form and f < 0.5 then
            -- each stroke leaves the bar at its own time and draws itself out
            local rk = sin(k * 12.9898 + self.iPh[n]) * 43758.5453
            rk = rk - floor(rk)
            local t = (f - 0.12 * rk) / 0.16
            if t < 1 then
              if t < 0 then t = 0 end
              gather = 1 - t * t * (3 - 2 * t)
              local gx = (rk * 2 - 1) * w * 0.9 - bx
              ox = ox + (gx - ox) * gather
              oy = oy + (h + 1 - by - oy) * gather
              len = len * (1 - gather * 0.85)
              th = th * (1 - gather * 0.6)
            end
          end
          local y = onScreen and (ay + oy * s) or (by + oy)
          if y < clipLow or y > clipHigh then
            setVis(self, i, false)
          else
            local spr, side = strokeSprite(sk[k], len, th)
            figureShow(self, i, e, ax, ay, s, ox, oy, z, side)
            self.pBase[i] = scale * s
            setVis(self, i, true)
            setGlyph(self, i, 1)
            setFlip(self, i, false)
            setStroke(self, i, spr, ang)
            local t = fig.stone[k] + fig.sshim[k] * sin(age * 7.3 + k * 1.7) - energy * 0.08 + burn
            local r, gg, b = rampColor(fig.sramp[k], t)
            r, gg, b = coolDepth(self, r, gg, b, z)
            setColor(self, i, r, gg, b)
            setAlpha(self, i, da * fig.sbright[k] * (1 - gather * 0.7))
          end
        end
      end
    end
    return
  end
  for k = fig.n + 1, self.iN[n] do
    local i = self.iCell[base + k]
    if self.pAlive[i] and self.pInst[i] == n then setVis(self, i, false) end
  end
  for k = 1, fig.n do
    local i = self.iCell[base + k]
    if self.pAlive[i] and self.pInst[i] == n then
      if self.pSpr[i] ~= 0 then unstroke(self, i) end
      local gl = cells[k]
      local col, row = fig.col[k], fig.row[k]
      local ox = (col - (cols + 1) / 2) * pitchX
      if mirror then ox = -ox end
      local oy = (rows - row) * pitchY - oy0
      local gather = 0
      if form and f < 0.5 then
        -- each glyph leaves the bar at its own place and time
        local rk = sin(k * 12.9898 + self.iPh[n]) * 43758.5453
        rk = rk - floor(rk)
        local t = (f - 0.12 * rk) / 0.16          -- all in place by f = 0.28
        if t < 1 then
          if t < 0 then t = 0 end
          gather = 1 - t * t * (3 - 2 * t)
          local sx = (rk * 2 - 1) * w * 0.9 - bx
          ox = ox + (sx - ox) * gather
          oy = oy + (h + 1 - by - oy) * gather
        end
      end
      -- cells still inside the bar (climbing out, hanging down) are hidden
      local y = onScreen and (ay + oy * s) or (by + oy)
      if gl == 0 or y < clipLow or y > clipHigh then
        setVis(self, i, false)
      else
        figureShow(self, i, e, ax, ay, s, ox, oy, z, scale)
        setVis(self, i, true)
        if flick > 0 and fig.flick[k] and rnd(self) < flick then
          gl = pick(self, fig.flickSet)
        end
        setGlyph(self, i, gl)
        setFlip(self, i, mirror)
        -- each cell has its own part colour (bone, eye, flame core...),
        -- shimmering where the part glows, cooler and darker behind the bar
        local t = fig.tone[k] + fig.shim[k] * sin(age * 7.3 + k * 1.7) - energy * 0.08 + burn
        local r, gg, b = rampColor(fig.cramp[k], t)
        r, gg, b = coolDepth(self, r, gg, b, z)
        setColor(self, i, r, gg, b)
        setAlpha(self, i, da * fig.bright[k] * (1 - gather * 0.5))
      end
    end
  end
end

function Sim:_updateFlame(n, e, dt)
  local L = self.eTheme[e].byLayer[self.iLayer[n]]
  local age = self.iAge[n] + dt
  local life = self.iLife[n]
  -- a call-out that lasts as long as its call (the kick blade: while it
  -- can still be kicked) holds at its height until the call ends
  if L.hold and age > life * 0.4 and self.tKick[e] > 0.5 and self.tCast[e] > 0.5 and self.iCut[n] == 0 then
    age = life * 0.4
  end
  self.iAge[n] = age
  local f = age / life
  if f >= 1 then
    -- the tip breaks off as embers, the rest goes out
    local base = (n - 1) * MAXC
    for k = 1, self.iN[n] do
      local i = self.iCell[base + k]
      if self.pAlive[i] and self.pInst[i] == n and self.pU[i] > 0.6 and self.pVis[i] and rnd(self) < 0.7 then
        local g = self.eG[e]
        cellToMover(self, i, e, (rnd(self) - 0.5) * 30 * g, (40 + rnd(self) * 60) * g, 0, 0.9,
          0.35 + rnd(self) * 0.5, L.emberSet, L.emberRamp)
      end
    end
    idissolve(self, n, 0)
    return
  end
  local grow = smooth(age / 0.18) * (1 - smooth((f - 0.7) / 0.3))
  local castPull = self.sCast[e]
  local energy = self.eEnergy[e] + self.sCombat[e] * 0.5
  local hc = self.iA[n]
  local scale = self.iScale[n]
  local pitchY = scale * 0.72 * (1 + energy * 0.15)
  local pitchX = scale * 0.5
  local sway = self.iB[n] * (1 + energy * 0.4)
  local nx, ny = self.iNX[n], self.iNY[n]
  -- a flame on an end of the bar leans outward, then up
  local x0, y0, z = self.iX[n], self.iY[n], self.iZ[n]
  local da = depthAlpha(self, z) * L.alpha
  local ph, ph2 = self.iPh[n], self.iPh2[n]
  local base = (n - 1) * MAXC
  local shown = hc * grow * (1 - castPull * 0.45)
  local ramp = L.ramp
  for k = 1, self.iN[n] do
    local i = self.iCell[base + k]
    if self.pAlive[i] and self.pInst[i] == n then
      local fr = self.pU[i]
      local row = self.pW[i]
      if row + 0.5 > shown then
        setVis(self, i, false)
      else
        local lick = sin(age * L.freq - row * 0.85 + ph) * sway * fr ^ 1.3
                   + sin(age * 2.3 + ph2) * sway * 0.35 * fr
        local up = (row + 0.4) * pitchY * (0.9 + 0.1 * sin(age * 11 + row + ph))
        local x = x0 + nx * up * 0.6 + self.pPh[i] * pitchX * (1 - fr * 0.4) + lick
        local y = y0 + up * (ny > 0 and 1 or 0.55)
        if ny < 0 then y = y0 - up * 0.2 + row * pitchY * 0.9 end
        attachedShow(self, i, e, x, y, z, self.pSize0[i] * (1.15 - fr * 0.45))
        setVis(self, i, true)
        if rnd(self) < self.pFlick[i] then
          setGlyph(self, i, pick(self, fr < 0.34 and L.baseSet or (fr < 0.7 and L.midSet or L.tipSet)))
        end
        local t = fr * 0.85 + (1 - grow) * 0.15 + (sin(age * 13 + row * 2 + ph) * 0.06)
        local r, g, b = rampColor(ramp, t)
        r, g, b = coolDepth(self, r, g, b, z)
        setColor(self, i, r, g, b)
        setAlpha(self, i, da * (1 - fr * 0.45) * (0.5 + 0.5 * grow))
      end
    end
  end
  -- embers break off the tip now and then
  if L.embers > 0 and grow > 0.6 and rnd(self) < L.embers * dt * (1 + energy) then
    local g = self.eG[e]
    local i = alloc(self, e, K_MOVER, self.iLayer[n])
    if i then
      local tipX = x0 + sin(age * L.freq - hc * 0.85 + ph) * sway
      local tipY = y0 + hc * pitchY * grow
      local r, gg, b = rampColor(L.emberRamp, 0)
      local px, py, s = project(self, tipX, tipY, z)
      born(self, i, px, py, scale * 0.8 * s, pick(self, L.emberSet), r, gg, b, 0.9)
      self.pVX[i], self.pVY[i] = (rnd(self) - 0.5) * 30 * g, (30 + rnd(self) * 50) * g
      self.pDrag[i], self.pLife[i] = 0.7, 0.5 + rnd(self) * 0.7
      self.pSet[i], self.pRamp[i], self.pFlick[i] = L.emberSet, L.emberRamp, 0.3
      self.pCurl[i] = (rnd(self) - 0.5) * 3
      self.pTint[i] = L.tint
      toWorld(self, i, e)
    end
  end
end

function Sim:_updateTendril(n, e, dt)
  local L = self.eTheme[e].byLayer[self.iLayer[n]]
  local age = self.iAge[n] + dt
  local life = self.iLife[n]
  -- a call-out that lasts as long as its call (the kick blade: while it
  -- can still be kicked) holds at its height until the call ends
  if L.hold and age > life * 0.4 and self.tKick[e] > 0.5 and self.tCast[e] > 0.5 and self.iCut[n] == 0 then
    age = life * 0.4
  end
  self.iAge[n] = age
  local f = age / life
  if f >= 1 then idissolve(self, n, L.dissolve == "rain" and 1 or 0) return end
  local grow = smooth(f / 0.3) * (1 - smooth((f - 0.75) / 0.25))
  grow = grow * (1 - self.eRecoil[e] * 0.8)
  local len = self.iC[n]
  local shown = len * grow
  local scale = self.iScale[n]
  local seg = scale * L.seg
  local x, y, z = self.iX[n], self.iY[n], self.iZ[n]
  local ang = self.iA[n]
  local curl = self.iB[n] * (1 + self.eEnergy[e] * 0.4)
  local wave = L.wave
  local ph = self.iPh[n]
  local base = (n - 1) * MAXC
  local da = depthAlpha(self, z) * L.alpha
  local h = self.eH[e]
  -- grip: a cast pulls the tentacles tight against the bar
  local tight = 1 - self.sCast[e] * 0.5
  for k = 1, len do
    local i = self.iCell[base + k]
    local fr = (k - 1) / (len - 1 > 0 and len - 1 or 1)
    ang = ang + curl * (0.04 + fr * 0.11) * tight + sin(age * L.waveRate - k * 0.45 + ph) * wave * (0.3 + fr)
    x = x + cos(ang) * seg
    y = y + sin(ang) * seg
    z = z + self.iVZ[n] * fr * 0.15
    if self.pAlive[i] and self.pInst[i] == n then
      if k > shown + 0.5 then
        setVis(self, i, false)
      else
        attachedShow(self, i, e, x, y, z, self.pSize0[i])
        setVis(self, i, true)
        if k < len and L.flick > 0 and rnd(self) < L.flick then
          setGlyph(self, i, pick(self, L.set))
        end
        local ramp = L.ramp
        if k == len or (L.accent and L.accent[((k - 1) % #L.accent) + 1]) then ramp = L.tipRamp end
        local r, g, b = rampColor(ramp, fr + sin(age * 5 + k) * 0.05)
        r, g, b = coolDepth(self, r, g, b, z)
        setColor(self, i, r, g, b)
        local tip = (k > shown - 1.5) and 1.15 or 1
        setAlpha(self, i, da * (1 - fr * 0.35) * tip)
      end
    end
  end
  local _ = h
end

---------------------------------------------------------------------------
-- Free particle updates.
---------------------------------------------------------------------------
function Sim:_updateMover(i, e, dt, age)
  local life = self.pLife[i]
  if age >= life then kill(self, i) return end
  local vx, vy = self.pVX[i], self.pVY[i]
  if self.pU[i] == 2 and self.tCast[e] > 0 and self.eState[e] == E_LIVE then
    -- a cast charge: hold on the bar edge it was pulled to
    if age > life * 0.9 then self.pLife[i] = life + 0.1 end
  end
  vy = vy + self.pAY[i] * dt
  local drag = self.pDrag[i]
  if drag > 0 then
    local f = 1 - drag * dt
    if f < 0 then f = 0 end
    vx, vy = vx * f, vy * f
  end
  local curl = self.pCurl[i]
  if curl ~= 0 then
    local a = curl * dt
    local ca, sa = cos(a), sin(a)
    vx, vy = vx * ca - vy * sa, vx * sa + vy * ca
  end
  self.pVX[i], self.pVY[i] = vx, vy
  local x = self.pX[i] + vx * dt
  local y = self.pY[i] + vy * dt
  self.pX[i], self.pY[i] = x, y
  local f = age / life
  local size = self.pSize0[i] * (1 + self.pDepth[i] * f)
  showAt(self, i, x, y, size)
  local ramp = self.pRamp[i]
  if ramp ~= 0 then
    local r, g, b = rampColor(ramp, f)
    setColor(self, i, r, g, b)
  end
  setAlpha(self, i, self.pABase[i] * (1 - f * f))
  local fl = self.pFlick[i]
  if fl > 0 and rnd(self) < fl then
    local set = self.pSet[i]
    if set ~= 0 then setGlyph(self, i, pick(self, set)) end
  end
end

-- Stamp one static trail glyph where a rain head is.
local function stamp(sim, e, li, i, t)
  local j = alloc(sim, e, K_TRAIL, li)
  if not j then return end
  local r, g, b = rampColor(sim.pRamp[i], t)
  sim.pWorld[j] = sim.pWorld[i]
  sim.pTint[j] = sim.pTint[i]
  born(sim, j, sim.pX[i], sim.pY[i], sim.pSize[i], sim.pGlyph[i], r, g, b, sim.pABase[i])
  sim.pLife[j] = sim.pTrail[i]
  sim.pStep[j] = 1
  sim.pFlip[j] = sim.pFlip[i]
end

function Sim:_stepHead(i, e)
  local step = self.pStep[i] + 1
  self.pStep[i] = step
  local steps = self.pSteps[i]
  stamp(self, e, self.pLayer[i], i, step / (steps + 1))
  if step >= steps or (self.eState[e] == E_FREE) then kill(self, i) return end
  local dx, dy = self.pVX[i], self.pVY[i]
  local j = self.pCurl[i] * 0.12
  local zig = self.pU[i]
  if zig > 0 then j = j + (rnd(self) - 0.5) * zig end
  if j ~= 0 then
    local cj, sj = cos(j), sin(j)
    dx, dy = dx * cj - dy * sj, dx * sj + dy * cj
    self.pVX[i], self.pVY[i] = dx, dy
  end
  local scale = 1 + self.pDepth[i] * step / (steps + 1) * 0.9
  if scale > 1.9 then scale = 1.9 elseif scale < 0.45 then scale = 0.45 end
  local size0 = self.pSize0[i]
  local pitch = size0 * self.pPitch[i] * scale
  local nx, ny = self.pX[i] + dx * pitch, self.pY[i] + dy * pitch
  self.pX[i], self.pY[i], self.pSize[i] = nx, ny, size0 * scale
  showAt(self, i, nx, ny, size0 * scale)
  setGlyph(self, i, pick(self, self.pSet[i]))
  setAlpha(self, i, self.pABase[i])
end

function Sim:_updateHead(i, e, dt)
  local acc = self.pAcc[i] + self.pSpeed[i] * dt
  local guard = 0
  while acc >= 1 and guard < 3 do
    acc = acc - 1
    guard = guard + 1
    self:_stepHead(i, e)
    if not self.pAlive[i] then return end
  end
  self.pAcc[i] = acc
end

-- Cast current: glyphs racing round the bar's outline in the cast's colour.
function Sim:_updateCrawl(i, e, dt)
  local w, h = self.eW[e], self.eH[e]
  if self.tCast[e] <= 0 and self.sCast[e] < 0.15 then kill(self, i) return end
  local sp = self.pSpeed[i] * (0.6 + self.sCast[e] * 1.6)
  local P = 4 * w + 4 * h
  local u = self.pU[i] + sp * dt * self.eG[e] / P
  self.pU[i] = u
  local x, y, nx, ny = perimeter(w, h, u)
  local out = 3 * self.eG[e]
  x, y = x + nx * out, y + ny * out
  attachedShow(self, i, e, x, y, 0, self.pSize0[i])
  if rnd(self) < 0.3 then setGlyph(self, i, pick(self, self.pSet[i])) end
  local ramp = self.eCastRamp[e] or self.pRamp[i]
  local r, g, b = rampColor(ramp, (u * 3) % 1)
  setColor(self, i, r, g, b)
  -- outside the clear zone only where the outline passes the ends
  setAlpha(self, i, 0.9 * self.sCast[e] + 0.1)
end

-- The reticle on your target: four brackets that slam in from far out when
-- you target it, then breathe. They flash white while your kick is ready.
function Sim:_updateBracket(i, e)
  local fx = self.fx
  if self.tTarget[e] < 0.5 and self.sTarget[e] < 0.1 then kill(self, i) return end
  local k = self.pW[i]
  local w, h, g = self.eW[e], self.eH[e], self.eG[e]
  local acq = self.eAcquire[e]
  local open = (11 + acq * acq * 70 + sin(self.eTime[e] * 3.1) * 2.5) * g
  local sx = (k == 1 or k == 3) and -1 or 1
  local sy = (k == 1 or k == 2) and 1 or -1
  local x = sx * (w + open)
  local y = sy * (h + open * 0.5) + (sy > 0 and NAME_ROOM * 0.6 or 0)
  attachedShow(self, i, e, x, y, 0, self.pSize0[i])
  local blink = self.sKick[e] > 0.3 and (floor(self.eTime[e] * 8) % 2 == 0)
  local r, gg, b = rampColor(blink and fx.kickRamp or fx.reticleRamp, acq)
  setColor(self, i, r, gg, b)
  setAlpha(self, i, (0.6 + 0.4 * acq) * self.sTarget[e] + (blink and 0.3 or 0))
end

---------------------------------------------------------------------------
-- Tick.
---------------------------------------------------------------------------
local function ease(cur, target, rate, dt)
  local f = rate * dt
  if f > 1 then f = 1 end
  return cur + (target - cur) * f
end

-- The bar's motion on the field: inertia, lean, impact, footprints.
-- When you turn the camera every plate slides across the screen together.
-- That isn't the mob moving, so with three or more plates the median slide
-- is taken off each one before it leans, stamps prints or hits a hard stop.
local camX, camY = {}, {}
local function median(t, n)
  for a = 2, n do                       -- insertion sort, n <= maxEmitters
    local v, b = t[a], a - 1
    while b >= 1 and t[b] > v do t[b + 1] = t[b]; b = b - 1 end
    t[b + 1] = v
  end
  if n % 2 == 1 then return t[(n + 1) / 2] end
  return (t[n / 2] + t[n / 2 + 1]) * 0.5
end

function Sim:_camera(dt)
  local n = 0
  for e = 1, self.maxEm do
    if self.eState[e] ~= E_FREE and self.eWorld[e] and self.eSeen[e] > 0 then
      n = n + 1
      camX[n] = (self.eCX[e] - self.ePrevX[e]) / dt
      camY[n] = (self.eCY[e] - self.ePrevY[e]) / dt
    end
  end
  self.camN = n
  if n >= 3 then
    self.camVX, self.camVY = median(camX, n), median(camY, n)
  else
    self.camVX, self.camVY = 0, 0
  end
end

-- Local units per yard of the mob's own speed, when only the speed is known.
local SPEED_UNITS = 16

function Sim:_motion(e, dt)
  if not self.eWorld[e] and self.eMobSpeed[e] >= 0 then return self:_speedOnly(e, dt) end
  local cx, cy = self.eCX[e], self.eCY[e]
  local vx, vy = 0, 0
  if self.eWorld[e] and self.eSeen[e] > 0 then
    vx = (cx - self.ePrevX[e]) / dt - self.camVX
    vy = (cy - self.ePrevY[e]) / dt - self.camVY
    -- Is that motion the mob's? A mob that reads as standing still isn't
    -- moving. With fewer than 3 plates the camera can't be subtracted, so
    -- unless the mob reads as moving, trust the screen only while you stand
    -- still; otherwise it's taken as no motion (fail closed).
    local ms = self.eMobSpeed[e]
    if ms == 0 or (ms < 0 and self.camN < 3 and not self.selfStill) then vx, vy = 0, 0 end
  end
  self.ePrevX[e], self.ePrevY[e] = cx, cy
  if self.eWorld[e] then self.eSeen[e] = 1 else self.eSeen[e] = 0 end
  local k = self.eKW[e]
  if k <= 0 then k = 1 end
  -- a jump of more than a screen is a teleport or a reused plate: ignore it
  if vx * vx + vy * vy > 6000 * 6000 then vx, vy = 0, 0 end
  local svx = ease(self.eVX[e], vx, 12, dt)
  local svy = ease(self.eVY[e], vy, 12, dt)
  self.eVX[e], self.eVY[e] = svx, svy
  local speed = sqrt(svx * svx + svy * svy) / k          -- local units per second
  -- Lag spring: the attached figures trail behind the motion and swing past
  -- when it stops (a damped spring, so they overshoot a little).
  local maxLag = self.eW[e] * 0.55
  local mk = self.moveK
  local tx, ty = -svx / k * 0.075 * mk, -svy / k * 0.06 * mk
  if tx > maxLag then tx = maxLag elseif tx < -maxLag then tx = -maxLag end
  if ty > maxLag then ty = maxLag elseif ty < -maxLag then ty = -maxLag end
  local ovx = self.eOVX[e] + ((tx - self.eLX[e]) * 160 - self.eOVX[e] * 15) * dt
  local ovy = self.eOVY[e] + ((ty - self.eLY[e]) * 160 - self.eOVY[e] * 15) * dt
  self.eOVX[e], self.eOVY[e] = ovx, ovy
  self.eLX[e] = self.eLX[e] + ovx * dt
  self.eLY[e] = self.eLY[e] + ovy * dt
  -- Impact: a hard stop after running throws everything forward.
  local peak = self.ePeak[e]
  if speed > peak then
    peak = speed
    if speed > 30 then self.eDirX[e], self.eDirY[e] = svx, svy end
  end
  -- (fast means more than about a bar's width a second, for its size on screen)
  if peak > self.eW[e] * 1.8 and peak > 50 and speed < peak * 0.35 then
    self:_impact(e)
    peak = speed
  end
  self.ePeak[e] = peak * (1 - 3 * dt)
  self.eSpeed[e] = speed
  -- Footprints: one print every stride of travel.
  if speed > 15 and mk > 0 and self.eWorld[e] and self.eState[e] == E_LIVE then
    local stride = self.eStride[e] + speed * dt
    local th = self.eTheme[e]
    local len = (th.strideLen or 22) * self.eG[e] / mk
    if stride >= len then
      stride = stride - len
      self:_footprint(e, svx / k, svy / k)
    end
    self.eStride[e] = stride
  end
end

-- No position on screen (the game won't give the bar's), but the game gives
-- the mob's own speed: that still says whether it runs and when it stops dead.
-- There's no direction, so the figures don't lean and no prints are left; a
-- hard stop throws its burst up out of the bar.
function Sim:_speedOnly(e, dt)
  self.eSeen[e] = 0
  self.eVX[e], self.eVY[e] = ease(self.eVX[e], 0, 12, dt), ease(self.eVY[e], 0, 12, dt)
  local ovx = self.eOVX[e] + ((0 - self.eLX[e]) * 160 - self.eOVX[e] * 15) * dt
  local ovy = self.eOVY[e] + ((0 - self.eLY[e]) * 160 - self.eOVY[e] * 15) * dt
  self.eOVX[e], self.eOVY[e] = ovx, ovy
  self.eLX[e], self.eLY[e] = self.eLX[e] + ovx * dt, self.eLY[e] + ovy * dt
  local speed = ease(self.eSpeed[e], self.eMobSpeed[e] * SPEED_UNITS, 12, dt)
  local peak = self.ePeak[e]
  if speed > peak then peak = speed end
  -- more than a walk (about 3.75 yards a second), then under a third of it
  if peak > 60 and speed < peak * 0.35 then
    self.eDirX[e], self.eDirY[e] = 0, 1
    self:_impact(e)
    peak = speed
  end
  self.ePeak[e] = peak * (1 - 3 * dt)
  self.eSpeed[e] = speed
end

-- One print left on the ground under the bar, where it stays and fades.
function Sim:_footprint(e, vx, vy)
  local th = self.eTheme[e]
  local set = th.wakeSet
  if not set then return end
  local foot = self.eFoot[e]
  self.eFoot[e] = 1 - foot
  local w, h, g = self.eW[e], self.eH[e], self.eG[e]
  local d = sqrt(vx * vx + vy * vy)
  if d < 0.01 then d = 1 end
  -- prints fall at the trailing side of the bar, alternating left and right
  local px = -vx / d * w * 0.55 + (foot == 0 and -1 or 1) * 5 * g * (vy / d)
  local py = -h - 6 * g + (foot == 0 and -2 or 2) * g
  local count = th.wakeCount or 1
  for c = 1, count do
    local i = alloc(self, e, K_TRAIL, Core.SIGNAL_LAYER_LAST - 2)
    if not i then return end
    local r, gg, b = rampColor(th.wakeRamp, 0)
    local gl = set[((c - 1) % #set) + 1]
    self.pSentX[i], self.pSentY[i], self.pSentS[i] = 0, 0, 0
    born(self, i, px + (c - (count + 1) / 2) * 6 * g, py, 11 * g, gl, r, gg, b, 0.8)
    self.pLife[i] = th.wakeLife or 2.2
    self.pStep[i] = 1
    self.pFlip[i] = (foot == 1) and th.wakeMirror or false
    toWorld(self, i, e)
  end
end

function Sim:_impact(e)
  local mk = self.moveK
  if not self.fx or mk <= 0 then return end
  self.eSquash[e] = mk < 1.5 and mk or 1.5
  local th = self.eTheme[e]
  local dx, dy = self.eDirX[e], self.eDirY[e]
  local d = sqrt(dx * dx + dy * dy)
  if d < 0.01 then return end
  dx, dy = dx / d, dy / d
  local w, h, g = self.eW[e], self.eH[e], self.eG[e]
  local n = floor(16 * self.mult * self.densK * mk)
  for _ = 1, n do
    local i = alloc(self, e, K_MOVER, Core.SIGNAL_LAYER_LAST)
    if not i then break end
    local x = dx * w + (rnd(self) - 0.5) * w * 0.4
    local y = (rnd(self) * 2 - 1) * h
    local r, gg, b = rampColor(th.emberRamp, 0)
    born(self, i, x, y, 13 * g, pick(self, th.emberSet), r, gg, b, 1)
    local s = (150 + rnd(self) * 90) * g
    local a = (rnd(self) - 0.5) * 0.9
    local ca, sa = cos(a), sin(a)
    self.pVX[i] = (dx * ca - dy * sa) * s
    self.pVY[i] = (dx * sa + dy * ca) * s + 30 * g
    self.pAY[i], self.pDrag[i], self.pLife[i] = -120 * g, 1.6, 0.6
    self.pSet[i], self.pRamp[i] = th.emberSet, th.emberRamp
    toWorld(self, i, e)
  end
  self.eEnergy[e] = self.eEnergy[e] + 0.6
end

-- (23 and 24 were the rain streams at you and off to the side, gone in 0.70.1)
local SL_CHARGE, SL_RETICLE, SL_CRAWL, SL_HEAL, SL_TEAM, SL_GLINT =
  17, 18, 19, 20, 21, 22
Core.SIGNAL_LAYER_FIRST = 17

local function accrue(sim, slot, rate, dt)
  local acc = sim.eAcc[slot] + rate * dt
  if acc > 4 then acc = 4 end
  local n = floor(acc)
  sim.eAcc[slot] = acc - n
  return n
end

-- Each GoblinEye signal has its own shape on top of the theme.
function Sim:_signals(e, dt, base)
  local fx = self.fx
  local mult = self.mult * self.densK * self.sigK
  local th = self.eTheme[e]
  local g = self.eG[e]
  local w, h = self.eW[e], self.eH[e]
  -- Casting: glyphs are pulled in onto the bar from all round, and current
  -- races round its outline in the cast's colour (grey '#' if it can't be
  -- interrupted).
  if self.tCast[e] > 0 and self.eCastRamp[e] then
    local n = accrue(self, base + SL_CHARGE, (18 + 50 * self.sCast[e]) * mult, dt)
    for _ = 1, n do
      local i = alloc(self, e, K_MOVER, SL_CHARGE)
      if not i then break end
      local tx, ty, nx, ny = perimeter(w, h, rnd(self))
      local dist = (30 + rnd(self) * 34) * g
      local x = tx + nx * dist + (rnd(self) - 0.5) * 24 * g
      local y = ty + ny * dist + (ny == 0 and (rnd(self) - 0.5) * 34 * g or 0)
      local ramp, set = self.eCastRamp[e], self.eCastSet[e]
      local r, gg, b = rampColor(ramp, 1)
      born(self, i, x, y, 12 * g, pick(self, set), r, gg, b, 0.95)
      local life = 0.4 + rnd(self) * 0.3
      self.pVX[i], self.pVY[i] = (tx - x) / life, (ty - y) / life
      self.pLife[i] = life
      self.pU[i] = 2
      self.pDepth[i] = -0.5
      self.pSet[i], self.pRamp[i] = set, ramp
      self.pFlick[i] = 0.5
      self.pTint[i] = 0
    end
    local cslot = base + SL_CRAWL
    local want = floor(10 * mult)
    local guard = 0
    while self.eCount[cslot] < want and guard < 4 do
      guard = guard + 1
      local i = alloc(self, e, K_CRAWL, SL_CRAWL)
      if not i then break end
      local set = self.eCastSet[e]
      local r, gg, b = rampColor(self.eCastRamp[e], 0.5)
      born(self, i, 0, 0, 12 * g, pick(self, set), r, gg, b, 0.5)
      self.pU[i] = rnd(self)
      self.pSpeed[i] = 160 + rnd(self) * 80
      self.pSet[i], self.pRamp[i] = set, self.eCastRamp[e]
      self.pTint[i] = 0
    end
  end
  -- Your target: the reticle.
  local rslot = base + SL_RETICLE
  if self.tTarget[e] > 0.5 then
    local guard = 0
    while self.eCount[rslot] < 4 and guard < 4 do
      guard = guard + 1
      local i = alloc(self, e, K_BRACKET, SL_RETICLE)
      if not i then break end
      local k = self.eCount[rslot]
      local r, gg, b = rampColor(fx.reticleRamp, 0)
      born(self, i, 0, 0, 15 * g, fx.bracketGlyph[k], r, gg, b, 0.9)
      self.pW[i] = k
      self.pTint[i] = 0
    end
  end
  -- (0.70.1: no more rain streams fired out of the bar at you, at your pet
  -- or off to the side; asked in game: "those all need to go". The call-outs
  -- say it: the maw, the claw at your pet, the comets of a loose mob.)
  local onYou = self.sOnYou[e]
  -- Still on you: a snap at you every second or two, at an uneven beat; on
  -- the ones you aren't targeting a slower one, a reminder (0.73.1: several
  -- on you at once snapping every two seconds read as a frenzy)
  if onYou > 0.5 then
    local t = self.eSnap[e] - dt
    if t <= 0 then
      self:react(e, "onYou")
      t = self.eTier[e] == TIER_LIGHT and 3.5 + rnd(self) * 1.5 or 1.8 + rnd(self) * 1.2
    end
    self.eSnap[e] = t
  end
  -- A healer with mana: its light rises again every few seconds.
  if self.tHealer[e] > 0.5 and self.tOom[e] < 0.5 then
    local t = self.eMend[e] - dt
    if t <= 0 then
      self:react(e, "healer")
      t = 6 + rnd(self) * 2
    end
    self.eMend[e] = t
  end
  -- A totem to kill first: marked again every few seconds while it stands.
  if self.tTotem[e] > 0.5 then
    local t = self.eMark[e] - dt
    if t <= 0 then
      self:react(e, "totem")
      t = 3 + rnd(self)
    end
    self.eMark[e] = t
  end
  -- A nemesis: its horns rise again every few seconds while it lives.
  if self.tNemesis[e] > 0.5 then
    local t = self.eDread[e] - dt
    if t <= 0 then
      self:react(e, "nemesis")
      t = 4 + rnd(self) * 2
    end
    self.eDread[e] = t
  end
  -- Enemy healer: green crosses rising in three columns off the top edge
  -- (grey and sputtering when it's out of mana).
  local heal = self.sHealer[e]
  if heal > 0.05 then
    local oom = self.sOom[e]
    local n = accrue(self, base + SL_HEAL, 9 * heal * (1 - oom * 0.75) * mult, dt)
    for _ = 1, n do
      local i = alloc(self, e, K_MOVER, SL_HEAL)
      if not i then break end
      local col = floor(rnd(self) * 3) - 1
      local ramp = oom > 0.5 and fx.oomRamp or fx.healRamp
      local r, gg, b = rampColor(ramp, 0)
      born(self, i, col * w * 0.6, h, 13 * g, pick(self, fx.healSet), r, gg, b, 1)
      self.pVX[i], self.pVY[i] = 0, (34 + rnd(self) * 8) * g
      self.pLife[i] = 1.4
      self.pSet[i], self.pRamp[i] = fx.healSet, ramp
      self.pTint[i] = 0
      self.pDepth[i] = 0.3
      toWorld(self, i, e)
    end
  end
  -- Your team is on it: one stream per ally converging on the bar.
  local team = self.sTeam[e]
  if team > 0.05 then
    local n = accrue(self, base + SL_TEAM, 2.5 * team * mult, dt)
    for _ = 1, n do
      local a = rnd(self) * TWO_PI
      local R = (80 + rnd(self) * 25) * g
      local x, y = cos(a) * R, sin(a) * R * 0.6 + 8 * g
      local d = sqrt(x * x + y * y)
      local hr, hg, hb = rampColor(fx.teamRamp, 0)
      local i = rainFrom(self, e, SL_TEAM, x, y, -x, -y, fx.castSet[1], fx.teamRamp, 12,
        floor(d / (12 * g * 0.95)), 26, 0.7, -0.3, 0, 0, hr, hg, hb)
      if not i then break end
      self.pTint[i] = 0
    end
  end
  -- Quest mob or rare: glints off the top edge, gold or silver.
  local glint = self.sQuest[e] + self.sRare[e]
  if glint > 0.05 then
    local n = accrue(self, base + SL_GLINT, 4 * glint * mult, dt)
    local ramp = self.sRare[e] > self.sQuest[e] and fx.rareRamp or fx.questRamp
    for _ = 1, n do
      local i = sprayOne(self, e, SL_GLINT, 1, 10, 30, fx.glintSet, ramp, 11, 1.1, 0, 0.3, 0.1, 0)
      if not i then break end
      self.pTint[i] = 0
    end
  end
  -- Nemesis: a double heartbeat at an uneven pace.
  if self.sNemesis[e] > 0.3 then
    local b = self.eBeat[e] - dt
    if b <= 0 then
      self:event(e, EV_BEAT)
      b = (self.eSquash[e] > 0.3) and (0.75 + rnd(self) * 0.5) or 0.2
    end
    self.eBeat[e] = b
  end
end

-- One flowing layer of an emitter: things come out at this rate.
function Sim:_layer(e, L, li, slot, rate, dt)
  local acc = self.eAcc[slot] + rate * dt
  -- at most this many of a layer's pieces alive at once
  local most = L.most
  if most and self.eInst[slot] >= most then
    self.eAcc[slot] = acc > 1 and 1 or acc
    return
  end
  -- Turns on the bar: when a figure found no room, it waits for the next
  -- clear place and the others don't jump the queue, so a rare figure (a
  -- lunge) still gets its moment.
  local wait = self.eWait[e]
  if wait ~= 0 and wait ~= li and L.type == "figure" and L.climbs then
    if acc > 1 then acc = 1 end
  else
    local guard = 0
    while acc >= 1 and guard < 6 do
      acc = acc - 1
      guard = guard + 1
      if spawn[L.type](self, e, L, li) then
        if wait == li then self.eWait[e], wait = 0, 0 end
      else
        if self.noRoom then
          acc = 1
          if wait == 0 then self.eWait[e], wait = li, li end
        else
          acc = 0
        end
        break
      end
    end
  end
  if acc > 3 then acc = 3 end
  self.eAcc[slot] = acc
end

function Sim:tick(rdt)
  self.time = self.time + rdt
  local MAXL = Core.MAX_LAYERS
  local mult = self.mult * self.densK
  local figK = self.figK
  local fx = self.fx
  self:_camera(rdt)
  self.tierT = self.tierT + rdt
  -- fixedTiers: each plate keeps the size it was added with (tests and
  -- previews of one look on its own)
  if self.tierT >= TIER_EVERY and not self.fixedTiers then
    self.tierT = 0
    self:_tiers()
  end
  -- everything animates at the speed setting; the bars' own motion stays real time
  local dt = rdt * self.speedK

  for e = 1, self.maxEm do
    local state = self.eState[e]
    if state ~= E_FREE then
      self.eTime[e] = self.eTime[e] + dt
      local energy = self.eEnergy[e] * (1 - 1.4 * dt)
      if energy < 0.001 then energy = 0 end
      self.eEnergy[e] = energy
      local drift = self.eDrift[e] + (rnd(self) - 0.5) * dt * 0.9
      if drift < 0.55 then drift = 0.55 elseif drift > 1.45 then drift = 1.45 end
      self.eDrift[e] = drift
      local nod = self.eNod[e] + (rnd(self) - 0.5) * dt * 0.6
      if nod < -0.5 then nod = -0.5 elseif nod > 0.5 then nod = 0.5 end
      self.eNod[e] = nod
      self.sTarget[e] = ease(self.sTarget[e], self.tTarget[e], 6, dt)
      self.sOnYou[e] = ease(self.sOnYou[e], self.tOnYou[e], 5, dt)
      self.sOnPet[e] = ease(self.sOnPet[e], self.tOnPet[e], 5, dt)
      self.sHealer[e] = ease(self.sHealer[e], self.tHealer[e], 3, dt)
      self.sOom[e] = ease(self.sOom[e], self.tOom[e], 3, dt)
      self.sNemesis[e] = ease(self.sNemesis[e], self.tNemesis[e], 3, dt)
      self.sTeam[e] = ease(self.sTeam[e], self.tTeam[e], 4, dt)
      self.sLoose[e] = ease(self.sLoose[e], self.tLoose[e], 4, dt)
      self.sQuest[e] = ease(self.sQuest[e], self.tQuest[e], 3, dt)
      self.sTapped[e] = ease(self.sTapped[e], self.tTapped[e], 2, dt)
      self.sKick[e] = ease(self.sKick[e], self.tKick[e], 10, dt)
      self.sCombat[e] = ease(self.sCombat[e], self.tCombat[e], 2, dt)
      self.sTrend[e] = ease(self.sTrend[e], self.tTrend[e], 3, dt)
      self.sRare[e] = ease(self.sRare[e], self.tRare[e], 3, dt)
      self.sCast[e] = ease(self.sCast[e], self.tCast[e], self.tCast[e] > 0 and 1.4 or 6, dt)
      self.eSquash[e] = self.eSquash[e] * (1 - 5 * dt)
      self.eShake[e] = self.eShake[e] * (1 - 9 * dt)
      self.eAcquire[e] = self.eAcquire[e] * (1 - 2.4 * dt)
      self.eRecoil[e] = self.eRecoil[e] * (1 - 2.5 * dt)
      if fx then
        local onYou, nem = self.sOnYou[e], self.sNemesis[e]
        if onYou * 0.5 >= nem * 0.4 then
          self.eTintR[e], self.eTintG[e], self.eTintB[e] = fx.youR, fx.youG, fx.youB
          -- the red travels: a wave of it pulses through
          self.eTintA[e] = onYou * (0.35 + 0.2 * sin(self.eTime[e] * 5))
        else
          self.eTintR[e], self.eTintG[e], self.eTintB[e] = fx.nemR, fx.nemG, fx.nemB
          self.eTintA[e] = nem * 0.4
        end
        local ta = self.eTintA[e] * self.sigK
        self.eTintA[e] = ta < 0.9 and ta or 0.9
      end
      self:_motion(e, rdt)

      if state == E_LIVE then
        local theme = self.eTheme[e]
        local base = (e - 1) * MAXL
        local surge = (1 + energy * 0.8 + self.sCombat[e] * 0.5) * self.eBoost[e]
        -- While a cast gathers, fewer new things climb out: it is drawing in.
        local outward = 1 - self.sCast[e] * 0.55
        local q = self.eTier[e] == TIER_LIGHT and theme.quiet
        if self.eReact[e] == 0 then
          local qb = (e - 1) * QUEUE
          for k = qb + 1, qb + QUEUE do
            if self.qName[k] ~= 0 then self:_nextCall(e); break end
          end
        end
        if self.eReact[e] > 0 and self.eHand[e] == 1 then
          -- handed off: the call-out has the plate
        elseif self.eHand[e] == 1 then
          -- the call-out is done: the look comes straight back
          self.eHand[e] = 0
          for li = 1, Core.MAX_LAYERS do
            if lookLayer(li) and self.eAcc[base + li] < 1 then self.eAcc[base + li] = 1 end
          end
        elseif q then
          -- the quiet form: one glint of the element and one small signature
          -- piece, or, for the rest of a pack, a faint mark of it
          local rate = mult * surge * outward
          if self.eFollow[e] > 0 then
            if q.mark then self:_layer(e, q.mark, q.markLi, base + q.markLi, q.mark.rate * rate, dt) end
          else
            for k = 1, q.n do
              local L = q.L[k]
              local r = L.rate * rate
              local slot = base + q.li[k]
              if L.type == "figure" then
                r = r * figK
                -- the signature is always there: one small piece at a time,
                -- the next one starting as the last one goes
                if figK > 0 and self.eInst[slot] == 0 and self.eAcc[slot] < 1 then self.eAcc[slot] = 1 end
              end
              self:_layer(e, L, q.li[k], slot, r, dt)
            end
          end
        else
          local layers = theme.layers
          for li = 1, #layers do
            local L = layers[li]
            local slot = base + li
            if L.persistent then
              local want = (L.type == "figure" and figK <= 0) and 0 or L.n
              local guard = 0
              while self.eInst[slot] < want and guard < 4 do
                guard = guard + 1
                if not spawn[L.type](self, e, L, li, self.eInst[slot] + 1) then break end
              end
            else
              local rate = L.rate * mult * surge * outward
              if L.type == "figure" then rate = rate * figK end
              self:_layer(e, L, li, slot, rate, dt)
            end
          end
        end
        if fx and self.sigK > 0 then self:_signals(e, dt, base) end
      end
    end
  end

  -- Instances.
  for n = 1, self.maxInst do
    if self.iAlive[n] then
      local e = self.iEm[n]
      local t = self.iType[n]
      if t == I_FIG then self:_updateFigure(n, e, dt)
      elseif t == I_FLAME then self:_updateFlame(n, e, dt)
      else self:_updateTendril(n, e, dt) end
    end
  end

  -- Free particles. What was left in the world rides with it when the
  -- camera turns (all plates sliding together).
  local pAlive, pKind, pEm, pAge = self.pAlive, self.pKind, self.pEm, self.pAge
  local cdx, cdy = self.camVX * rdt, self.camVY * rdt
  local pan = cdx * cdx + cdy * cdy > 0.0001
  local pWorld = self.pWorld
  for i = 1, self.cap do
    if pAlive[i] then
      local k = pKind[i]
      if pan and pWorld[i] and (k == K_TRAIL or k == K_MOVER or k == K_HEAD) then
        self.pX[i], self.pY[i] = self.pX[i] + cdx, self.pY[i] + cdy
        self.pSentX[i], self.pSentY[i] = self.pSentX[i] + cdx, self.pSentY[i] + cdy
        self.dPos[i] = true
        mark(self, i)
      end
      if k ~= K_CELL then
        local e = pEm[i]
        local age = pAge[i] + dt
        pAge[i] = age
        if k == K_TRAIL then
          local step = floor(age / self.pLife[i] * 8) + 1
          if step > 8 then
            kill(self, i)
          elseif step ~= self.pStep[i] then
            self.pStep[i] = step
            setAlpha(self, i, self.pABase[i] * FADE[step])
          end
        elseif k == K_MOVER then
          self:_updateMover(i, e, dt, age)
        elseif k == K_HEAD then
          self:_updateHead(i, e, dt)
        elseif k == K_CRAWL then
          self:_updateCrawl(i, e, dt)
        elseif k == K_BRACKET then
          self:_updateBracket(i, e)
        end
      end
    end
  end

  for e = 1, self.maxEm do
    if self.eState[e] == E_RELEASE and self.eUsed[e] == 0 then self:_freeEmitter(e) end
  end
end

---------------------------------------------------------------------------
-- Fixed-step clock (rain-animation-clock.js): at most 4 catch-up steps, and
-- a reset after a gap longer than 250 ms. Returns the number of steps to run.
---------------------------------------------------------------------------
function Core.newClock(step)
  return { step = step, acc = 0 }
end

function Core.clockAdvance(clock, elapsed)
  if elapsed > 0.25 then
    clock.acc = 0
    return 1
  end
  local acc = clock.acc + elapsed
  local n = 0
  local step = clock.step
  while acc >= step and n < 4 do
    acc = acc - step
    n = n + 1
  end
  if acc >= step then acc = 0 end
  clock.acc = acc
  return n
end

return Core
