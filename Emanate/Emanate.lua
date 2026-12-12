-- Emanate: the WoW layer. Puts the core's glyphs on frames of our own that sit
-- on each enemy's health bar, and feeds the core everything the game (and
-- GoblinEye, when Emanate runs inside it) knows about that mob.
--
-- Rules kept here:
-- * Never touch Blizzard's nameplate frames: no reparenting, no hooks, no
--   attribute changes. Our frames are children of WorldFrame. They only anchor
--   to the plate's health bar and read its size, position and scale.
-- * Every value read from the game goes through pcall and issecretvalue and
--   fails closed: if we can't read it plainly, a default is used.
-- * Everything sits behind the plate: our frames are BACKGROUND strata at
--   frame level 0, and the core dims any glyph over the bar or the name.
--   No setting and no look can change that.
-- * All textures and frames are created once, out of combat. Per frame there
--   are no table, string or closure allocations.
-- * Cosmetic only.

local ADDON, parent = ...
parent.Emanate = parent.Emanate or {}
local ns = parent.Emanate
local Core, Themes = ns.Core, ns.Themes
-- the kinds of glyph drawn solid with glow "auto": figure cells and crawlers
local SOLID_KIND1, SOLID_KIND2 = Core.K.CELL, Core.K.CRAWL

-- Standalone ("Emanate") or built into GoblinEye ("GoblinEyeTargetWatch").
local MODULE = ADDON ~= "Emanate"

local pcall, type, floor, random, abs = pcall, type, math.floor, math.random, math.abs
local issecret = issecretvalue or function() return false end
local profile = debugprofilestop or function() return 0 end

local CAP, MAX_EM = 6000, 40
local STEP = 1 / 30
local TEXTURE = "Interface\\AddOns\\" .. ADDON .. (MODULE and "\\Emanate" or "") .. "\\media\\glyphs"
-- the same glyphs with a dark halo, for solid (BLEND) glyphs: a thin outline
-- that keeps their colour strong over any ground
local TEXTURE_SOLID = TEXTURE .. "_solid"
local CMD = MODULE and "/gewatch fx" or "/ema"
local FALLBACK_W, FALLBACK_H = 55, 5     -- half size used when the bar can't be read
local HIT_GAP = 0.12                      -- at most one hit flinch this often per mob

local DEFAULTS = { enabled = true, intensity = 4, theme = "auto", size = 1.0, who = "enemies", zoom = "auto",
  glow = "auto" }

-- Scaling for the view. The looks are made for a bar about this wide on screen
-- (in the game's 768-tall screen units) and a camera this far out (yards).
-- A smaller bar, or the camera further out, draws everything bigger, so the
-- figures still read when you play zoomed out. Modest: x1.36 at 39 yards (the
-- farthest zoom in a 16001 probe), never more than x1.5 at 100%.
local MIN_BAR_SCREEN = 90
local REF_ZOOM, ZOOM_POWER, ZOOM_MAX = 18, 0.4, 1.5
local BASE_CAMERA = 15                    -- yards per unit of cameraDistanceMaxZoomFactor

-- The sliders: Options → AddOns → Goblin Eye (or Emanate) and "set" on the
-- slash command. Values are kept as the engine takes them; "scale" turns one
-- into what the slider shows (100 = 100%). Defaults are the look as designed.
local SETTINGS = {
  { key = "size", label = "Size", low = 0.25, high = 3, step = 0.05, scale = 100, unit = "%", default = 1,
    tip = "How big everything is drawn and how far it reaches out of the bar." },
  { key = "zoomStrength", label = "Zoom scaling", low = 0, high = 2, step = 0.1, scale = 100, unit = "%", default = 1,
    tip = "How much bigger it is drawn as the camera zooms out. 0 = the camera makes no difference." },
  { key = "minBar", label = "Small bar boost", low = 0, high = 200, step = 10, scale = 1, unit = "", default = MIN_BAR_SCREEN,
    tip = "A bar narrower than this on screen is drawn as if it were this wide, so its figures still read. 0 = off." },
  { key = "density", label = "Density", low = 0.25, high = 3, step = 0.05, scale = 100, unit = "%", default = 1,
    tip = "How much of everything: rain, flames, sparks and how many glyphs one mob may use." },
  { key = "figures", label = "Figures", low = 0, high = 3, step = 0.05, scale = 100, unit = "%", default = 1,
    tip = "How many figures climb out of the bar. Above 100% they may crowd closer together. 0 = none." },
  { key = "speed", label = "Animation speed", low = 0.25, high = 3, step = 0.05, scale = 100, unit = "%", default = 1,
    tip = "How fast everything moves, grows and fades. Reacting to the mob's own movement stays in real time." },
  { key = "depth", label = "Depth", low = 0, high = 2, step = 0.05, scale = 100, unit = "%", default = 1,
    tip = "Perspective and parallax: things in front bigger and swinging more, things behind smaller, darker and bluer. 0 = flat." },
  { key = "opacity", label = "Opacity", low = 0.1, high = 1, step = 0.05, scale = 100, unit = "%", default = 1,
    tip = "How solid every glyph is." },
  { key = "brightness", label = "Brightness", low = 0.5, high = 2, step = 0.05, scale = 100, unit = "%", default = 1,
    tip = "Colour strength of every glyph." },
  { key = "saturation", label = "Colour saturation", low = 0, high = 2, step = 0.05, scale = 100, unit = "%", default = 1,
    tip = "0 = grey, 100% = the look's own colours, 200% = more vivid." },
  { key = "trails", label = "Rain trail length", low = 0.25, high = 3, step = 0.05, scale = 100, unit = "%", default = 1,
    tip = "How long the trails behind falling glyphs last." },
  { key = "movement", label = "Movement reaction", low = 0, high = 3, step = 0.05, scale = 100, unit = "%", default = 1,
    tip = "How much the figures lean when the mob runs, the footprints it leaves and the burst when it stops. 0 = none." },
  { key = "signals", label = "Reaction strength", low = 0, high = 3, step = 0.05, scale = 100, unit = "%", default = 1,
    tip = "How strongly it reacts to the game: targeted, on you, casting, hit, kicked, healers, nemesis and the rest. 0 = none." },
  { key = "tilt", label = "Camera tilt", low = 0, high = 2, step = 0.05, scale = 100, unit = "%", default = 1,
    tip = "How much lower things toward you sit, as seen from a camera looking down. 0 = no tilt." },
  { key = "distance", label = "Distance scaling", low = 0, high = 2, step = 0.05, scale = 100, unit = "%", default = 1,
    tip = "How much smaller far mobs' effects are (Goblin Eye's range). 100% = three quarters size at 40 yards. 0 = off." },
  { key = "textDim", label = "Glyphs over name and numbers", low = 0, high = 0.4, step = 0.01, scale = 100, unit = "%",
    default = Core.CLEAR_ALPHA,
    tip = "How visible glyphs are where they cross the name and health numbers. Lower keeps the text clearer. 0 = hidden there." },
}
local SETTING = {}
for _, s in ipairs(SETTINGS) do SETTING[s.key] = s; SETTING[s.key:lower()] = s end
ns.SETTINGS = SETTINGS

local db
local sim, clock
local compiled = {}
local field                                -- full-screen frame for what has left the bar
local textures, texHome, texShown, texLevel, texBlend = {}, {}, {}, {}, {}
local emFrames, emUnit, emBar, emBarless, emScale, emBlend = {}, {}, {}, {}, {}, {}
local emHitT, emCastKind, emRepick = {}, {}, {}
-- where the bar's position on screen was last read from ("bar", "own frame",
-- "plate" or false), and the plate, for the fallbacks
local emPosFrom, emPlate = {}, {}
-- signals per emitter: from the game (polled) and from GoblinEye (NoteRow)
local sgTarget, sgCombat, sgTapped, sgRare, sgOnYou = {}, {}, {}, {}, {}
local geSeen, geOnYou, geOnPet, geHealer, geOom, geNemesis, geTeam = {}, {}, {}, {}, {}, {}, {}
local geLoose, geQuest, geKick, geCombat, geBoss, geTrend = {}, {}, {}, {}, {}, {}
local unitEm = {}
local U0, U1, V0, V1 = {}, {}, {}, {}
local UNIT_TOKENS, TARGET_TOKENS = {}, {}
for i = 1, 40 do
  UNIT_TOKENS[i] = "nameplate" .. i
  TARGET_TOKENS["nameplate" .. i] = "nameplate" .. i .. "target"
