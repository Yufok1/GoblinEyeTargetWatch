-- Emanate core: the effect simulation. Pure Lua 5.1, no WoW API calls, so it
-- runs and is unit-tested outside the game (tests/test_core.lua).
--
-- Everything is preallocated. A tick allocates no tables, strings or closures:
-- particles live in parallel arrays ("struct of arrays"), free slots sit on a
-- stack, and the renderer reads a list of changed slot numbers.
--
-- Coordinates are pixels relative to the emitter (the nameplate centre), with
-- y pointing up, as in WoW. The WoW layer turns them into SetPoint offsets.

-- In GoblinEye the addon table is shared, so everything lives in .Emanate.
local _, parent = ...
parent = parent or {}
parent.Emanate = parent.Emanate or {}
local ns = parent.Emanate

local floor, sin, cos, sqrt, pi = math.floor, math.sin, math.cos, math.sqrt, math.pi
local TWO_PI = pi * 2

local Core = {}
ns.Core = Core

-- The browser rain's stepped trail fade (trails/rain-trail-lengths.js).
local FADE = { 1, .68, .45, .29, .18, .105, .06, .032 }
Core.FADE = FADE

-- Particle kinds.
local K_MOVER, K_TRAIL, K_HEAD, K_FIG, K_RIM, K_ORBIT, K_SOLID, K_WORD = 1, 2, 3, 4, 5, 6, 7, 8
Core.K = { MOVER = 1, TRAIL = 2, HEAD = 3, FIG = 4, RIM = 5, ORBIT = 6, SOLID = 7, WORD = 8 }

-- Emitter states and tiers.
local E_FREE, E_LIVE, E_RELEASE = 0, 1, 2
local TIER_LIGHT, TIER_FULL = 1, 2
Core.TIER_LIGHT, Core.TIER_FULL = TIER_LIGHT, TIER_FULL

Core.MAX_LAYERS = 10

---------------------------------------------------------------------------
-- Random numbers: Park-Miller, exact in doubles, no global state.
---------------------------------------------------------------------------
local function rnd(sim)
  local s = (sim.seed * 16807) % 2147483647
  sim.seed = s
  return (s - 1) / 2147483646
end
Core.rnd = rnd

local function clamp01(v)
  if v < 0 then return 0 elseif v > 1 then return 1 end
  return v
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

local PARTICLE_FIELDS = {
  "pAlive", "pEm", "pKind", "pLayer", "pX", "pY", "pBX", "pBY", "pOX", "pOY",
  "pVX", "pVY", "pAY", "pDrag", "pSize", "pSize0", "pDepth", "pAge", "pLife",
  "pGlyph", "pG0", "pG1", "pFlip", "pR", "pG", "pB", "pA", "pABase", "pFlick",
  "pPh", "pAmp", "pW", "pK", "pSpeed", "pAcc", "pSteps", "pStep", "pVis",
  "pJit", "pSentX", "pSentY", "pSentS",
  -- change flags read by the renderer
  "dNew", "dPos", "dGlyph", "dColor", "dAlpha", "dVis", "dMark",
}

-- cap: number of glyph slots to preallocate. maxEmitters: emitter slots.
function Core.new(cap, maxEmitters, seed)
  local sim = setmetatable({}, Sim)
  sim.cap = cap
  sim.limit = cap          -- current budget (intensity can lower it)
  sim.maxEm = maxEmitters
  sim.seed = (seed and seed > 0 and seed < 2147483647) and floor(seed) or 12345
  for _, f in ipairs(PARTICLE_FIELDS) do sim[f] = {} end
  for i = 1, cap do
    sim.pAlive[i] = false
    for _, f in ipairs(PARTICLE_FIELDS) do
      if f ~= "pAlive" and sim[f][i] == nil then sim[f][i] = 0 end
    end
    sim.pFlip[i] = false
    sim.dNew[i], sim.dPos[i], sim.dGlyph[i], sim.dColor[i], sim.dAlpha[i], sim.dMark[i] =
      false, false, false, false, false, false
    sim.pVis[i] = true
  end
  sim.free, sim.freeTop = {}, cap
  for i = 1, cap do sim.free[i] = cap - i + 1 end  -- pop gives 1, 2, 3 ...
  sim.used = 0
  sim.changed, sim.nChanged = {}, 0
  for i = 1, cap do sim.changed[i] = 0 end

  sim.eState, sim.eTheme, sim.eTier, sim.eUsed, sim.eQuota = {}, {}, {}, {}, {}
  sim.eTime, sim.eBoost, sim.eAcc, sim.eCount, sim.eRot = {}, {}, {}, {}, {}
  sim.eEnergy, sim.eDrift, sim.eNod = {}, {}, {}
  sim.freed, sim.nFreed = {}, 0
  for e = 1, maxEmitters do
    sim.eState[e], sim.eTheme[e], sim.eTier[e], sim.eUsed[e], sim.eQuota[e] = E_FREE, false, 0, 0, 0
    sim.eTime[e], sim.eBoost[e] = 0, 1
    sim.eEnergy[e], sim.eDrift[e], sim.eNod[e] = 0, 1, 0
    sim.freed[e] = 0
  end
  for k = 1, maxEmitters * Core.MAX_LAYERS do
    sim.eAcc[k], sim.eCount[k], sim.eRot[k] = 0, 0, 0
  end

  sim.mult = 1             -- intensity multiplier for spawn rates
  sim.quotaFull, sim.quotaLight = 320, 90
  sim.lightReserve = 0.25  -- light emitters may not use the last 25% of the budget
  sim.time = 0
  return sim
