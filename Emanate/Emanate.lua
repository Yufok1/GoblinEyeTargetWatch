-- Emanate: the thin WoW layer. Turns the core's particles into pooled
-- textures on small frames of our own that follow enemy nameplates.
--
-- Rules kept here (from the MatrixRainUI brief):
-- * Never touch Blizzard's nameplate frames: no reparenting, no hooks, no
--   attribute changes. Our frames are children of WorldFrame and only anchor
--   to the plate (or read its position, in "follow" mode).
-- * Every value read from the game goes through pcall and issecretvalue and
--   fails closed: if we can't read it plainly, the effect is skipped or uses a
--   default. Nothing here can make the rain stop because of a secret value.
-- * All textures and frames are created once at login, out of combat. Per
--   frame there are no table, string or closure allocations.
-- * Cosmetic only: no gameplay information is shown that the plate doesn't
--   already show.

local ADDON, parent = ...
parent.Emanate = parent.Emanate or {}
local ns = parent.Emanate
local Core, Themes = ns.Core, ns.Themes

-- Standalone ("Emanate") or built into GoblinEye ("GoblinEyeTargetWatch").
local MODULE = ADDON ~= "Emanate"

local pcall, type, floor, random = pcall, type, math.floor, math.random
local issecret = issecretvalue or function() return false end
local profile = debugprofilestop or function() return 0 end

local CAP, MAX_EM = 1200, 40
local STEP = 1 / 30
local TEXTURE = "Interface\\AddOns\\" .. ADDON .. (MODULE and "\\Emanate" or "") .. "\\media\\glyphs"
local CMD = MODULE and "/gewatch fx" or "/ema"

local DEFAULTS = {
  enabled = true, intensity = 2, theme = "auto", size = 1.0, attach = "anchor",
  layer = "back", who = "enemies", lod = true, blend = "theme", yOffset = 0,
  depthScale = true,
}

local db
local sim, clock
local compiled = {}
local textures, texEm, texShown = {}, {}, {}
local emFrames, emUnit, emPlate, emFollow, emBlend = {}, {}, {}, {}, {}
local unitEm = {}
local U0, U1, V0, V1 = {}, {}, {}, {}
local SUBLEVEL = {}
local UNIT_TOKENS = {}
for i = 1, 40 do UNIT_TOKENS[i] = "nameplate" .. i end
local ready = false        -- pool built and driver running
local built = false        -- pool built (once, out of combat)
local startPending = false
local emCasting, emSignalBoost, emRole = {}, {}, {}
local testEmitter, testCycle, testCycleIndex, testCycleTime = nil, false, 0, 0
local stats = { avg = 0, peak = 0, peakTime = 0, frames = 0 }
local eventOK = {}

local function say(msg)
  if DEFAULT_CHAT_FRAME then
    DEFAULT_CHAT_FRAME:AddMessage((MODULE and "|cff00ff41Goblin Eye fx|r " or "|cff00ff41Emanate|r ") .. msg)
  end
end

-- Read a game value safely: returns nil if the call fails or the value is secret.
local function safe(fn, a, b)
  if not fn then return nil end
  local ok, v = pcall(fn, a, b)
  if not ok or v == nil or issecret(v) then return nil end
  return v
end

---------------------------------------------------------------------------
-- Setup
---------------------------------------------------------------------------
local function buildUV()
  local cols, rows = ns.GLYPH_COLS, ns.GLYPH_ROWS
  local inset = 0.5 / (cols * 64)
  for g = 1, ns.GLYPH_COUNT do
    local c = (g - 1) % cols
    local r = floor((g - 1) / cols)
    U0[g] = c / cols + inset
    U1[g] = (c + 1) / cols - inset
    V0[g] = r / rows + inset
    V1[g] = (r + 1) / rows - inset
  end
  local K = Core.K
  SUBLEVEL[K.TRAIL], SUBLEVEL[K.MOVER], SUBLEVEL[K.HEAD] = -6, -4, -2
  SUBLEVEL[K.ORBIT], SUBLEVEL[K.SOLID], SUBLEVEL[K.RIM] = 0, 1, 2
  SUBLEVEL[K.FIG], SUBLEVEL[K.WORD] = 4, 6