end
local ready, built, startPending = false, false, false
local testEmitter, testCycle, testCycleIndex, testCycleTime = nil, false, 0, 0
local testStory, storyT, testX, testY = false, 0, 0, 0
local testPlate
local stats = { avg = 0, peak = 0, peakTime = 0, frames = 0 }
local eventOK = {}
local worldScale = 1
local camK = 1
local camKind, camVal = 0, 0   -- what the camera size came from (see camText)
-- You: whether you are moving, turning or zooming. With fewer than 3
-- plates on screen the core can't tell your own motion from a mob's, so it
-- trusts a lone plate's motion only while we're sure you stand still.
local youMoving, youTurning, youLooking = false, false, false
local youFacing, youZoom, youActive, youStill = nil, nil, -99, false
local SETTLE = 0.35                         -- seconds after you stop before a lone plate counts
local evCount = {}                          -- how often each movement event fired (for the probes)
local watchTick                              -- the movement watch of "probes watch" (set further down)

local function say(msg)
  if DEFAULT_CHAT_FRAME then
    DEFAULT_CHAT_FRAME:AddMessage((MODULE and "|cff00ff41Goblin Eye fx|r " or "|cff00ff41Emanate|r ") .. msg)
  end
end

-- Read a game value safely: nil if the call fails or the value is secret.
local function safe(fn, a, b)
  if not fn then return nil end
  local ok, v = pcall(fn, a, b)
  if not ok or v == nil or issecret(v) then return nil end
  return v
end

local function getField(t, k) return t[k] end
local function safeField(t, k)
  if type(t) ~= "table" then return nil end
  local ok, v = pcall(getField, t, k)
  if ok and type(v) == "table" then return v end
  return nil
end

-- True only for a plain true; a secret value counts as false (fail closed).
local function plain(v)
  if issecret(v) then return false end
  return v == true
end
local function num(b) return b and 1 or 0 end
local function now() return GetTime and GetTime() or 0 end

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
end

local function behind(f)
  f:SetFrameStrata("BACKGROUND")
  f:SetFrameLevel(0)
end

local function createPool()
  field = CreateFrame("Frame", nil, WorldFrame)
  field:SetAllPoints(WorldFrame)
  behind(field)
  field:Show()
  for e = 1, MAX_EM do
    local f = CreateFrame("Frame", nil, WorldFrame)
    f:SetSize(1, 1)
    behind(f)
    f:Hide()
    emFrames[e], emUnit[e], emBar[e], emBarless[e], emScale[e], emBlend[e] = f, false, false, false, 1, "ADD"
    emHitT[e], emCastKind[e], emRepick[e] = 0, 0, false
    emPosFrom[e], emPlate[e] = false, false
    sgTarget[e], sgCombat[e], sgTapped[e], sgRare[e], sgOnYou[e] = 0, 0, 0, 0, 0
    geSeen[e], geOnYou[e], geOnPet[e], geHealer[e], geOom[e], geNemesis[e], geTeam[e] = -99, 0, 0, 0, 0, 0, 0
    geLoose[e], geQuest[e], geKick[e], geCombat[e], geBoss[e], geTrend[e] = 0, 0, 0, 0, 0, 0
  end
  for i = 1, CAP do
    local t = field:CreateTexture(nil, "ARTWORK")
    t:SetTexture(TEXTURE)
    t:SetBlendMode("ADD")
    t:Hide()
    textures[i], texHome[i], texShown[i], texLevel[i], texBlend[i] = t, 0, false, 99, "ADD"
  end
end

-- A stand-in plate for test mode, drawn above the effect like a real one, so
-- you can check the name and numbers stay readable.
local function createTestPlate()
  local p = CreateFrame("Frame", nil, WorldFrame)
  p:SetFrameStrata("LOW")
  p:SetSize(110, 10)
  local bg = p:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints(p)
  bg:SetColorTexture(0.12, 0.02, 0.02, 0.9)
  local fill = p:CreateTexture(nil, "ARTWORK")
  fill:SetPoint("TOPLEFT", p, "TOPLEFT", 0, 0)
  fill:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", 0, 0)
  fill:SetWidth(78)
  fill:SetColorTexture(0.75, 0.1, 0.1, 1)
  local name = p:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  name:SetPoint("BOTTOM", p, "TOP", 0, 2)
  name:SetText("Test dummy")
  local pct = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  pct:SetPoint("CENTER", p, "CENTER", 0, 0)
  pct:SetText("71%")
  p:Hide()
  testPlate = p
end

---------------------------------------------------------------------------
-- Rendering: apply the core's changes to textures. A glyph still on the bar
-- draws on its mob's frame; one that has left it draws on the field.
---------------------------------------------------------------------------
local function render()
  local changed = sim.changed
  local pAlive, pEm, pVis, pWorld, pLevel = sim.pAlive, sim.pEm, sim.pVis, sim.pWorld, sim.pLevel
  local pX, pY, pS, pGlyph, pFlip = sim.pSentX, sim.pSentY, sim.pSentS, sim.pGlyph, sim.pFlip
  local pR, pG, pB, pA, pSolid, pKind = sim.pR, sim.pG, sim.pB, sim.pA, sim.pSolid, sim.pKind
  local dNew, dPos, dGlyph, dColor, dAlpha = sim.dNew, sim.dPos, sim.dGlyph, sim.dColor, sim.dAlpha
  for n = 1, sim.nChanged do
    local i = changed[n]
    local t = textures[i]
    if not pAlive[i] then
      if texShown[i] then t:Hide(); texShown[i] = false end
    else
      local e = pEm[i]
      local world = pWorld[i]
      local home = world and 0 or e
      local rel = world and field or emFrames[e]
      local new = dNew[i]
      local moved = false
      if home ~= texHome[i] then
        t:SetParent(rel)
        t:ClearAllPoints()
        texHome[i], texLevel[i] = home, 99
        moved = true
      end
      local bl = emBlend[e]
      -- auto: the figures, and everything behind the bar, solid; the light
      -- (fire, sparks, rain) in front glowing
      if bl == "AUTO" then bl = (pSolid[i] or pKind[i] == SOLID_KIND1 or pKind[i] == SOLID_KIND2) and "BLEND" or "ADD" end
      if bl ~= texBlend[i] then
        t:SetBlendMode(bl)
        t:SetTexture(bl == "BLEND" and TEXTURE_SOLID or TEXTURE)
        texBlend[i] = bl
        moved = true   -- a new texture: set its coordinates again
      end
      local lv = pLevel[i]
      if lv ~= texLevel[i] then t:SetDrawLayer("ARTWORK", lv); texLevel[i] = lv end
      if new or moved or dPos[i] then
        local s = pS[i]
        if world then t:SetPoint("CENTER", field, "BOTTOMLEFT", pX[i], pY[i])
        else t:SetPoint("CENTER", rel, "CENTER", pX[i], pY[i]) end
        if s < 0.5 then s = 0.5 end
        t:SetSize(s, s)
      end
      if new or moved or dGlyph[i] then
        local g = pGlyph[i]
        if pFlip[i] then t:SetTexCoord(U1[g], U0[g], V0[g], V1[g])
        else t:SetTexCoord(U0[g], U1[g], V0[g], V1[g]) end
      end
      if new or moved or dColor[i] then t:SetVertexColor(pR[i], pG[i], pB[i]) end
      if new or moved or dAlpha[i] then t:SetAlpha(pA[i]) end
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
-- The health bar
---------------------------------------------------------------------------
local function isRegion(v)
  return type(v) == "table" and type(v.GetCenter) == "function" and type(v.GetSize) == "function"
end

-- Finds the plate's health bar (read only), or nil.
local function findBar(plate)
  local uf = safeField(plate, "UnitFrame")
  if not uf then return nil end
  local bar = safeField(uf, "healthBar")
  if isRegion(bar) then return bar end
  local box = safeField(uf, "HealthBarsContainer")
  bar = box and safeField(box, "healthBar")
  if isRegion(bar) then return bar end
  return nil
end

local function readScale(region)
  local ok, s = pcall(region.GetEffectiveScale, region)
  if ok and type(s) == "number" and not issecret(s) and s > 0 then return s end
  return nil
end