end

-- Intensity: 1 low, 2 normal, 3 high, 4 hell.
local INTENSITY = {
  { mult = 0.5, limit = 0.25, full = 180, light = 50 },
  { mult = 1.0, limit = 0.45, full = 320, light = 90 },
  { mult = 1.6, limit = 0.70, full = 480, light = 130 },
  { mult = 2.4, limit = 1.00, full = 700, light = 180 },
}
Core.INTENSITY = INTENSITY

function Sim:setIntensity(level)
  local p = INTENSITY[level] or INTENSITY[2]
  self.mult = p.mult
  self.limit = floor(self.cap * p.limit)
  self.quotaFull, self.quotaLight = p.full, p.light
  for e = 1, self.maxEm do
    if self.eState[e] ~= E_FREE then
      self.eQuota[e] = (self.eTier[e] == TIER_FULL) and p.full or p.light
    end
  end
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

-- Called by the renderer once it has applied the changes.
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

local function setPos(sim, i, x, y, size)
  sim.pX[i], sim.pY[i], sim.pSize[i] = x, y, size
  local dx, dy, ds = x - sim.pSentX[i], y - sim.pSentY[i], size - sim.pSentS[i]
  if dx > 0.5 or dx < -0.5 or dy > 0.5 or dy < -0.5 or ds > 0.5 or ds < -0.5 then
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

local function setColor(sim, i, r, g, b)
  local dr = r - sim.pR[i]
  local dg = g - sim.pG[i]
  local db = b - sim.pB[i]
  if dr > 0.02 or dr < -0.02 or dg > 0.02 or dg < -0.02 or db > 0.02 or db < -0.02 then
    sim.pR[i], sim.pG[i], sim.pB[i] = r, g, b
    sim.dColor[i] = true
    mark(sim, i)
  end
end

local function setAlpha(sim, i, a)
  if a > 1 then a = 1 elseif a < 0 then a = 0 end
  local d = a - sim.pA[i]
  if d > 0.015 or d < -0.015 or (a == 0 and sim.pA[i] ~= 0) then
    sim.pA[i] = a
    sim.dAlpha[i] = true
    mark(sim, i)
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
-- Allocation.
---------------------------------------------------------------------------
local function alloc(sim, e, kind, layer)
  if sim.freeTop == 0 or sim.used >= sim.limit then return nil end
  if sim.eUsed[e] >= sim.eQuota[e] then return nil end
  if sim.eTier[e] == TIER_LIGHT and sim.used >= sim.limit * (1 - sim.lightReserve) then
    return nil
  end
  local i = sim.free[sim.freeTop]
  sim.freeTop = sim.freeTop - 1
  sim.used = sim.used + 1
  sim.eUsed[e] = sim.eUsed[e] + 1
  local slot = (e - 1) * Core.MAX_LAYERS + layer
  sim.eCount[slot] = sim.eCount[slot] + 1

  sim.pAlive[i], sim.pEm[i], sim.pKind[i], sim.pLayer[i] = true, e, kind, layer
  sim.pAge[i], sim.pLife[i], sim.pVX[i], sim.pVY[i], sim.pAY[i], sim.pDrag[i] = 0, 1, 0, 0, 0, 0
  sim.pPh[i], sim.pAmp[i], sim.pW[i], sim.pJit[i], sim.pFlick[i], sim.pDepth[i] = 0, 0, 0, 0, 0, 0
  sim.pStep[i], sim.pSteps[i], sim.pAcc[i], sim.pSpeed[i], sim.pK[i] = 0, 0, 0, 0, 0
  sim.pBX[i], sim.pBY[i], sim.pOX[i], sim.pOY[i] = 0, 0, 0, 0
  sim.pFlip[i] = false
  sim.pR[i], sim.pG[i], sim.pB[i], sim.pA[i], sim.pABase[i] = 1, 1, 1, 1, 1
  sim.pSentX[i], sim.pSentY[i], sim.pSentS[i] = 0, 0, 0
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

-- Common birth: size, glyph, colour.
local function born(sim, i, x, y, size, glyph, r, g, b, a)
  sim.pX[i], sim.pY[i], sim.pSize[i], sim.pSize0[i] = x, y, size, size
  sim.pSentX[i], sim.pSentY[i], sim.pSentS[i] = x, y, size
  sim.pGlyph[i], sim.pG0[i], sim.pG1[i] = glyph, glyph, glyph
  sim.pR[i], sim.pG[i], sim.pB[i] = r, g, b
  sim.pA[i], sim.pABase[i] = a, a
end