end

local function frameStrata()
  return db.layer == "front" and "MEDIUM" or "BACKGROUND"
end

local function createPool()
  local holder = CreateFrame("Frame", nil, WorldFrame)
  holder:Hide()
  for i = 1, CAP do
    local t = holder:CreateTexture(nil, "ARTWORK")
    t:SetTexture(TEXTURE)
    t:SetBlendMode("ADD")
    t:Hide()
    textures[i], texEm[i], texShown[i] = t, 0, false
  end
  for e = 1, MAX_EM do
    local f = CreateFrame("Frame", nil, WorldFrame)
    f:SetSize(1, 1)
    f:SetFrameStrata(frameStrata())
    f:SetFrameLevel(1)
    f:Hide()
    emFrames[e], emUnit[e], emPlate[e], emFollow[e], emBlend[e] = f, false, false, false, "ADD"
    emCasting[e], emSignalBoost[e], emRole[e] = false, 1, false
  end
end

---------------------------------------------------------------------------
-- Rendering: apply the core's changes to textures.
---------------------------------------------------------------------------
local function render()
  local changed = sim.changed
  local pAlive, pEm, pKind, pVis = sim.pAlive, sim.pEm, sim.pKind, sim.pVis
  local pX, pY, pS, pGlyph, pFlip = sim.pSentX, sim.pSentY, sim.pSentS, sim.pGlyph, sim.pFlip
  local pR, pG, pB, pA, pK = sim.pR, sim.pG, sim.pB, sim.pA, sim.pK
  local dNew, dPos, dGlyph, dColor, dAlpha = sim.dNew, sim.dPos, sim.dGlyph, sim.dColor, sim.dAlpha
  local K = Core.K
  for n = 1, sim.nChanged do
    local i = changed[n]
    local t = textures[i]
    if not pAlive[i] then
      if texShown[i] then t:Hide(); texShown[i] = false end
    else
      local e = pEm[i]
      local f = emFrames[e]
      local new = dNew[i]
      if new then
        if texEm[i] ~= e then t:SetParent(f); texEm[i] = e end
        t:ClearAllPoints()
        t:SetBlendMode(emBlend[e])
        local k = pKind[i]
        local sub = SUBLEVEL[k] or 0
        if k == K.WORD and pK[i] == 1 then sub = 3 end   -- extruded back copy
        t:SetDrawLayer("ARTWORK", sub)
      end
      if new or dPos[i] then
        local s = pS[i]
        t:SetPoint("CENTER", f, "CENTER", pX[i], pY[i])
        t:SetSize(s, s)
      end
      if new or dGlyph[i] then
        local g = pGlyph[i]
        if pFlip[i] then t:SetTexCoord(U1[g], U0[g], V0[g], V1[g])
        else t:SetTexCoord(U0[g], U1[g], V0[g], V1[g]) end
      end
      if new or dColor[i] then t:SetVertexColor(pR[i], pG[i], pB[i]) end
      if new or dAlpha[i] then t:SetAlpha(pA[i]) end
      local show = pVis[i]
      if show ~= texShown[i] then
        if show then t:Show() else t:Hide() end
        texShown[i] = show
      end
    end
  end
  sim:clearChanged()
end

---------------------------------------------------------------------------
-- Emitters <-> plates
---------------------------------------------------------------------------
local function pinToScreen(e, plate)
  -- Fix the emitter where the plate is now (used when the plate goes away).
  local f = emFrames[e]
  if not plate or not plate.GetCenter then return false end
  local ok, x, y = pcall(plate.GetCenter, plate)
  if not ok or not x or not y or issecret(x) or issecret(y) then return false end
  local ps = safe(plate.GetEffectiveScale, plate)
  local ws = safe(WorldFrame.GetEffectiveScale, WorldFrame)
  if not ps or not ws or ws == 0 then return false end
  local fs = f:GetScale()
  f:SetParent(WorldFrame)
  f:ClearAllPoints()
  f:SetPoint("CENTER", WorldFrame, "BOTTOMLEFT", x * ps / ws / fs, y * ps / ws / fs + db.yOffset)
  return true
end