-- Read where the bar is and how big, and tell the core. Called every frame
-- for every mob. The emitter frame's scale makes one of its units one of the
-- bar's, so everything is sized to the bar on screen.
-- How far out the camera is, as a size factor (1 = the distance the looks are
-- made for). The live camera distance if the game gives it, else the maximum
-- zoom setting (most people who raise it play at it), else 1.
local function param(key)
  local v = key == "size" and db.size or (db.params and db.params[key])
  if type(v) ~= "number" or v ~= v then return SETTING[key].default end
  return v
end

local function zoomFactor(yards)
  local strength = param("zoomStrength")
  local k = (yards / REF_ZOOM) ^ (ZOOM_POWER * strength)
  local cap = ZOOM_MAX ^ strength
  if cap > Core.VIEW_MAX then cap = Core.VIEW_MAX end
  if k < 1 then k = 1 elseif k > cap then k = cap end
  return k
end

-- Read every frame, with no easing, so the size moves in step with the
-- camera and the plate's own scale (no strings made here: camText does that).
local function readCamera()
  local forced = tonumber(db.zoom)
  if forced then camKind, camVal = 1, forced return forced end
  if db.zoom == "off" then camKind = 2 return 1 end
  local z = safe(GetCameraZoom)
  if type(z) == "number" and z == z and z > 0 then
    camKind, camVal = 3, z
    return zoomFactor(z)
  end
  local getCVar = (C_CVar and C_CVar.GetCVar) or GetCVar
  local m = tonumber(safe(getCVar, "cameraDistanceMaxZoomFactor"))
  if m and m == m and m > 0 then
    camKind, camVal = 4, m
    return zoomFactor(m * BASE_CAMERA)
  end
  camKind = 0
  return 1
end

local function camText()
  if camKind == 1 then return "set to " .. camVal end
  if camKind == 2 then return "off" end
  if camKind == 3 then return string.format("camera %.1f yd", camVal) end
  if camKind == 4 then return string.format("max zoom setting %.1f", camVal) end
  return "none"
end

-- The view factor for one effect: whichever is bigger of the camera factor
-- and what it takes to draw the bar as if it were MIN_BAR_SCREEN wide.
local function viewFor(screenW)
  local v = camK
  if screenW and screenW > 0 then
    local small = param("minBar") / screenW
    if small > v then v = small end
  end
  return v
end

-- Read whether you're moving or turning (every frame). Still only with
-- positive evidence: moving readable and false, facing readable and
-- unchanged, no turn or free look held, the camera not zooming, for a moment.
local function readYou()
  local t = now()
  local mv = safe(IsPlayerMoving)
  local sp = safe(GetUnitSpeed, "player")
  local f = safe(GetPlayerFacing)
  local z = safe(GetCameraZoom)
  if mv == true or (type(sp) == "number" and sp > 0) then youActive = t end
  if type(f) == "number" then
    if youFacing and abs(f - youFacing) > 0.0015 then youActive = t end
    youFacing = f
  else
    youFacing = nil
  end
  if type(z) == "number" then
    if youZoom and abs(z - youZoom) > 0.01 then youActive = t end
    youZoom = z
  end
  if youMoving or youTurning or youLooking then youActive = t end
  youStill = (mv == false or (type(sp) == "number" and sp == 0)) and youFacing ~= nil and t - youActive > SETTLE
  sim:setSelfStill(youStill)
end

-- A region's centre in the field's units (x, y and the factor to get there),
-- or nil if it can't be read, is secret, or isn't a number.
local function readCentre(region, es)
  local ok, x, y = pcall(region.GetCenter, region)
  if not ok or type(x) ~= "number" or type(y) ~= "number" or issecret(x) or issecret(y) or x ~= x or y ~= y then
    return nil
  end
  es = es or readScale(region)
  if not es then return nil end
  return x, y, es / worldScale
end

local function track(e)
  local bar, f = emBar[e], emFrames[e]
  local es = readScale(bar)
  if not es then
    sim:setView(e, viewFor(nil))
    sim:setAnchor(e, 0, 0, 0, FALLBACK_W, FALLBACK_H, false)
    return
  end
  local kw = es / worldScale
  if abs(kw - emScale[e]) > emScale[e] * 0.01 then
    f:SetScale(kw)
    emScale[e] = kw
  end
  local w, h = FALLBACK_W * 2, FALLBACK_H * 2
  if not emBarless[e] then
    local ok, bw, bh = pcall(bar.GetSize, bar)
    if ok and type(bw) == "number" and type(bh) == "number" and not issecret(bw) and not issecret(bh) then
      w, h = bw, bh
    end
  end
  sim:setView(e, viewFor(w * es))
  -- Where the bar is on screen. The bar itself first; if the game won't say
  -- (it refused for nameplate bars in a 16001 probe), our own frame, which is
  -- anchored on the bar's centre; then the plate. Each is in its own scale,
  -- so it's turned into the field's units with that frame's scale.
  local x, y, k = readCentre(bar, es)
  local from = "bar"
  if not x then x, y, k = readCentre(f, nil); from = "own frame" end
  if not x and emPlate[e] then x, y, k = readCentre(emPlate[e], nil); from = "plate" end
  if x then
    emPosFrom[e] = from
    sim:setAnchor(e, x * k, y * k, kw, w * 0.5, h * 0.5, true)
  else
    emPosFrom[e] = false
    sim:setAnchor(e, 0, 0, 0, w * 0.5, h * 0.5, false)
  end
end

---------------------------------------------------------------------------
-- Choosing the look: by player class, else beast family, else creature type.
---------------------------------------------------------------------------
-- A player's class file, or nil. Inside Goblin Eye this is its class finder
-- (what WoW shows now, what was seen before the fight, or the battleground
-- scoreboard); otherwise UnitClass. Anything unreadable or secret is nil, and
-- then the look doesn't guess (fail closed).
local function classOf(unit)
  local cf
  if MODULE and type(parent.KnownClass) == "function" then
    local ok, v = pcall(parent.KnownClass, unit)
    if ok then cf = v end
  elseif UnitClass then
    local ok, _, v = pcall(UnitClass, unit)
    if ok then cf = v end
  end
  if type(cf) == "string" and not issecret(cf) and cf ~= "" then return cf end
  return nil
end