---------------------------------------------------------------------------
-- Emitters.
---------------------------------------------------------------------------
function Sim:addEmitter(theme, tier, boost)
  for e = 1, self.maxEm do
    if self.eState[e] == E_FREE then
      self.eState[e] = E_LIVE
      self.eTheme[e] = theme
      self.eTier[e] = tier
      self.eQuota[e] = (tier == TIER_FULL) and self.quotaFull or self.quotaLight
      self.eUsed[e] = 0
      self.eTime[e] = rnd(self) * 10
      self.eBoost[e] = boost or 1
      self.eEnergy[e] = 0
      self.eDrift[e] = 0.8 + rnd(self) * 0.4
      self.eNod[e] = (rnd(self) - 0.5)
      local base = (e - 1) * Core.MAX_LAYERS
      for l = 1, Core.MAX_LAYERS do
        self.eAcc[base + l] = rnd(self)   -- desynchronise mobs
        self.eCount[base + l] = 0
        self.eRot[base + l] = rnd(self) * TWO_PI
      end
      return e
    end
  end
  return nil
end

function Sim:setTier(e, tier)
  if self.eState[e] ~= E_LIVE or self.eTier[e] == tier then return end
  self.eTier[e] = tier
  self.eQuota[e] = (tier == TIER_FULL) and self.quotaFull or self.quotaLight
end

function Sim:setBoost(e, boost)
  if self.eState[e] ~= E_FREE then self.eBoost[e] = boost end
end

-- Live game signals feed an emitter's energy: a hit, a cast, being targeted.
-- Energy raises spawn rate, spin and launch speed, then decays on its own, so
-- the effect follows the fight instead of playing a loop.
function Sim:pulse(e, amount)
  if self.eState[e] ~= E_LIVE then return end
  local v = self.eEnergy[e] + amount
  if v > 2 then v = 2 end
  self.eEnergy[e] = v
end

function Sim:emitterAlive(e)
  return self.eState[e] ~= E_FREE
end

-- Shatter one glyph into a free-flying mover (used by figures, words, release).
local function shatter(sim, i, cx, cy, speed, set, ramp, life)
  local dx, dy = sim.pX[i] - cx, sim.pY[i] - cy
  local d = sqrt(dx * dx + dy * dy)
  if d < 0.01 then
    local a = rnd(sim) * TWO_PI
    dx, dy, d = cos(a), sin(a), 1
  end
  local s = speed * (0.6 + rnd(sim) * 0.8)
  sim.pKind[i] = K_MOVER
  sim.pVX[i] = dx / d * s + (rnd(sim) - 0.5) * speed * 0.6
  sim.pVY[i] = dy / d * s + (rnd(sim) - 0.5) * speed * 0.6
  sim.pAY[i], sim.pDrag[i] = 0, 0.8
  sim.pAge[i], sim.pLife[i] = 0, life * (0.6 + rnd(sim) * 0.8)
  sim.pPh[i], sim.pAmp[i], sim.pJit[i], sim.pDepth[i] = 0, 0, 0, 0.4
  sim.pSize0[i] = sim.pSize[i]
  sim.pFlick[i] = 0.5
  sim.pBY[i] = 0      -- not an inward mover
  sim.pK[i] = set     -- glyph set (table) carried in pK for movers
  sim.pW[i] = ramp    -- colour ramp (table) carried in pW for movers
  sim.pABase[i] = sim.pA[i] > 0.05 and sim.pA[i] or 0.6
  setVis(sim, i, true)
end

-- dramatic: true for a death (souls released), false for leaving range.
function Sim:release(e, dramatic)
  if self.eState[e] ~= E_LIVE then return end
  self.eState[e] = E_RELEASE
  local theme = self.eTheme[e]
  local speed = dramatic and 220 or 60
  local life = dramatic and 1.4 or 0.5
  for i = 1, self.cap do
    if self.pAlive[i] and self.pEm[i] == e then
      local k = self.pKind[i]
      if k == K_HEAD then
        kill(self, i)
      elseif k == K_FIG or k == K_RIM or k == K_ORBIT or k == K_SOLID or k == K_WORD then
        if not self.pVis[i] then
          kill(self, i)
        else
          shatter(self, i, 0, 0, speed, theme.shatterSet, theme.shatterRamp, life)
        end
      elseif k == K_MOVER and not dramatic then
        if self.pLife[i] - self.pAge[i] > 0.5 then self.pLife[i] = self.pAge[i] + 0.5 end
      end
    end
  end
  if dramatic then
    -- A burst of the theme's own characters from the plate.
    local n = floor(40 * self.mult)
    for _ = 1, n do
      local i = alloc(self, e, K_MOVER, Core.MAX_LAYERS)
      if not i then break end
      local a = rnd(self) * TWO_PI
      local r, g, b = rampColor(theme.shatterRamp, 0)
      born(self, i, cos(a) * 6, sin(a) * 4, 16, pick(self, theme.shatterSet), r, g, b, 1)
      self.pX[i] = cos(a) * 6
      shatter(self, i, 0, 0, 260, theme.shatterSet, theme.shatterRamp, 1.3)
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

-- Immediate removal with no afterglow (addon disabled, reload of themes).
function Sim:removeNow(e)
  if self.eState[e] == E_FREE then return end
  for i = 1, self.cap do
    if self.pAlive[i] and self.pEm[i] == e then kill(self, i) end
  end
  self:_freeEmitter(e)
end

