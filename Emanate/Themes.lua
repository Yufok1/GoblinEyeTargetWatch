-- Emanate themes: what each effect is made of. Pure Lua 5.1, no WoW API calls.
--
-- Everything here is built from familiar characters (letters, digits,
-- punctuation, binary, katakana) arranged in space: lit 3D shapes drawn with a
-- brightness ramp, faces and skulls typed from punctuation, words built out of
-- their own letters, rain that fires out of the plate with depth.
--
-- All art, the pixel font and the shapes are original to this addon.
-- The 3D shading uses the brightness-ramp technique popularised by a1k0n's
-- donut.c (".,-~:;=!*#$@"); no code from it is used.

-- In GoblinEye the addon table is shared, so everything lives in .Emanate.
local _, parent = ...
parent = parent or {}
parent.Emanate = parent.Emanate or {}
local ns = parent.Emanate

local floor, sin, cos, sqrt, pi = math.floor, math.sin, math.cos, math.sqrt, math.pi
local TWO_PI = pi * 2

local Themes = {}
ns.Themes = Themes

---------------------------------------------------------------------------
-- Glyph index
---------------------------------------------------------------------------
local function utf8chars(s)
  local out = {}
  for c in s:gmatch("[%z\1-\127\194-\244][\128-\191]*") do out[#out + 1] = c end
  return out
end
Themes.utf8chars = utf8chars

local glyphIndex
local function index()
  if not glyphIndex then
    glyphIndex = {}
    for i, c in ipairs(ns.GLYPH_CHARS) do glyphIndex[c] = i end
  end
  return glyphIndex
end

local function glyph(c)
  local g = index()[c]
  if not g then error("Emanate: no glyph in the atlas for '" .. c .. "'") end
  return g
end
Themes.glyph = glyph

-- Named character sets.
local KATAKANA = "ｦｧｨｩｪｫｬｭｮｯｰｱｲｳｴｵｶｷｸｹｺｻｼｽｾｿﾀﾁﾂﾃﾄﾅﾆﾇﾈﾉﾊﾋﾌﾍﾎﾏﾐﾑﾒﾓﾔﾕﾖﾗﾘﾙﾚﾛﾜﾝ"
local DIGITS = "0123456789"
local SETS = {
  katakana = KATAKANA,
  matrix = KATAKANA .. DIGITS .. "日二十人",
  binary = "01",
  digits = DIGITS,
  hex = "0123456789ABCDEF",
  letters = "ABCDEFGHIJKLMNOPQRSTUVWXYZ",
  punct = ".,;:'\"`!?-~_",
  -- brightness ramps, dim to bright (used by lit 3D shapes)
  donut = ".,-~:;=!*#$@",
  dense = ".:-=+*#%@",
  frostlum = ".:+*x#%",
  runelum = ".:;iIl!|*#",
}
Themes.SETS = SETS

local function compileSet(spec)
  local s = SETS[spec] or spec
  local out = {}
  for _, c in ipairs(utf8chars(s)) do
    if c ~= " " then out[#out + 1] = glyph(c) end
  end
  assert(#out > 0, "empty glyph set")
  return out
end

---------------------------------------------------------------------------
-- Colour ramps: list of {t, "rrggbb"}.
---------------------------------------------------------------------------
local function compileRamp(list)
  local out = {}
  for _, stop in ipairs(list) do
    local hex = stop[2]
    out[#out + 1] = stop[1]
    out[#out + 1] = tonumber(hex:sub(1, 2), 16) / 255
    out[#out + 1] = tonumber(hex:sub(3, 4), 16) / 255
    out[#out + 1] = tonumber(hex:sub(5, 6), 16) / 255
  end
  return out
end

---------------------------------------------------------------------------
-- 3x5 pixel font (original). Letters may be wider where they need it.
-- A word is drawn with one real character per lit pixel.
---------------------------------------------------------------------------
local PIXEL = {
  A = { ".#.", "#.#", "###", "#.#", "#.#" }, B = { "##.", "#.#", "##.", "#.#", "##." },
  C = { ".##", "#..", "#..", "#..", ".##" }, D = { "##.", "#.#", "#.#", "#.#", "##." },
  E = { "###", "#..", "##.", "#..", "###" }, F = { "###", "#..", "##.", "#..", "#.." },
  G = { ".##", "#..", "#.#", "#.#", ".##" }, H = { "#.#", "#.#", "###", "#.#", "#.#" },
  I = { "###", ".#.", ".#.", ".#.", "###" }, J = { "..#", "..#", "..#", "#.#", ".#." },
  K = { "#.#", "#.#", "##.", "#.#", "#.#" }, L = { "#..", "#..", "#..", "#..", "###" },
  M = { "#...#", "##.##", "#.#.#", "#...#", "#...#" },
  N = { "#..#", "##.#", "#.##", "#..#", "#..#" },
  O = { "###", "#.#", "#.#", "#.#", "###" }, P = { "##.", "#.#", "##.", "#..", "#.." },
  Q = { ".#.", "#.#", "#.#", "##.", ".##" }, R = { "##.", "#.#", "##.", "#.#", "#.#" },
  S = { ".##", "#..", ".#.", "..#", "##." }, T = { "###", ".#.", ".#.", ".#.", ".#." },
  U = { "#.#", "#.#", "#.#", "#.#", "###" }, V = { "#.#", "#.#", "#.#", "#.#", ".#." },
  W = { "#...#", "#...#", "#.#.#", "##.##", "#...#" },
  X = { "#.#", "#.#", ".#.", "#.#", "#.#" }, Y = { "#.#", "#.#", ".#.", ".#.", ".#." },
  Z = { "###", "..#", ".#.", "#..", "###" },
  ["0"] = { ".#.", "#.#", "#.#", "#.#", ".#." }, ["1"] = { ".#.", "##.", ".#.", ".#.", "###" },
  ["2"] = { "##.", "..#", ".#.", "#..", "###" }, ["3"] = { "##.", "..#", ".#.", "..#", "##." },
  ["4"] = { "#.#", "#.#", "###", "..#", "..#" }, ["5"] = { "###", "#..", "##.", "..#", "##." },
  ["6"] = { ".##", "#..", "###", "#.#", "###" }, ["7"] = { "###", "..#", ".#.", ".#.", ".#." },
  ["8"] = { "###", "#.#", "###", "#.#", "###" }, ["9"] = { "###", "#.#", "###", "..#", "##." },
  ["!"] = { "#", "#", "#", ".", "#" }, ["?"] = { "##.", "..#", ".#.", "...", ".#." },
  ["-"] = { "...", "...", "###", "...", "..." }, [" "] = { "..", "..", "..", "..", ".." },
}
Themes.PIXEL = PIXEL

local function compileWord(word)
  local w = { n = 0, px = {}, py = {}, g = {} }
  local x = 0
  for _, c in ipairs(utf8chars(word:upper())) do
    local p = PIXEL[c]
    assert(p, "no pixel letter for " .. c)
    local width = #p[1]
    for row = 1, 5 do
      for col = 1, width do
        if p[row]:sub(col, col) == "#" then
          w.n = w.n + 1
          w.px[w.n], w.py[w.n] = x + col - 1, row - 1
          w.g[w.n] = glyph(c)
        end
      end
    end
    x = x + width + 1
  end
  w.width = x - 1
  return w
end
Themes.compileWord = compileWord

---------------------------------------------------------------------------
-- Figures: rows of ASCII art. pairs = "ab cd": a<->b, c<->d animate.
---------------------------------------------------------------------------
local function compileFigure(rows, pairMap)
  local f = { n = 0, col = {}, row = {}, g0 = {}, g1 = {}, w = 0, h = #rows }
  for r, line in ipairs(rows) do
    local cs = utf8chars(line)
    if #cs > f.w then f.w = #cs end
    for c, ch in ipairs(cs) do
      if ch ~= " " then
        f.n = f.n + 1
        f.col[f.n], f.row[f.n] = c, r
        f.g0[f.n] = glyph(ch)
        f.g1[f.n] = glyph(pairMap[ch] or ch)
      end
    end
  end
  return f
end

local function compilePairs(spec)
  local map = {}
  if spec then
    for pair in spec:gmatch("%S+") do
      local cs = utf8chars(pair)
      map[cs[1]], map[cs[2]] = cs[2], cs[1]
    end
  end
  return map
end

---------------------------------------------------------------------------
-- 3D shapes for lit solids: unit-size point clouds with surface normals.
---------------------------------------------------------------------------
local SHAPES = {}

SHAPES.sphere = function(n)
  local px, py, pz, nx, ny, nz = {}, {}, {}, {}, {}, {}
  local golden = pi * (3 - sqrt(5))
  for k = 1, n do
    local y = 1 - (k - 0.5) / n * 2
    local r = sqrt(1 - y * y)
    local a = golden * k
    px[k], py[k], pz[k] = cos(a) * r, y, sin(a) * r
    nx[k], ny[k], nz[k] = px[k], py[k], pz[k]
  end
  return px, py, pz, nx, ny, nz
end

SHAPES.torus = function(n)
  local px, py, pz, nx, ny, nz = {}, {}, {}, {}, {}, {}
  local R, r = 1, 0.38
  local nu = floor(sqrt(n * 2.6))
  local nv = floor(n / nu)
  local k = 0
  for u = 1, nu do
    local a = (u - 1) / nu * TWO_PI
    for v = 1, nv do
      local b = (v - 1) / nv * TWO_PI + (u % 2) * pi / nv
      k = k + 1
      local ca, sa, cb, sb = cos(a), sin(a), cos(b), sin(b)
      -- ring lies flat (x-z plane), tube around it
      px[k], py[k], pz[k] = (R + r * cb) * ca, r * sb, (R + r * cb) * sa
      nx[k], ny[k], nz[k] = cb * ca, sb, cb * sa
    end
  end
  return px, py, pz, nx, ny, nz
end

SHAPES.helix = function(n)
  local px, py, pz, nx, ny, nz = {}, {}, {}, {}, {}, {}
  local per = floor(n / 2)
  local k = 0
  for strand = 0, 1 do
    for s = 1, per do
      local f = (s - 1) / (per - 1)
      local a = f * TWO_PI * 2.2 + strand * pi
      k = k + 1
      px[k], py[k], pz[k] = cos(a) * 0.55, f * 2.4 - 1.2, sin(a) * 0.55
      nx[k], ny[k], nz[k] = cos(a), 0, sin(a)
    end
  end
  return px, py, pz, nx, ny, nz
end

SHAPES.cube = function(n)
  local px, py, pz, nx, ny, nz = {}, {}, {}, {}, {}, {}
  local per = floor(n / 6)
  local side = floor(sqrt(per))
  local k = 0
  local faces = { { 1, 0, 0 }, { -1, 0, 0 }, { 0, 1, 0 }, { 0, -1, 0 }, { 0, 0, 1 }, { 0, 0, -1 } }
  for _, fc in ipairs(faces) do
    for a = 1, side do
      for b = 1, side do
        local u = (a - 0.5) / side * 2 - 1
        local v = (b - 0.5) / side * 2 - 1
        k = k + 1
        local x, y, z
        if fc[1] ~= 0 then x, y, z = fc[1], u, v
        elseif fc[2] ~= 0 then x, y, z = u, fc[2], v
        else x, y, z = u, v, fc[3] end
        px[k], py[k], pz[k] = x * 0.62, y * 0.62, z * 0.62
        nx[k], ny[k], nz[k] = fc[1], fc[2], fc[3]
      end
    end
  end
  return px, py, pz, nx, ny, nz
end

-- A funnel that spirals down into the plate.
SHAPES.vortex = function(n)
  local px, py, pz, nx, ny, nz = {}, {}, {}, {}, {}, {}
  for k = 1, n do
    local f = (k - 1) / (n - 1)
    local a = f * TWO_PI * 5
    local r = 0.15 + f * 0.95
    px[k], py[k], pz[k] = cos(a) * r, f * 1.6 - 0.9, sin(a) * r
    local l = sqrt(1 + 0.36)
    nx[k], ny[k], nz[k] = cos(a) / l, -0.6 / l, sin(a) / l
  end
  return px, py, pz, nx, ny, nz
end
Themes.SHAPES = SHAPES

---------------------------------------------------------------------------
-- Layer defaults.
---------------------------------------------------------------------------
local DEFAULTS = {
  common = { fullOnly = false, lightShare = 0.5, rate = 0, n = 0, size = 15, alpha = 0.9,
             flick = 0, spin = 0, mirror = false },
  rim = { width = 110, y = -4, jitter = 3, n = 16 },
  burst = { a0 = 0, a1 = TWO_PI, dir = 1, r0 = 16, r1 = 120, ex = 1.5, oy = 0,
            speed0 = 30, speed1 = 60, gravity = 0, drag = 0, life = 1, depth = 0.5,
            sway = 0, jitter = 0, sweep = 0 },
  stream = { a0 = 0, a1 = TWO_PI, dir = 1, r0 = 16, r1 = 120, ex = 1.3, oy = 0, rate = 4,
             stepRate = 22, steps = 10, trail = 1, pitch = 0.95, depth = 0.7, zig = 0,
             instant = false, sweep = 0, head = "e8fff0", maxDist = 190, alpha = 1 },
  figure = { y0 = -16, vy = 20, spread = 30, drift = 5, life = 3, sway = 5, swayRate = 2,
             anim = 2.5, grow = 0.4, clip = -2, motion = "rise", reach = 30, shatterSpeed = 80 },
  orbit = { n = 16, rx = 50, cy = 20, tilt = 0.3, pulse = 0, jitter = 0 },
  solid = { shape = "sphere", n = 90, radius = 40, cy = 30, camDist = 4, wobble = 0.4,
            byLight = true, stride = 1, fullOnly = true, tiltB = 0.35 },
  word = { y = 62, size = 9, pitch = 0.95, extrude = true, exX = 3, exY = 3, fillSelf = true,
           resolve = 0.9, life = 3.4, scatter = 70, shatterSpeed = 70, fullOnly = true,
           rate = 0.12, lightShare = 0 },
}

local function compileLayer(spec, pairMap)
  local L = {}
  for k, v in pairs(DEFAULTS.common) do L[k] = v end
  local d = DEFAULTS[spec.type]
  assert(d, "unknown layer type " .. tostring(spec.type))
  for k, v in pairs(d) do L[k] = v end
  for k, v in pairs(spec) do L[k] = v end
  L.set = compileSet(spec.set or "matrix")
  L.ramp = compileRamp(spec.ramp or { { 0, "00ff41" }, { 1, "003b0f" } })
  if L.type == "stream" then
    local h = L.head
    L.headR = tonumber(h:sub(1, 2), 16) / 255
    L.headG = tonumber(h:sub(3, 4), 16) / 255
    L.headB = tonumber(h:sub(5, 6), 16) / 255
  elseif L.type == "figure" then
    local figs = {}
    for i, rows in ipairs(spec.figures) do figs[i] = compileFigure(rows, pairMap) end
    L.figures = figs
  elseif L.type == "word" then
    local words = {}
    for i, w in ipairs(spec.words) do words[i] = compileWord(w) end
    L.words = words
  elseif L.type == "solid" then
    L.px, L.py, L.pz, L.nx, L.ny, L.nz = SHAPES[L.shape](L.n)
    L.n = #L.px
  end
  return L
end

---------------------------------------------------------------------------
-- The themes.
---------------------------------------------------------------------------
local DEFS = {}
Themes.DEFS = DEFS

-- Hellmouth: the damned clawing out of a fel-fire pit.
DEFS.hellmouth = {
  title = "Hellmouth", blend = "ADD",
  pairs = "Oo X+ @0 ;' #=",
  shatterSet = "katakana", shatterRamp = { { 0, "d8ff40" }, { 0.4, "ff9a1a" }, { 1, "3a0500" } },
  layers = {
    { type = "rim", set = ")('^*", n = 18, width = 120, size = 16, flick = 0.35,
      ramp = { { 0, "3dff2e" }, { 0.6, "c8ff2a" }, { 1, "ff8c10" } } },
    { type = "burst", set = ")('^*~", rate = 46, r0 = 24, speed0 = 35, speed1 = 90, gravity = 80,
      drag = 0.6, life = 1.2, depth = 0.7, sway = 30, flick = 0.45, size = 17,
      ramp = { { 0, "3dff2e" }, { 0.3, "e8ff3a" }, { 0.55, "ffae1a" }, { 0.8, "ff3a0a" }, { 1, "300400" } } },
    { type = "figure", rate = 0.9, fullOnly = true, lightShare = 0, size = 18, vy = 24, life = 3.4,
      spread = 38, sway = 5, swayRate = 2.4, anim = 3, grow = 0.9, y0 = -22,
      figures = { { "(;O;)" }, { "(X_X)" }, { "(@_@)" }, { "\\(;O;)/" }, { " ,,, ", "(#O#)" },
                  { "\\(X_X)/", "  )|(  " } },
      ramp = { { 0, "3dff2e" }, { 0.5, "f0ff60" }, { 1, "ff7a10" } } },
    { type = "figure", motion = "bob", rate = 1.4, size = 14, y0 = -24, reach = 36, life = 2.2,
      spread = 52, sway = 3, figures = { { "\\|/" }, { "\\\\|//" }, { "\\ | /", " \\|/ " } },
      ramp = { { 0, "3dff2e" }, { 1, "ffb020" } } },
    { type = "stream", set = "katakana", rate = 8, steps = 10, trail = 1.0, r0 = 20, ex = 1.4,
      mirror = true, lightShare = 0.4, ramp = { { 0, "5cff3a" }, { 0.6, "ffc030" }, { 1, "ff4a10" } } },
    { type = "word", words = { "BURN", "DOOM", "HELL", "666" },
      ramp = { { 0, "fff070" }, { 0.5, "ff8a20" }, { 1, "5a0c00" } }, set = "katakana" },
  },
}

-- Drowned Deep: bubbles rise, rain is pulled down into the abyss.
DEFS.drowned = {
  title = "Drowned Deep", blend = "ADD",
  pairs = "o- O0 =_",
  shatterSet = "oO0°.", shatterRamp = { { 0, "b8f8ff" }, { 1, "02203a" } },
  layers = {
    { type = "rim", set = "~-_~", n = 16, size = 15, flick = 0.2,
      ramp = { { 0, "1a6cff" }, { 1, "40f0ff" } } },
    { type = "burst", set = "oO0°.", rate = 14, a0 = pi * 0.3, a1 = pi * 0.7, r0 = 14,
      speed0 = 12, speed1 = 32, gravity = 30, sway = 40, life = 2.2, depth = 0.3, size = 13,
      ramp = { { 0, "9ef6ff" }, { 0.5, "2fc0e0" }, { 1, "062a50" } } },
    { type = "stream", dir = -1, r1 = 130, set = "katakana", rate = 4, steps = 14, trail = 1.3,
      stepRate = 16, depth = 0.7, ramp = { { 0, "0a3a80" }, { 1, "60e8ff" } } },
    { type = "figure", rate = 0.6, fullOnly = true, lightShare = 0, vy = 10, life = 4.2, sway = 9,
      swayRate = 1.2, anim = 1.2, figures = { { "(-_-)" }, { "(o_o)" }, { "(=_=)" }, { " ° ", "(._.)" } },
      ramp = { { 0, "40d0ff" }, { 1, "c8fbff" } } },
    { type = "figure", motion = "bob", rate = 1.1, size = 14, reach = 42, life = 3, y0 = -30,
      spread = 55, sway = 7, swayRate = 3, figures = { { "(", ")", "(", ")" }, { ")", "(", ")", "(", ")" } },
      ramp = { { 0, "1060c0" }, { 1, "40ffe0" } } },
    { type = "word", words = { "DEEP", "DROWN", "SINK" }, set = "oO0°.",
      ramp = { { 0, "d0ffff" }, { 0.5, "40c8ff" }, { 1, "062050" } } },
  },
}

-- Rime: a spinning ice crystal, slow shards, frozen faces that crack.
DEFS.rime = {
  title = "Rime", blend = "ADD",
  pairs = "x+ oO",
  shatterSet = "*+x×.", shatterRamp = { { 0, "ffffff" }, { 0.5, "9ad8ff" }, { 1, "0a2a60" } },
  layers = {
    { type = "rim", set = "/\\^", n = 18, size = 13, flick = 0.08,
      ramp = { { 0, "c8eeff" }, { 1, "ffffff" } } },
    { type = "burst", set = "*+x×", rate = 16, speed0 = 18, speed1 = 45, drag = 0.9, life = 1.7,
      depth = 0.8, flick = 0.05, size = 13, ramp = { { 0, "ffffff" }, { 0.5, "88d0ff" }, { 1, "0a2a60" } } },
    { type = "solid", shape = "cube", n = 150, set = "frostlum", radius = 50, cy = 62, spin = 0.9,
      wobble = 0.3, tiltB = 0.5, size = 13, ramp = { { 0, "103a80" }, { 0.6, "8ad8ff" }, { 1, "ffffff" } } },
    { type = "figure", rate = 0.5, fullOnly = true, lightShare = 0, vy = 8, life = 4.5, anim = 0.8,
      figures = { { "[x_x]" }, { "[-_-]" }, { "[o_o]" } }, shatterSpeed = 110,
      ramp = { { 0, "9ad8ff" }, { 1, "ffffff" } } },
    { type = "stream", set = "|!:", a0 = pi * 1.25, a1 = pi * 1.75, rate = 3, steps = 6, trail = 1.6,
      depth = 0.2, stepRate = 10, ramp = { { 0, "ffffff" }, { 1, "3a8ad0" } } },
    { type = "word", words = { "COLD", "STILL", "RIME" }, set = "*+x",
      ramp = { { 0, "ffffff" }, { 0.5, "8ad8ff" }, { 1, "0a2a60" } } },
  },
}

-- Tempest: forked lightning, crackling sparks, a ring of storm cloud.
DEFS.tempest = {
  title = "Tempest", blend = "ADD",
  pairs = "Zz",
  shatterSet = "'.`*", shatterRamp = { { 0, "ffffff" }, { 0.4, "b080ff" }, { 1, "100830" } },
  layers = {
    { type = "stream", instant = true, set = "/\\|Z", rate = 4, steps = 12, zig = 1.3, trail = 0.7,
      r0 = 10, depth = 0.5, pitch = 0.8, size = 17, a0 = pi * 0.05, a1 = pi * 0.95,
      ramp = { { 0, "ffffff" }, { 0.5, "c8a0ff" }, { 1, "4060ff" } } },
    { type = "burst", set = "'.`*", rate = 12, speed0 = 80, speed1 = 170, drag = 2, life = 0.5,
      size = 12, flick = 0.6, ramp = { { 0, "ffffff" }, { 1, "6040ff" } } },
    { type = "orbit", set = "~=", n = 20, rx = 62, cy = 42, tilt = 0.25, spin = 1.2, jitter = 4,
      flick = 0.15, size = 16, alpha = 0.7, ramp = { { 0, "505a80" }, { 1, "a0b0ff" } } },
    { type = "rim", set = "=-", n = 14, flick = 0.6, size = 13, ramp = { { 0, "8080ff" }, { 1, "ffffff" } } },
    { type = "word", words = { "ZAP", "VOLT", "BOOM" }, set = "/\\|",
      ramp = { { 0, "ffffff" }, { 0.5, "b090ff" }, { 1, "201060" } } },
  },
}

-- Event Horizon: a lit accretion disk turning above the plate; everything falls in.
DEFS.horizon = {
  title = "Event Horizon", blend = "ADD",
  pairs = "() ][",
  shatterSet = ".,:'", shatterRamp = { { 0, "ffffff" }, { 0.4, "d040ff" }, { 1, "100018" } },
  layers = {
    { type = "solid", shape = "torus", n = 170, set = "donut", radius = 58, cy = 40, camDist = 3.6,
      spin = 1.4, tiltB = 0.6, wobble = 0.25, size = 15,
      ramp = { { 0, "2a0050" }, { 0.5, "c020ff" }, { 0.85, "ff90ff" }, { 1, "ffffff" } } },
    { type = "burst", dir = -1, r1 = 125, set = ".,:'", rate = 30, speed0 = 50, speed1 = 95, life = 2.2,
      depth = 0.8, size = 13, ramp = { { 0, "8020c0" }, { 0.7, "ff60ff" }, { 1, "ffffff" } } },
    { type = "stream", dir = -1, r1 = 140, set = "katakana", rate = 5, steps = 14, trail = 1.0,
      depth = 0.9, ramp = { { 0, "300060" }, { 1, "e060ff" } } },
    { type = "orbit", set = "()", n = 14, rx = 26, cy = 34, tilt = 0.12, spin = 3, size = 12,
      flick = 0.1, alpha = 0.8, ramp = { { 0, "ffffff" }, { 1, "c080ff" } } },
    { type = "word", words = { "NIL", "VOID", "NULL" }, set = ".,:'", y = 82,
      ramp = { { 0, "ffffff" }, { 0.5, "c040ff" }, { 1, "200030" } } },
  },
}

-- The Hive: a buzzing swarm of punctuation circling in jittery rings.
DEFS.hive = {
  title = "The Hive", blend = "ADD",
  pairs = "}) {( *+",
  shatterSet = "*.,'`", shatterRamp = { { 0, "fff060" }, { 1, "203000" } },
  layers = {
    { type = "orbit", set = "*.,'`:", n = 46, rx = 60, cy = 34, tilt = 0.5, spin = 2.6, jitter = 16,
      pulse = 0.2, flick = 0.3, size = 15, alpha = 1, ramp = { { 0, "d8e020" }, { 1, "70c010" } } },
    { type = "orbit", set = "*.,'`", n = 28, rx = 38, cy = 44, tilt = -0.4, spin = -1.9, jitter = 12,
      flick = 0.3, size = 14, alpha = 1, fullOnly = true, ramp = { { 0, "fff060" }, { 1, "a0d000" } } },
    { type = "burst", set = "*", rate = 10, speed0 = 20, speed1 = 55, sway = 90, jitter = 5,
      life = 1.5, size = 11, ramp = { { 0, "ffff80" }, { 1, "304000" } } },
    { type = "figure", rate = 1.6, size = 12, vy = 45, life = 1.6, sway = 14, swayRate = 9, anim = 12,
      figures = { { "}{" }, { "<*>" }, { ">8<" } }, shatterSpeed = 40,
      ramp = { { 0, "e0ff40" }, { 1, "fff8a0" } } },
    { type = "word", words = { "BZZZ", "SWARM", "HIVE" }, set = "*.,'",
      ramp = { { 0, "ffff90" }, { 0.5, "c0e020" }, { 1, "203000" } } },
  },
}

-- Bone Choir: skulls rise from the grave line and sing; ghost wisps drift up.
DEFS.bonechoir = {
  title = "Bone Choir", blend = "ADD",
  pairs = "o- x+ ^v",
  shatterSet = "'`.,~", shatterRamp = { { 0, "f0f0d8" }, { 0.5, "80c8a0" }, { 1, "101810" } },
  layers = {
    { type = "rim", set = "+†‡", n = 8, size = 15, flick = 0.06, width = 120,
      ramp = { { 0, "a0a898" }, { 1, "e8e8d0" } } },
    { type = "figure", rate = 0.55, fullOnly = true, lightShare = 0, vy = 14, life = 4, anim = 1.6,
      size = 13, grow = 0.5,
      figures = { { " .-. ", "(o.o)", " |=| " }, { "  ___  ", " /   \\ ", "| x x |", " \\ ^ / ", "  |||  " },
                  { " \\(x_x)/ ", "   ) (   " } },
      ramp = { { 0, "c8d8b8" }, { 1, "ffffff" } } },
    { type = "figure", motion = "bob", rate = 1.2, size = 13, reach = 34, life = 2.6, y0 = -26, spread = 50,
      figures = { { "\\m/" }, { "\\|/" } }, ramp = { { 0, "b0b8a0" }, { 1, "f0f0e0" } } },
    { type = "burst", set = "'`.,~", rate = 12, a0 = pi * 0.25, a1 = pi * 0.75, gravity = 25, sway = 30,
      speed0 = 10, speed1 = 25, life = 2.6, size = 13, ramp = { { 0, "e8f0e0" }, { 0.5, "80d0a0" }, { 1, "081008" } } },
    { type = "stream", set = "katakana", a0 = pi * 0.2, a1 = pi * 0.8, rate = 3, steps = 9, trail = 1.2,
      mirror = true, ramp = { { 0, "d0e0c8" }, { 1, "305838" } } },
    { type = "word", words = { "RIP", "DEAD", "HUSH" }, set = "'`.,",
      ramp = { { 0, "ffffff" }, { 0.5, "a0c8a8" }, { 1, "101810" } } },
  },
}

-- Data Traffic: the Matrix itself. Rain in every direction, a binary helix.
DEFS.datatraffic = {
  title = "Data Traffic", blend = "ADD",
  pairs = "01 10",
  shatterSet = "matrix", shatterRamp = { { 0, "d0ffd8" }, { 0.3, "00ff41" }, { 1, "002a0a" } },
  layers = {
    { type = "stream", set = "matrix", rate = 14, steps = 13, trail = 1.2, depth = 1.0, mirror = true,
      lightShare = 0.5, ramp = { { 0, "00ff41" }, { 0.6, "00cc33" }, { 1, "005a16" } } },
    { type = "solid", shape = "helix", n = 72, set = "binary", byLight = false, flick = 0.15,
      radius = 40, cy = 60, spin = 1.7, wobble = 0.2, tiltB = 0.15, size = 14,
      ramp = { { 0, "005a16" }, { 0.6, "00ff41" }, { 1, "c8ffd0" } } },
    { type = "burst", set = "binary", rate = 12, speed0 = 30, speed1 = 70, life = 0.8, jitter = 7,
      flick = 0.3, size = 12, ramp = { { 0, "c8ffd0" }, { 1, "004010" } } },
    { type = "figure", rate = 0.7, fullOnly = true, lightShare = 0, vy = 24, life = 2.6, anim = 4,
      size = 13, figures = { { "[0x1F]" }, { "<ERR>" }, { "{404}" }, { "[01101]" } },
      ramp = { { 0, "00ff41" }, { 1, "c8ffd0" } } },
    { type = "rim", set = "|!:", n = 20, flick = 0.5, size = 13, ramp = { { 0, "00a028" }, { 1, "40ff70" } } },
    { type = "word", words = { "ERR", "404", "SYS", "0XDEAD" }, set = "binary", fillSelf = true,
      ramp = { { 0, "e0ffe8" }, { 0.5, "00ff41" }, { 1, "002a0a" } } },
  },
}

-- Sigil Engine: two counter-turning rune rings around a lit rune sphere.
DEFS.sigil = {
  title = "Sigil Engine", blend = "ADD",
  pairs = "<> {} []",
  shatterSet = "*+.·", shatterRamp = { { 0, "ffffff" }, { 0.5, "ff40d0" }, { 1, "100030" } },
  layers = {
    { type = "orbit", set = "katakana", n = 20, rx = 64, cy = 44, tilt = 0.42, spin = 0.8, size = 16, alpha = 1,
      flick = 0.04, mirror = true, ramp = { { 0, "30f0e0" }, { 1, "ff60e0" } } },
    { type = "orbit", set = "<>{}[]", n = 12, rx = 40, cy = 50, tilt = -0.45, spin = -1.4, size = 14, alpha = 1,
      fullOnly = true, ramp = { { 0, "ff60e0" }, { 1, "ffffff" } } },
    { type = "solid", shape = "sphere", n = 90, set = "runelum", radius = 26, cy = 50, spin = 1.1, size = 12,
      ramp = { { 0, "301060" }, { 0.5, "20c0d0" }, { 1, "ffffff" } } },
    { type = "burst", set = "*+.·", rate = 10, a0 = pi * 0.2, a1 = pi * 0.8, gravity = 20, speed0 = 15,
      speed1 = 35, life = 1.8, size = 11, flick = 0.2, ramp = { { 0, "ffffff" }, { 0.5, "40e0ff" }, { 1, "200040" } } },
    { type = "word", words = { "RUNE", "SEAL", "OMEN" }, set = "katakana", y = 78,
      ramp = { { 0, "ffffff" }, { 0.5, "40e0ff" }, { 1, "200040" } } },
  },
}

-- Radiant: straight rays of light, a halo, the blessed rising.
DEFS.radiant = {
  title = "Radiant", blend = "ADD",
  pairs = "oO ^-",
  shatterSet = "·.*+", shatterRamp = { { 0, "ffffff" }, { 0.5, "ffd040" }, { 1, "301000" } },
  layers = {
    { type = "stream", set = "|-+*", rate = 7, steps = 8, trail = 0.6, depth = 0.9, stepRate = 26,
      ramp = { { 0, "ffffff" }, { 0.5, "ffd040" }, { 1, "ff7a10" } }, head = "ffffff" },
    { type = "orbit", set = "o*°", n = 16, rx = 30, cy = 66, tilt = 0.35, spin = 1.5, size = 14, alpha = 1,
      ramp = { { 0, "fff0a0" }, { 1, "ffffff" } } },
    { type = "burst", set = "·.*+", rate = 12, a0 = pi * 0.15, a1 = pi * 0.85, gravity = 15, speed0 = 12,
      speed1 = 30, life = 2, size = 11, ramp = { { 0, "ffffff" }, { 0.6, "ffc030" }, { 1, "402000" } } },
    { type = "figure", rate = 0.7, fullOnly = true, lightShare = 0, vy = 26, life = 2.8, anim = 2,
      figures = { { "\\o/" }, { "\\(^o^)/" } }, ramp = { { 0, "ffe080" }, { 1, "ffffff" } } },
    { type = "word", words = { "LUX", "SOL", "GLORY" }, set = "|-+*",
      ramp = { { 0, "ffffff" }, { 0.5, "ffd040" }, { 1, "402000" } } },
  },
}

-- Chronometer (invented): a clock face of digits, sweeping hands, falling sand.
DEFS.chronometer = {
  title = "Chronometer", blend = "ADD",
  pairs = "@o *+",
  shatterSet = "digits", shatterRamp = { { 0, "fff0c0" }, { 0.5, "d0a040" }, { 1, "201000" } },
  layers = {
    { type = "orbit", set = "digits", n = 12, rx = 50, cy = 50, tilt = 0.95, spin = 0.15, size = 17, alpha = 1,
      ramp = { { 0, "d0a040" }, { 1, "fff0c0" } } },
    { type = "stream", set = "=-", a0 = pi * 0.5, a1 = pi * 0.5, sweep = -1.0, rate = 3, steps = 4,
      trail = 1.4, ex = 1, r0 = 4, oy = 46, depth = 0.1, stepRate = 30, fullOnly = true,
      ramp = { { 0, "fff0c0" }, { 1, "a07020" } } },
    { type = "stream", set = ".:", a0 = pi * 0.5, a1 = pi * 0.5, sweep = -6.0, rate = 6, steps = 5,
      trail = 0.7, ex = 1, r0 = 4, oy = 46, depth = 0.1, stepRate = 40, fullOnly = true,
      ramp = { { 0, "ffffff" }, { 1, "c08030" } } },
    { type = "rim", set = "@*o", n = 14, flick = 0.3, size = 14, ramp = { { 0, "a07020" }, { 1, "ffe0a0" } } },
    { type = "burst", set = ".:", a0 = pi * 1.3, a1 = pi * 1.7, gravity = -70, speed0 = 10, speed1 = 30,
      life = 1.4, rate = 14, size = 11, ramp = { { 0, "ffe0a0" }, { 1, "402000" } } },
    { type = "word", words = { "TICK", "TOCK", "XII" }, set = "digits", y = 98,
      ramp = { { 0, "fff0c0" }, { 0.5, "d0a040" }, { 1, "201000" } } },
  },
}

-- Spore Bloom (invented): mushrooms push up through the plate and burst;
-- threads of mycelium creep out sideways.
DEFS.sporebloom = {
  title = "Spore Bloom", blend = "ADD",
  pairs = "^* oO",
  shatterSet = "°o.·*", shatterRamp = { { 0, "ffd0f0" }, { 0.5, "80ffb0" }, { 1, "002018" } },
  layers = {
    { type = "rim", set = "~.~", n = 14, flick = 0.15, size = 13, ramp = { { 0, "20a080" }, { 1, "a0ffb0" } } },
    { type = "burst", set = "°o.·*", rate = 12, a0 = pi * 0.2, a1 = pi * 0.8, gravity = 10, sway = 50,
      speed0 = 8, speed1 = 20, life = 3, size = 11, ramp = { { 0, "ffb0f0" }, { 0.5, "a0ff80" }, { 1, "003020" } } },
    { type = "stream", set = ":;~", a0 = -0.35, a1 = 0.35, zig = 0.7, rate = 2, steps = 11, trail = 2.0,
      depth = 0, stepRate = 12, ex = 1.6, ramp = { { 0, "60ffc0" }, { 1, "106040" } } },
    { type = "stream", set = ":;~", a0 = pi - 0.35, a1 = pi + 0.35, zig = 0.7, rate = 2, steps = 11,
      trail = 2.0, depth = 0, stepRate = 12, ex = 1.6, ramp = { { 0, "60ffc0" }, { 1, "106040" } } },
    { type = "figure", rate = 0.6, fullOnly = true, lightShare = 0, vy = 9, life = 4.2, anim = 1.5,
      grow = 0.7, figures = { { ".-^-.", "  |  " }, { " .--. ", "(____)", "  ||  " } },
      shatterSpeed = 50, ramp = { { 0, "40ffa0" }, { 0.6, "ffa0e0" }, { 1, "ffe0ff" } } },
    { type = "word", words = { "BLOOM", "ROT", "SPORE" }, set = "°o.",
      ramp = { { 0, "ffe0ff" }, { 0.5, "80ffb0" }, { 1, "002018" } } },
  },
}

Themes.ORDER = { "hellmouth", "drowned", "rime", "tempest", "horizon", "hive", "bonechoir",
                 "datatraffic", "sigil", "radiant", "chronometer", "sporebloom" }

-- Auto mode: the mob's creature type picks a theme (English client names;
-- other languages fall back to a random theme per mob).
Themes.BY_CREATURE = {
  Demon = "hellmouth", Undead = "bonechoir", Elemental = "tempest", Mechanical = "datatraffic",
  Beast = "hive", Critter = "hive", Aberration = "horizon", Giant = "rime", Dragonkin = "radiant",
  Humanoid = "datatraffic", Totem = "sigil", ["Not specified"] = "sigil", ["Gas Cloud"] = "horizon",
}

---------------------------------------------------------------------------
-- Compile all themes (at load, never per frame).
---------------------------------------------------------------------------
function Themes.compile(name)
  local def = DEFS[name]
  assert(def, "unknown theme " .. tostring(name))
  local pairMap = compilePairs(def.pairs)
  local t = { name = name, title = def.title, blend = def.blend or "ADD", layers = {} }
  t.shatterSet = compileSet(def.shatterSet)
  t.shatterRamp = compileRamp(def.shatterRamp)
  for i, spec in ipairs(def.layers) do t.layers[i] = compileLayer(spec, pairMap) end
  assert(#t.layers < (ns.Core and ns.Core.MAX_LAYERS or 10), "too many layers in " .. name)
  return t
end

function Themes.compileAll()
  local out = {}
  for _, name in ipairs(Themes.ORDER) do out[name] = Themes.compile(name) end
  return out
end

return Themes