local lookGuessed = false   -- the last look was picked for a player whose class couldn't be read
local function lookFor(unit)
  lookGuessed = false
  local mode = db.theme
  if compiled[mode] then return compiled[mode] end
  if mode ~= "mix" and unit ~= "test" then
    local classFile
    if safe(UnitIsPlayer, unit) == true then
      classFile = classOf(unit)
      lookGuessed = classFile == nil
    end
    local family = safe(UnitCreatureFamily, unit)
    local ctype = safe(UnitCreatureType, unit)
    if type(family) ~= "string" then family = nil end
    if type(ctype) ~= "string" then ctype = nil end
    return compiled[Themes.pick(classFile, family, ctype)] or compiled.void
  end
  return compiled[Themes.ORDER[random(#Themes.ORDER)]]
end

---------------------------------------------------------------------------
-- Signals
---------------------------------------------------------------------------
-- Everything we know about one mob, merged and handed to the core.
local function applySignals(e)
  local ge = now() - geSeen[e] < 2
  local onYou = sgOnYou[e]
  local combat = sgCombat[e]
  local rare = sgRare[e]
  if ge then
    if geOnYou[e] > onYou then onYou = geOnYou[e] end
    if geCombat[e] > combat then combat = geCombat[e] end
    if geBoss[e] > rare then rare = geBoss[e] end
  end
  sim:setSignals(e, sgTarget[e], onYou,
    ge and geOnPet[e] or 0, ge and geHealer[e] or 0, ge and geOom[e] or 0,
    ge and geNemesis[e] or 0, ge and geTeam[e] or 0, ge and geLoose[e] or 0,
    ge and geQuest[e] or 0, sgTapped[e], ge and geKick[e] or 0, combat, rare)
  sim:setTrend(e, ge and geTrend[e] or 0)
end

-- The slow read (four times a second): target, combat, tapped, rank, and
-- whether it is looking at you.
local function poll(e)
  local u = emUnit[e]
  if not u or u == "test" then return end
  sgTarget[e] = num(safe(UnitIsUnit, u, "target") == true)
  sgCombat[e] = num(safe(UnitAffectingCombat, u) == true)
  sgTapped[e] = num(safe(UnitIsTapDenied, u) == true)
  local c = safe(UnitClassification, u)
  sgRare[e] = num(c == "rare" or c == "rareelite" or c == "worldboss")
  local tt = TARGET_TOKENS[u]
  sgOnYou[e] = num(tt ~= nil and safe(UnitIsUnit, tt, "player") == true)
  -- the mob's own speed, when the game lets us read it (-1: unknown)
  local ms = safe(GetUnitSpeed, u)
  sim:setMobSpeed(e, (type(ms) == "number" and ms == ms and ms >= 0) and ms or -1)
  applySignals(e)
end

local CAST_BY_KIND = { cc = Core.CAST.CC, heal = Core.CAST.HEAL, lethal = Core.CAST.LETHAL }

local function setCast(e, kind)
  if emCastKind[e] == kind then return end
  emCastKind[e] = kind
  sim:setCast(e, kind)
end

---------------------------------------------------------------------------
-- Emitters <-> plates
---------------------------------------------------------------------------
local function resetSignals(e)
  sgTarget[e], sgCombat[e], sgTapped[e], sgRare[e], sgOnYou[e] = 0, 0, 0, 0, 0
  geSeen[e] = -99
  emHitT[e], emCastKind[e] = 0, 0
  sim:setRange(e, 1)
  sim:setMobSpeed(e, -1)
end

-- Glow: auto (solid behind the bar, glowing in front, unless the look sets
-- its own), or everything additive (glowing), or everything solid.
local function blendFor(theme)
  local g = db.glow
  if g == "ADD" or g == "BLEND" then return g end
  return theme.blend or "AUTO"
end

local function addPlate(unit)
  if not ready or not db.enabled or unitEm[unit] then return end
  local plate = C_NamePlate and safe(C_NamePlate.GetNamePlateForUnit, unit)
  if type(plate) ~= "table" then return end
  if db.who == "enemies" and safe(UnitCanAttack, "player", unit) ~= true then return end
  local bar = findBar(plate)
  local barless = bar == nil
  if barless then
    if not isRegion(plate) then return end
    bar = plate
  end
  local theme = lookFor(unit)
  local e = sim:addEmitter(theme, Core.TIER_FULL, 1)
  if not e then return end
  local f = emFrames[e]
  f:SetParent(WorldFrame)
  behind(f)
  f:ClearAllPoints()
  if not pcall(f.SetPoint, f, "CENTER", bar, "CENTER", 0, 0) then
    sim:removeNow(e)
    return
  end
  emScale[e] = 0
  emUnit[e], emBar[e], emBarless[e], emBlend[e] = unit, bar, barless, blendFor(theme)
  emPlate[e] = plate
  emRepick[e] = lookGuessed
  unitEm[unit] = e
  resetSignals(e)
  sim:setReach(e, db.size)
  track(e)
  f:Show()
  poll(e)
end

-- Fix the emitter's frame where the bar last was, so what's left of the
-- effect stays put while it fades (the plate itself may be reused).
local function pin(e)
  local kw = sim.eKW[e]
  if not sim.eWorld[e] or kw <= 0 then return false end
  local f = emFrames[e]
  f:ClearAllPoints()
  f:SetPoint("CENTER", field, "BOTTOMLEFT", sim.eCX[e] / kw, sim.eCY[e] / kw)
  return true
end

local function removePlate(unit)
  if issecret(unit) or type(unit) ~= "string" then return end
  local e = unitEm[unit]
  if not e then return end
  unitEm[unit] = nil
  emUnit[e], emBar[e], emPlate[e] = false, false, false
  if pin(e) then
    sim:release(e, safe(UnitIsDead, unit) == true)
  else
    sim:removeNow(e)
  end
end

local function clearAll()
  for e = 1, MAX_EM do
    if sim:emitterAlive(e) then sim:removeNow(e) end
    emUnit[e], emBar[e] = false, false
    emFrames[e]:Hide()
  end
  for u in pairs(unitEm) do unitEm[u] = nil end
  testEmitter, testStory = nil, false
  if testPlate then testPlate:Hide() end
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

local function emitterFor(unit)
  if not ready or type(unit) ~= "string" or issecret(unit) then return nil end
  return unitEm[unit]
end

---------------------------------------------------------------------------
-- Test mode: an effect in the middle of the screen on a stand-in plate.
-- "story" walks it through the signals, over and over.
---------------------------------------------------------------------------
local function placeTest()
  local e = testEmitter
  local f = emFrames[e]
  local ww = safe(WorldFrame.GetWidth, WorldFrame) or 1920
  local wh = safe(WorldFrame.GetHeight, WorldFrame) or 1080
  local x, y = ww * 0.5 + testX, wh * 0.5 - 40 + testY
  f:ClearAllPoints()
  f:SetPoint("CENTER", field, "BOTTOMLEFT", x, y)
  testPlate:ClearAllPoints()
  testPlate:SetPoint("CENTER", field, "BOTTOMLEFT", x, y)
  sim:setAnchor(e, x, y, 1, 55, 5, true)
end

local function startTest(themeName, story)
  if testEmitter and sim:emitterAlive(testEmitter) then sim:removeNow(testEmitter) end
  testEmitter = nil
  local theme = compiled[themeName] or lookFor("test")
  local e = sim:addEmitter(theme, Core.TIER_FULL, 1)
  if not e then say("no free effect slot") return end
  local f = emFrames[e]
  f:SetParent(WorldFrame)
  behind(f)
  f:SetScale(1)
  emScale[e], emBlend[e], emUnit[e], emBar[e] = 1, blendFor(theme), "test", false
  resetSignals(e)
  -- the test plate's motion is made up, so it's always the mob's own
  sim:setMobSpeed(e, 7)
  sim:setReach(e, db.size)
  testEmitter, testStory, storyT, testX, testY = e, story and true or false, 0, 0, 0
  placeTest()
  f:Show()
  testPlate:Show()
  say("test: " .. theme.name .. (story and " (story: walks, stops, gets targeted, casts at you, is hit, is kicked)" or ""))
end

local function stopTest()
  testCycle, testStory = false, false
  if testEmitter and sim:emitterAlive(testEmitter) then
    if pin(testEmitter) then sim:release(testEmitter, true) else sim:removeNow(testEmitter) end
  end
  if testEmitter then emUnit[testEmitter] = false end
  testEmitter = nil
  testPlate:Hide()
end

local function near(t, at) return t >= at and t < at + STEP * 1.5 end

-- The story, 10 seconds long, on a loop.
local function story(dt)
  local e = testEmitter
  local t0 = storyT
  storyT = (storyT + dt) % 10
  local t = storyT
  if t < t0 then testX = 0 end
  if t > 1.5 and t < 3.0 then testX = testX + 80 * dt
  elseif t > 3.0 and t < 3.6 then testX = testX - 30 * dt
  elseif t > 9.4 then testX = testX * (1 - 4 * dt) end
  placeTest()
  local onYou = (t > 4.4 and t < 9) and 1 or 0
  sim:setSignals(e, t > 3.8 and 1 or 0, onYou, 0, 0, 0, 0, 0, 0, 0, 0,
    (t > 6.6 and t < 7.6) and 1 or 0, t > 4.4 and 1 or 0, 0)
  if near(t, 4.6) then sim:setCast(e, Core.CAST.LETHAL) end
  if near(t, 6.0) then sim:setCast(e, 0); sim:event(e, Core.EV.CAST_DONE) end
  if near(t, 6.4) or near(t, 6.9) or near(t, 7.3) then sim:event(e, Core.EV.HIT) end
  if near(t, 7.6) then sim:setCast(e, Core.CAST.CC) end
  if near(t, 8.4) then sim:setCast(e, 0); sim:event(e, Core.EV.CAST_BROKEN) end
end

---------------------------------------------------------------------------
-- Driver
---------------------------------------------------------------------------
local driver = CreateFrame("Frame")
local slowTimer = 0
-- your own movement, turning (right mouse) and free look (left mouse)
local MOVE_EVENTS = {
  PLAYER_STARTED_MOVING = true, PLAYER_STOPPED_MOVING = false,
  PLAYER_STARTED_TURNING = true, PLAYER_STOPPED_TURNING = false,
  PLAYER_STARTED_LOOKING = true, PLAYER_STOPPED_LOOKING = false,
}

local function onUpdate(_, elapsed)
  if not ready then return end
  local t0 = profile()
  worldScale = readScale(WorldFrame) or worldScale
  local ww = safe(WorldFrame.GetWidth, WorldFrame)
  local wh = safe(WorldFrame.GetHeight, WorldFrame)
  if ww and wh then sim:setYou(ww * 0.5, wh * 0.38) end
  camK = readCamera()
  readYou()
  watchTick()
  for e = 1, MAX_EM do
    if emBar[e] then track(e) end
  end
  if testEmitter then sim:setView(testEmitter, camK) end
  local n = Core.clockAdvance(clock, elapsed)
  for _ = 1, n do
    if testStory and testEmitter then story(STEP) end
    sim:tick(STEP)
  end
  -- Effects the core finished releasing: hide their frames.
  for k = 1, sim.nFreed do
    local e = sim.freed[k]
    if not emUnit[e] then emFrames[e]:Hide() end
  end
  if n > 0 then render() end
  slowTimer = slowTimer + elapsed
  if slowTimer > 0.25 then
    slowTimer = 0
    for e = 1, MAX_EM do
      if emBar[e] then
        poll(e)
        -- a player whose class couldn't be read when the plate came: once
        -- it can (Goblin Eye saw it, the scoreboard filled), give it its look
        if emRepick[e] and emUnit[e] and classOf(emUnit[e]) then
          local u = emUnit[e]
          removePlate(u)
          addPlate(u)
        end
      end
    end
  end
  if testCycle then
    testCycleTime = testCycleTime + elapsed
    if testCycleTime > 6 then
      testCycleTime = 0
      testCycleIndex = testCycleIndex % #Themes.ORDER + 1
      startTest(Themes.ORDER[testCycleIndex], false)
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
    sim = Core.new(CAP, MAX_EM, floor(now() * 1000) % 2147483646 + 1)
    sim.fx = Themes.fx()
    clock = Core.newClock(STEP)
    createPool()
    createTestPlate()
    built = true
  end
  worldScale = readScale(WorldFrame) or 1
  sim:setIntensity(db.intensity)
  for key in pairs(Core.PARAMS) do sim:setParam(key, param(key)) end
  camK = readCamera()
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

local function onHealth(unit)
  local e = emitterFor(unit)
  if not e then return end
  local t = now()
  if t - emHitT[e] < HIT_GAP then return end
  -- out of combat a health change is regeneration, not a hit
  if sgCombat[e] < 0.5 and geCombat[e] < 0.5 then return end
  emHitT[e] = t
  sim:event(e, Core.EV.HIT)
end

local function onCastStart(unit)
  local e = emitterFor(unit)
  if not e then return end
  -- GoblinEye refines the kind (cc, heal, lethal, can't be kicked) on its next row update
  if emCastKind[e] == 0 then setCast(e, Core.CAST.PLAIN) end
end

local function onCastEnd(unit, how)
  local e = emitterFor(unit)
  if not e then return end
  -- an instant cast succeeds with no cast bar: only a cast that was gathering releases
  if how and (emCastKind[e] ~= 0 or how == Core.EV.CAST_BROKEN) then sim:event(e, how) end
  setCast(e, 0)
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
    if type(db.params) ~= "table" then db.params = {} end
  elseif event == "PLAYER_LOGIN" then
    start()
  elseif event == "PLAYER_REGEN_ENABLED" then
    if startPending then startPending = false; start() end
  elseif not ready then
    return
  elseif event == "NAME_PLATE_UNIT_ADDED" then
    if type(arg1) == "string" and not issecret(arg1) then addPlate(arg1) end
  elseif event == "NAME_PLATE_UNIT_REMOVED" then
    removePlate(arg1)
  elseif event == "PLAYER_TARGET_CHANGED" then
    for e = 1, MAX_EM do if emBar[e] then poll(e) end end
  elseif event == "UNIT_HEALTH" then
    onHealth(arg1)
  elseif event == "UNIT_SPELLCAST_START" or event == "UNIT_SPELLCAST_CHANNEL_START" then
    onCastStart(arg1)
  elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
    onCastEnd(arg1, Core.EV.CAST_DONE)
  elseif event == "UNIT_SPELLCAST_INTERRUPTED" then
    onCastEnd(arg1, Core.EV.CAST_BROKEN)
  elseif event == "UNIT_SPELLCAST_STOP" or event == "UNIT_SPELLCAST_CHANNEL_STOP"
    or event == "UNIT_SPELLCAST_FAILED" then
    onCastEnd(arg1, nil)
  elseif event == "PLAYER_REGEN_DISABLED" then
    for e = 1, MAX_EM do if emBar[e] then sim:event(e, Core.EV.COMBAT) end end
  elseif event == "PLAYER_ENTERING_WORLD" then
    rebuild()
  elseif MOVE_EVENTS[event] ~= nil then
    evCount[event] = (evCount[event] or 0) + 1
    local on = MOVE_EVENTS[event]
    if event == "PLAYER_STARTED_MOVING" or event == "PLAYER_STOPPED_MOVING" then youMoving = on
    elseif event == "PLAYER_STARTED_TURNING" or event == "PLAYER_STOPPED_TURNING" then youTurning = on
    else youLooking = on end
    youActive = now()
  end
end)

driver:RegisterEvent("ADDON_LOADED")
driver:RegisterEvent("PLAYER_LOGIN")
for ev in pairs(MOVE_EVENTS) do tryRegister(ev) end
for _, ev in ipairs({ "NAME_PLATE_UNIT_ADDED", "NAME_PLATE_UNIT_REMOVED", "PLAYER_TARGET_CHANGED",
  "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED", "UNIT_HEALTH",
  "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_CHANNEL_START", "UNIT_SPELLCAST_STOP",
  "UNIT_SPELLCAST_CHANNEL_STOP", "UNIT_SPELLCAST_SUCCEEDED", "UNIT_SPELLCAST_INTERRUPTED",
  "UNIT_SPELLCAST_FAILED" }) do
  tryRegister(ev)
end

---------------------------------------------------------------------------
-- GoblinEye's signals. GoblinEye calls this for each radar row it updates
-- that has a nameplate. Plain values only; secrets count as off.
--   casting      the row's cast bar is showing
--   castKind     "cc", "heal", "lethal" or nil (GoblinEye's ClassifyCast)
--   shielded     the cast can't be interrupted
--   castOnYou    the cast is aimed at you
--   onYou, onPet the mob is targeting you / your pet
--   healer, oom  an enemy healer / out of mana
--   nemesis      a player GoblinEye calls your nemesis
--   team         how many allies are on it (0 = none)
--   loose, quest, kick, combat, boss
--   trend        "closing", "opening" or nil
--   rangeLow, rangeHigh  Goblin Eye's range band in yards (either may be nil)
---------------------------------------------------------------------------
function ns.NoteRow(unit, casting, castKind, shielded, castOnYou, onYou, onPet, healer, oom,
                    nemesis, team, loose, quest, kick, combat, boss, trend, rangeLow, rangeHigh)
  local e = emitterFor(unit)
  if not e then return end
  -- Goblin Eye's range band (yards, either end may be missing): far mobs reach less
  local lo = (type(rangeLow) == "number" and not issecret(rangeLow) and rangeLow > 0) and rangeLow or nil
  local hi = (type(rangeHigh) == "number" and not issecret(rangeHigh)) and rangeHigh or nil
  sim:setRange(e, Core.rangeFactor(lo, hi, sim:getParam("distance")))
  geSeen[e] = now()
  geOnYou[e] = num(plain(onYou) or plain(castOnYou))
  geOnPet[e], geHealer[e], geOom[e] = num(plain(onPet)), num(plain(healer)), num(plain(oom))
  geNemesis[e], geLoose[e], geQuest[e] = num(plain(nemesis)), num(plain(loose)), num(plain(quest))
  geKick[e], geCombat[e], geBoss[e] = num(plain(kick)), num(plain(combat)), num(plain(boss))
  local n = (not issecret(team) and type(team) == "number") and team or 0
  if n > 5 then n = 5 end
  geTeam[e] = n
  geTrend[e] = (trend == "closing" and 1) or (trend == "opening" and -1) or 0
  if plain(casting) then
    local kind = Core.CAST.PLAIN
    if plain(shielded) then kind = Core.CAST.SHIELDED
    elseif type(castKind) == "string" and not issecret(castKind) and CAST_BY_KIND[castKind] then
      kind = CAST_BY_KIND[castKind]
    end
    setCast(e, kind)
  elseif emCastKind[e] ~= 0 and casting == false then
    setCast(e, 0)
  end
  applySignals(e)
end

---------------------------------------------------------------------------
-- Probe: checks what couldn't be verified outside the game.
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
  say("  C_NamePlate.GetNamePlateForUnit: " .. yesno(C_NamePlate and C_NamePlate.GetNamePlateForUnit) ..
    "   issecretvalue: " .. yesno(issecretvalue))
  for _, ev in ipairs({ "NAME_PLATE_UNIT_ADDED", "UNIT_HEALTH", "UNIT_SPELLCAST_START",
    "UNIT_SPELLCAST_SUCCEEDED", "UNIT_SPELLCAST_INTERRUPTED" }) do
    say("  event " .. ev .. ": " .. yesno(eventOK[ev]))
  end
  local function raw(fn, arg)
    if not fn then return "missing" end
    local ok, v = pcall(fn, arg)
    return ok and describe(v) or "error"
  end
  say("  camera: GetCameraZoom " .. raw(GetCameraZoom) .. "  max zoom setting " ..
    raw((C_CVar and C_CVar.GetCVar) or GetCVar, "cameraDistanceMaxZoomFactor") ..
    "  zoom size x" .. string.format("%.2f", camK) .. " (" .. camText() .. ")")
  local t = textures[1]
  say("  atlas texture: " .. describe(t and t.GetTexture and t:GetTexture()) ..
    " (if " .. CMD .. " test shows green boxes, the TGA didn't load)")
  local plate = C_NamePlate and safe(C_NamePlate.GetNamePlateForUnit, "target")
  if type(plate) ~= "table" then
    say("  target plate: none (target an enemy with its nameplate showing and probe again)")
    return
  end
  local bar = findBar(plate)
  say("  health bar found: " .. yesno(bar) .. "  plate strata: " .. describe(safe(plate.GetFrameStrata, plate)) ..
    "  level: " .. describe(safe(plate.GetFrameLevel, plate)))
  if bar then
    local ok, w, h = pcall(bar.GetSize, bar)
    local okc, x, y = pcall(bar.GetCenter, bar)
    say("  bar size: " .. (ok and (describe(w) .. " x " .. describe(h)) or "error") ..
      "  centre: " .. (okc and (describe(x) .. ", " .. describe(y)) or "error") ..
      "  scale: " .. describe(readScale(bar)))
  end
  local okc, _, cf = pcall(UnitClass, "target")
  say("  player: " .. describe(safe(UnitIsPlayer, "target")) .. "  class: " .. (okc and describe(cf) or "error") ..
    "  family: " .. describe(safe(UnitCreatureFamily, "target")) ..
    "  type: " .. describe(safe(UnitCreatureType, "target")))
  say("  classification: " .. describe(safe(UnitClassification, "target")) ..
    "  in combat: " .. describe(safe(UnitAffectingCombat, "target")) ..
    "  tapped: " .. describe(safe(UnitIsTapDenied, "target")) ..
    "  looking at you: " .. describe(safe(UnitIsUnit, "targettarget", "player")))
  local e
  for u, em in pairs(unitEm) do
    if safe(UnitIsUnit, u, "target") == true then e = em end
  end
  if e then
    say(string.format("  target effect: look %s, %s, bar %.0f x %.0f (%.0f on screen), drawn x%.2f, %d glyphs",
      sim.eTheme[e].name, emBarless[e] and "no health bar found (on the plate)" or "on the health bar",
      sim.eW[e] * 2, sim.eH[e] * 2, sim.eW[e] * 2 * (readScale(emBar[e] or WorldFrame) or 1),
      sim.eView[e], sim.eUsed[e]))
  else
    say("  target effect: none on the target")
  end
end

---------------------------------------------------------------------------
-- Probes: everything about this client that couldn't be checked outside
-- the game, run at once. Results are saved (SavedVariables, under probes)
-- and shown in a box you can copy from. "probes watch" also records 20
-- seconds of your movement and the target's, for the steps that need you
-- to move. Only runs when asked; nothing here is on the per-frame path.
---------------------------------------------------------------------------
local copyBox
local watchUntil, watchNext, watchLog = 0, 0, nil
local probeTex

local function showCopy(text)
  if not copyBox then
    local f = CreateFrame("Frame", nil, UIParent)
    f:SetSize(560, 320)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    f:SetFrameStrata("DIALOG")
    local bg = f:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(f)
    bg:SetColorTexture(0, 0, 0, 0.85)
    local box = CreateFrame("EditBox", nil, f)
    box:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -10)
    box:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -10, 10)
    box:SetMultiLine(true)
    box:SetAutoFocus(false)
    box:SetFontObject("ChatFontSmall")
    box:SetScript("OnEscapePressed", function() f:Hide() end)
    f.box = box
    copyBox = f
  end
  copyBox.box:SetText(text)
  copyBox:Show()
  copyBox.box:SetFocus()
  copyBox.box:HighlightText()
end

-- one probe: a label and what came back, never an error
local function try(lines, label, fn, ...)
  local ok, a, b, c, d = pcall(fn, ...)
  local v
  if not ok then
    -- what the game said, without the file path in front
    v = "error: " .. tostring(a):gsub("^.-:%d+: ", ""):sub(1, 140)
  else
    v = describe(a)
    if b ~= nil then v = v .. ", " .. describe(b) end
    if c ~= nil then v = v .. ", " .. describe(c) end
    if d ~= nil then v = v .. ", " .. describe(d) end
  end
  lines[#lines + 1] = label .. ": " .. (v:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

local function has(path)
  local t = _G
  for part in path:gmatch("[^%.]+") do
    if type(t) ~= "table" then return false end
    local ok, v = pcall(getField, t, part)
    if not ok then return false end
    t = v
  end
  return t ~= nil
end

local function targetPlate()
  for u, e in pairs(unitEm) do
    if safe(UnitIsUnit, u, "target") == true then return u, e end
  end
  local u = next(unitEm)
  return u, u and unitEm[u]
end

local function runProbes()
  local L = {}
  local _, build, _, iface = GetBuildInfo()
  L[1] = "Goblin Eye fx probes, build " .. tostring(build) .. ", interface " .. tostring(iface)
  try(L, "in combat", InCombatLockdown)
  -- what exists
  local missing = {}
  for _, name in ipairs({ "GetUnitSpeed", "IsPlayerMoving", "GetPlayerFacing", "GetCameraZoom", "C_CVar.GetCVar",
    "C_CVar.GetCVarDefault", "C_Commentator.GetCamera", "UnitPosition", "CheckInteractDistance", "C_PvP.GetScoreInfo",
    "UnitRace", "GetFramerate", "issecretvalue", "C_NamePlate.GetNamePlateForUnit" }) do
    if not has(name) then missing[#missing + 1] = name end
  end
  L[#L + 1] = "API missing: " .. (#missing > 0 and table.concat(missing, ", ") or "none")
  -- textures: blend modes, rotation, 8-number texture coordinates
  if not probeTex then probeTex = field:CreateTexture(nil, "ARTWORK"); probeTex:Hide() end
  local t = probeTex
  t:SetTexture(TEXTURE)
  for _, m in ipairs({ "DISABLE", "BLEND", "ALPHAKEY", "ADD", "MOD" }) do
    local ok = pcall(t.SetBlendMode, t, m)
    local okGet, back = pcall(t.GetBlendMode, t)
    L[#L + 1] = "blend " .. m .. ": " .. (ok and "set" or "refused") .. ", reads " .. (okGet and describe(back) or "error")
  end
  t:SetBlendMode("ADD")
  L[#L + 1] = "SetRotation: " .. (pcall(t.SetRotation, t, 0.3) and "ok" or "refused")
  L[#L + 1] = "SetTexCoord 8 numbers: " .. (pcall(t.SetTexCoord, t, 0, 0, 0, 1, 1, 0, 1, 1) and "ok" or "refused")
  -- you
  try(L, "IsPlayerMoving", IsPlayerMoving)
  try(L, "GetUnitSpeed player", GetUnitSpeed, "player")
  try(L, "GetPlayerFacing", GetPlayerFacing)
  try(L, "GetCameraZoom", GetCameraZoom)
  local getCVar = (C_CVar and C_CVar.GetCVar) or GetCVar
  try(L, "cameraFov", getCVar, "cameraFov")
  if C_CVar and C_CVar.GetCVarDefault then try(L, "cameraFov default", C_CVar.GetCVarDefault, "cameraFov") end
  try(L, "max zoom setting", getCVar, "cameraDistanceMaxZoomFactor")
  if C_Commentator and C_Commentator.GetCamera then try(L, "commentator camera", C_Commentator.GetCamera) end
  try(L, "framerate", GetFramerate)
  local evs = {}
  for ev in pairs(MOVE_EVENTS) do
    evs[#evs + 1] = ev:gsub("PLAYER_", ""):lower() .. (eventOK[ev] and "" or " (not registered)") .. " " .. (evCount[ev] or 0)
  end
  table.sort(evs)
  L[#L + 1] = "move events seen: " .. table.concat(evs, ", ")
  L[#L + 1] = "you still: " .. tostring(youStill) .. ", plates for the camera: " .. tostring(sim.camN)
  -- the plates
  local n, speedOK, speedSecret = 0, 0, 0
  for u in pairs(unitEm) do
    n = n + 1
    local ok, v = pcall(GetUnitSpeed, u)
    if ok and issecret(v) then speedSecret = speedSecret + 1 elseif ok and type(v) == "number" then speedOK = speedOK + 1 end
  end
  L[#L + 1] = string.format("plates with effects: %d, mob speed readable %d, secret %d", n, speedOK, speedSecret)
  try(L, "personal plate", function() return C_NamePlate.GetNamePlateForUnit("player") ~= nil end)
  local u, e = targetPlate()
  if u then
    L[#L + 1] = "plate probed: " .. u .. (safe(UnitIsUnit, u, "target") == true and " (your target)" or " (not your target)")
    local plate = safe(C_NamePlate.GetNamePlateForUnit, u)
    if type(plate) == "table" then
      try(L, "plate scale, effective", function() return plate:GetScale(), plate:GetEffectiveScale() end)
      try(L, "plate alpha, effective", function() return plate:GetAlpha(), plate:GetEffectiveAlpha() end)
      try(L, "plate strata, level", function() return plate:GetFrameStrata(), plate:GetFrameLevel() end)
    end
    if type(plate) == "table" then
      try(L, "plate centre", plate.GetCenter, plate)
      local uf = safeField(plate, "UnitFrame")
      if type(uf) == "table" then
        try(L, "plate's unit frame strata, level", function() return uf:GetFrameStrata(), uf:GetFrameLevel() end)
        local name = safeField(uf, "name")
        if type(name) == "table" then
          try(L, "name text layer, its frame", function()
            local layer = name:GetDrawLayer()
            local owner = name:GetParent()
            return layer, owner and owner:GetFrameStrata(), owner and owner:GetFrameLevel()
          end)
        end
      end
    end
    local f = emFrames[e]
    try(L, "effect frame strata, level", function() return f:GetFrameStrata(), f:GetFrameLevel() end)
    try(L, "effect frame centre", f.GetCenter, f)
    L[#L + 1] = "bar position read from: " .. (emPosFrom[e] or "nothing (motion uses the mob's speed)")
    local bar = emBar[e]
    if bar then
      try(L, "bar centre", bar.GetCenter, bar)
      try(L, "bar left, bottom", function() return bar:GetLeft(), bar:GetBottom() end)
      try(L, "bar points", bar.GetNumPoints, bar)
      try(L, "bar scale, effective", function() return bar:GetScale(), bar:GetEffectiveScale() end)
      try(L, "bar size", bar.GetSize, bar)
      try(L, "bar alpha, effective", function() return bar:GetAlpha(), bar:GetEffectiveAlpha() end)
      try(L, "bar strata, level", function() return bar:GetFrameStrata(), bar:GetFrameLevel() end)
    end
    try(L, "mob speed", GetUnitSpeed, u)
    try(L, "UnitRace", UnitRace, u)
    try(L, "UnitClass", UnitClass, u)
    if MODULE and parent.KnownClass then try(L, "Goblin Eye class", parent.KnownClass, u) end
    try(L, "CheckInteractDistance 1-4", function()
      local a = { CheckInteractDistance(u, 1), CheckInteractDistance(u, 2), CheckInteractDistance(u, 3), CheckInteractDistance(u, 4) }
      return a[1], a[2], a[3], a[4]
    end)
    L[#L + 1] = string.format("effect: look %s, glyphs %d, distance size x%.2f, view x%.2f, size factor %.2f, mob speed %s",
      sim.eTheme[e].name, sim.eUsed[e], sim.eRange[e], sim.eView[e], sim.eG[e], tostring(sim.eMobSpeed[e]))
    L[#L + 1] = string.format("camera size x%.2f (%s)", camK, camText())
  else
    L[#L + 1] = "plate probed: none (no nameplate with an effect on screen)"
  end
  -- the battleground scoreboard (secret inside a live match, per the docs)
  if C_PvP and C_PvP.GetScoreInfo then
    try(L, "scoreboard row 1 class", function()
      local info = C_PvP.GetScoreInfo(1)
      if issecret(info) then return info end
      if type(info) ~= "table" then return nil end
      return info.classToken, info.className
    end)
  end
  if MODULE then
    L[#L + 1] = string.format("Goblin Eye logs: probeLog %d, colorLog %d, gateLog %s",
      type(parent.probeLog) == "table" and #parent.probeLog or 0,
      type(parent.colorLog) == "table" and #parent.colorLog or 0,
      type(parent.gateLog) == "table" and (next(parent.gateLog) and "has entries" or "empty") or "none")
  end
  return L
end

local function probes(rest)
  if rest == "watch" then
    watchLog = { "watch, " .. date("%m-%d %H:%M:%S") .. ": time, you still, moving, turning, looking, facing, " ..
      "camera plates, target mob speed (yd/s), its motion, lean, impact, camera yd, camera size, bar scale, view, size" }
    watchUntil, watchNext = now() + 20, 0
    db.probes = db.probes or {}
    db.probes.watch = watchLog
    say("watching for 20 seconds: do the moving steps now; " .. CMD .. " probes shows the results after")
    return
  end
  local L = runProbes()
  db.probes = { time = date("%Y-%m-%d %H:%M:%S"), lines = L, watch = watchLog or (db.probes and db.probes.watch) }
  local text = table.concat(L, "\n")
  if db.probes.watch then text = text .. "\n" .. table.concat(db.probes.watch, "\n") end
  say(string.format("probes: %d results, saved (they are in the SavedVariables file after /reload or logout)", #L))
  say("  a box with all of them is open: press Ctrl+C to copy, Escape to close")
  showCopy(text)
end

-- One line of the movement watch (four a second while it runs, to catch zooms).
function watchTick()
  local t = now()
  if t > watchUntil or t < watchNext then return end
  watchNext = t + 0.25
  local _, e = targetPlate()
  local zoom = safe(GetCameraZoom)
  local es = e and emBar[e] and readScale(emBar[e])
  watchLog[#watchLog + 1] = string.format("%.2f, %s, %s, %s, %s, %s, %d, %s, %s, %s, %s, %s, %.2f, %s, %s, %s",
    20 - (watchUntil - t), tostring(youStill), tostring(youMoving), tostring(youTurning), tostring(youLooking),
    youFacing and string.format("%.3f", youFacing) or "unreadable", sim.camN,
    e and string.format("%.2f", sim.eMobSpeed[e]) or "-", e and string.format("%.0f", sim.eSpeed[e]) or "-",
    e and string.format("%.1f", sim.eLX[e]) or "-", e and (sim.eSquash[e] > 0.3 and "yes" or "no") or "-",
    type(zoom) == "number" and string.format("%.1f", zoom) or "-", camK, es and string.format("%.3f", es) or "-",
    e and string.format("%.2f", sim.eView[e]) or "-", e and string.format("%.2f", sim.eG[e]) or "-")
  if t + 0.25 > watchUntil then say("watch done; " .. CMD .. " probes shows it with the rest") end
end

---------------------------------------------------------------------------
-- Slash commands
---------------------------------------------------------------------------
local INTENSITY_NAMES = { low = 1, normal = 2, high = 3, hell = 4 }

---------------------------------------------------------------------------
-- Settings API: the options page and the slash commands both go through
-- this, so they always agree. Every change applies at once and is saved.
---------------------------------------------------------------------------
local ZOOM_MODES = { auto = true, off = true }
local GLOW_MODES = { auto = true, ADD = true, BLEND = true }

-- Every look name, for the options page's look list.
function ns.Looks() return Themes.ORDER end

function ns.Get(key)
  if not db then return nil end
  if SETTING[key] then return param(SETTING[key].key) end
  return db[key]
end

-- Change one setting. Returns the value used, or nil if it was refused.
function ns.Set(key, v)
  if not db then return nil end
  local s = SETTING[key]
  if s then
    if type(v) ~= "number" or v ~= v then return nil end
    if v < s.low then v = s.low elseif v > s.high then v = s.high end
    key = s.key
    if key == "size" then
      db.size = v
      if built then
        for e = 1, MAX_EM do if emUnit[e] then sim:setReach(e, v) end end
      end
    else
      db.params[key] = v
      if built and Core.PARAMS[key] then sim:setParam(key, v) end
      if built and (key == "zoomStrength" or key == "minBar") then camK = readCamera() end
    end
    return v
  elseif key == "enabled" then
    setEnabled(v and true or false)
    return db.enabled
  elseif key == "intensity" then
    v = INTENSITY_NAMES[v] or tonumber(v)
    if not v or v ~= v or v < 1 or v > 4 then return nil end
    db.intensity = floor(v)
    if built then sim:setIntensity(db.intensity) end
    return db.intensity
  elseif key == "theme" then
    if v ~= "auto" and v ~= "mix" and not Themes.LOOKS[v] then return nil end
    db.theme = v
    if ready then rebuild() end
    return v
  elseif key == "who" then
    if v ~= "enemies" and v ~= "all" then return nil end
    db.who = v
    if ready then rebuild() end
    return v
  elseif key == "zoom" then
    local n = tonumber(v)
    if n then
      if n ~= n or n < 1 or n > 3 then return nil end
      v = tostring(n)
    elseif not ZOOM_MODES[v] then
      return nil
    end
    db.zoom = v
    if built then camK = readCamera() end
    return v
  elseif key == "glow" then
    if not GLOW_MODES[v] then return nil end
    db.glow = v
    if built then
      for e = 1, MAX_EM do
        if emUnit[e] and sim:emitterAlive(e) then emBlend[e] = blendFor(sim.eTheme[e]) end
      end
    end
    return v
  end
  return nil
end

-- Everything back to the look as designed.
function ns.Reset()
  if not db then return end
  for k, v in pairs(DEFAULTS) do db[k] = v end
  db.params = {}
  if built then
    sim:setIntensity(db.intensity)
    for key in pairs(Core.PARAMS) do sim:setParam(key, param(key)) end
  end
  if ready then rebuild() elseif db.enabled then start() end
end

local function shown(s, v)
  local x = v * s.scale
  if s.unit == "%" then return string.format("%d%%", floor(x + 0.5)) end
  return string.format("%d", floor(x + 0.5))
end
ns.SettingText = shown

local function help()
  say("commands (" .. CMD .. " <command>):")
  say("  on | off | toggle")
  say("  theme <look|auto|mix>  -  themes  (list the looks)")
  say("  intensity 1-4  (4 = everything, the default)")
  say("  size 25%-300%  (how big, how far it reaches out of the bar)  -  who enemies|all")
  say("  zoom auto|off|1-3  (bigger when the camera is far out; auto reads the camera)")
  say("  glow auto|on|off  (solid figures and glowing fire, all glowing, or all solid)")
  say("  set <setting> <value>  (e.g. set density 150%)  -  params  (list them)")
  if MODULE then say("  all of these are also in Options, AddOns, Goblin Eye, under Nameplate effects") end
  say("  test [look|all|story|story <look>|off]   -  stats   -  probe   -  reset")
  say("  probes  (check this client, saved and shown to copy)  -  probes watch  (20 s of you moving and zooming)")
end

function ns.Command(msg)
  if not db then say("still loading") return end
  local cmd, rest = (msg or ""):lower():match("^%s*(%S*)%s*(.-)%s*$")
  local needsRun = cmd ~= "" and cmd ~= "help" and cmd ~= "on" and cmd ~= "off" and cmd ~= "toggle"
    and cmd ~= "reset" and cmd ~= "set" and cmd ~= "params" and cmd ~= "size" and cmd ~= "zoom"
    and cmd ~= "intensity" and cmd ~= "glow" and cmd ~= "theme" and cmd ~= "who"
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
    say("looks: " .. table.concat(Themes.ORDER, ", "))
    say("  auto picks by player class, beast family, then creature type; mix is random per mob")
  elseif cmd == "theme" then
    if ns.Set("theme", rest) then
      say("look: " .. rest)
    else
      say("unknown look; " .. CMD .. " themes lists them")
    end
  elseif cmd == "intensity" then
    local v = ns.Set("intensity", INTENSITY_NAMES[rest] or tonumber(rest))
    if v then
      say("intensity: " .. v)
    else
      say("intensity 1-4")
    end
  elseif cmd == "size" or cmd == "set" then
    local key, value = rest:match("^(%S+)%s+(%S+)$")
    if cmd == "size" then key, value = "size", rest end
    local s = key and SETTING[key]
    local pct = value and value:match("^([%d%.]+)%%$")
    local v = s and (pct and tonumber(pct) and tonumber(pct) / s.scale or tonumber(value))
    -- on a % setting, a plain number of 10 or more is a percentage too (size 150)
    if s and v and not pct and s.unit == "%" and v >= 10 then v = v / s.scale end
    if v and s and (v < s.low - 1e-9 or v > s.high + 1e-9) then v = nil end
    v = s and v and ns.Set(s.key, v)
    if v then
      say(s.label .. ": " .. shown(s, v))
    elseif s then
      say(s.label .. " " .. shown(s, s.low) .. " to " .. shown(s, s.high))
    else
      say("set <setting> <value>; " .. CMD .. " params lists them")
    end
  elseif cmd == "params" then
    for _, s in ipairs(SETTINGS) do
      say(string.format("  %s (%s): %s   [%s to %s, default %s]", s.key, s.label, shown(s, param(s.key)),
        shown(s, s.low), shown(s, s.high), shown(s, s.default)))
    end
    say(string.format("  intensity %d, look %s, who %s, zoom %s, glow %s", db.intensity, db.theme, db.who,
      tostring(db.zoom), db.glow))
  elseif cmd == "zoom" then
    local v = ns.Set("zoom", rest)
    if v then
      say("zoom: " .. v .. (built and (" (now x" .. string.format("%.2f", camK) .. ", " .. camText() .. ")") or ""))
    else
      say("zoom auto|off|1-3")
    end
  elseif cmd == "glow" then
    local v = ns.Set("glow", (rest == "on" and "ADD") or (rest == "off" and "BLEND") or rest)
    if v then say("glow: " .. ((v == "ADD" and "on") or (v == "BLEND" and "off") or v))
    else say("glow auto|on|off") end
  elseif cmd == "who" and ns.Set("who", rest) then
    say("who: " .. rest)
  elseif cmd == "test" then
    if rest == "off" then
      stopTest(); say("test off")
    elseif rest == "all" then
      testCycle, testCycleIndex, testCycleTime = true, 1, 0
      startTest(Themes.ORDER[1], false)
    else
      testCycle = false
      local storyLook = rest:match("^story%s*(.*)$")
      if storyLook then startTest(storyLook ~= "" and storyLook or "hellfire", true)
      else startTest(rest ~= "" and rest or nil, false) end
    end
  elseif cmd == "stats" then
    local live = 0
    for e = 1, MAX_EM do if sim:emitterAlive(e) then live = live + 1 end end
    say(string.format("glyphs %d / %d, effects %d, avg %.3f ms/frame, peak %.2f ms",
      sim.used, CAP, live, stats.avg, stats.peak))
  elseif cmd == "probe" then
    probe()
  elseif cmd == "probes" then
    probes(rest)
  elseif cmd == "reset" then
    ns.Reset()
    say("settings reset")
  else
    help()
  end
end

-- For the tests: the live core and which mob has which effect.
function ns.State() return sim, unitEm, emFrames, field end

if not MODULE then
  SLASH_EMANATE1, SLASH_EMANATE2 = "/emanate", "/ema"
  SlashCmdList.EMANATE = ns.Command
end