---------------------------------------------------------------------------
-- Spawners, one per layer type. L is a compiled layer (see Themes.lua).
---------------------------------------------------------------------------
local spawn = {}

-- Rim: a line of flickering glyphs along the plate (fire line, frost crust).
spawn.rim = function(sim, e, L, li, k)
  local i = alloc(sim, e, K_RIM, li)
  if not i then return false end
  local n = L.n
  local x = ((k - 0.5) / n - 0.5) * L.width
  local r, g, b = rampColor(L.ramp, rnd(sim))
  born(sim, i, x, L.y, L.size * (0.8 + rnd(sim) * 0.4), pick(sim, L.set), r, g, b, L.alpha)
  sim.pBX[i], sim.pBY[i] = x, L.y
  sim.pFlick[i] = L.flick
  sim.pPh[i] = rnd(sim) * TWO_PI
  sim.pFlip[i] = L.mirror and rnd(sim) < 0.5
  return true
end

-- Orbit: a ring that turns in 3D; front glyphs bigger and brighter.
spawn.orbit = function(sim, e, L, li, k)
  local i = alloc(sim, e, K_ORBIT, li)
  if not i then return false end
  local r, g, b = rampColor(L.ramp, rnd(sim))
  born(sim, i, 0, 0, L.size, pick(sim, L.set), r, g, b, L.alpha)
  sim.pPh[i] = (k - 1) / L.n * TWO_PI
  sim.pFlick[i] = L.flick
  sim.pJit[i] = L.jitter
  sim.pFlip[i] = L.mirror and rnd(sim) < 0.5
  return true
end

-- Solid: a lit 3D shape whose surface is drawn in characters chosen by brightness.
spawn.solid = function(sim, e, L, li, k)
  local i = alloc(sim, e, K_SOLID, li)
  if not i then return false end
  local r, g, b = rampColor(L.ramp, 0.5)
  born(sim, i, 0, 0, L.size, L.set[1], r, g, b, L.alpha)
  sim.pK[i] = (k - 1) * L.stride + 1     -- which point of the shape
  sim.pFlick[i] = L.flick
  sim.pPh[i] = rnd(sim) * TWO_PI
  return true
end

-- Burst: radial particles (flames, shards, bubbles, sparks), outward or inward.
spawn.burst = function(sim, e, L, li)
  local i = alloc(sim, e, K_MOVER, li)
  if not i then return false end
  local a = L.a0 + rnd(sim) * (L.a1 - L.a0)
  if L.sweep ~= 0 then a = a + sim.eTime[e] * L.sweep end
  local ca, sa = cos(a), sin(a)
  local sp = (L.speed0 + rnd(sim) * (L.speed1 - L.speed0)) * (1 + sim.eEnergy[e] * 0.4)
  local x, y, vx, vy
  if L.dir >= 0 then
    local r = L.r0 * (0.4 + rnd(sim) * 0.6)
    x, y = ca * r * L.ex, sa * r + L.oy
    vx, vy = ca * sp * L.ex, sa * sp
  else
    local r = L.r1 * (0.75 + rnd(sim) * 0.5)
    x, y = ca * r * L.ex, sa * r + L.oy
    vx, vy = -ca * sp * L.ex, -sa * sp
  end
  local g = pick(sim, L.set)
  local r, gg, b = rampColor(L.ramp, 0)
  born(sim, i, x, y, L.size * (0.7 + rnd(sim) * 0.6), g, r, gg, b, L.alpha)
  sim.pVX[i], sim.pVY[i], sim.pAY[i], sim.pDrag[i] = vx, vy, L.gravity, L.drag
  sim.pLife[i] = L.life * (0.7 + rnd(sim) * 0.6)
  sim.pDepth[i] = L.depth
  sim.pFlick[i] = L.flick
  sim.pPh[i], sim.pAmp[i] = rnd(sim) * TWO_PI, L.sway
  sim.pJit[i] = L.jitter
  sim.pK[i], sim.pW[i] = L.set, L.ramp
  sim.pFlip[i] = L.mirror and rnd(sim) < 0.5
  sim.pBY[i] = L.dir  -- remembers direction for the inward kill test
  return true
end

-- Stamp one static trail glyph (afterglow) at a stream's head position.
local function stamp(sim, e, li, L, x, y, size, glyph, t, flip)
  local i = alloc(sim, e, K_TRAIL, li)
  if not i then return end
  local r, g, b = rampColor(L.ramp, t)
  born(sim, i, x, y, size, glyph, r, g, b, L.alpha)
  sim.pLife[i] = L.trail
  sim.pStep[i] = 1
  sim.pFlip[i] = flip
end

