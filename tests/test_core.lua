-- Plain Lua 5.1 tests for Emanate's core and looks. Run: lua5.1 tests/test_core.lua
local ns = dofile("tests/load.lua")
local Core, Themes = ns.Core, ns.Themes
local K, EV, CAST = Core.K, Core.EV, Core.CAST

local passed, failed = 0, 0
local function test(name, fn)
  local ok, err = pcall(fn)
  if ok then passed = passed + 1; print("ok   " .. name)
  else failed = failed + 1; print("FAIL " .. name .. ": " .. tostring(err)) end
end

local looks = Themes.compileAll()
local STEP = 1 / 30
local CX, CY = 400, 300

-- A sim with one mob whose bar is centred at (CX, CY), half width W.
local function newSim(look, W, seed)
  local sim = Core.new(5000, 2, seed or 777)
  sim.fx = Themes.fx()
  sim:setIntensity(4)
  local e = sim:addEmitter(looks[look], Core.TIER_FULL)
  sim:setAnchor(e, CX, CY, 1, W or 55, (W or 55) * 5 / 55, true)
  -- only your target wears the full look (0.73.1); these tests are about
  -- the full look itself, so the plate keeps it
  sim.fixedTiers = true
  return sim, e
end
local function run(sim, e, ticks, each, after)
  for t = 1, ticks do
    if each then each(t) end
    sim:tick(STEP)
    if after then after(t) end
    sim:clearChanged()
  end
end
local function slot(e, l) return (e - 1) * Core.MAX_LAYERS + l end
-- where a glyph is, in the bar's own units
local function localPos(sim, i, e)
  local x, y = sim.pSentX[i], sim.pSentY[i]
  if sim.pWorld[i] then
    local k = sim.eKW[e]
    x, y = (x - sim.eCX[e]) / k, (y - sim.eCY[e]) / k
  end
  return x, y
end