local function attach(e, plate)
  local f = emFrames[e]
  f:SetFrameStrata(frameStrata())
  f:SetScale(db.size)
  emFollow[e] = false
  local mode = db.attach
  local ok = false
  if mode == "anchor" or mode == "parent" then
    if mode == "parent" then
      ok = pcall(f.SetParent, f, plate)
    else
      f:SetParent(WorldFrame)
      ok = true
    end
    if ok then
      f:ClearAllPoints()
      ok = pcall(f.SetPoint, f, "CENTER", plate, "CENTER", 0, db.yOffset)
    end
  end
  if not ok then
    f:SetParent(WorldFrame)
    emFollow[e] = true
    if not pinToScreen(e, plate) then return false end
  end
  f:Show()
  return true
end

local function computeTier(unit)
  if not db.lod then return Core.TIER_FULL end
  if unit == "test" then return Core.TIER_FULL end
  if safe(UnitIsUnit, unit, "target") == true then return Core.TIER_FULL end
  local c = safe(UnitClassification, unit)
  if c == "elite" or c == "worldboss" or c == "rareelite" then return Core.TIER_FULL end
  return Core.TIER_LIGHT
end

-- GoblinEye roles get their own look in auto mode: a nemesis burns, an enemy
-- healer glows. (GoblinEye already shows both in its panel.)
local ROLE_THEME = { nemesis = "hellmouth", healer = "radiant" }