-- Stream: a Matrix rain stream fired along a ray. Only the head moves; it leaves
-- static glyphs behind that fade in 8 steps. Glyphs grow with distance from the
-- plate (the browser rain's "toward" depth model, vanishing point = the plate).
spawn.stream = function(sim, e, L, li)
  local a = L.a0 + rnd(sim) * (L.a1 - L.a0)
  if L.sweep ~= 0 then a = a + sim.eTime[e] * L.sweep end
  local dx, dy = cos(a) * L.ex, sin(a)
  local nrm = sqrt(dx * dx + dy * dy)
  dx, dy = dx / nrm, dy / nrm
  local r0 = (L.dir >= 0) and L.r0 or L.r1
  local x, y = dx * r0, dy * r0 + L.oy
  if L.dir < 0 then dx, dy = -dx, -dy end

  if L.instant then
    -- A bolt: the whole path appears at once, then fades.
    local px, py = x, y
    for s = 1, L.steps do
      local dist = sqrt(px * px + (py - L.oy) * (py - L.oy))
      local scale = 1 + L.depth * dist / 100
      if scale > 2.6 then scale = 2.6 end
      stamp(sim, e, li, L, px, py, L.size * scale, pick(sim, L.set), s / L.steps, false)
      local j = (rnd(sim) - 0.5) * L.zig
      local cj, sj = cos(j), sin(j)
      local ndx, ndy = dx * cj - dy * sj, dx * sj + dy * cj
      local pitch = L.size * L.pitch * scale
      px, py = px + ndx * pitch, py + ndy * pitch
    end
    return true
  end

  local i = alloc(sim, e, K_HEAD, li)
  if not i then return false end
  local hr, hg, hb = L.headR, L.headG, L.headB
  born(sim, i, x, y, L.size, pick(sim, L.set), hr, hg, hb, 1)
  sim.pVX[i], sim.pVY[i] = dx, dy
  sim.pSpeed[i] = L.stepRate * (0.75 + rnd(sim) * 0.5)
  sim.pSteps[i] = floor(L.steps * (0.6 + rnd(sim) * 0.8))
  sim.pStep[i] = 0
  sim.pAcc[i] = 0
  sim.pDepth[i] = L.depth
  sim.pFlip[i] = L.mirror
  return true
end

-- Figure: multi-row ASCII art (faces, skulls, hands) that climbs out of the
-- plate, animates, then either shatters into rain (rise) or sinks back (bob).
spawn.figure = function(sim, e, L, li)
  local figs = L.figures
  local fig = figs[floor(rnd(sim) * #figs) + 1]
  if sim.freeTop < fig.n or sim.eUsed[e] + fig.n > sim.eQuota[e] then return false end
  local bx = (rnd(sim) * 2 - 1) * L.spread
  local by = L.y0
  local vx = (rnd(sim) * 2 - 1) * L.drift
  local size = L.size * (0.85 + rnd(sim) * 0.3)
  local pitchX, pitchY = size * 0.56, size * 0.9
  local life = L.life * (0.8 + rnd(sim) * 0.4)
  local ph = rnd(sim) * TWO_PI
  local cols, rows = fig.w, fig.h
  for c = 1, fig.n do
    local i = alloc(sim, e, K_FIG, li)
    if not i then break end
    local col, row = fig.col[c], fig.row[c]
    local ox = (col - (cols + 1) / 2) * pitchX
    local oy = (rows - row) * pitchY
    local t = (rows > 1) and (rows - row) / (rows - 1) or 0.5
    local r, g, b = rampColor(L.ramp, t * 0.6)
    born(sim, i, bx + ox, by + oy, size, fig.g0[c], r, g, b, L.alpha)
    sim.pG1[i] = fig.g1[c]
    sim.pBX[i], sim.pBY[i], sim.pOX[i], sim.pOY[i] = bx, by, ox, oy
    sim.pVX[i], sim.pVY[i] = vx, L.vy
    sim.pLife[i] = life
    sim.pPh[i], sim.pAmp[i], sim.pW[i] = ph, L.sway, L.swayRate
    sim.pK[i] = t
    sim.pVis[i] = (by + oy) >= L.clip
    if not sim.pVis[i] then sim.dVis[i] = 2 end
  end
  return true
end

-- Word: "code resolving". Scrambled characters fly in and lock into a word drawn
-- with a 3x5 pixel font, each pixel being a real character (by default the
-- letter itself), with a dimmer extruded copy behind it for depth. It holds,
-- then breaks apart into rain.
spawn.word = function(sim, e, L, li)
  local words = L.words
  local w = words[floor(rnd(sim) * #words) + 1]
  local need = w.n * (L.extrude and 2 or 1)
  if sim.freeTop < need or sim.eUsed[e] + need > sim.eQuota[e] then return false end
  local size = L.size
  local pitch = size * L.pitch
  local x0 = -(w.width - 1) * pitch / 2
  for pass = (L.extrude and 2 or 1), 1, -1 do
    local back = pass == 2
    for c = 1, w.n do
      local i = alloc(sim, e, K_WORD, li)
      if not i then return true end
      local tx = x0 + w.px[c] * pitch
      local ty = L.y + (4 - w.py[c]) * pitch
      if back then tx, ty = tx + L.exX, ty + L.exY end
      local a = rnd(sim) * TWO_PI
      local r0 = L.scatter * (0.5 + rnd(sim))
      local r, g, b = rampColor(L.ramp, back and 1 or 0)
      born(sim, i, tx + cos(a) * r0, ty + sin(a) * r0, back and size * 0.8 or size,
        pick(sim, L.set), r, g, b, back and L.alpha * 0.45 or L.alpha)
      sim.pBX[i], sim.pBY[i] = tx, ty
      sim.pOX[i], sim.pOY[i] = sim.pX[i], sim.pY[i]
      sim.pG1[i] = L.fillSelf and w.g[c] or pick(sim, L.set)
      sim.pLife[i] = L.life
      sim.pPh[i] = rnd(sim) * 0.25          -- each pixel locks at its own moment
      sim.pK[i] = back and 1 or 0
    end
  end
  return true
end

Core.spawn = spawn

local PERSISTENT = { rim = true, orbit = true, solid = true }

---------------------------------------------------------------------------
-- Tick: advance everything by dt seconds (a fixed step from the clock).
---------------------------------------------------------------------------
function Sim:tick(dt)
  self.time = self.time + dt
  local MAXL = Core.MAX_LAYERS
  local mult = self.mult

  -- Emitters: spawn.
  for e = 1, self.maxEm do
    local state = self.eState[e]
    if state ~= E_FREE then
      local t = self.eTime[e] + dt
      self.eTime[e] = t
      -- Energy decays; drift and nod wander at random so no motion repeats.
      local energy = self.eEnergy[e] * (1 - 1.4 * dt)
      if energy < 0.001 then energy = 0 end
      self.eEnergy[e] = energy
      local drift = self.eDrift[e] + (rnd(self) - 0.5) * dt * 0.9
      if drift < 0.55 then drift = 0.55 elseif drift > 1.45 then drift = 1.45 end
      self.eDrift[e] = drift
      local nod = self.eNod[e] + (rnd(self) - 0.5) * dt * 0.6
      if nod < -0.5 then nod = -0.5 elseif nod > 0.5 then nod = 0.5 end
      self.eNod[e] = nod
      local surge = 1 + energy
      local theme = self.eTheme[e]
      local base = (e - 1) * MAXL
      local full = self.eTier[e] == TIER_FULL
      local layers = theme.layers
      for li = 1, #layers do
        local L = layers[li]
        local slot = base + li
        self.eRot[slot] = self.eRot[slot] + L.spin * dt * (drift + energy * 0.8)
        if state == E_LIVE then
          local active = full or not L.fullOnly
          if PERSISTENT[L.type] then
            local want = full and L.n or floor(L.n * L.lightShare)
            if not active then want = 0 end
            -- Build persistent layers up a few glyphs per tick.
            local have = self.eCount[slot]
            local guard = 0
            while have < want and guard < 4 do
              if not spawn[L.type](self, e, L, li, have + 1) then break end
              have = self.eCount[slot]
              guard = guard + 1
            end
          elseif active then
            local rate = L.rate * mult * self.eBoost[e] * surge * (full and 1 or L.lightShare)
            local acc = self.eAcc[slot] + rate * dt
            local guard = 0
            while acc >= 1 and guard < 8 do
              acc = acc - 1
              guard = guard + 1
              if not spawn[L.type](self, e, L, li) then acc = 0 break end
            end
            if acc > 4 then acc = 4 end
            self.eAcc[slot] = acc
          end
        end
      end
    end
  end

  -- Particles: update.
  local pAlive, pKind, pEm = self.pAlive, self.pKind, self.pEm
  local pAge, pLife = self.pAge, self.pLife
  for i = 1, self.cap do
    if pAlive[i] then
      local e = pEm[i]
      local k = pKind[i]
      local age = pAge[i] + dt
      pAge[i] = age
      if k == K_TRAIL then
        local step = floor(age / pLife[i] * 8) + 1
        if step > 8 then
          kill(self, i)
        elseif step ~= self.pStep[i] then
          self.pStep[i] = step
          setAlpha(self, i, self.pABase[i] * FADE[step])
        end
      elseif k == K_MOVER then
        self:_updateMover(i, dt, age)
      elseif k == K_HEAD then
        self:_updateHead(i, e, dt)
      elseif k == K_FIG then
        self:_updateFigure(i, e, dt, age)
      elseif k == K_RIM then
        self:_updateRim(i, e)
      elseif k == K_ORBIT then
        self:_updateOrbit(i, e)
      elseif k == K_SOLID then
        self:_updateSolid(i, e)
      elseif k == K_WORD then
        self:_updateWord(i, e, age)
      end
      -- Persistent layers whose tier went away fade out by shattering gently.
      k = pKind[i]
      if pAlive[i] and (k == K_RIM or k == K_ORBIT or k == K_SOLID) then
        local L = self.eTheme[e].layers[self.pLayer[i]]
        if L.fullOnly and self.eTier[e] ~= TIER_FULL then kill(self, i) end
      end
    end
  end

  -- Emitters that finished releasing.
  for e = 1, self.maxEm do
    if self.eState[e] == E_RELEASE and self.eUsed[e] == 0 then self:_freeEmitter(e) end
  end
end

function Sim:_updateMover(i, dt, age)
  local life = self.pLife[i]
  if age >= life then kill(self, i) return end
  local vx, vy = self.pVX[i], self.pVY[i]
  vy = vy + self.pAY[i] * dt
  local drag = self.pDrag[i]
  if drag > 0 then
    local f = 1 - drag * dt
    if f < 0 then f = 0 end
    vx, vy = vx * f, vy * f
  end
  self.pVX[i], self.pVY[i] = vx, vy
  local x = self.pX[i] + vx * dt
  local y = self.pY[i] + vy * dt
  local amp = self.pAmp[i]
  if amp ~= 0 then x = x + sin(age * 4 + self.pPh[i]) * amp * dt end
  local dist = sqrt(x * x + y * y)
  if self.pBY[i] < 0 and dist < 6 then kill(self, i) return end
  local f = age / life
  local grow = 1 + self.pDepth[i] * dist / 100
  if grow > 2.6 then grow = 2.6 end
  local size = self.pSize0[i] * grow
  local jit = self.pJit[i]
  local rx, ry = x, y
  if jit > 0 and rnd(self) < 0.3 then
    rx = x + (rnd(self) - 0.5) * jit
    ry = y + (rnd(self) - 0.5) * jit
  end
  setPos(self, i, rx, ry, size)
  self.pX[i], self.pY[i] = x, y   -- keep the true path; jitter is display only
  local ramp = self.pW[i]
  if ramp ~= 0 then
    local r, g, b = rampColor(ramp, f)
    setColor(self, i, r, g, b)
  end
  setAlpha(self, i, self.pABase[i] * (1 - f * f))
  local fl = self.pFlick[i]
  if fl > 0 and rnd(self) < fl then
    local set = self.pK[i]
    if set ~= 0 then setGlyph(self, i, pick(self, set)) end
  end
end

function Sim:_updateHead(i, e, dt)
  local L = self.eTheme[e].layers[self.pLayer[i]]
  local acc = self.pAcc[i] + self.pSpeed[i] * dt
  local guard = 0
  while acc >= 1 and guard < 3 do
    acc = acc - 1
    guard = guard + 1
    local x, y = self.pX[i], self.pY[i]
    local dyo = y - L.oy
    local dist = sqrt(x * x + dyo * dyo)
    local step = self.pStep[i] + 1
    self.pStep[i] = step
    stamp(self, e, self.pLayer[i], L, x, y, self.pSize[i], self.pGlyph[i],
      step / self.pSteps[i], self.pFlip[i])
    if not self.pAlive[i] then return end
    if step >= self.pSteps[i] or (L.dir < 0 and dist < 8) or dist > L.maxDist
       or self.eState[e] ~= E_LIVE then
      kill(self, i)
      self.pAcc[i] = 0
      return
    end
    local dx, dy = self.pVX[i], self.pVY[i]
    if L.zig > 0 then
      local j = (rnd(self) - 0.5) * L.zig
      local cj, sj = cos(j), sin(j)
      dx, dy = dx * cj - dy * sj, dx * sj + dy * cj
    end
    local scale = 1 + self.pDepth[i] * dist / 100
    if scale > 2.6 then scale = 2.6 end
    local pitch = L.size * L.pitch * scale
    setPos(self, i, x + dx * pitch, y + dy * pitch, L.size * scale)
    setGlyph(self, i, pick(self, L.set))
  end
  self.pAcc[i] = acc
end

function Sim:_updateFigure(i, e, dt, age)
  local L = self.eTheme[e].layers[self.pLayer[i]]
  local life = self.pLife[i]
  local bx = self.pBX[i] + self.pVX[i] * dt
  local by
  local f = age / life
  if L.motion == "bob" then
    -- Reach up out of the plate and sink back, a full cycle per life.
    by = L.y0 + (1 - cos(f * TWO_PI)) * 0.5 * L.reach
    if f >= 1 then kill(self, i) return end
  else
    by = self.pBY[i] + self.pVY[i] * dt
    if f >= 1 then
      if self.pVis[i] then
        local theme = self.eTheme[e]
        shatter(self, i, bx, by + 8, L.shatterSpeed, theme.shatterSet, theme.shatterRamp, 0.9)
      else
        kill(self, i)
      end
      return
    end
  end
  self.pBX[i], self.pBY[i] = bx, by
  local grow = 1 + L.grow * f
  local sway = sin(age * self.pW[i] + self.pPh[i]) * self.pAmp[i]
  local x = bx + self.pOX[i] * grow + sway
  local y = by + self.pOY[i] * grow
  setPos(self, i, x, y, self.pSize0[i] * grow)
  setVis(self, i, y >= L.clip)
  -- Two-frame animation (mouths open and close, eyes blink).
  local frame = floor(age * L.anim + self.pPh[i]) % 2
  setGlyph(self, i, frame == 0 and self.pG0[i] or self.pG1[i])
  local r, g, b = rampColor(L.ramp, self.pK[i] * 0.6 + f * 0.4)
  setColor(self, i, r, g, b)
  local a = L.alpha
  if f > 0.85 then a = a * (1 - (f - 0.85) / 0.15 * 0.5) end
  setAlpha(self, i, a)
end

function Sim:_updateRim(i, e)
  local L = self.eTheme[e].layers[self.pLayer[i]]
  if rnd(self) < self.pFlick[i] then
    setGlyph(self, i, pick(self, L.set))
    local r, g, b = rampColor(L.ramp, rnd(self))
    setColor(self, i, r, g, b)
    setPos(self, i, self.pBX[i] + (rnd(self) - 0.5) * L.jitter,
      self.pBY[i] + rnd(self) * L.jitter, self.pSize0[i] * (0.8 + rnd(self) * 0.4))
  end
end

function Sim:_updateOrbit(i, e)
  local L = self.eTheme[e].layers[self.pLayer[i]]
  local slot = (e - 1) * Core.MAX_LAYERS + self.pLayer[i]
  local ang = self.pPh[i] + self.eRot[slot]
  local t = self.eTime[e]
  local pulse = 1 + L.pulse * sin(t * 2.2 * self.eDrift[e]) + self.eEnergy[e] * 0.12
  local ca, sa = cos(ang), sin(ang)
  -- Ring in the x-z plane, tilted toward the viewer by L.tilt.
  local x = ca * L.rx * pulse
  local z = sa * L.rx * pulse
  local y = L.cy + z * L.tilt
  local depth = 1 + 0.35 * (-sa)          -- front (sa < 0) is closer and bigger
  local jit = self.pJit[i]
  if jit > 0 then
    x = x + (rnd(self) - 0.5) * jit
    y = y + (rnd(self) - 0.5) * jit
  end
  setPos(self, i, x, y, self.pSize0[i] * depth)
  setAlpha(self, i, L.alpha * (0.35 + 0.65 * (0.5 - sa * 0.5)))
  if self.pFlick[i] > 0 and rnd(self) < self.pFlick[i] then
    setGlyph(self, i, pick(self, L.set))
    local r, g, b = rampColor(L.ramp, rnd(self))
    setColor(self, i, r, g, b)
  end
end

function Sim:_updateSolid(i, e)
  local L = self.eTheme[e].layers[self.pLayer[i]]
  local slot = (e - 1) * Core.MAX_LAYERS + self.pLayer[i]
  local k = self.pK[i]
  local t = self.eTime[e]
  local A = self.eRot[slot]              -- spin about the vertical axis
  local B = L.tiltB + L.wobble * self.eNod[e] * 2  -- tilt toward the viewer, wandering nod
  local cA, sA, cB, sB = cos(A), sin(A), cos(B), sin(B)
  local px, py, pz = L.px[k], L.py[k], L.pz[k]
  local nx, ny, nz = L.nx[k], L.ny[k], L.nz[k]
  -- rotate about y by A
  local x1 = px * cA + pz * sA
  local z1 = -px * sA + pz * cA
  local nx1 = nx * cA + nz * sA
  local nz1 = -nx * sA + nz * cA
  -- rotate about x by B
  local y2 = py * cB - z1 * sB
  local z2 = py * sB + z1 * cB
  local ny2 = ny * cB - nz1 * sB
  local nz2 = ny * sB + nz1 * cB
  -- perspective: camera at distance K2 looking down -z
  local zc = z2 + L.camDist
  local s = L.camDist / zc
  local sx = x1 * L.radius * s
  local sy = y2 * L.radius * s + L.cy
  -- light from upper-left-front
  local lum = nx1 * -0.5 + ny2 * 0.6 + nz2 * -0.62
  -- The far side shows through dimly (it reads as volume); only points facing
  -- straight away are hidden.
  local visible = nz2 < 0.7
  setVis(self, i, visible)
  if not visible then return end
  setPos(self, i, sx, sy, L.size * s)
  local lt = clamp01((lum + 0.45) / 1.35)
  if nz2 > 0 then lt = lt * 0.45 end
  if L.byLight then
    local set = L.set
    local n = #set
    local gi = floor(lt * (n - 1) + 0.5) + 1
    setGlyph(self, i, set[gi])
  elseif self.pFlick[i] > 0 and rnd(self) < self.pFlick[i] then
    setGlyph(self, i, pick(self, L.set))
  end
  local r, g, b = rampColor(L.ramp, lt)
  setColor(self, i, r, g, b)
  setAlpha(self, i, L.alpha * (0.4 + 0.6 * lt) * (0.7 + 0.3 * s))
end

function Sim:_updateWord(i, e, age)
  local L = self.eTheme[e].layers[self.pLayer[i]]
  local life = self.pLife[i]
  if age >= life then
    local theme = self.eTheme[e]
    shatter(self, i, 0, L.y + 20, L.shatterSpeed, theme.shatterSet, theme.shatterRamp, 1.0)
    return
  end
  local tIn = L.resolve + self.pPh[i]
  if age < tIn then
    -- Scrambling in: fly toward the target, glyphs cycling.
    local f = age / tIn
    local ease = 1 - (1 - f) * (1 - f)
    local x = self.pOX[i] + (self.pBX[i] - self.pOX[i]) * ease
    local y = self.pOY[i] + (self.pBY[i] - self.pOY[i]) * ease
    setPos(self, i, x, y, self.pSize0[i])
    if rnd(self) < 0.6 then setGlyph(self, i, pick(self, L.set)) end
  else
    -- Locked: the letter shows; a slow shimmer runs across it.
    setPos(self, i, self.pBX[i], self.pBY[i], self.pSize0[i])
    setGlyph(self, i, self.pG1[i])
    local shimmer = 0.5 + 0.5 * sin(age * 6 - self.pBX[i] * 0.08)
    local back = self.pK[i]
    local r, g, b = rampColor(L.ramp, back > 0 and 1 or shimmer * 0.5)
    setColor(self, i, r, g, b)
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
