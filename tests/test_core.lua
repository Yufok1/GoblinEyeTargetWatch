-- Plain Lua 5.1 tests for Emanate's core. Run: lua5.1 tests/test_core.lua
package.path = "tests/?.lua;" .. package.path
local ns = dofile("tests/load.lua")
local Core, Themes = ns.Core, ns.Themes

local passed, failed = 0, 0
local function test(name, fn)
  local ok, err = pcall(fn)
  if ok then passed = passed + 1; print("ok   " .. name)
  else failed = failed + 1; print("FAIL " .. name .. ": " .. tostring(err)) end
end

local themes = Themes.compileAll()
local STEP = 1 / 30

local function drain(sim) sim:clearChanged() end

local function run(sim, ticks) for _ = 1, ticks do sim:tick(STEP); drain(sim) end end

local function count(sim)
  local n = 0
  for i = 1, sim.cap do if sim.pAlive[i] then n = n + 1 end end
  return n
end

test("every theme compiles and every character is in the atlas", function()
  for _, name in ipairs(Themes.ORDER) do
    local t = themes[name]
    assert(t and #t.layers > 0, name)
  end
  assert(#Themes.ORDER == 12)
end)

test("ramp interpolation hits its stops", function()
  local ramp = { 0, 0, 0, 0, 1, 1, 0.5, 0 }
  local r, g, b = Core.rampColor(ramp, 0.5)
  assert(math.abs(r - 0.5) < 1e-9 and math.abs(g - 0.25) < 1e-9 and b == 0)
  r = Core.rampColor(ramp, 2); assert(r == 1)
  r = Core.rampColor(ramp, -1); assert(r == 0)
end)

test("pixel words: every pixel is its own letter", function()
  local w = Themes.compileWord("HELL")
  assert(w.n > 30 and w.width == 15, w.n .. " " .. w.width)
  assert(w.g[1] == Themes.glyph("H"))
end)

test("each theme runs 20 s at full tier, stays bounded and produces glyphs", function()
  for _, name in ipairs(Themes.ORDER) do
    local sim = Core.new(1200, 8, 7)
    sim:setIntensity(4)
    local e = sim:addEmitter(themes[name], Core.TIER_FULL)
    local maxSeen = 0
    for _ = 1, 600 do
      sim:tick(STEP)
      for n = 1, sim.nChanged do
        local i = sim.changed[n]
        if sim.pAlive[i] then
          local x, y = sim.pX[i], sim.pY[i]
          assert(x == x and y == y, name .. " NaN position")
          assert(math.abs(x) < 600 and math.abs(y) < 600, name .. " ran away: " .. x .. "," .. y)
          assert(sim.pSize[i] > 0 and sim.pSize[i] < 200, name .. " size " .. sim.pSize[i])
          assert(sim.pGlyph[i] >= 1 and sim.pGlyph[i] <= ns.GLYPH_COUNT, name .. " glyph")
        end
      end
      drain(sim)
      local c = count(sim)
      if c > maxSeen then maxSeen = c end
    end
    assert(maxSeen > 40, name .. " too sparse: " .. maxSeen)
    assert(sim.eUsed[e] <= sim.eQuota[e], name .. " over quota")
  end
end)

test("global budget and per-emitter quotas are never exceeded", function()
  local sim = Core.new(1200, 40, 99)
  sim:setIntensity(2)
  local es = {}
  for k = 1, 40 do
    es[k] = sim:addEmitter(themes[Themes.ORDER[(k - 1) % 12 + 1]], k <= 3 and Core.TIER_FULL or Core.TIER_LIGHT)
  end
  for _ = 1, 900 do
    sim:tick(STEP)
    assert(sim.used <= sim.limit, "budget " .. sim.used .. " > " .. sim.limit)
    assert(sim.used == count(sim), "used counter drifted")
    for k = 1, 40 do assert(sim.eUsed[es[k]] <= sim.eQuota[es[k]]) end
    drain(sim)
  end
end)

test("light tier never spawns full-only layers (faces, words, solids)", function()
  local sim = Core.new(1200, 4, 3)
  sim:setIntensity(3)
  sim:addEmitter(themes.hellmouth, Core.TIER_LIGHT)
  for _ = 1, 600 do
    sim:tick(STEP)
    for i = 1, sim.cap do
      if sim.pAlive[i] then
        local k = sim.pKind[i]
        assert(k ~= Core.K.WORD and k ~= Core.K.SOLID, "full-only kind on light tier")
        if k == Core.K.FIG then
          local L = themes.hellmouth.layers[sim.pLayer[i]]
          assert(not L.fullOnly, "full-only figure on light tier")
        end
      end
    end
    drain(sim)
  end
end)

test("switching full -> light removes full-only persistent layers", function()
  local sim = Core.new(1200, 4, 5)
  local e = sim:addEmitter(themes.horizon, Core.TIER_FULL)
  run(sim, 120)
  local solids = 0
  for i = 1, sim.cap do if sim.pAlive[i] and sim.pKind[i] == Core.K.SOLID then solids = solids + 1 end end
  assert(solids > 50, "torus not built: " .. solids)
  sim:setTier(e, Core.TIER_LIGHT)
  run(sim, 5)
  for i = 1, sim.cap do assert(not (sim.pAlive[i] and sim.pKind[i] == Core.K.SOLID)) end
end)

test("trail glyphs fade through the 8-step table and never move", function()
  local sim = Core.new(400, 2, 11)
  sim:addEmitter(themes.datatraffic, Core.TIER_FULL)
  run(sim, 30)
  local i
  for k = 1, sim.cap do if sim.pAlive[k] and sim.pKind[k] == Core.K.TRAIL and sim.pAge[k] < 0.05 then i = k break end end
  assert(i, "no fresh trail glyph")
  local x, y, base = sim.pX[i], sim.pY[i], sim.pABase[i]
  local seen = {}
  local lastAge = -1
  for _ = 1, 60 do
    sim:tick(STEP)
    if not sim.pAlive[i] or sim.pKind[i] ~= Core.K.TRAIL or sim.pAge[i] < lastAge then break end
    lastAge = sim.pAge[i]
    assert(sim.pX[i] == x and sim.pY[i] == y, "trail moved")
    seen[sim.pStep[i]] = sim.pA[i]
    drain(sim)
  end
  for s = 2, 8 do
    if seen[s] then assert(math.abs(seen[s] - base * Core.FADE[s]) < 0.02, "step " .. s) end
  end
end)

test("a tick allocates nothing once warm (no tables, strings or closures)", function()
  local sim = Core.new(1200, 12, 21)
  sim:setIntensity(4)
  for k = 1, 12 do sim:addEmitter(themes[Themes.ORDER[k]], k <= 4 and Core.TIER_FULL or Core.TIER_LIGHT) end
  run(sim, 300)
  collectgarbage("collect")
  collectgarbage("stop")
  local before = collectgarbage("count")
  run(sim, 600)
  local after = collectgarbage("count")
  collectgarbage("restart")
  assert(after - before < 1, string.format("allocated %.2f KB over 600 ticks", after - before))
end)

test("release with afterglow frees the emitter and all its glyphs", function()
  local sim = Core.new(1200, 4, 8)
  local e = sim:addEmitter(themes.bonechoir, Core.TIER_FULL)
  run(sim, 200)
  assert(sim.eUsed[e] > 0)
  sim:release(e, true)
  local freed = false
  for _ = 1, 200 do
    sim:tick(STEP)
    for n = 1, sim.nFreed do if sim.freed[n] == e then freed = true end end
    drain(sim)
  end
  assert(freed and not sim:emitterAlive(e), "emitter not freed")
  assert(sim.used == 0 and count(sim) == 0, "glyphs left: " .. sim.used)
  assert(sim:addEmitter(themes.rime, Core.TIER_LIGHT) == e, "slot not reused")
end)

test("removeNow clears instantly", function()
  local sim = Core.new(600, 2, 4)
  local e = sim:addEmitter(themes.hive, Core.TIER_FULL)
  run(sim, 60)
  sim:removeNow(e)
  assert(sim.used == 0 and not sim:emitterAlive(e))
end)

test("changed list has no duplicates and covers every flagged slot", function()
  local sim = Core.new(1200, 4, 13)
  sim:addEmitter(themes.tempest, Core.TIER_FULL)
  sim:addEmitter(themes.sigil, Core.TIER_FULL)
  for _ = 1, 200 do
    sim:tick(STEP)
    local seen = {}
    for n = 1, sim.nChanged do
      local i = sim.changed[n]
      assert(not seen[i], "duplicate " .. i)
      seen[i] = true
    end
    for i = 1, sim.cap do
      if sim.dPos[i] or sim.dGlyph[i] or sim.dAlpha[i] then assert(seen[i], "unlisted change " .. i) end
    end
    drain(sim)
  end
end)

test("figures start inside the plate (hidden) and emerge", function()
  local sim = Core.new(1200, 2, 17)
  sim:addEmitter(themes.hellmouth, Core.TIER_FULL)
  local hiddenSeen, shownSeen = false, false
  for _ = 1, 300 do
    sim:tick(STEP)
    for i = 1, sim.cap do
      if sim.pAlive[i] and sim.pKind[i] == Core.K.FIG then
        if sim.pVis[i] then shownSeen = true else hiddenSeen = true end
      end
    end
    drain(sim)
  end
  assert(hiddenSeen and shownSeen)
end)

test("same seed, same result", function()
  local function snap(seed)
    local sim = Core.new(800, 4, seed)
    sim:addEmitter(themes.drowned, Core.TIER_FULL)
    run(sim, 150)
    local s = 0
    for i = 1, sim.cap do if sim.pAlive[i] then s = s + sim.pX[i] * 3 + sim.pY[i] * 7 + sim.pGlyph[i] end end
    return s
  end
  assert(snap(42) == snap(42) and snap(42) ~= snap(43))
end)

test("clock: fixed steps, at most 4 catch-up, reset after a 250 ms gap", function()
  local c = Core.newClock(1 / 30)
  assert(Core.clockAdvance(c, 1 / 60) == 0)
  assert(Core.clockAdvance(c, 1 / 60) == 1)
  assert(Core.clockAdvance(c, 0.2) == 4 and c.acc == 0)
  assert(Core.clockAdvance(c, 0.5) == 1 and c.acc == 0)
end)

test("intensity changes budget and quotas", function()
  local sim = Core.new(1200, 4, 1)
  sim:setIntensity(1); local low = sim.limit
  sim:setIntensity(4); assert(sim.limit > low and sim.limit == 1200)
end)

test("a pulse (hit, cast, targeted) surges spawning, then decays", function()
  local function spawned(withPulse)
    local sim = Core.new(1200, 2, 55)
    sim:setIntensity(4)
    local e = sim:addEmitter(themes.hellmouth, Core.TIER_FULL)
    run(sim, 60)
    if withPulse then sim:pulse(e, 2) end
    local births = 0
    for _ = 1, 15 do
      sim:tick(STEP)
      for n = 1, sim.nChanged do if sim.dNew[sim.changed[n]] then births = births + 1 end end
      drain(sim)
    end
    return births, sim.eEnergy[e]
  end
  local calm = spawned(false)
  local hot, energy = spawned(true)
  assert(hot > calm * 1.4, "no surge: " .. calm .. " vs " .. hot)
  assert(energy < 1.4, "energy did not decay: " .. energy)
end)

test("spin and tilt wander instead of looping", function()
  local sim = Core.new(600, 2, 9)
  local e = sim:addEmitter(themes.horizon, Core.TIER_FULL)
  local a = sim.eDrift[e]
  run(sim, 300)
  assert(sim.eDrift[e] ~= a and sim.eDrift[e] >= 0.55 and sim.eDrift[e] <= 1.45)
end)

print(string.format("\n%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