-------------------------------------------------------------------------------
-- The looks
-------------------------------------------------------------------------------
test("every look compiles, and every figure fits its cell budget", function()
  -- 22 since 0.65 (mote and sigil were cut when the looks were reworked);
  -- 36 since 0.74, with a look for each beast family and one for totems;
  -- 54 since 0.75, with demons, humanoids, elementals, undead and dragonkin
  -- told apart by family, name and class
  assert(#Themes.ORDER == 54, "54 looks")
  for _, name in ipairs(Themes.ORDER) do
    local t = looks[name]
    assert(t and #t.layers > 0 and #t.layers <= 16, name)
    for _, L in ipairs(t.layers) do
      if L.type == "figure" then
        for _, f in ipairs(L.figures) do assert(f.n >= 1 and f.n <= Core.MAXC, name .. " figure too big") end
      end
    end
  end
end)

-- Asked in game (2026-12-12): "Faces got to go, they were too big and stupid
-- looking", "I don't want stupid and cartoony". Tooth, claw, talon, beak,
-- weapons and the elements stay.
test("no faces: no figure is a face, a skull, a head or a cartoon creature", function()
  for _, gone in ipairs({ "damned", "infernoface", "bigskull", "horned", "fireskull", "skull", "wraith",
    "wolf", "bear", "boar", "spider", "dropspider", "bat", "owl", "bird", "crab", "croc", "fish", "eyes",
    "butterfly", "cloud", "dragon", "banner", "eye", "totem", "flower", "crane" }) do
    assert(Themes.ART[gone] == nil, "figure " .. gone .. " is back")
  end
  for _, keep in ipairs({ "claw", "talon", "beak", "jaws", "fangs", "sword", "axe", "spear" }) do
    assert(Themes.ART[keep], "figure " .. keep .. " is missing")
  end
end)

test("no words: only figures, flames, tentacles and rain, and no word in any figure", function()
  local okTypes = { figure = true, flame = true, tendril = true, rain = true }
  for _, name in ipairs(Themes.ORDER) do
    for _, spec in ipairs(Themes.LOOKS[name].layers) do
      assert(okTypes[spec.type], name .. " has a " .. tostring(spec.type) .. " layer")
      assert(spec.words == nil and spec.text == nil, name .. " spells something")
    end
  end
  -- letters only ever stand for a shape: a row of the same letter (teeth: vvv, VVV)
  for art, def in pairs(Themes.ART) do
    for _, rows in ipairs(def.frames) do
      for _, line in ipairs(rows) do
        for run in line:gmatch("%a%a%a+") do
          local r = run:lower()
          assert(not r:find("[^" .. r:sub(1, 1) .. "]"), "figure " .. art .. " spells " .. run)
        end
      end
    end
  end
  -- and none of the old words is anywhere in a look
  for _, name in ipairs(Themes.ORDER) do
    local spec = Themes.LOOKS[name]
    for _, l in ipairs(spec.layers) do
      for _, k in ipairs({ "set", "pattern", "tipSet", "baseSet", "midSet" }) do
        local v = l[k]
        if type(v) == "string" then
          for _, w in ipairs({ "BZZZ", "SWARM", "HIVE", "BURN", "DOOM", "HELL", "DEEP", "DROWN", "SINK",
            "COLD", "STILL", "RIME", "ZAP", "VOLT", "BOOM", "NIL", "VOID", "NULL", "RIP", "DEAD", "HUSH" }) do
            assert(not v:upper():find(w, 1, true), name .. " spells " .. w)
          end
        end
      end
    end
  end
end)

test("each look is its own: no two share the same figures and palette", function()
  local sig = {}
  for _, name in ipairs(Themes.ORDER) do
    local spec = Themes.LOOKS[name]
    local parts = { spec.palette }
    for _, l in ipairs(spec.layers) do
      parts[#parts + 1] = l.type
      if l.figures then for _, f in ipairs(l.figures) do parts[#parts + 1] = f end end
    end
    local s = table.concat(parts, ",")
    assert(not sig[s], name .. " is the same as " .. tostring(sig[s]))
    sig[s] = name
    local hasShape = false
    for _, l in ipairs(spec.layers) do if l.type ~= "rain" then hasShape = true end end
    assert(hasShape, name .. " is only rain")
  end
end)

test("0.74: the picker reads IDs and any casing, family before type, and each beast family is its own", function()
  local P = Themes.pick
  -- by ID, where the name can't be read or is in another language
  assert(P(nil, nil, nil, 3) == "hellfire" and P(nil, nil, nil, 11) == "idol")
  assert(P(nil, nil, "Wildtier", 1) == "wild", "a German beast goes by its ID")
  assert(P(nil, nil, nil, 1, 5) == "boar" and P(nil, "Wildschwein", "Wildtier", 1, 5) == "boar")
  assert(P(nil, nil, nil, 8) == nil, "a critter by ID still gets nothing")
  -- an unknown ID falls through to the neutral look
  assert(P(nil, nil, nil, 99, 99) == "void")
  -- any casing
  assert(P(nil, "wind serpent", "beast") == "windserpent" and P(nil, "CORE HOUND", nil) == "corehound")
  assert(P(nil, nil, "critter") == nil and P(nil, nil, "TOTEM") == "idol")
  -- the family wins over the type, even one that gets nothing
  assert(P(nil, "Felhunter", "Demon") == "felfire" and P(nil, "Crab", "Critter") == "crab")
  -- every family a beast can be on Forever has a look of its own
  local seen = {}
  for _, fam in ipairs({ "Bat", "Bear", "Boar", "Carrion Bird", "Cat", "Crab", "Crocolisk", "Gorilla", "Hyena",
    "Owl", "Raptor", "Scorpid", "Spider", "Tallstrider", "Turtle", "Wind Serpent", "Wolf" }) do
    local l = P(nil, fam, "Beast")
    assert(l and Themes.LOOKS[l], fam .. " has no look")
    assert(not seen[l], fam .. " shares " .. l .. " with " .. tostring(seen[l]))
    seen[l] = fam
  end
  assert(P(nil, "Bird of Prey", "Beast") == "birdofprey")
  -- every family and type ID names something the picker knows
  for id, fam in pairs(Themes.FAMILY_BY_ID) do assert(Themes.BY_FAMILY[fam], "family " .. id) end
  for id, ct in pairs(Themes.TYPE_BY_ID) do
    assert(Themes.BY_CREATURE[ct] or Themes.NONE[ct], "type " .. id)
  end
  for fam, l in pairs(Themes.BY_FAMILY) do assert(Themes.LOOKS[l], fam) end
  for ct, l in pairs(Themes.BY_CREATURE) do assert(Themes.LOOKS[l], ct) end
end)

test("the look fits the mob: class, then beast family, then creature type", function()
  local P = Themes.pick
  -- the complaint: a coyote (a wolf-family beast) must not get a swarm
  assert(P(nil, "Wolf", "Beast") == "fang")
  assert(P(nil, nil, "Humanoid") == "warband")       -- an ogre
  assert(P(nil, "Felhunter", "Demon") == "felfire")
  assert(P(nil, nil, "Demon") == "hellfire")
  assert(P(nil, "Spider", "Beast") == "venom")
  assert(P(nil, "Bear", "Beast") == "brute")
  assert(P(nil, "Bat", "Beast") == "gale")
  assert(P(nil, nil, "Beast") == "wild")
  assert(P("MAGE", nil, "Humanoid") == "arcane")      -- a player's class wins over type
  assert(P(nil, nil, nil) == "void" and P(nil, nil, "Something new") == "void")
  -- critters and pets get nothing (0.65: their old look went with the creatures)
  assert(P(nil, nil, "Critter") == nil and P(nil, nil, "Wild Pet") == nil and P(nil, nil, "Non-combat Pet") == nil)
  -- totems have their own carved idol since 0.74 (they shared the giants' look)
  assert(P(nil, nil, "Totem") == "idol")
  -- every creature type gets a different look from the others that fight
  local seen = {}
  for _, ct in ipairs({ "Demon", "Undead", "Elemental", "Giant", "Dragonkin", "Mechanical",
    "Humanoid", "Aberration", "Beast" }) do
    local l = P(nil, nil, ct)
    assert(not seen[l], ct .. " shares " .. l .. " with " .. tostring(seen[l]))
    seen[l] = ct
  end
  -- every class has its own look apart from the two healers of light
  local cls = {}
  for c, l in pairs(Themes.BY_CLASS) do
    assert(looks[l], c)
    cls[l] = (cls[l] or 0) + 1
  end
  for l, n in pairs(cls) do assert(n == 1 or l == "radiant" or l == "fang" or l == "hellfire" or l == "felfire", l) end
  for _, t in ipairs({ Themes.BY_CREATURE, Themes.BY_FAMILY }) do
    for k, l in pairs(t) do assert(looks[l], k .. " maps to missing look " .. l) end
  end
end)

test("within a type, the mob's name and class pick its look (0.75)", function()
  local P = Themes.pick
  -- elementals by element
  assert(P(nil, nil, "Elemental", nil, nil, "Rumbling Exile") == "rubble")
  assert(P(nil, nil, "Elemental", nil, nil, "Stone Fury") == "rubble")
  assert(P(nil, nil, "Elemental", nil, nil, "Searing Infernal") == "blaze")     -- not "sea"
  assert(P(nil, nil, "Elemental", nil, nil, "Lava Spawn") == "blaze")
  assert(P(nil, nil, "Elemental", nil, nil, "Water Elemental") == "surge")
  assert(P(nil, nil, "Elemental", nil, nil, "Tidal Lord") == "surge")
  assert(P(nil, nil, "Elemental", nil, nil, "Ice Revenant") == "rime")
  assert(P(nil, nil, "Elemental", nil, nil, "Dust Devil") == "tempest")
  assert(P(nil, nil, "Elemental", nil, nil, "Thundering Exile") == "tempest")
  assert(P(nil, nil, "Elemental", nil, nil, "Gyth") == "tempest")             -- no clue: the type's
  -- the undead by kind, and by class
  assert(P(nil, nil, "Undead", nil, nil, "Rotting Dead") == "ghoul")
  assert(P(nil, nil, "Undead", nil, nil, "Plague Monstrosity") == "ghoul")
  assert(P(nil, nil, "Undead", nil, nil, "Wailing Banshee") == "specter")
  assert(P(nil, nil, "Undead", nil, nil, "Haunted Servitor") == "specter")
  assert(P(nil, nil, "Undead", nil, nil, "Skeletal Acolyte", "MAGE") == "necro")
  assert(P(nil, nil, "Undead", nil, nil, "Lich Kel'Thuzad") == "necro")
  assert(P(nil, nil, "Undead", nil, nil, "Skeletal Warrior", "WARRIOR") == "bone")
  assert(P(nil, nil, "Undead", nil, nil, "Skeleton") == "bone")
  -- demons by family (ID or name), then by name
  assert(P(nil, nil, "Demon", nil, 23) == "imp" and P(nil, "Imp", "Demon") == "imp")
  assert(P(nil, nil, "Demon", nil, 16) == "voidwalker" and P(nil, nil, "Demon", nil, 17) == "succubus")
  assert(P(nil, nil, "Demon", nil, 19) == "doomguard")
  assert(P(nil, nil, "Demon", nil, nil, "Burning Imp") == "imp")
  assert(P(nil, nil, "Demon", nil, nil, "Impsy") == "hellfire")                -- whole words only
  assert(P(nil, nil, "Demon", nil, nil, "Infernal Sentry") == "doomguard")
  assert(P(nil, nil, "Demon", nil, nil, "Felhound") == "hellfire")
  -- humanoids by race, then by class; warriors keep the warband
  assert(P(nil, nil, "Humanoid", nil, nil, "Murloc Tidehunter") == "murloc")
  assert(P(nil, nil, "Humanoid", nil, nil, "Witchwing Slayer") == "harpy")
  assert(P(nil, nil, "Humanoid", nil, nil, "Razormane Hunter") == "quilboar")
  assert(P(nil, nil, "Humanoid", nil, nil, "Death's Head Acolyte") == "quilboar")
  assert(P(nil, nil, "Humanoid", nil, nil, "Scarlet Chaplain", "PALADIN") == "zealot")
  assert(P(nil, nil, "Humanoid", nil, nil, "Defias Pillager", "MAGE") == "conjurer")
  assert(P(nil, nil, "Humanoid", nil, nil, "Defias Footpad", "ROGUE") == "cutthroat")
  assert(P(nil, nil, "Humanoid", nil, nil, "Defias Thug", "WARRIOR") == "warband")
  assert(P(nil, nil, "Humanoid", nil, nil, "Murloc Oracle", "MAGE") == "murloc")   -- race before class
  -- dragonkin: whelps and dragonspawn; the rest keep their wyrmfire
  assert(P(nil, nil, "Dragonkin", nil, nil, "Black Whelp") == "whelp")
  assert(P(nil, nil, "Dragonkin", nil, nil, "Blackwing Legionnaire") == "drakonid")
  assert(P(nil, nil, "Dragonkin", nil, nil, "Onyxia") == "wyrmfire")
  -- by ID on another client's type name too
  assert(P(nil, nil, "Elementar", 4, nil, "Fire Elemental") == "blaze")
  -- a player's class still wins, and a player's name never decides
  assert(P("WARRIOR", nil, "Humanoid", nil, nil, "Murlocfan") == "steel")
  -- the beasts are as they were, whatever their names
  assert(P(nil, "Wolf", "Beast", nil, nil, "Ghostpaw Runner") == "fang")
  -- an unreadable name or class changes nothing
  assert(P(nil, nil, "Elemental", nil, nil, nil, nil) == "tempest")
  assert(P(nil, nil, "Humanoid", nil, nil, "", nil) == "warband")
  -- every rule names a real look, and every look is reachable from a mob
  local reach = {}
  for _, t in ipairs({ Themes.BY_CREATURE, Themes.BY_FAMILY, Themes.BY_CLASS }) do
    for _, l in pairs(t) do reach[l] = true end
  end
  for ct, rules in pairs(Themes.BY_NAME) do
    assert(Themes.BY_CREATURE[ct], ct)
    for _, r in ipairs(rules) do assert(looks[r[1]], r[1]); reach[r[1]] = true end
  end
  for ct, t in pairs(Themes.BY_NPC_CLASS) do
    for _, l in pairs(t) do assert(looks[l], l); reach[l] = true end
  end
  for _, l in ipairs(Themes.ORDER) do assert(reach[l], l .. " is never picked") end
  -- which types read the name
  assert(Themes.namedType("Elemental") and Themes.namedType(nil, 6) and not Themes.namedType("Beast"))
  assert(not Themes.namedType("Giant") and not Themes.namedType(nil, nil))
end)

-------------------------------------------------------------------------------
-- On the bar, sized to it, behind the text
-------------------------------------------------------------------------------
test("everything comes out of the bar: figures root on it, wings sit on its ends", function()
  for _, name in ipairs(Themes.ORDER) do
    local sim, e = newSim(name, 55)
    local W = 55
    run(sim, e, 150, function()
      for n = 1, sim.maxInst do
        if sim.iAlive[n] and sim.iAge[n] <= STEP + 1e-6 then
          local L = looks[name].byLayer[sim.iLayer[n]]
          local figW = (L.type == "figure") and sim.iFig[n].w * sim.iScale[n] * 0.56 or 0
          local limit = W * 1.02
          if L.motion == "crawl" or L.motion == "flash" or L.motion == "attach" then
            limit = W + figW * 0.6 + L.reach * sim.eG[e] * 0.12 + 2 * sim.eG[e] + 1
          elseif L.motion == "orbit" then
            limit = L.radius * sim.eG[e] * 1.16
          end
          assert(math.abs(sim.iX[n]) <= limit, string.format("%s: a %s (%s) starts %.0f from the centre (bar half %d)",
            name, L.type, tostring(L.motion), sim.iX[n], W))
        end
      end
    end)
  end
end)

test("free glyphs are born on the bar or on what came out of it", function()
  for _, name in ipairs(Themes.ORDER) do
    local sim, e = newSim(name, 55)
    run(sim, e, 120, function()
      for i = 1, sim.cap do
        if sim.pAlive[i] and sim.dNew[i] and sim.pKind[i] == K.HEAD then
          local x, y = localPos(sim, i, e)
          local dx, dy = math.max(0, math.abs(x) - 55), math.max(0, math.abs(y) - 5)
          assert(dx * dx + dy * dy < 30 * 30, name .. ": rain starts off the bar")
        end
      end
    end)
  end
end)

test("size: the effect scales with the bar and stays within a few bar widths", function()
  for _, name in ipairs(Themes.ORDER) do
    local far = {}
    for k, W in ipairs({ 30, 110 }) do
      local sim, e = newSim(name, W)
      local worst, ds = 0, {}
      -- (a long look: with the thinner full look of 0.73.1 there are fewer
      -- pieces at any one moment, so a short look is mostly chance)
      run(sim, e, 400, function(t)
        if t > 90 and t % 5 == 0 then
          for i = 1, sim.cap do
            -- (rings round the bar are left out: they must also clear the
            -- name, which is text and the same size on every bar; the orbit
            -- test holds them to that)
            local ring = sim.pKind[i] == K.CELL and sim.pInst[i] > 0
              and sim.eTheme[e].byLayer[sim.pLayer[i]].motion == "orbit"
            if sim.pAlive[i] and sim.pVis[i] and sim.pA[i] > 0.05 and not ring then
              local x, y = localPos(sim, i, e)
              -- (figures climb clear of the name, which is text and the same
              -- size on every bar, so above the bar it counts from the name's top)
              local h = W * 5 / 55
              local top = y > h and (h + Core.NAME_ROOM) or h
              local dx = math.max(0, math.abs(x) - W)
              local dy = y > 0 and math.max(0, y - top) or math.max(0, -y - h)
              local d = math.sqrt(dx * dx + dy * dy) / W
              ds[#ds + 1] = d
              if d > worst then worst = d end
            end
          end
        end
      end)
      table.sort(ds)
      local p95 = ds[math.floor(#ds * 0.95)]
      assert(worst < 4.5, string.format("%s reaches %.1f bar half-widths out", name, worst))
      assert(p95 < 2.4, string.format("%s: most of it reaches %.1f half-widths out", name, p95))
      far[k] = p95
    end
    assert(math.abs(far[1] - far[2]) < 0.25, name .. " doesn't scale with the bar")
  end
end)

test("reach setting is capped", function()
  local sim, e = newSim("hellfire", 55)
  -- (0.25 to 3 since the size slider: asked for a wide range, 2026-12-12)
  sim:setReach(e, 50); assert(sim.eReach[e] == 3)
  sim:setReach(e, 0); assert(sim.eReach[e] == 0.25)
  sim:setReach(e, 0 / 0); assert(sim.eReach[e] == 0.25)
  sim:setAnchor(e, CX, CY, 1, 5000, 5000, true)
  assert(sim.eW[e] < 400 and sim.eH[e] < 60, "a silly bar size is ignored")
end)

test("far zoom: the view factor draws everything bigger, still out of the bar", function()
  local sim, e = newSim("hellfire", 55)
  sim:setView(e, 0); assert(sim.eView[e] == 1)
  sim:setView(e, 10); assert(sim.eView[e] == 4)
  sim:setView(e, 0 / 0); assert(sim.eView[e] == 1, "NaN counts as 1")
  sim:setView(e, 2); sim:setReach(e, 1)
  assert(math.abs(sim.eG[e] - 2) < 1e-9, "size setting and view multiply")
  local VIEW = 2.2
  for _, name in ipairs(Themes.ORDER) do
    local med = {}
    for k, v in ipairs({ 1, VIEW }) do
      local sim2, e2 = newSim(name, 55, 4242)
      sim2:setView(e2, v)
      local sizes = {}
      run(sim2, e2, 120, function(t)
        for i = 1, sim2.cap do
          if sim2.pAlive[i] and sim2.dNew[i] then
            if t > 60 and sim2.pKind[i] == K.CELL then sizes[#sizes + 1] = sim2.pSentS[i] end
            if sim2.pKind[i] == K.HEAD then
              local x, y = localPos(sim2, i, e2)
              local dx, dy = math.max(0, math.abs(x) - 55), math.max(0, math.abs(y) - 5)
              assert(dx * dx + dy * dy < (30 * v) ^ 2, name .. ": rain starts off the bar when zoomed out")
            end
          end
        end
        for n = 1, sim2.maxInst do
          if sim2.iAlive[n] and sim2.iAge[n] <= STEP + 1e-6 then
            local L = looks[name].byLayer[sim2.iLayer[n]]
            local figW = (L.type == "figure") and sim2.iFig[n].w * sim2.iScale[n] * 0.56 or 0
            local limit = 55 * 1.02
            if L.motion == "crawl" or L.motion == "flash" or L.motion == "attach" then
              limit = 55 + figW * 0.6 + L.reach * sim2.eG[e2] * 0.12 + 2 * sim2.eG[e2] + 1
            elseif L.motion == "orbit" then
              limit = L.radius * sim2.eG[e2] * 1.16
            end
            assert(math.abs(sim2.iX[n]) <= limit, name .. ": a figure starts off the bar when zoomed out")
          end
        end
      end)
      table.sort(sizes)
      med[k] = sizes[math.floor(#sizes / 2) + 1] or 0
    end
    if med[1] > 0 then
      local r = med[2] / med[1]
      assert(r > VIEW * 0.75 and r < VIEW * 1.3,
        string.format("%s: figure glyphs grow x%.2f for view x%.1f", name, r, VIEW))
    end
  end
end)

test("far zoom: big glyphs still stay off the name and numbers", function()
  for _, name in ipairs(Themes.ORDER) do
    local sim, e = newSim(name, 40)
    sim:setView(e, 2.4)
    run(sim, e, 150, function(t)
      sim:setSignals(e, 1, 1, 1, 1, 0, 1, 3, 1, 1, 0, 1, 1, 1)
      if t == 40 then sim:setCast(e, CAST.LETHAL) end
      if t == 80 then sim:event(e, EV.CAST_DONE) end
      if t % 15 == 0 then sim:event(e, EV.HIT) end
      for i = 1, sim.cap do
        if sim.pAlive[i] and sim.pVis[i] and sim.pA[i] > Core.CLEAR_ALPHA + 0.001 then
          local x, y = localPos(sim, i, e)
          local half = sim.pSentS[i] / (sim.pWorld[i] and sim.eKW[e] or 1) * 0.5
          -- the glyph's own box must not reach the name (just above the bar)
          -- or the health numbers (on the bar); a glyph's ink is the middle half of its cell
          local W, H = sim.eW[e], sim.eH[e]
          local over = math.abs(x) - half * 0.5 < W + 3 and y + half * 0.5 > -H - 3 and y - half * 0.5 < H + Core.NAME_ROOM
          assert(not over, string.format("%s: a bright %.0f px glyph over the text at %.0f, %.0f", name, half * 2, x, y))
        end
      end
    end)
  end
end)

test("nothing is bright over the bar or the name, in any look, whatever is going on", function()
  for _, name in ipairs(Themes.ORDER) do
    local sim, e = newSim(name, 55)
    run(sim, e, 180, function(t)
      sim:setSignals(e, 1, 1, 1, 1, t > 90 and 1 or 0, 1, 3, 1, 1, 0, 1, 1, 1)
      if t == 40 then sim:setCast(e, CAST.LETHAL) end
      if t == 80 then sim:event(e, EV.CAST_DONE) end
      if t % 15 == 0 then sim:event(e, EV.HIT) end
      for i = 1, sim.cap do
        if sim.pAlive[i] and sim.pVis[i] and sim.pA[i] > Core.CLEAR_ALPHA + 0.001 then
          assert(not Core.inClearZone(sim, i, e), name .. ": a bright glyph over the bar or name")
        end
      end
    end)
  end
end)

test("draw order follows depth: behind the bar is drawn under what's in front", function()
  local sim, e = newSim("hellfire", 55)
  local seenLow, seenHigh = false, false
  -- the thinned look (0.73.1) has fewer figures out at once, so look over
  -- the whole run, not one moment
  run(sim, e, 240, nil, function(t)
    if t < 60 then return end
    for i = 1, sim.cap do
      if sim.pAlive[i] and sim.pKind[i] == K.CELL then
        local l = sim.pLevel[i]
        assert(l >= -8 and l <= 7)
        if l < 0 then seenLow = true else seenHigh = true end
      end
    end
  end)
  assert(seenLow and seenHigh, "figures both behind and in front of the bar")
end)

-------------------------------------------------------------------------------
-- Every signal does something you can see, and they stack
-------------------------------------------------------------------------------
local function withSignals(look, sig, ticks)
  local sim, e = newSim(look, 55)
  run(sim, e, ticks or 60, function() sim:setSignals(e, sig.target or 0, sig.onYou or 0, sig.onPet or 0,
    sig.healer or 0, sig.oom or 0, sig.nemesis or 0, sig.team or 0, sig.loose or 0, sig.quest or 0,
    sig.tapped or 0, sig.kick or 0, sig.combat or 0, sig.rare or 0) end)
  return sim, e
end
local function meanColor(sim, e, l)
  local r, g, b, n = 0, 0, 0, 0
  for i = 1, sim.cap do
    if sim.pAlive[i] and sim.pEm[i] == e and (not l or sim.pLayer[i] == l) and sim.pR[i] >= 0 then
      r, g, b, n = r + sim.pR[i], g + sim.pG[i], b + sim.pB[i], n + 1
    end
  end
  return r / n, g / n, b / n, n
end

test("your target: a four-corner reticle", function()
  local sim, e = withSignals("fang", { target = 1 })
  assert(sim.eCount[slot(e, 18)] == 4)
  local sim0, e0 = withSignals("fang", {})
  assert(sim0.eCount[slot(e0, 18)] == 0)
end)

-- 0.70.1 (asked in game: the white-to-red dots streaming out of the plate
-- over the mob "all need to go"): no rain streams at you, at your pet or off
-- to the side. The call-outs show it instead (tested below).
local function streams(sim, e)
  local n = 0
  for i = 1, sim.cap do
    if sim.pAlive[i] and sim.pEm[i] == e and sim.pLayer[i] >= 17 and sim.pLayer[i] <= 24
      and (sim.pKind[i] == K.HEAD or sim.pKind[i] == K.TRAIL) then n = n + 1 end
  end
  return n
end

test("on you: the whole effect flushes red, and no streams fire out of the bar", function()
  local sim, e = withSignals("fang", { onYou = 1 }, 120)
  assert(sim.eTintA[e] > 0.1, "no red")
  assert(streams(sim, e) == 0, "streams fired at you")
end)

test("on your pet, or loose on someone else: no streams off to the side", function()
  local a, ea = withSignals("fang", { onPet = 1 }, 120)
  local b, eb = withSignals("fang", { loose = 1 }, 120)
  assert(streams(a, ea) == 0 and streams(b, eb) == 0, "streams off the side")
end)

test("enemy healer: crosses rising; out of mana they go grey and thin out", function()
  local sim, e = withSignals("warband", { healer = 1 }, 90)
  local simO, eO = withSignals("warband", { healer = 1, oom = 1 }, 90)
  local _, g1, _, n1 = meanColor(sim, e, 20)
  local _, g2, _, n2 = meanColor(simO, eO, 20)
  assert(n1 > 0 and n2 > 0 and n2 < n1, "fewer when out of mana")
  assert(g1 > g2 + 0.1, "green, then grey")
end)

test("team on it: one stream per ally converging on the bar", function()
  local one = withSignals("warband", { team = 1 }, 120)
  local three = withSignals("warband", { team = 3 }, 120)
  assert(three.eCount[slot(1, 21)] > one.eCount[slot(1, 21)])
end)

test("quest mob gold glints, rare silver glints", function()
  local q, e = withSignals("wild", { quest = 1 }, 60)
  local r, e2 = withSignals("wild", { rare = 1 }, 60)
  local qr, qg, qb = meanColor(q, e, 22)
  local rr, rg, rb = meanColor(r, e2, 22)
  assert(qb < rb - 0.1, "gold vs silver")
end)

test("tapped by someone else: the colour drains out", function()
  local sim, e = withSignals("hellfire", { tapped = 1 }, 90)
  local sim0, e0 = withSignals("hellfire", {}, 90)
  local function sat(s, em)
    local tot, n = 0, 0
    for i = 1, s.cap do
      if s.pAlive[i] and s.pEm[i] == em and s.pR[i] >= 0 then
        local mx = math.max(s.pR[i], s.pG[i], s.pB[i]); local mn = math.min(s.pR[i], s.pG[i], s.pB[i])
        tot, n = tot + (mx - mn), n + 1
      end
    end
    return tot / n
  end
  assert(sat(sim, e) < sat(sim0, e0) * 0.6)
end)

test("nemesis: an uneven heartbeat throws crimson rings", function()
  local sim, e = newSim("steel", 55)
  local rings = 0
  run(sim, e, 120, function() sim:setSignals(e, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0) end, function()
    if sim.eSquash[e] > 0.45 then rings = rings + 1 end
  end)
  assert(sim.eTintA[e] > 0.1, "no crimson")
  assert(rings > 0, "no heartbeat")
end)

test("casts: gathered in from all round, each kind in its own colour", function()
  local cols = {}
  for _, kind in ipairs({ CAST.PLAIN, CAST.CC, CAST.HEAL, CAST.LETHAL, CAST.SHIELDED }) do
    local sim, e = newSim("arcane", 55)
    sim:setCast(e, kind)
    run(sim, e, 40)
    local r, g, b, n = meanColor(sim, e, 17)
    assert(n > 0 and sim.eCount[slot(e, 19)] > 0, "charge and current")
    for _, c in ipairs(cols) do
      assert(math.abs(c[1] - r) + math.abs(c[2] - g) + math.abs(c[3] - b) > 0.12, "two cast kinds look alike")
    end
    cols[#cols + 1] = { r, g, b }
  end
end)

test("cast lands: blast out of the outline; kicked: it drops dead and the figures recoil", function()
  local sim, e = newSim("arcane", 55)
  sim:setCast(e, CAST.LETHAL); run(sim, e, 30)
  local before = sim.used
  sim:event(e, EV.CAST_DONE)
  assert(sim.used > before + 10 and sim.eEnergy[e] == 2 and sim.eCastKind[e] == 0)
  sim:setCast(e, CAST.CC); run(sim, e, 20)
  sim:event(e, EV.CAST_BROKEN)
  assert(sim.eRecoil[e] == 1 and sim.tCast[e] == 0)
end)

test("kick ready: the reticle flashes", function()
  local sim, e = newSim("fang", 55)
  local cols = {}
  run(sim, e, 60, function() sim:setSignals(e, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0) end, function(t)
    if t > 30 then
      for i = 1, sim.cap do
        if sim.pAlive[i] and sim.pKind[i] == K.BRACKET then cols[math.floor(sim.pR[i] * 10 + sim.pG[i] * 100)] = true end
      end
    end
  end)
  local n = 0
  for _ in pairs(cols) do n = n + 1 end
  assert(n >= 2, "the reticle doesn't flash")
end)

test("hit: chips fly and every figure flinches", function()
  local sim, e = newSim("brute", 55)
  run(sim, e, 30)
  local before = sim.used
  sim:event(e, EV.HIT)
  assert(sim.eShake[e] == 1 and sim.used > before)
end)

test("combat: a shock ring and everything burns faster", function()
  -- (measured once the shock ring has played: since 0.73.1 the look hands
  -- the plate to the one call-out on it, and only comes back after)
  local function burn(sig)
    local sim, e = withSignals("hellfire", sig, 120)
    local sum = 0
    run(sim, e, 120, function() sim:setSignals(e, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, sig.combat or 0, 0) end,
      function() sum = sum + sim.used end)
    return sum
  end
  assert(burn({ combat = 1 }) > burn({}) * 1.1)
end)

test("closing on you: figures come further forward", function()
  local function meanZ(trend)
    local sim, e = newSim("bone", 55)
    sim:setTrend(e, trend)
    local z, n = 0, 0
    run(sim, e, 150, function()
      for k = 1, sim.maxInst do
        if sim.iAlive[k] and sim.iAge[k] <= STEP + 1e-6 then z, n = z + sim.iZ[k], n + 1 end
      end
    end)
    return z / n
  end
  assert(meanZ(1) > meanZ(-1) + 0.2)
end)

test("signals stack: all of them at once show all of them", function()
  local sim, e = withSignals("tempest", { target = 1, onYou = 1, healer = 1, team = 2, quest = 1,
    nemesis = 1, loose = 1 }, 90)
  -- (23 and 24, the streams, went in 0.70.1)
  for _, l in ipairs({ 18, 20, 21, 22 }) do assert(sim.eCount[slot(e, l)] > 0, "layer " .. l) end
end)

-------------------------------------------------------------------------------
-- Movement: the wake, inertia, lean and impact
-------------------------------------------------------------------------------
test("moving: footprints stay where they fell, the figures lean, a hard stop squashes", function()
  local sim, e = newSim("fang", 55)
  local x = CX
  local leaned, prints = 0, {}
  local squash = 0
  run(sim, e, 120, function(t)
    if t > 20 and t < 70 then x = x + 6 end   -- a dash, then a dead stop
    sim:setAnchor(e, x, CY, 1, 55, 5, true)
  end, function(t)
    if math.abs(sim.eLX[e]) > leaned then leaned = math.abs(sim.eLX[e]) end
    for i = 1, sim.cap do
      if sim.dNew[i] or not sim.pAlive[i] then prints[i] = nil end
      if sim.pAlive[i] and sim.pKind[i] == K.TRAIL and sim.pWorld[i] and sim.pLayer[i] == Core.SIGNAL_LAYER_LAST - 2 then
        prints[i] = prints[i] or sim.pSentX[i]
        assert(math.abs(prints[i] - sim.pSentX[i]) < 0.01, "a footprint moved")
      end
    end
    if t >= 70 and t < 80 and sim.eSquash[e] > squash then squash = sim.eSquash[e] end
  end)
  assert(squash > 0.3, "no impact on the hard stop")
  assert(leaned > 2, "no lean")
  assert(next(prints), "no footprints")
end)

test("turning the camera slides every plate together: that is not the mobs moving", function()
  local sim = Core.new(5000, 4, 5)
  sim.fx = Themes.fx(); sim:setIntensity(4)
  local es = {}
  for k = 1, 4 do es[k] = sim:addEmitter(looks.fang, Core.TIER_FULL) end
  local pan = 0
  local squash, lean = 0, 0
  for t = 1, 120 do
    if t > 20 and t < 70 then pan = pan + 8 end
    for k = 1, 4 do sim:setAnchor(es[k], 200 * k + pan, 300, 1, 55, 5, true) end
    sim:tick(STEP)
    for k = 1, 4 do
      if sim.eSquash[es[k]] > squash then squash = sim.eSquash[es[k]] end
      if math.abs(sim.eLX[es[k]]) > lean then lean = math.abs(sim.eLX[es[k]]) end
    end
    sim:clearChanged()
  end
  assert(squash < 0.05 and lean < 0.5, "a camera turn was taken for the mobs running")
end)

-------------------------------------------------------------------------------
-- Machinery
-------------------------------------------------------------------------------
test("a tick allocates nothing once warm", function()
  local sim, e = newSim("hellfire", 55)
  local x = CX
  local function tick(t)
    x = CX + 80 * math.sin(t / 20)
    sim:setAnchor(e, x, CY, 1, 55, 5, true)
    sim:setSignals(e, 1, 1, 0, 1, 0, 1, 2, 0, 1, 0, 1, 1, 0)
    if t % 30 == 0 then sim:event(e, EV.HIT) end
    if t % 90 == 0 then sim:setCast(e, CAST.LETHAL) end
    if t % 90 == 60 then sim:event(e, EV.CAST_DONE) end
  end
  run(sim, e, 600, tick)
  -- No full collect first: a collect shrinks Lua's own call stack, and the
  -- next deep call (a shape being made) regrows it. That's the collector,
  -- not the tick. Stopping the collector is enough: from here on the count
  -- only grows by what the ticks allocate.
  collectgarbage("stop")
  local before = collectgarbage("count")
  run(sim, e, 600, tick)
  local grew = collectgarbage("count") - before
  collectgarbage("restart")
  assert(grew < 1, string.format("allocated %.2f KB over 600 ticks", grew))
end)

test("release lets it come apart, then frees everything; removeNow clears at once", function()
  local sim, e = newSim("bone", 55)
  run(sim, e, 60)
  sim:release(e, true)
  run(sim, e, 200)
  assert(not sim:emitterAlive(e) and sim.used == 0 and sim.instUsed == 0)
  local sim2, e2 = newSim("bone", 55)
  run(sim2, e2, 60)
  sim2:removeNow(e2)
  assert(sim2.used == 0 and sim2.instUsed == 0)
end)

test("same seed, same result", function()
  local a, ea = newSim("venom", 55, 99)
  local b, eb = newSim("venom", 55, 99)
  run(a, ea, 90); run(b, eb, 90)
  for i = 1, a.cap do assert(a.pAlive[i] == b.pAlive[i] and a.pSentX[i] == b.pSentX[i]) end
end)

test("trail glyphs fade through the 8-step table and never move", function()
  local sim, e = newSim("rime", 55)
  local x0 = {}
  run(sim, e, 120, nil, function()
    for i = 1, sim.cap do
      if sim.dNew[i] then x0[i] = nil end
      if sim.pAlive[i] and sim.pKind[i] == K.TRAIL then
        if x0[i] then assert(x0[i] == sim.pSentX[i]) else x0[i] = sim.pSentX[i] end
      else x0[i] = nil end
    end
  end)
end)

test("clock: fixed steps, at most 4 catch-up, reset after a 250 ms gap", function()
  local c = Core.newClock(STEP)
  assert(Core.clockAdvance(c, STEP * 2.5) == 2)
  assert(Core.clockAdvance(c, STEP * 6) == 4)
  assert(Core.clockAdvance(c, 0.3) == 1)
end)

test("intensity 4 is the default and the most", function()
  local sim = Core.new(100, 1, 1)
  sim:setIntensity(99)
  assert(sim.mult == Core.INTENSITY[4].mult)
  sim:setIntensity(1)
  assert(sim.mult < Core.INTENSITY[4].mult)
end)

-------------------------------------------------------------------------------
-- Settings: every knob does what its name says, and the defaults are the look
-------------------------------------------------------------------------------
local floor = math.floor
local function withParam(look, key, v, ticks, each, seed)
  local sim, e = newSim(look, 55, seed)
  if key then assert(sim:setParam(key, v), key) end
  run(sim, e, ticks or 90, each and function(t) each(sim, e, t) end)
  return sim, e
end
local function count(sim, e, pred)
  local n = 0
  for i = 1, sim.cap do
    if sim.pAlive[i] and sim.pEm[i] == e and (not pred or pred(i)) then n = n + 1 end
  end
  return n
end
local function figures(sim, e)
  local n = 0
  for k = 1, #sim.iAlive do
    if sim.iAlive[k] and sim.iEm[k] == e and sim.iType[k] == Core.I.FIG then n = n + 1 end
  end
  return n
end
local function meanAlpha(sim, e)
  local a, n = 0, 0
  for i = 1, sim.cap do
    if sim.pAlive[i] and sim.pEm[i] == e and sim.pA[i] > 0 then a, n = a + sim.pA[i], n + 1 end
  end
  return n > 0 and a / n or 0
end
local function allSignals(sim, e) sim:setSignals(e, 1, 1, 1, 1, 0, 1, 3, 1, 1, 0, 1, 1, 1) end

test("settings: every knob has a default inside its range, and values are clamped", function()
  local sim = Core.new(100, 1, 1)
  local n = 0
  for key, p in pairs(Core.PARAMS) do
    n = n + 1
    assert(p[2] <= p[1] and p[1] <= p[3], key .. " default outside its range")
    assert(sim:getParam(key) == p[1], key .. " doesn't start at its default")
    assert(sim:setParam(key, 1e9) == p[3] and sim:getParam(key) == p[3], key .. " not capped")
    assert(sim:setParam(key, -1e9) == p[2] and sim:getParam(key) == p[2], key .. " not floored")
    assert(sim:setParam(key, 0 / 0) == nil and sim:getParam(key) == p[2], key .. " took NaN")
    assert(sim:setParam(key, "2") == nil, key .. " took a string")
  end
  assert(n == 13, "13 knobs")
  assert(sim:setParam("nope", 1) == nil and sim:getParam("nope") == nil)
  assert(Core.PARAMS.textDim[1] == Core.CLEAR_ALPHA)
end)

test("settings at their defaults draw exactly what no settings draw", function()
  local function trace(set)
    local sim, e = newSim("hellfire", 55, 31)
    if set then for key, p in pairs(Core.PARAMS) do sim:setParam(key, p[1]) end end
    local h = 0
    run(sim, e, 150, function(t)
      allSignals(sim, e)
      sim:setAnchor(e, CX + (t < 80 and t * 6 or 480), CY, 1, 55, 5, true)
      if t == 40 then sim:event(e, EV.HIT) end
    end, function()
      for i = 1, sim.cap do
        if sim.pAlive[i] then h = (h * 31 + floor(sim.pSentX[i] * 16) + floor(sim.pA[i] * 255) + floor(sim.pR[i] * 255)) % 2147483629 end
      end
    end)
    return h
  end
  assert(trace(false) == trace(true))
end)

test("density: more of everything, less of everything", function()
  local lo = count(withParam("hellfire", "density", 0.25, 120))
  local mid = count(withParam("hellfire", nil, nil, 120))
  local hi = count(withParam("hellfire", "density", 3, 120))
  assert(lo < mid * 0.6, "0.25 should be well under: " .. lo .. " vs " .. mid)
  assert(hi > mid * 1.3, "3 should be well over: " .. hi .. " vs " .. mid)
end)

test("figures: 0 means none climb out, 3 means more do", function()
  for _, look in ipairs({ "hellfire", "fang", "rime", "warband" }) do
    local seen0, seen1, seen3 = 0, 0, 0
    withParam(look, "figures", 0, 150, function(sim, e) seen0 = seen0 + figures(sim, e) end)
    withParam(look, nil, nil, 150, function(sim, e) seen1 = seen1 + figures(sim, e) end)
    withParam(look, "figures", 3, 150, function(sim, e) seen3 = seen3 + figures(sim, e) end)
    assert(seen0 == 0, look .. ": figures with figures at 0")
    assert(seen1 > 0 and seen3 > seen1, look .. ": " .. seen1 .. " then " .. seen3)
  end
end)

test("speed: things grow up faster or slower, the bar's own lean doesn't change", function()
  local function age(v)
    local sim, e = newSim("hellfire", 55)
    sim:setParam("speed", v)
    local t0 = sim.eTime[e]
    run(sim, e, 60)
    return sim.eTime[e] - t0
  end
  assert(math.abs(age(0.25) - 0.5) < 1e-6 and math.abs(age(1) - 2) < 1e-6 and math.abs(age(3) - 6) < 1e-6)
  -- moving the bar: the lag spring sees the same real speed whatever the setting
  local function lean(v)
    local sim, e = withParam("hellfire", "speed", v, 20, function(sim, e, t)
      sim:setAnchor(e, CX + t * 10, CY, 1, 55, 5, true)
    end)
    return sim.eSpeed[e]
  end
  assert(math.abs(lean(0.25) - lean(3)) < 1e-6)
end)

test("depth: 0 is flat (no perspective, nothing dimmed for being behind), 2 is deeper", function()
  local sim = Core.new(100, 1, 1)
  sim:setParam("depth", 0)
  local x, y, s = Core.project(sim, 10, 5, -1.5)
  assert(x == 10 and y == 5 and s == 1)
  assert(Core.depthAlpha(sim, -1.8) == 1)
  local r, g, b = Core.coolDepth(sim, 1, 0.5, 0, -1.8)
  assert(r == 1 and g == 0.5 and b == 0)
  sim:setParam("depth", 1)
  local _, _, s1 = Core.project(sim, 10, 5, 1.5)
  local a1 = Core.depthAlpha(sim, -1)
  sim:setParam("depth", 2)
  local _, _, s2 = Core.project(sim, 10, 5, 1.5)
  assert(s2 > s1 and s1 > 1, "in front is bigger, deeper is more so")
  assert(Core.depthAlpha(sim, -1) < a1 and Core.depthAlpha(sim, -1.8) >= 0.15)
  local _, _, sFar = Core.project(sim, 10, 5, 1.6)
  assert(sFar <= 4 + 1e-9, "perspective never blows up")
end)

test("opacity lowers every glyph's alpha", function()
  local full = meanAlpha(withParam("hellfire", nil, nil, 90))
  local half = meanAlpha(withParam("hellfire", "opacity", 0.5, 90))
  assert(half < full * 0.65 and half > full * 0.35, half .. " vs " .. full)
end)

test("saturation 0 is grey, 2 is more vivid; brightness scales colour", function()
  local function spread(sim, e)
    local s, n = 0, 0
    for i = 1, sim.cap do
      if sim.pAlive[i] and sim.pEm[i] == e and sim.pR[i] >= 0 then
        local r, g, b = sim.pR[i], sim.pG[i], sim.pB[i]
        s, n = s + math.max(r, g, b) - math.min(r, g, b), n + 1
      end
    end
    return s / n
  end
  local grey = spread(withParam("hellfire", "saturation", 0, 90))
  local mid = spread(withParam("hellfire", nil, nil, 90))
  local vivid = spread(withParam("hellfire", "saturation", 2, 90))
  assert(grey < 0.03, "grey at 0: " .. grey)
  assert(vivid > mid, vivid .. " vs " .. mid)
  local dim = meanColor(withParam("felfire", "brightness", 0.5, 90))
  local norm = meanColor(withParam("felfire", nil, nil, 90))
  assert(dim < norm * 0.7, dim .. " vs " .. norm)
  local sim, e = withParam("felfire", "brightness", 2, 90)
  for i = 1, sim.cap do
    if sim.pAlive[i] then assert(sim.pR[i] <= 1 and sim.pG[i] <= 1 and sim.pB[i] <= 1) end
  end
end)

test("trails: longer or shorter rain trails", function()
  local function trailLife(v)
    local sim, e = withParam("rime", "trails", v, 120)
    local s, n = 0, 0
    -- over two seconds, not one tick: rain comes and goes
    for _ = 1, 60 do
      sim:tick(STEP)
      for i = 1, sim.cap do
        if sim.pAlive[i] and sim.pEm[i] == e and sim.pKind[i] == K.HEAD then s, n = s + sim.pTrail[i], n + 1 end
      end
    end
    return n > 0 and s / n or 0
  end
  local a, b, c = trailLife(0.25), trailLife(1), trailLife(3)
  assert(b > 0 and a < b and c > b, a .. " " .. b .. " " .. c)
end)

test("movement 0: no lean, no footprints, no impact when the mob stops", function()
  local function go(v)
    local maxLean, prints, squash = 0, 0, 0
    local sim, e = withParam("fang", "movement", v, 120, function(sim, e, t)
      local x = CX + (t < 60 and t * 14 or 840)
      sim:setAnchor(e, x, CY, 1, 55, 5, true)
      maxLean = math.max(maxLean, math.abs(sim.eLX[e]))
      squash = math.max(squash, sim.eSquash[e])
    end)
    return maxLean, squash, sim.eStride[e]
  end
  local l0, s0, st0 = go(0)
  local l1, s1 = go(1)
  local l3 = go(3)
  assert(l0 == 0 and s0 == 0 and st0 == 0, "still moved: " .. l0 .. " " .. s0 .. " " .. st0)
  assert(l1 > 0 and s1 > 0, "default leans and lands")
  assert(l3 > l1, "3 leans further")
end)

test("signals 0: the mob stops reacting (no tint, no hit chips, no cast pull)", function()
  local sim, e = withParam("hellfire", "signals", 0, 90, function(sim, e, t)
    allSignals(sim, e)
    sim:setCast(e, 1)
    if t == 30 then sim:event(e, EV.HIT) end
  end)
  assert(sim.eTintA[e] == 0, "tinted")
  local calm = count(withParam("hellfire", nil, nil, 90))
  assert(count(sim, e) <= calm * 1.15, "reacting anyway: " .. count(sim, e) .. " vs " .. calm)
  local busy = count(withParam("hellfire", nil, nil, 90, function(sim, e, t)
    allSignals(sim, e)
    sim:setCast(e, 1)
  end))
  local loud = count(withParam("hellfire", "signals", 3, 90, function(sim, e, t)
    allSignals(sim, e)
    sim:setCast(e, 1)
  end))
  assert(loud > busy, loud .. " vs " .. busy)
end)

test("textDim: glyphs over the name and numbers are kept to that alpha", function()
  for _, v in ipairs({ 0, 0.3 }) do
    local sim, e = withParam("hellfire", "textDim", v, 120, function(sim, e) allSignals(sim, e) end)
    for i = 1, sim.cap do
      if sim.pAlive[i] and sim.pEm[i] == e and sim.pA[i] > 0 and Core.inClearZone(sim, i, e) then
        assert(sim.pA[i] <= v + 0.013, "bright over the text: " .. sim.pA[i] .. " at " .. v)
      end
    end
  end
end)

test("settings changed while running take effect at once", function()
  local sim, e = newSim("hellfire", 55, 5)
  run(sim, e, 60)
  sim:setParam("opacity", 0.2)
  run(sim, e, 2)
  for i = 1, sim.cap do
    if sim.pAlive[i] and sim.pEm[i] == e then assert(sim.pA[i] <= 0.2 + 0.013) end
  end
  sim:setParam("density", 3)
  assert(sim.eQuota[e] == math.min(sim.limit, floor(Core.INTENSITY[4].quota * 3)))
  sim:setIntensity(1)
  assert(sim.eQuota[e] == floor(Core.INTENSITY[1].quota * 3), "intensity keeps the density setting")
end)

-------------------------------------------------------------------------------
-- v0.63: elegant composition, honest motion, real depth
-------------------------------------------------------------------------------
local function layerOf(sim, n) return sim.eTheme[sim.iEm[n]].byLayer[sim.iLayer[n]] end
local function cellsOf(sim, n)
  local out = {}
  local base = (n - 1) * Core.MAXC
  local fig = sim.iFig[n]
  for k = 1, fig.n do
    local i = sim.iCell[base + k]
    if sim.pAlive[i] and sim.pInst[i] == n then out[#out + 1] = i end
  end
  return out
end

test("a lone mob: your own strafing or turning isn't read as the mob moving", function()
  -- one plate slides across the screen (you strafe past a mob that stands still)
  local function slide(setup)
    local sim, e = newSim("fang", 55, 9)
    setup(sim, e)
    local x, squash, lean, prints = CX, 0, 0, 0
    run(sim, e, 120, function(t)
      if t > 20 and t < 70 then x = x + 6 end
      sim:setAnchor(e, x, CY, 1, 55, 5, true)
    end, function()
      if sim.eSquash[e] > squash then squash = sim.eSquash[e] end
      if math.abs(sim.eLX[e]) > lean then lean = math.abs(sim.eLX[e]) end
      for i = 1, sim.cap do
        if sim.dNew[i] and sim.pKind[i] == K.TRAIL and sim.pLayer[i] == Core.SIGNAL_LAYER_LAST - 2 then prints = prints + 1 end
      end
    end)
    return squash, lean, prints
  end
  -- you are moving and the mob's speed can't be read: fail closed
  local s, l, p = slide(function(sim) sim:setSelfStill(false) end)
  assert(s < 0.05 and l < 0.5 and p == 0, "your own motion moved a lone mob")
  -- you are moving, but the mob reads as standing still
  s, l, p = slide(function(sim, e) sim:setSelfStill(false); sim:setMobSpeed(e, 0) end)
  assert(s < 0.05 and l < 0.5 and p == 0, "a mob reading speed 0 still moved")
  -- the mob reads as running: trust what the screen shows
  s, l, p = slide(function(sim, e) sim:setSelfStill(false); sim:setMobSpeed(e, 7) end)
  assert(s > 0.3 and l > 2 and p > 0, "a running mob didn't move")
  -- you stand still: whatever moves on screen is the mob
  s, l, p = slide(function(sim) sim:setSelfStill(true) end)
  assert(s > 0.3 and l > 2 and p > 0, "a mob moving while you stand still didn't move")
end)

-- Figures that climb out of the bar do it clear of the name: under the name
-- they'd only be faded out (0.65: in game only their tips showed).
test("climbing figures reach clear of the name, never stuck in the faded zone", function()
  local nLooks = 0
  for _, name in ipairs(Themes.ORDER) do
    local has = false
    for _, L in ipairs(looks[name].layers) do
      if L.type == "figure" and (L.motion == "claw" or L.motion == "lunge") then has = true end
    end
    if has then
      nLooks = nLooks + 1
      local sim, e = newSim(name, 55, 2)
      local clear, faded = 0, 0
      run(sim, e, 240, function() sim:setSignals(e, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0); sim:setTrend(e, 1) end,
        function()
          for n = 1, sim.maxInst do
            local L = sim.iAlive[n] and sim.iType[n] == Core.I.FIG and layerOf(sim, n)
            if L and (L.motion == "claw" or L.motion == "lunge") then
              local f = sim.iAge[n] / sim.iLife[n]
              if f > 0.3 and f < 0.7 and sim.eRecoil[e] < 0.01 then
                for _, i in ipairs(cellsOf(sim, n)) do
                  if sim.pVis[i] then
                    if Core.inClearZone(sim, i, e) then faded = faded + 1 else clear = clear + 1 end
                  end
                end
              end
            end
          end
        end)
      assert(clear > 0, name .. ": no climbing figure seen")
      assert(faded <= clear * 0.25, string.format("%s: %d of %d glyphs of a grown figure under the name",
        name, faded, faded + clear))
    end
  end
  assert(nLooks >= 8, "looks with climbing figures: " .. nLooks)
end)

-- 0.74: the motions no look used before. A crawler runs along a rail clear
-- above the name (it used to run on the bar, where it would only be faded
-- out), the nearest ones included; a hanging figure drops until the whole of
-- it shows below the bar and the faded strip under it.
test("crawlers run clear above the name, and hanging figures show whole below the bar", function()
  local crawl, hang = 0, 0
  for _, name in ipairs(Themes.ORDER) do
    local motions = {}
    for _, L in ipairs(looks[name].layers) do
      if L.type == "figure" then motions[L.motion] = true end
    end
    for _, strokes in ipairs({ false, true }) do
      if motions.crawl or motions.hang then
        local sim, e = newSim(name, 55, 3)
        sim:setStrokes(strokes)
        local clear, faded, low, whole, part = 0, 0, 0, 0, 0
        local h = sim.eH[e]
        -- coming at you (the nearest pieces are drawn lowest)
        run(sim, e, 900, function() sim:setSignals(e, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0); sim:setTrend(e, 1) end,
          function()
            for n = 1, sim.maxInst do
              local L = sim.iAlive[n] and sim.iType[n] == Core.I.FIG and layerOf(sim, n)
              local f = L and sim.iAge[n] / sim.iLife[n]
              if L and L.motion == "crawl" and sim.iAge[n] > 0.3 then
                for _, i in ipairs(cellsOf(sim, n)) do
                  if sim.pVis[i] and sim.pA[i] > 0.05 then
                    if Core.inClearZone(sim, i, e) then faded = faded + 1 else clear = clear + 1 end
                  end
                end
              elseif L and L.motion == "hang" and f > 0.35 and f < 0.65 then
                local shown, n0 = 0, 0
                -- what this frame of it draws: its strokes, or its glyphs
                local fig, fr = sim.iFig[n], sim.iFrame[n]
                if strokes and fig.ns > 0 then n0 = fig.sn[fr]
                else
                  for k = 1, fig.n do if fig.frames[fr][k] > 0 then n0 = n0 + 1 end end
                end
                local base, need = (n - 1) * Core.MAXC, math.max(fig.n, fig.ns)
                for k = 1, need do
                  local i = sim.iCell[base + k]
                  if sim.pAlive[i] and sim.pInst[i] == n and sim.pVis[i] then
                    shown = shown + 1
                    local _, y = localPos(sim, i, e)
                    if y > -h - 3 then low = low + 1 end
                  end
                end
                if n0 > 0 then
                  if shown >= n0 * 0.9 then whole = whole + 1 else part = part + 1 end
                end
              end
            end
          end)
        if motions.crawl then
          crawl = crawl + 1
          assert(clear > 0, name .. ": no crawler seen")
          assert(faded <= clear * 0.05, string.format("%s: %d of %d crawler glyphs under the name", name, faded,
            faded + clear))
        end
        if motions.hang then
          hang = hang + 1
          assert(whole > 0, name .. ": no hanging figure seen")
          assert(part <= whole * 0.1, string.format("%s: a hanging figure was cut short %d times in %d", name, part,
            part + whole))
          assert(low == 0, name .. ": a hanging glyph reached up into the bar")
        end
      end
    end
  end
  assert(crawl >= 2 and hang >= 1, "looks with crawlers and hanging figures")
end)

test("orbit: circling figures go round the bar and name, never across them", function()
  local looks_ = {}
  for _, name in ipairs(Themes.ORDER) do
    for _, L in ipairs(looks[name].layers) do
      if L.type == "figure" and L.motion == "orbit" then looks_[name] = true end
    end
  end
  local nLooks = 0
  for name in pairs(looks_) do
    nLooks = nLooks + 1
    for _, W in ipairs({ 30, 55, 90 }) do
      local sim, e = newSim(name, W, 3)
      local seen = 0
      run(sim, e, 200, function(t)
        sim:setSignals(e, t > 100 and 1 or 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
        if t == 120 then sim:setCast(e, CAST.PLAIN) end
      end, function()
        for n = 1, sim.maxInst do
          if sim.iAlive[n] and sim.iType[n] == Core.I.FIG and layerOf(sim, n).motion == "orbit" then
            for _, i in ipairs(cellsOf(sim, n)) do
              if sim.pVis[i] then
                seen = seen + 1
                assert(not Core.inClearZone(sim, i, e), name .. " (bar " .. W .. "): an orbiting glyph crossed the bar or name")
              end
            end
          end
        end
      end)
      assert(seen > 0, name .. ": nothing orbited")
    end
  end
  assert(nLooks >= 1, "orbit looks found: " .. nLooks)
end)

test("depth every tick: draw level and solid-or-glow follow where a glyph is now", function()
  local sim, e = newSim("hellfire", 55, 6)
  local moved = false
  local start = {}
  run(sim, e, 200, function() sim:setTrend(e, 1) end, function()
    for i = 1, sim.cap do
      if sim.pAlive[i] and sim.pVis[i] and sim.pKind[i] == K.CELL then
        assert(sim.pLevel[i] == Core.levelFor(sim.pZ[i]), "level is stale")
        assert(sim.pSolid[i] == (sim.pZ[i] < Core.SOLID_Z), "solid flag is stale")
        if sim.dNew[i] then start[i] = sim.pLevel[i] end
        if start[i] and start[i] ~= sim.pLevel[i] then moved = true end
      end
    end
  end)
  assert(moved, "no glyph ever changed level as it moved in depth")
  -- flat (depth 0): nothing is drawn solid
  local flat, fe = withParam("hellfire", "depth", 0, 120)
  assert(count(flat, fe, function(i) return flat.pSolid[i] end) == 0, "solid glyphs with depth off")
end)

test("pieces that break off keep the mob's motion, and ride the world when the camera turns", function()
  local function burst(movement)
    local sim, e = newSim("hellfire", 55, 8)
    sim:setParam("movement", movement)
    local sum, n, x = 0, 0, CX
    run(sim, e, 70, function(t)
      if t > 10 then x = x + 8 end
      sim:setAnchor(e, x, CY, 1, 55, 5, true)
      if t > 40 and t % 5 == 0 then sim:event(e, EV.HIT) end
    end, function(t)
      if t > 40 then
        for i = 1, sim.cap do
          if sim.dNew[i] and sim.pAlive[i] and sim.pWorld[i] and sim.pKind[i] == K.MOVER then
            sum, n = sum + sim.pVX[i], n + 1
          end
        end
      end
    end)
    return n > 0 and sum / n or 0, n
  end
  local still, n0 = burst(0)
  local carried, n1 = burst(1)
  assert(n0 > 0 and n1 > 0, "nothing broke off")
  assert(carried - still > 60, "released pieces don't carry the mob's motion: " .. carried .. " vs " .. still)
  -- camera turn: four plates slide together, and what was left in the world slides with them
  local sim = Core.new(5000, 4, 5)
  sim.fx = Themes.fx(); sim:setIntensity(4)
  local es = {}
  for k = 1, 4 do es[k] = sim:addEmitter(looks.fang, Core.TIER_FULL) end
  local pan = 0
  local tracked, startX, startPan
  local checks = 0
  for t = 1, 90 do
    if t > 40 then pan = pan + 5 end
    for k = 1, 4 do sim:setAnchor(es[k], 200 * k + pan, 300, 1, 55, 5, true) end
    sim:tick(STEP)
    if t == 40 then
      -- follow the trail with the most life left, so it lives long enough to see
      local best = 0
      for i = 1, sim.cap do
        if sim.pAlive[i] and sim.pWorld[i] and sim.pKind[i] == K.TRAIL and not sim.dNew[i] then
          local left = sim.pLife[i] - sim.pAge[i]
          if left > best then best, tracked, startX, startPan = left, i, sim.pSentX[i], pan end
        end
      end
    end
    if tracked and sim.dNew[tracked] then tracked = false end   -- gone, and the slot reused
    if tracked and t > 41 and sim.pAlive[tracked] and sim.pKind[tracked] == K.TRAIL then
      assert(math.abs((sim.pSentX[tracked] - startX) - (pan - startPan)) < 6, "a trail didn't ride with the world")
      checks = checks + 1
    end
    sim:clearChanged()
  end
  assert(checks >= 5, "no trail followed long enough: " .. checks)
end)

test("distance: farther mobs reach less, by the distance setting", function()
  local f = Core.rangeFactor
  assert(f(nil, nil, 1) == 1, "unknown range changes nothing")
  assert(f(0, 5, 1) == 1 and f(0, 10, 1) == 1, "near mobs are full size")
  assert(f(40, nil, 1) < f(20, 30, 1) and f(20, 30, 1) < 1, "farther is smaller")
  assert(math.abs(f(40, 60, 1) - 0.75) < 0.001, "the far floor is three quarters")
  assert(f(40, 60, 0) == 1, "distance 0 turns it off")
  assert(math.abs(f(40, 60, 2) - 0.5) < 0.001, "distance 2 halves the far ones")
  local sim, e = newSim("fang", 55)
  local g = sim.eG[e]
  sim:setRange(e, 0.75)
  assert(math.abs(sim.eG[e] - g * 0.75) < 1e-9, "range doesn't scale the reach")
  sim:setReach(e, 2)
  assert(math.abs(sim.eG[e] - g * 1.5) < 1e-9, "range lost on a reach change")
  sim:setRange(e, 1)
  sim:setView(e, 2)
  assert(math.abs(sim.eG[e] - g * 4) < 1e-9)
end)

test("tilt: things toward you sit lower on screen, the more so the more tilt", function()
  local sim = Core.new(10, 1, 1)
  local function y(z) local _, yy = Core.project(sim, 0, 20, z) return yy end
  assert(y(1) < y(0) and y(0) < y(-1), "near is not lower than far at y=20")
  -- coherent at any height: a tall part toward you also sits lower
  local _, top0 = Core.project(sim, 0, 60, 0)
  local _, top1 = Core.project(sim, 0, 60, 1)
  assert(top1 < top0, "a tall near part moved up")
  local d1 = y(0) - y(1)
  sim:setParam("tilt", 2)
  assert(y(0) - y(1) > d1 * 1.5, "tilt 2 is not steeper")
  sim:setParam("tilt", 0)
  assert(math.abs(y(1) - y(0)) < 3, "tilt 0 still shifts")
end)

-------------------------------------------------------------------------------
-- Call-outs: each of Goblin Eye's calls on a plate has its own figure
-------------------------------------------------------------------------------
-- live instances of one call-out's figure on a plate
local function reacting(sim, e, name)
  local li = sim.eTheme[e].reactions[name].li
  local n = 0
  for k = 1, sim.maxInst do
    if sim.iAlive[k] and sim.iEm[k] == e and sim.iLayer[k] == li then n = n + 1 end
  end
  return n
end

-- One call-out at a time on a plate (0.73.1): a call that comes while
-- another plays follows right after it. True if `name` shows within `secs`.
local function soon(sim, e, name, secs, each)
  if reacting(sim, e, name) > 0 then return true end
  for _ = 1, math.floor((secs or 0.5) / STEP + 0.5) do
    if each then each() end
    sim:tick(STEP); sim:clearChanged()
    if reacting(sim, e, name) > 0 then return true end
  end
  return false
end

test("call-outs: every look has every call's figure, in slots past its own layers", function()
  for _, name in ipairs(Themes.ORDER) do
    local t = looks[name]
    for key, r in pairs(Themes.REACTIONS) do
      local c = t.reactions[key]
      assert(c and c.L.react and c.li == r.li, name .. " " .. key)
      assert(r.li > #t.layers and r.li <= Core.MAX_LAYERS, key .. " slot clashes")
      assert(t.byLayer[r.li] == c.L, name .. " " .. key .. " not by its slot")
    end
    for i, L in ipairs(t.layers) do assert(t.byLayer[i] == L, name .. " layer " .. i) end
  end
end)

test("call-outs never share a slot with the signal effects", function()
  for key, r in pairs(Themes.REACTIONS) do
    assert(r.li > Core.SIGNAL_LAYER_LAST and r.li <= Core.MAX_LAYERS, key .. " shares a signal slot")
  end
end)

test("the reticle stays whole while a call-out's figure is up", function()
  local sim, e = newSim("fang", 55)
  -- it turns on you and snaps, and only then do you target it
  local k = 0
  repeat
    run(sim, e, 1, function() sim:setSignals(e, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0) end)
    k = k + 1
  until reacting(sim, e, "onYou") > 0 or k > 200
  assert(reacting(sim, e, "onYou") > 0, "it never snapped")
  run(sim, e, 3, function() sim:setSignals(e, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0) end)
  local n = 0
  for i = 1, sim.cap do
    if sim.pAlive[i] and sim.pEm[i] == e and sim.pKind[i] == K.BRACKET then n = n + 1 end
  end
  assert(n == 4, "the reticle has " .. n .. " corners")
end)

test("aggro: it turns on you and a maw comes at you, then keeps snapping while it's on you", function()
  local sim, e = newSim("fang", 55)
  run(sim, e, 30, function() sim:setSignals(e, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0) end)
  assert(reacting(sim, e, "aggro") == 0, "a maw before it turned on you")
  sim:setSignals(e, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0)
  assert(reacting(sim, e, "aggro") == 1, "no maw when it turned on you")
  local fig = sim.iFig[(function()
    for k = 1, sim.maxInst do
      if sim.iAlive[k] and sim.iLayer[k] == sim.eTheme[e].reactions.aggro.li then return k end
    end
  end)()]
  assert(fig and fig.n > 20, "the maw is empty")
  local snaps = 0
  run(sim, e, 240, function() sim:setSignals(e, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0) end, function()
    snaps = math.max(snaps, reacting(sim, e, "onYou"))
  end)
  assert(snaps >= 1, "it stopped snapping while still on you")
  -- off you: the snapping stops
  run(sim, e, 60, function() sim:setSignals(e, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0) end)
  run(sim, e, 120, function() sim:setSignals(e, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0) end, function()
    assert(reacting(sim, e, "onYou") == 0, "still snapping once off you")
  end)
end)

test("a cast that lands on you flies at you; one at someone else doesn't", function()
  local sim, e = newSim("arcane", 55)
  sim:setCast(e, CAST.LETHAL); run(sim, e, 20)
  sim:event(e, EV.CAST_DONE)
  assert(reacting(sim, e, "castYou") == 0, "flew at you though it wasn't on you")
  run(sim, e, 60, function() sim:setSignals(e, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0) end)
  sim:setCast(e, CAST.LETHAL); run(sim, e, 20, function() sim:setSignals(e, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0) end)
  sim:event(e, EV.CAST_DONE, false)
  assert(reacting(sim, e, "castYou") == 0, "selection is not a spell target")
  sim:setCast(e, CAST.PLAIN)
  sim:event(e, EV.CAST_DONE, true)
  assert(reacting(sim, e, "castYou") == 1, "a cast on you didn't fly at you")
end)

test("kick: a blade stands over it while the cast can be kicked; kicked, it breaks into splinters", function()
  local sim, e = newSim("hellfire", 55)
  local function sig(k) sim:setSignals(e, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, k, 1, 0) end
  -- kick ready with no cast going: nothing to kick
  run(sim, e, 10, function() sig(1) end)
  assert(reacting(sim, e, "kick") == 0, "a blade with no cast")
  run(sim, e, 10, function() sig(0) end)
  sim:setCast(e, CAST.CC); run(sim, e, 10, function() sig(0) end)
  sig(1)
  assert(reacting(sim, e, "kick") == 1, "no blade when it can be kicked")
  -- it holds for as long as the cast can be kicked, past its own life
  run(sim, e, 90, function() sig(1) end)
  assert(reacting(sim, e, "kick") == 1, "the blade went while still kickable")
  sim:event(e, EV.CAST_BROKEN)
  assert(reacting(sim, e, "broken") >= 1, "kicked, but nothing broke")
  run(sim, e, 30, function() sig(0) end)
  assert(reacting(sim, e, "kick") == 0, "the blade outlived the kick")
end)

test("nemesis: dark horns rise out of it, and again every few seconds", function()
  local sim, e = newSim("warband", 55)
  local function sig(n) sim:setSignals(e, 1, 0, 0, 0, 0, n, 0, 0, 0, 0, 0, 1, 0) end
  sig(1)
  assert(reacting(sim, e, "nemesis") == 1, "no horns")
  local seen, gone = 0, false
  run(sim, e, 300, function() sig(1) end, function()
    local n = reacting(sim, e, "nemesis")
    if n == 0 then gone = true elseif gone then seen = seen + 1; gone = false end
  end)
  assert(seen >= 1, "the horns didn't rise again")
end)

test("healer: a ring of mending light rises over it, and again while it can still heal", function()
  local sim, e = newSim("fang", 55)
  local function sig(heal, oom) sim:setSignals(e, 1, 0, 0, heal, oom, 0, 0, 0, 0, 0, 0, 1, 0) end
  sig(1, 0)
  assert(reacting(sim, e, "healer") == 1, "no ring of light on a healer")
  local again, gone = 0, false
  run(sim, e, 330, function() sig(1, 0) end, function()
    local n = reacting(sim, e, "healer")
    if n == 0 then gone = true elseif gone then again = again + 1; gone = false end
  end)
  assert(again >= 1, "the light didn't rise again")
  -- out of mana: the light breaks, and doesn't come back
  sig(1, 1)
  assert(reacting(sim, e, "drained") >= 1, "out of mana, but nothing broke")
  run(sim, e, 20, function() sig(1, 1) end)
  assert(reacting(sim, e, "healer") == 0, "the light outlived its mana")
  run(sim, e, 300, function() sig(1, 1) end, function()
    assert(reacting(sim, e, "healer") == 0, "light again with no mana")
  end)
end)

test("loose on someone else: streaks dart off the side it's running to", function()
  local sim, e = newSim("fang", 55)
  run(sim, e, 5, function() sim:setSignals(e, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0) end)
  sim:setSignals(e, 1, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 1, 0)
  assert(reacting(sim, e, "loose") == 1, "nothing ran loose")
  local side = sim.eLooseSide[e]
  for k = 1, sim.maxInst do
    if sim.iAlive[k] and sim.iLayer[k] == sim.eTheme[e].reactions.loose.li then
      assert(sim.iVX[k] * side > 0, "it ran the wrong way")
    end
  end
end)

test("on your pet: a claw rakes off the end of the bar", function()
  local sim, e = newSim("fang", 55)
  run(sim, e, 5, function() sim:setSignals(e, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0) end)
  sim:setSignals(e, 1, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0)
  assert(reacting(sim, e, "onPet") == 1, "nothing at your pet")
end)

test("more of your side on it: spears close in, once for each one who joins", function()
  local sim, e = newSim("fang", 55)
  local function sig(n) sim:setSignals(e, 1, 0, 0, 0, 0, 0, n, 0, 0, 0, 0, 1, 0) end
  run(sim, e, 5, function() sig(0) end)
  sig(1)
  assert(reacting(sim, e, "team") == 1, "no spears when your side got on it")
  -- the second one's spears follow right after the first (one call-out at a
  -- time since 0.73.1; they used to stack)
  sig(2)
  local fresh = false
  for _ = 1, 30 do
    sim:tick(STEP); sim:clearChanged(); sig(2)
    local li = sim.eTheme[e].reactions.team.li
    for k = 1, sim.maxInst do
      if sim.iAlive[k] and sim.iEm[k] == e and sim.iLayer[k] == li and sim.iAge[k] < 0.1 then fresh = true end
    end
    if fresh then break end
  end
  assert(fresh, "no spears for the second one")
  run(sim, e, 300, function() sig(2) end)
  assert(reacting(sim, e, "team") == 0, "spears kept coming with nobody new")
end)

-- one figure for a call that comes once: it fires as the call starts, and
-- only then
local function once(look, name, arg)
  local sim, e = newSim(look, 55)
  local a = {}
  local function sig(v)
    for k = 1, 14 do a[k] = 0 end
    a[1], a[12] = 1, 1
    if arg ~= 12 then a[arg] = v else a[12] = v end
    sim:setSignals(e, a[1], a[2], a[3], a[4], a[5], a[6], a[7], a[8], a[9], a[10], a[11], a[12], a[13], a[14])
  end
  run(sim, e, 5, function() sig(0) end)
  sig(1)
  -- (at once, or right after the fight's own call-out that starts with it)
  assert(soon(sim, e, name, 0.5, function() sig(1) end), "nothing when " .. name .. " came on")
  return sim, e, sig
end

test("the fight starts: two blades swing in and end crossed over it", function()
  local sim, e, sig = once("warband", "combat", 12)
  local li = sim.eTheme[e].reactions.combat.li
  local last = 0
  run(sim, e, 300, function() sig(1) end, function()
    for k = 1, sim.maxInst do
      if sim.iAlive[k] and sim.iEm[k] == e and sim.iLayer[k] == li then
        assert(sim.iFrame[k] >= last, "the blades swung back apart")
        last = sim.iFrame[k]
      end
    end
  end)
  assert(last >= 3, "the blades never crossed")
  assert(reacting(sim, e, "combat") == 0, "blades again in the same fight")
end)

test("quest, rare and tapped each show once as the call starts", function()
  for _, c in ipairs({ { "quest", 9 }, { "rare", 13 }, { "tapped", 10 } }) do
    local sim, e, sig = once("hellfire", c[1], c[2])
    run(sim, e, 300, function() sig(1) end)
    assert(reacting(sim, e, c[1]) == 0, c[1] .. " came back while the call held")
  end
end)

test("a totem to kill first is marked, and marked again while it stands", function()
  local sim, e, sig = once("monolith", "totem", 14)
  local again, gone = 0, false
  run(sim, e, 300, function() sig(1) end, function()
    local n = reacting(sim, e, "totem")
    if n == 0 then gone = true elseif gone then again = again + 1; gone = false end
  end)
  assert(again >= 1, "the totem wasn't marked again")
  run(sim, e, 300, function() sig(0) end)
  assert(reacting(sim, e, "totem") == 0, "still marked once the call ended")
end)

test("a cast starting puts up its kind: a cord for CC, petals for a heal, a vortex for a big one", function()
  for _, c in ipairs({ { CAST.CC, "bind" }, { CAST.HEAL, "bloom" }, { CAST.LETHAL, "vortex" } }) do
    local sim, e = newSim("fang", 55)
    run(sim, e, 5, function() sim:setSignals(e, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0) end)
    sim:setCast(e, CAST.PLAIN)
    for _, k in ipairs({ "bind", "bloom", "vortex" }) do assert(reacting(sim, e, k) == 0, "a plain cast put up " .. k) end
    sim:setCast(e, c[1])
    assert(reacting(sim, e, c[2]) == 1, "no " .. c[2] .. " as the cast started")
    sim:setCast(e, c[1])
    assert(reacting(sim, e, c[2]) == 1, "the same cast put up a second " .. c[2])
  end
end)

test("a mob joining a fight you're already in comes through a rift; at the pull they square up", function()
  local sim, e = newSim("warband", 55)
  local function sig(c) sim:setSignals(e, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, c, 0) end
  run(sim, e, 5, function() sig(0) end)
  sim:setFighting(true)
  sig(1)
  assert(reacting(sim, e, "combat") == 1 and reacting(sim, e, "add") == 0, "the pull read as an add")
  run(sim, e, 200, function() sig(0) end)
  sig(1)
  assert(reacting(sim, e, "add") == 1, "no rift for a mob joining late")
  sim:setFighting(false)
  run(sim, e, 200, function() sig(0) end)
  sig(1)
  assert(reacting(sim, e, "add") == 0 and reacting(sim, e, "combat") == 1,
    "out of the fight, a new one still read as an add")
end)

test("a boss pull: its wings spread again as the fight starts", function()
  local sim, e = newSim("hellfire", 55)
  local function sig(c) sim:setSignals(e, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, c, 1) end
  run(sim, e, 200, function() sig(0) end)
  assert(reacting(sim, e, "rare") == 0)
  sig(1)
  -- right after the blades of the fight starting
  assert(soon(sim, e, "rare", 0.5, function() sig(1) end), "no wings at the boss pull")
end)

test("heavy burst: the ones on you rake you; one of yours down: every one fighting crowns itself", function()
  local sim, a = newSim("fang", 55)
  local b = sim:addEmitter(looks.wild, Core.TIER_FULL)
  sim:setAnchor(b, CX + 200, CY, 1, 55, 5, true)
  local function sig(onA, combatB)
    sim:setSignals(a, 0, onA, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0)
    sim:setSignals(b, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, combatB, 0)
  end
  run(sim, a, 200, function() sig(1, 1) end)
  sim:shout("rend", "onYou")
  assert(reacting(sim, a, "rend") == 1 and reacting(sim, b, "rend") == 0, "the burst wasn't on the one on you")
  run(sim, a, 60, function() sig(0, 1) end)
  sim:shout("rend", "onYou")
  assert(reacting(sim, a, "rend") == 0 and reacting(sim, b, "rend") == 0, "burst blamed the pack")
  run(sim, a, 90, function() sig(0, 0) end)
  sim:shout("fallen", "combat")
  assert(reacting(sim, a, "fallen") == 1 and reacting(sim, b, "fallen") == 0, "a crown on one out of the fight")
end)

test("call-outs go past the plate's share of glyphs, so a busy plate still shows them", function()
  local sim, e = newSim("hellfire", 55)
  sim:setIntensity(1)
  run(sim, e, 120, function() sim:setSignals(e, 1, 0, 1, 1, 0, 0, 3, 1, 1, 0, 0, 1, 1) end)
  sim:setSignals(e, 1, 1, 1, 1, 0, 0, 3, 1, 1, 0, 0, 1, 1)
  assert(reacting(sim, e, "aggro") == 1, "a full plate swallowed the call")
end)

test("calls off: signals 0 shows none of them", function()
  local sim, e = newSim("fang", 55)
  sim:setParam("signals", 0)
  sim:setSignals(e, 1, 1, 0, 0, 0, 1, 0, 0, 0, 0, 0, 1, 0)
  assert(reacting(sim, e, "aggro") == 0 and reacting(sim, e, "nemesis") == 0)
end)

test("call-outs allocate nothing once warm", function()
  local sim, e = newSim("hellfire", 55)
  local function tick(t)
    local ph = t % 240
    local on = ph > 20 and ph < 150 and 1 or 0
    local q = t % 300
    sim:setSignals(e, 1, on, (q > 40 and q < 90) and 1 or 0, (q > 30 and q < 250) and 1 or 0,
      (q > 180) and 1 or 0, (t % 400) < 200 and 1 or 0, floor((t % 360) / 90), (q > 120 and q < 160) and 1 or 0,
      (q > 60 and q < 200) and 1 or 0, (q > 100 and q < 220) and 1 or 0, (ph > 60 and ph < 100) and 1 or 0,
      (t % 320) < 200 and 1 or 0, (q > 10 and q < 130) and 1 or 0, (q > 140 and q < 290) and 1 or 0)
    if ph == 50 then sim:setCast(e, (t % 720 < 240 and CAST.LETHAL) or (t % 720 < 480 and CAST.CC) or CAST.HEAL) end
    if ph == 10 then sim:setFighting(t % 480 < 240) end
    if ph == 130 then sim:shout("rend", "onYou") end
    if ph == 170 then sim:shout("fallen", "combat") end
    if ph == 110 then sim:event(e, t % 480 < 240 and EV.CAST_BROKEN or EV.CAST_DONE) end
  end
  run(sim, e, 960, tick)
  collectgarbage("stop")
  local before = collectgarbage("count")
  run(sim, e, 960, tick)
  local grew = collectgarbage("count") - before
  collectgarbage("restart")
  assert(grew < 1, string.format("allocated %.2f KB over 960 ticks", grew))
end)

-- A pull: n plates in a row across the screen, every one in combat.
local function newPull(n, looksFor, gap)
  local sim = Core.new(6000, 40, 4242)
  sim.fx = Themes.fx()
  sim:setIntensity(3)
  local es = {}
  for k = 1, n do
    local e = sim:addEmitter(looks[looksFor(k)], Core.TIER_FULL)
    sim:setAnchor(e, 100 + k * (gap or 160), 300, 1, 55, 5, true)
    es[k] = e
  end
  return sim, es
end
local function signals(sim, e, target, onYou)
  sim:setSignals(e, target, onYou, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0)
end
local function tickN(sim, n) for _ = 1, n do sim:tick(STEP); sim:clearChanged() end end
local function liveOf(sim, e, lo, hi)
  local n = 0
  for i = 1, sim.cap do
    if sim.pAlive[i] and sim.pEm[i] == e and (not lo or (sim.pLayer[i] >= lo and sim.pLayer[i] <= hi)) then n = n + 1 end
  end
  return n
end

test("a busy pull: only your target gets the full look, the rest the quiet one", function()
  -- 0.73.1 ("it still looks busy with only two mobs"): the ones on you no
  -- longer get the full look as well; their call-outs carry the warning
  local kinds = { "fang", "warband", "bone", "venom", "hellfire", "circuit", "rime", "gale", "steel", "void" }
  local sim, es = newPull(10, function(k) return kinds[k] end)
  for k, e in ipairs(es) do signals(sim, e, k == 4 and 1 or 0, (k == 2 or k == 7) and 1 or 0) end
  tickN(sim, 20)
  for k, e in ipairs(es) do
    local want = k == 4 and Core.TIER_FULL or Core.TIER_LIGHT
    assert(sim.eTier[e] == want, kinds[k] .. " has the wrong look size")
  end
  -- the target moves on: the old one goes quiet, the new one full
  signals(sim, es[4], 0, 0); signals(sim, es[9], 1, 0)
  tickN(sim, 10)
  assert(sim.eTier[es[4]] == Core.TIER_LIGHT and sim.eTier[es[9]] == Core.TIER_FULL, "the full look didn't follow the target")
end)

test("full looks are capped: everything on you at once doesn't make it busy", function()
  local sim, es = newPull(10, function() return "warband" end)
  for k, e in ipairs(es) do signals(sim, e, k == 10 and 1 or 0, 1) end
  tickN(sim, 20)
  local full = 0
  for _, e in ipairs(es) do if sim.eTier[e] == Core.TIER_FULL then full = full + 1 end end
  assert(full == Core.FULL_MAX, "full looks: " .. full)
  assert(sim.eTier[es[10]] == Core.TIER_FULL, "the target comes first")
end)

test("two mobs: only the one you target is full, even with the other on you", function()
  -- (until 0.73.1 a few plates were all full; two of them read as busy)
  local sim, es = newPull(2, function() return "fang" end)
  signals(sim, es[1], 1, 0); signals(sim, es[2], 0, 1)
  tickN(sim, 20)
  assert(sim.eTier[es[1]] == Core.TIER_FULL and sim.eTier[es[2]] == Core.TIER_LIGHT, "two mobs, two full looks")
  -- nothing targeted: both quiet
  signals(sim, es[1], 0, 0)
  tickN(sim, 10)
  assert(sim.eTier[es[1]] == Core.TIER_LIGHT, "the full look stayed with nothing targeted")
end)

-- 0.73.1: one call-out at a time on a plate, and nothing dropped or held up
local function showing(sim, e)
  local rs, live = sim.eTheme[e].reactions, {}
  for name, r in pairs(rs) do
    if type(r) == "table" and r.li then
      for k = 1, sim.maxInst do
        if sim.iAlive[k] and sim.iEm[k] == e and sim.iLayer[k] == r.li and sim.iAge[k] < sim.iLife[k] then
          live[name] = true
        end
      end
    end
  end
  return live
end

test("call-outs: every one has its place in the order of urgency", function()
  for name in pairs(Themes.REACTIONS) do
    assert(Core.RANK[name], name .. " has no rank")
  end
  assert(Core.RANK.aggro > Core.RANK.onPet and Core.RANK.onPet > Core.RANK.loose and Core.RANK.loose > Core.RANK.quest)
  assert(Core.RANK.broken > Core.RANK.kick, "kicked: the splinters wait on the blade")
end)

test("one call-out at a time: the urgent one cuts in, the others follow right after", function()
  local sim, e = newSim("fang", 55)
  run(sim, e, 10)
  sim:react(e, "quest")
  run(sim, e, 3)
  -- a warning cuts in on news at once
  sim:react(e, "aggro")
  assert(showing(sim, e).aggro, "aggro waited behind a quest marker")
  -- two more come while it plays: on your pet (urgent), then a loose mob
  run(sim, e, 2)
  sim:react(e, "onPet"); sim:react(e, "loose")
  local order, seen, since = {}, showing(sim, e), {}
  run(sim, e, 150, nil, function(t)
    local live, c = showing(sim, e), 0
    for name in pairs(live) do
      c = c + 1
      if not seen[name] then seen[name] = true; order[#order + 1] = name; since[name] = t * STEP end
    end
    -- the hand-off's fly-in aside, never two on the plate at once
    assert(c <= 2, "call-outs stacked on one plate")
  end)
  assert(seen.onPet and seen.loose, "a call-out was dropped")
  assert(order[1] == "onPet", "the more urgent didn't go first: " .. table.concat(order, ","))
  assert(since.onPet < 0.5, string.format("on your pet waited %.2f s", since.onPet))
  assert(since.loose < 2.5, string.format("the loose mob waited %.2f s", since.loose))
end)

test("a pull with several on you: the ones you aren't targeting snap at you now and then, not all the time", function()
  local sim, es = newPull(6, function() return "fang" end, 200)
  for k, e in ipairs(es) do signals(sim, e, k == 1 and 1 or 0, 1) end
  tickN(sim, 30)
  local up, ticks = 0, 300
  for _ = 1, ticks do
    tickN(sim, 1)
    for k = 2, 6 do if showing(sim, es[k]).onYou then up = up + 1 end end
  end
  local share = up / (ticks * 5)
  assert(share > 0.03, "the ones on you never snap")
  assert(share < 0.22, string.format("the ones on you snap %.0f%% of the time", share * 100))
end)

test("an 8-mob pull: every call-out still fires, on the right plate, the urgent ones at once", function()
  local kinds = { "fang", "warband", "bone", "venom", "hellfire", "circuit", "rime", "gale" }
  local sim, es = newPull(8, function(k) return kinds[k] end)
  for k, e in ipairs(es) do signals(sim, e, k == 5 and 1 or 0, 1) end
  tickN(sim, 30)
  local names = {}
  for name in pairs(Themes.REACTIONS) do names[#names + 1] = name end
  table.sort(names)
  for i, name in ipairs(names) do
    local e = es[(i - 1) % 8 + 1]
    -- something is already playing on that plate, so this one has to get
    -- past it
    sim:react(e, "combat")
    tickN(sim, 3)
    if name == "kick" then
      sim:setCast(e, CAST.CC)
      sim:setSignals(e, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 0, 0)
    end
    assert(sim:react(e, name) ~= false, name .. " was turned away")
    local wait, shown = 0, false
    for _ = 1, 90 do
      if showing(sim, e)[name] then shown = true; break end
      tickN(sim, 1); wait = wait + STEP
      if name == "kick" then sim:setSignals(e, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 0, 0) end
    end
    assert(shown, name .. " never showed in an 8-mob pull")
    -- warnings at once; news right after whatever warning is playing there
    local most = Core.RANK[name] >= 4 and 0.45 or 2.0
    if os.getenv("WAITS") then print(string.format("WAIT %-9s %.2f", name, wait)) end
    assert(wait <= most, string.format("%s took %.2f s to show", name, wait))
    if name == "kick" then sim:setCast(e, CAST.NONE or 0); signals(sim, e, 0, 1) end
    tickN(sim, 90)
  end
end)

test("the quiet form: the look's own element and signature piece, small and calm", function()
  for _, name in ipairs(Themes.ORDER) do
    local q = looks[name].quiet
    assert(q and q.n >= 1, name .. " has no quiet form")
    for k = 1, q.n do
      local L = q.L[k]
      assert(looks[name].byLayer[q.li[k]] == L, name .. ": quiet layer not in its slot")
      assert(q.li[k] > Core.REACT_LAST and q.li[k] <= Core.MAX_LAYERS, name .. ": quiet slot clashes")
      if L.type == "figure" then assert(L.shapeSize < 7 and L.kinds, name .. ": quiet piece should be smaller") end
    end
    -- it costs a fraction of the full look
    local full, quiet = 0, 0
    for _, tier in ipairs({ Core.TIER_FULL, Core.TIER_LIGHT }) do
      local sim, es = newPull(5, function() return name end, 300)
      for k, e in ipairs(es) do signals(sim, e, 0, 0) end
      local e = es[3]
      tickN(sim, 10)
      if tier == Core.TIER_FULL then signals(sim, e, 1, 0) end
      tickN(sim, 60)
      local sum = 0
      for _ = 1, 240 do tickN(sim, 1); sum = sum + liveOf(sim, e) end
      if tier == Core.TIER_FULL then full = sum else quiet = sum end
      if tier == Core.TIER_LIGHT then assert(liveOf(sim, e, 49, 51) > 0 or sum > 0, name .. ": quiet shows nothing") end
    end
    assert(quiet > 0, name .. ": the quiet form shows nothing")
    -- (the full look was cut to about half in 0.73.1, which brings the
    -- leanest ones, brute and bloom, near their quiet form; the quiet one is
    -- still well under the full and small in itself)
    assert(quiet < full * 0.75, string.format("%s: quiet costs %.0f%% of full", name, quiet / full * 100))
    assert(quiet / 240 < 180, string.format("%s: quiet averages %.0f pieces", name, quiet / 240))
  end
end)

-- 0.74: a look can name its quiet form's signature; it is always the look's
-- own piece, small, and one at a time.
test("a look's own signature: the quiet form wears it, small and one at a time", function()
  local named = 0
  for _, name in ipairs(Themes.ORDER) do
    local look = Themes.LOOKS[name]
    if look.sign then
      named = named + 1
      local q = looks[name].quiet
      local sign = q.L[q.n]
      assert(sign.type == "figure" and not sign.persistent, name .. ": its sign isn't a moving figure")
      local want = type(look.sign) == "table" and look.sign.shapes or look.layers[look.sign].shapes
      assert(sign.kinds[1] == want[1], name .. ": the quiet form doesn't wear its sign")
      assert(sign.shapeSize < 7 and sign.most == 1, name .. ": its sign should be small and one at a time")
      local sim, es = newPull(3, function() return name end, 400)
      for _, e in ipairs(es) do signals(sim, e, 0, 0) end
      tickN(sim, 60)
      local e, most, seen = es[2], 0, 0
      for _ = 1, 600 do
        tickN(sim, 1)
        local alive = 0
        for n = 1, sim.maxInst do
          if sim.iAlive[n] and sim.iEm[n] == e and sim.iLayer[n] == Themes.QUIET_LI + 1 then alive = alive + 1 end
        end
        if alive > most then most = alive end
        if alive > 0 then seen = seen + 1 end
      end
      assert(seen > 300, name .. ": its sign is seldom there")
      assert(most <= 2, name .. ": its sign doubled up (" .. most .. " at once)")
    end
  end
  assert(named >= 10, "looks with a named sign: " .. named)
end)

test("a quiet mob is never bare: its signature piece is always there, one at a time", function()
  for _, name in ipairs({ "hellfire", "fang", "bone", "circuit", "shade", "wild" }) do
    local sim, es = newPull(5, function() return name end, 400)
    for _, e in ipairs(es) do signals(sim, e, 0, 0) end
    tickN(sim, 60)
    local e, on, frames, most = es[3], 0, 0, 0
    assert(sim.eTier[e] == Core.TIER_LIGHT, name .. " didn't go quiet")
    for _ = 1, 600 do
      tickN(sim, 1)
      local n = 0
      for i = 1, sim.maxInst do
        if sim.iAlive[i] and sim.iEm[i] == e and sim.iLayer[i] == Themes.QUIET_LI + 1 then n = n + 1 end
      end
      frames = frames + 1
      if n > 0 then on = on + 1 end
      if n > most then most = n end
    end
    assert(on / frames > 0.9, name .. ": the signature piece is there only " .. math.floor(100 * on / frames) .. "% of the time")
    assert(most <= 2, name .. ": " .. most .. " signature pieces at once is busy")
  end
end)

test("a pack of the same kind standing together shares one quiet form; the rest carry a faint mark", function()
  local sim = Core.new(6000, 40, 99)
  sim.fx = Themes.fx()
  sim:setIntensity(3)
  local es = {}
  for k = 1, 6 do
    es[k] = sim:addEmitter(looks.fang, Core.TIER_FULL)
    -- a knot of wolves, plates overlapping
    sim:setAnchor(es[k], 500 + (k - 1) % 3 * 70, 300 + math.floor((k - 1) / 3) * 24, 1, 55, 5, true)
    signals(sim, es[k], 0, 0)
  end
  -- and one wolf far off, on its own
  local lone = sim:addEmitter(looks.fang, Core.TIER_FULL)
  sim:setAnchor(lone, 1500, 300, 1, 55, 5, true)
  signals(sim, lone, 0, 0)
  tickN(sim, 20)
  local leads = 0
  for _, e in ipairs(es) do if sim.eFollow[e] == 0 then leads = leads + 1 end end
  assert(leads <= 2, "the pack should share its form: " .. leads .. " lead")
  assert(sim.eFollow[lone] == 0, "a wolf on its own should have its own")
  local sumLead, sumFollow, nf = 0, 0, 0
  for _ = 1, 300 do
    tickN(sim, 1)
    for _, e in ipairs(es) do
      if sim.eFollow[e] == 0 then sumLead = sumLead + liveOf(sim, e)
      else
        sumFollow = sumFollow + liveOf(sim, e); nf = nf + 1
        assert(liveOf(sim, e, 1, 16) == 0 and liveOf(sim, e, 49, 50) == 0, "a follower draws more than its mark")
      end
    end
  end
  assert(nf > 0 and sumFollow > 0, "the rest of the pack should carry a faint mark")
  assert(sumFollow / nf < sumLead / leads / 300 * 0.5, "the mark should be faint")
  -- a different kind standing in the pack keeps its own
  local ogre = sim:addEmitter(looks.warband, Core.TIER_FULL)
  sim:setAnchor(ogre, 570, 300, 1, 55, 5, true)
  signals(sim, ogre, 0, 0)
  tickN(sim, 10)
  assert(sim.eFollow[ogre] == 0, "another kind never follows a wolf")
end)

test("quiet plates move their glyphs less often", function()
  local sim, es = newPull(6, function() return "fang" end)
  for k, e in ipairs(es) do signals(sim, e, k == 1 and 1 or 0, 0) end
  tickN(sim, 20)
  assert(sim.eEps[es[1]] < sim.eEps[es[2]], "a quiet plate should redraw on a bigger move")
end)

test("hand off: a call-out takes the plate, the look's pieces fly into it, then the look comes back", function()
  for _, name in ipairs({ "hellfire", "fang", "wyrmfire", "circuit" }) do
    local sim, e = newSim(name, 55)
    sim:setSignals(e, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0)
    run(sim, e, 120)
    assert(liveOf(sim, e, 1, 16) > 0, name .. ": no look before the call")
    local lookInst = 0
    for n = 1, sim.maxInst do if sim.iAlive[n] and sim.iEm[n] == e and sim.iLayer[n] <= 16 then lookInst = lookInst + 1 end end
    assert(lookInst > 0, name .. ": no look pieces to hand off")
    -- aggro
    sim:setSignals(e, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0)
    assert(reacting(sim, e, "aggro") > 0, name .. ": no aggro call")
    -- the look's pieces are on their way into it, none of them left standing
    local flying, standing = 0, 0
    for i = 1, sim.cap do
      if sim.pAlive[i] and sim.pEm[i] == e and sim.pLayer[i] <= 16 then
        if sim.pKind[i] == K.MOVER then flying = flying + 1 elseif sim.pKind[i] == K.CELL then standing = standing + 1 end
      end
    end
    assert(flying > 0 and standing == 0, name .. ": the look's pieces should fly into the call")
    -- while it plays, the look waits; the plate never goes bare
    local t, back = 0, false
    while reacting(sim, e, "aggro") > 0 and t < 400 do
      sim:tick(STEP); sim:clearChanged(); t = t + 1
      if t > 12 then
        for n = 1, sim.maxInst do
          assert(not (sim.iAlive[n] and sim.iEm[n] == e and sim.iLayer[n] <= 16 and sim.iAge[n] < 0.1),
            name .. ": the look came out during the call")
        end
      end
      local shown = 0
      for i = 1, sim.cap do if sim.pAlive[i] and sim.pEm[i] == e and sim.pVis[i] and sim.pA[i] > 0.02 then shown = shown + 1 end end
      assert(shown > 0, name .. ": the plate went bare at tick " .. t)
    end
    assert(t < 400, name .. ": the call never ended")
    for _ = 1, 60 do
      sim:tick(STEP); sim:clearChanged()
      if liveOf(sim, e, 1, 16) > 0 then back = true end
    end
    assert(back, name .. ": the look didn't come back")
  end
end)

test("call-outs keep the look's own colours for their shape", function()
  for _, name in ipairs(Themes.ORDER) do
    local own
    for _, L in ipairs(looks[name].layers) do if L.type == "figure" and L.pal and not Themes.LOOKS[name].layers[_].palette then own = L.pal end end
    if own then
      for key, r in pairs(looks[name].reactions) do
        for _, part in ipairs({ "a", "d", "f", "e", "m" }) do
          assert(r.L.pal[part] == own[part], name .. ": " .. key .. "'s " .. part .. " isn't in the look's colours")
        end
      end
    end
  end
end)

-- 0.72 (picked in game): every call-out still reads as a warning first. The
-- shape is the look's, its edge (points, teeth, blade edges) is red when it's
-- aimed at you or your pet, and caution yellow when it's on your healer.
test("call-outs at you or your pet have a red edge, one on your healer a yellow edge", function()
  local red = { aggro = true, onYou = true, castYou = true, rend = true, onPet = true }
  local function hex(c) return tonumber(c:sub(1, 2), 16), tonumber(c:sub(3, 4), 16), tonumber(c:sub(5, 6), 16) end
  local wr, wg, wb = hex(Themes.EDGES.warn.t.ramp[2])
  assert(wr > 200 and wg < 90 and wb < 90, "the warning edge isn't red")
  local cr, cg, cb = hex(Themes.EDGES.caution.t.ramp[2])
  assert(cr > 220 and cg > 200 and cb < 110 and cg > cr * 0.85, "the caution edge isn't yellow")
  assert(Themes.REACTIONS.onHealer, "no call-out for a mob on your healer")
  for _, name in ipairs(Themes.ORDER) do
    local own
    for _, L in ipairs(looks[name].layers) do if L.type == "figure" and L.pal and not Themes.LOOKS[name].layers[_].palette then own = L.pal end end
    for key, r in pairs(looks[name].reactions) do
      local want = (red[key] and looks[name].edges.warn) or (key == "onHealer" and looks[name].edges.caution) or nil
      if want then
        assert(r.L.pal.t == want.t and r.L.pal.x == want.x, name .. ": " .. key .. " has the wrong edge")
      elseif own then
        assert(r.L.pal.t == own.t, name .. ": " .. key .. " shouldn't carry a warning edge")
      end
    end
  end
end)

test("a mob going for your healer: its call-out plays", function()
  local sim, es = newPull(1, function() return "hellfire" end)
  local e = es[1]
  local li = Themes.REACTIONS.onHealer.li
  sim:setSignals(e, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0)
  tickN(sim, 10)
  sim:setSignals(e, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 1)
  tickN(sim, 3)
  local n = 0
  for i = 1, sim.maxInst do if sim.iAlive[i] and sim.iEm[i] == e and sim.iLayer[i] == li then n = n + 1 end end
  assert(n > 0, "no call-out when a mob goes for your healer")
  assert(sim.tOnHealer[e] == 1, "on your healer not kept")
end)

test("a busy pull allocates nothing once warm, with plates going full and quiet", function()
  local sim, es = newPull(12, function(k) return Themes.ORDER[k] end, 90)
  local function step(t)
    local tg = (math.floor(t / 90) % 12) + 1
    for k, e in ipairs(es) do signals(sim, e, k == tg and 1 or 0, ((k + math.floor(t / 150)) % 4 == 0) and 1 or 0) end
    if t % 200 == 100 then sim:shout("fallen", "combat") end
    sim:tick(STEP); sim:clearChanged()
  end
  for t = 1, 1200 do step(t) end
  collectgarbage("collect")
  -- (a full collect shrinks Lua's stack; the deepest path grows it back once.
  -- That isn't the effect allocating, so grow it first.)
  for t = 1201, 1260 do step(t) end
  collectgarbage("stop")
  local before = collectgarbage("count")
  for t = 1261, 2460 do step(t) end
  local grew = collectgarbage("count") - before
  collectgarbage("restart")
  assert(grew < 1, string.format("allocated %.2f KB over 1200 ticks", grew))
end)

print(string.format("\n%d passed, %d failed", passed, failed))
if failed > 0 then os.exit(1) end