local function pickTheme(unit, role)
  local mode = db.theme
  if compiled[mode] then return compiled[mode] end
  if mode == "auto" and role and compiled[ROLE_THEME[role]] then return compiled[ROLE_THEME[role]] end
  if mode == "auto" and unit ~= "test" then
    local ct = safe(UnitCreatureType, unit)
    local name = ct and Themes.BY_CREATURE[ct]
    if name and compiled[name] then return compiled[name] end
  end
  return compiled[Themes.ORDER[random(#Themes.ORDER)]]
end

local function blendFor(theme)
  if db.blend == "add" then return "ADD" elseif db.blend == "blend" then return "BLEND" end
  return theme.blend or "ADD"
end

local function addPlate(unit, role)
  if not ready or not db.enabled or unitEm[unit] then return end
  local plate = C_NamePlate and safe(C_NamePlate.GetNamePlateForUnit, unit)
  if not plate or type(plate) ~= "table" then return end
  if db.who == "enemies" and safe(UnitCanAttack, "player", unit) ~= true then return end
  local theme = pickTheme(unit, role)
  local tier = computeTier(unit)
  if role == "nemesis" then tier = Core.TIER_FULL end
  local e = sim:addEmitter(theme, tier, 1)
  if not e then return end
  emBlend[e] = blendFor(theme)
  if not attach(e, plate) then sim:removeNow(e) return end
  unitEm[unit], emUnit[e], emPlate[e] = e, unit, plate
  emCasting[e], emSignalBoost[e], emRole[e] = false, 1, role or false
end

local function removePlate(unit)
  if issecret(unit) then return end
  local e = unitEm[unit]
  if not e then return end
  unitEm[unit] = nil
  emUnit[e] = false
  emRole[e] = false
  local plate = emPlate[e]
  emPlate[e] = false
  emFollow[e] = false
  -- Pin the afterglow where the mob was, then let it fade (or burst on death).
  if pinToScreen(e, plate) then
    local dead = safe(UnitIsDead, unit) == true
    sim:release(e, dead)
  else
    sim:removeNow(e)
  end
end

local function clearAll()
  for e = 1, MAX_EM do
    if sim:emitterAlive(e) then sim:removeNow(e) end
    emUnit[e], emPlate[e], emFollow[e] = false, false, false
    emFrames[e]:Hide()
  end
  for u in pairs(unitEm) do unitEm[u] = nil end
  testEmitter = nil
  render()
end

local function scanPlates()
  for i = 1, 40 do addPlate(UNIT_TOKENS[i]) end
end

local function rebuild()
  if not ready then return end
  clearAll()
  scanPlates()
end

local function updateTiers()
  for e = 1, MAX_EM do
    local u = emUnit[e]
    if u and sim:emitterAlive(e) then
      local tier = computeTier(u)
      if emRole[e] == "nemesis" then tier = Core.TIER_FULL end
      if tier == Core.TIER_FULL and sim.eTier[e] ~= Core.TIER_FULL then sim:pulse(e, 1) end
      sim:setTier(e, tier)
    end
  end
end

-- A pulse for one plate's emitter (hit, cast), or for all of them.
local function pulseUnit(unit, amount)
  if not ready or issecret(unit) or type(unit) ~= "string" then return end
  local e = unitEm[unit]
  if e then sim:pulse(e, amount) end
end

local function pulseAll(amount)
  for e = 1, MAX_EM do
    if emUnit[e] then sim:pulse(e, amount) end
  end
end

local function updateBoosts()
  for e = 1, MAX_EM do
    local u = emUnit[e]
    if u and u ~= "test" and sim:emitterAlive(e) then
      local b = safe(UnitAffectingCombat, u) == true and 1.5 or 1
      if emSignalBoost[e] > b then b = emSignalBoost[e] end
      sim:setBoost(e, b)
    end
  end
end

local function updateDepthScale()
  if not db.depthScale then return end
  local ws = safe(WorldFrame.GetEffectiveScale, WorldFrame)
  if not ws or ws == 0 then return end
  for e = 1, MAX_EM do
    local plate = emPlate[e]
    if plate and db.attach ~= "parent" then
      local ps = safe(plate.GetEffectiveScale, plate)
      if ps then
        local s = db.size * ps / ws
        if s < 0.3 then s = 0.3 elseif s > 3 then s = 3 end
        emFrames[e]:SetScale(s)
      end
    end
  end
end

---------------------------------------------------------------------------
-- Test mode: an emitter in the middle of the screen, no mob needed.
---------------------------------------------------------------------------
local function startTest(themeName)
  if testEmitter and sim:emitterAlive(testEmitter) then sim:removeNow(testEmitter) end
  testEmitter = nil
  local theme = compiled[themeName] or pickTheme("test")
  local e = sim:addEmitter(theme, Core.TIER_FULL, 1)
  if not e then say("no free emitter slot") return end
  emBlend[e] = blendFor(theme)
  local f = emFrames[e]
  f:SetParent(WorldFrame)
  f:SetFrameStrata(frameStrata())
  f:SetScale(db.size)
  f:ClearAllPoints()
  f:SetPoint("CENTER", WorldFrame, "CENTER", 0, -40)
  f:Show()
  emUnit[e], emPlate[e], emFollow[e] = "test", false, false
  testEmitter = e
  say("test: " .. theme.title .. " (" .. theme.name .. ")")
end

local function stopTest()
  testCycle = false
  if testEmitter and sim:emitterAlive(testEmitter) then sim:release(testEmitter, true) end
  if testEmitter then emUnit[testEmitter] = false end
  testEmitter = nil
end

---------------------------------------------------------------------------
-- Driver
---------------------------------------------------------------------------
local driver = CreateFrame("Frame")
local slowTimer = 0

local function onUpdate(_, elapsed)
  if not ready then return end
  local t0 = profile()
  local n = Core.clockAdvance(clock, elapsed)
  for _ = 1, n do sim:tick(STEP) end
  -- Emitters the core finished releasing: hide their frames.
  for k = 1, sim.nFreed do
    local e = sim.freed[k]
    if not emUnit[e] then emFrames[e]:Hide() end
  end
  if n > 0 then render() end
  -- Follow-mode emitters track their plate every frame.
  for e = 1, MAX_EM do
    if emFollow[e] and emPlate[e] then pinToScreen(e, emPlate[e]) end
  end
  slowTimer = slowTimer + elapsed
  if slowTimer > 0.5 then
    slowTimer = 0
    updateBoosts()
    updateDepthScale()
  end
  if testCycle then
    testCycleTime = testCycleTime + elapsed
    if testCycleTime > 6 then
      testCycleTime = 0
      testCycleIndex = testCycleIndex % #Themes.ORDER + 1
      startTest(Themes.ORDER[testCycleIndex])
    end
  end
  local dt = profile() - t0
  stats.avg = stats.avg * 0.98 + dt * 0.02
  stats.frames = stats.frames + 1
  if dt > stats.peak or stats.frames - stats.peakTime > 300 then
    stats.peak, stats.peakTime = dt, stats.frames
  end
end

local function tryRegister(event)
  eventOK[event] = pcall(driver.RegisterEvent, driver, event)
end

-- Build once (out of combat), then run. Off means no OnUpdate at all, so
-- with the effects off the host addon pays nothing per frame.
local function start()
  if ready or not db or not db.enabled then return end
  if not built then
    if InCombatLockdown and InCombatLockdown() then
      startPending = true
      return
    end
    buildUV()
    compiled = Themes.compileAll()
    sim = Core.new(CAP, MAX_EM, floor((GetTime and GetTime() or 1) * 1000) % 2147483646 + 1)
    clock = Core.newClock(STEP)
    createPool()
    built = true
  end
  sim:setIntensity(db.intensity)
  ready = true
  driver:SetScript("OnUpdate", onUpdate)
  scanPlates()
end

local function stop()
  if not ready then return end
  testCycle = false
  clearAll()
  ready = false
  driver:SetScript("OnUpdate", nil)
end

local function setEnabled(on)
  db.enabled = on
  if on then start() else stop() end
end

driver:SetScript("OnEvent", function(_, event, arg1)
  if event == "ADDON_LOADED" then
    if arg1 ~= ADDON then return end
    if MODULE then
      GoblinEyeTargetWatchDB = GoblinEyeTargetWatchDB or {}
      GoblinEyeTargetWatchDB.emanate = GoblinEyeTargetWatchDB.emanate or {}
      db = GoblinEyeTargetWatchDB.emanate
    else
      EmanateDB = EmanateDB or {}
      db = EmanateDB
    end
    for k, v in pairs(DEFAULTS) do if db[k] == nil then db[k] = v end end
  elseif event == "PLAYER_LOGIN" then
    start()
  elseif event == "PLAYER_REGEN_ENABLED" then
    if startPending then startPending = false; start() end
  elseif not ready then
    return
  elseif event == "NAME_PLATE_UNIT_ADDED" then
    if not issecret(arg1) then addPlate(arg1) end
  elseif event == "NAME_PLATE_UNIT_REMOVED" then
    removePlate(arg1)
  elseif event == "PLAYER_TARGET_CHANGED" then
    updateTiers()
  elseif event == "UNIT_SPELLCAST_START" or event == "UNIT_SPELLCAST_CHANNEL_START" then
    pulseUnit(arg1, 0.8)      -- the mob starts casting: the effect flares
  elseif event == "UNIT_HEALTH" then
    pulseUnit(arg1, 0.25)     -- the event alone (no value read): it was hit or healed
  elseif event == "PLAYER_REGEN_DISABLED" then
    pulseAll(0.6)             -- a fight starts
  elseif event == "PLAYER_ENTERING_WORLD" then
    rebuild()
  end
end)

driver:RegisterEvent("ADDON_LOADED")
driver:RegisterEvent("PLAYER_LOGIN")
for _, ev in ipairs({ "NAME_PLATE_UNIT_ADDED", "NAME_PLATE_UNIT_REMOVED", "PLAYER_TARGET_CHANGED",
  "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED", "UNIT_SPELLCAST_START",
  "UNIT_SPELLCAST_CHANNEL_START", "UNIT_HEALTH" }) do
  tryRegister(ev)
end

---------------------------------------------------------------------------
-- GoblinEye's signals. GoblinEye calls this for each radar row it updates
-- with a nameplate: casting, targeting you, enemy healer, nemesis, team
-- target. Plain booleans only; no allocation.
---------------------------------------------------------------------------
-- True only for a plain true; a secret value counts as false (fail closed).
local function plain(v)
  if issecret(v) then return false end
  return v == true
end

function ns.NoteRow(unit, casting, targetingYou, healer, nemesis, teamTarget, castOnYou)
  if not ready or not unit or issecret(unit) or type(unit) ~= "string" then return end
  local e = unitEm[unit]
  if not e then return end
  casting, targetingYou, healer = plain(casting), plain(targetingYou), plain(healer)
  nemesis, teamTarget, castOnYou = plain(nemesis), plain(teamTarget), plain(castOnYou)
  if casting and not emCasting[e] then sim:pulse(e, castOnYou == true and 1.3 or 0.8) end
  emCasting[e] = casting
  local boost = 1
  if targetingYou == true then boost = 1.6 end
  if teamTarget == true then boost = boost + 0.4 end
  if boost > emSignalBoost[e] then sim:pulse(e, 0.6) end
  emSignalBoost[e] = boost
  -- Role changes re-dress the mob (auto theme only).
  local role = (nemesis == true and "nemesis") or (healer == true and "healer") or false
  if role ~= emRole[e] and db.theme == "auto" then
    removePlate(unit)
    addPlate(unit, role or nil)
    local ne = unitEm[unit]
    if ne then sim:pulse(ne, 1.5) end
  elseif teamTarget == true and sim.eTier[e] ~= Core.TIER_FULL then
    sim:setTier(e, Core.TIER_FULL)
  end
end

---------------------------------------------------------------------------
-- Probe: checks the things we couldn't verify outside the game.
---------------------------------------------------------------------------
local function yesno(v) return v and "|cff00ff00yes|r" or "|cffff4040no|r" end

local function describe(v)
  if v == nil then return "nil" end
  if issecret(v) then return "|cffff8000secret|r" end
  return tostring(v)
end

local function probe()
  local _, build, _, iface = GetBuildInfo()
  say("probe: build " .. tostring(build) .. ", interface " .. tostring(iface))
  say("  C_NamePlate.GetNamePlateForUnit: " .. yesno(C_NamePlate and C_NamePlate.GetNamePlateForUnit))
  say("  issecretvalue: " .. yesno(issecretvalue) .. "   debugprofilestop: " .. yesno(debugprofilestop))
  for _, ev in ipairs({ "NAME_PLATE_UNIT_ADDED", "NAME_PLATE_UNIT_REMOVED", "PLAYER_TARGET_CHANGED" }) do
    say("  event " .. ev .. ": " .. yesno(eventOK[ev]))
  end
  local t = textures[1]
  say("  atlas texture: " .. describe(t and t.GetTexture and t:GetTexture()) ..
    " (if " .. CMD .. " test shows green boxes, the TGA didn't load)")
  local plate = C_NamePlate and safe(C_NamePlate.GetNamePlateForUnit, "target")
  if not plate then
    say("  target plate: none (target an enemy with its nameplate showing and probe again)")
    return
  end
  local ok, x, y = pcall(plate.GetCenter, plate)
  say("  target plate center: " .. (ok and (describe(x) .. ", " .. describe(y)) or "error"))
  say("  plate scale: " .. describe(safe(plate.GetEffectiveScale, plate)) ..
    "  strata: " .. describe(safe(plate.GetFrameStrata, plate)) ..
    "  level: " .. describe(safe(plate.GetFrameLevel, plate)))
  local okc, ct = pcall(UnitCreatureType, "target")
  say("  creature type: " .. (okc and describe(ct) or "error") ..
    "  classification: " .. describe(select(2, pcall(UnitClassification, "target"))))
  say("  can attack: " .. describe(select(2, pcall(UnitCanAttack, "player", "target"))) ..
    "  in combat: " .. describe(select(2, pcall(UnitAffectingCombat, "target"))) ..
    "  is target: " .. describe(select(2, pcall(UnitIsUnit, "target", "target"))))
  local e
  for u, em in pairs(unitEm) do
    if safe(UnitIsUnit, u, "target") == true then e = em end
  end
  if e then
    say("  target effect: on, tier " .. (sim.eTier[e] == Core.TIER_FULL and "full" or "light") ..
      ", " .. (emFollow[e] and "following by position (anchor refused)" or ("anchored (" .. db.attach .. ")")) ..
      ", theme " .. sim.eTheme[e].name)
  else
    say("  target effect: none on the target")
  end
end

---------------------------------------------------------------------------
-- Slash commands
---------------------------------------------------------------------------
local INTENSITY_NAMES = { low = 1, normal = 2, high = 3, hell = 4 }

local function help()
  say("commands (" .. CMD .. " <command>):")
  say("  on | off | toggle")
  say("  theme <name|auto|mix>  -  themes  (list)")
  say("  intensity 1-4  (low, normal, high, hell)")
  say("  size 0.5-2.5   -  lod on|off   -  who enemies|all")
  say("  attach anchor|parent|follow   -  layer back|front   -  blend theme|add|blend")
  say("  test [theme|all|off]   -  stats   -  probe   -  reset")
end

function ns.Command(msg)
  if not db then say("still loading") return end
  local cmd, rest = (msg or ""):lower():match("^%s*(%S*)%s*(.-)%s*$")
  local needsRun = cmd ~= "" and cmd ~= "help" and cmd ~= "on" and cmd ~= "off" and cmd ~= "toggle"
    and cmd ~= "reset"
  if needsRun and not ready then
    say(db.enabled and "starting after this fight" or ("off; type " .. CMD .. " on"))
    return
  end
  if cmd == "" or cmd == "help" then
    help()
  elseif cmd == "on" or cmd == "off" or cmd == "toggle" then
    if cmd == "toggle" then setEnabled(not db.enabled) else setEnabled(cmd == "on") end
    say(db.enabled and (ready and "on" or "on after this fight") or "off")
  elseif cmd == "themes" then
    for _, name in ipairs(Themes.ORDER) do say("  " .. name .. "  -  " .. compiled[name].title) end
    say("  auto (by creature type), mix (random per mob)")
  elseif cmd == "theme" then
    if rest == "auto" or rest == "mix" or compiled[rest] then
      db.theme = rest
      rebuild()
      say("theme: " .. rest)
    else
      say("unknown theme; /ema themes lists them")
    end
  elseif cmd == "intensity" then
    local v = INTENSITY_NAMES[rest] or tonumber(rest)
    if v and v >= 1 and v <= 4 then
      db.intensity = floor(v)
      sim:setIntensity(db.intensity)
      say("intensity: " .. db.intensity)
    else
      say("intensity 1-4")
    end
  elseif cmd == "size" then
    local v = tonumber(rest)
    if v and v >= 0.5 and v <= 2.5 then db.size = v; rebuild(); say("size: " .. v)
    else say("size 0.5-2.5") end
  elseif cmd == "lod" then
    db.lod = (rest ~= "off"); updateTiers(); say("level of detail: " .. (db.lod and "on" or "off (full on every mob)"))
  elseif cmd == "who" and (rest == "enemies" or rest == "all") then
    db.who = rest; rebuild(); say("who: " .. rest)
  elseif cmd == "attach" and (rest == "anchor" or rest == "parent" or rest == "follow") then
    db.attach = rest; rebuild(); say("attach: " .. rest)
  elseif cmd == "layer" and (rest == "back" or rest == "front") then
    db.layer = rest; rebuild(); say("layer: " .. rest)
  elseif cmd == "blend" and (rest == "theme" or rest == "add" or rest == "blend") then
    db.blend = rest; rebuild(); say("blend: " .. rest)
  elseif cmd == "test" then
    if rest == "off" then
      stopTest(); say("test off")
    elseif rest == "all" then
      testCycle, testCycleIndex, testCycleTime = true, 1, 0
      startTest(Themes.ORDER[1])
    else
      testCycle = false
      startTest(rest ~= "" and rest or nil)
    end
  elseif cmd == "stats" then
    local live = 0
    for e = 1, MAX_EM do if sim:emitterAlive(e) then live = live + 1 end end
    say(string.format("glyphs %d / %d (pool %d), effects %d, avg %.3f ms/frame, peak %.2f ms",
      sim.used, sim.limit, CAP, live, stats.avg, stats.peak))
  elseif cmd == "probe" then
    probe()
  elseif cmd == "reset" then
    for k, v in pairs(DEFAULTS) do db[k] = v end
    if built then sim:setIntensity(db.intensity) end
    if ready then rebuild() else start() end
    say("settings reset")
  else
    help()
  end
end

if not MODULE then
  SLASH_EMANATE1, SLASH_EMANATE2 = "/emanate", "/ema"
  SlashCmdList.EMANATE = ns.Command
end
