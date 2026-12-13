-- Emanate looks: what climbs out of each kind of mob's health bar, and in
-- what colours. Pure Lua 5.1, no WoW API calls.
--
-- Every figure is ASCII art typed from familiar characters (letters,
-- punctuation, digits, a few symbols), one glyph per character so it can
-- move, animate, burn and come apart. Each character belongs to a part (body,
-- eyes, mouth, teeth, fire...) and each look paints its parts from a small
-- palette of related colours: hot white cores through yellow and orange into
-- deep red, bone with glowing eyes, ice blues around a white core. No word is
-- ever spelled out, and nothing cycles through hues.
--
-- All art and palettes are original to this addon.

local _, parent = ...
parent = parent or {}
parent.Emanate = parent.Emanate or {}
local ns = parent.Emanate

local Themes = {}
ns.Themes = Themes

---------------------------------------------------------------------------
-- Glyphs.
---------------------------------------------------------------------------
local function utf8chars(s)
  local out = {}
  for c in s:gmatch("[%z\1-\127\194-\244][\128-\191]*") do out[#out + 1] = c end
  return out
end
Themes.utf8chars = utf8chars

local glyphIndex
local function glyph(c)
  if not glyphIndex then
    glyphIndex = {}
    for i, ch in ipairs(ns.GLYPH_CHARS) do glyphIndex[ch] = i end
  end
  local g = glyphIndex[c]
  if not g then error("Emanate: no glyph in the atlas for '" .. c .. "'") end
  return g
end
Themes.glyph = glyph

local KATAKANA = "ｦｧｨｩｪｫｬｭｮｯｰｱｲｳｴｵｶｷｸｹｺｻｼｽｾｿﾀﾁﾂﾃﾄﾅﾆﾇﾈﾉﾊﾋﾌﾍﾎﾏﾐﾑﾒﾓﾔﾕﾖﾗﾘﾙﾚﾛﾜﾝ"
local SETS = {
  matrix = KATAKANA .. "0123456789日二十人",
  binary = "01",
  hex = "0123456789ABCDEF",
  fireBase = "(()){",
  fireMid = "(){}",
  fireTip = "'`,.^",
  embers = "*.'`°·",
  ash = ".,'`·°",
  bone = "|!:;i",
  frost = "*+x×.°",
  spark = "*+'.",
  rune = "†‡※∴◇◆☆",
  kanji = "日二十人口王木水火土",
  void = "◎○●°oO0",
  smoke = "~-=:",
  leaf = "%&@*",
  storm = "/\\|'",
  stars = "☆★*+.",
  water = "~-'.,",
  dust = ".,:;'",
  holy = "†+*|'",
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
Themes.compileSet = compileSet

---------------------------------------------------------------------------
-- Colour ramps: a list of {t, "rrggbb"}, or of hex strings spread evenly.
-- t = 0 is the brightest, hottest end and t = 1 the darkest.
---------------------------------------------------------------------------
-- Stronger colour (asked for in game, 2026-12-12: "these colors don't really
-- pop"). Each stop keeps its hue; its saturation is pushed up and its value
-- lifted, so glowing colours don't wash out and solid ones hold their colour
-- on bright ground. Near-greys (bone, steel, stone) stay grey, only lifted.
local VIVID_SAT, VIVID_VALUE, GREY = 2.2, 0.6, 0.08
local function vivid(r, g, b)
  local mx = r > g and (r > b and r or b) or (g > b and g or b)
  local mn = r < g and (r < b and r or b) or (g < b and g or b)
  if mx <= 0 then return r, g, b end
  local s = (mx - mn) / mx
  local nv = mx ^ VIVID_VALUE
  if s < GREY then
    local k = nv / mx
    return r * k, g * k, b * k
  end
  local ns = 1 - (1 - s) ^ VIVID_SAT
  local d = mx - mn
  return nv * (1 - ns * (mx - r) / d), nv * (1 - ns * (mx - g) / d), nv * (1 - ns * (mx - b) / d)
end
Themes.vivid = vivid

local function compileRamp(list)
  local out = {}
  local n = #list
  for k, stop in ipairs(list) do
    local t, hex
    if type(stop) == "string" then
      t, hex = (n > 1) and (k - 1) / (n - 1) or 0, stop
    else
      t, hex = stop[1], stop[2]
    end
    local r, g, b = vivid(tonumber(hex:sub(1, 2), 16) / 255, tonumber(hex:sub(3, 4), 16) / 255,
      tonumber(hex:sub(5, 6), 16) / 255)
    out[#out + 1] = t
    out[#out + 1] = r
    out[#out + 1] = g
    out[#out + 1] = b
  end
  return out
end
Themes.compileRamp = compileRamp

---------------------------------------------------------------------------
-- Figures: one or more frames of ASCII art. "parts" maps a character to the
-- part it belongs to (default "a"); "paint" gives a part letter per cell
-- instead. "flick" lists characters that flicker like fire. Parts:
--   a body (flesh, fur, bone, steel)   d darker body, shadow, outline
--   e eyes                             m mouth, the glow inside
--   t teeth, claws, nails, fangs       f fire on the figure
--   h a hot white core                 x an accent (blood, a rune, a gem)
---------------------------------------------------------------------------
local ART = {}
Themes.ART = ART

-- Every figure is a weapon, a claw, a fang, a talon, a beak, or a shape of
-- the element itself: never a face and never a whole creature. Each is short
-- (three to five rows) and its bottom row starts inside the bar, so it bursts
-- out of the bar's edge and sinks back without towering over the plate.

-- A taloned hand tearing up out of the bar: hooked nails out, then clenched.
ART.claw = {
  frames = {
    { [[,   ,   ,]],
      [[ \\  \\  \\]],
      [[  ))  ))  ))]],
      [[ //  //  //]] },
    { [[]],
      [[ ,   ,   ,]],
      [[  ))  ))  ))]],
      [[ //  //  //]] },
  },
  parts = { [","] = "t", ["\\"] = "t", [")"] = "a", ["/"] = "d" },
}

-- A bird of prey's foot: three hooked talons spread, then snap shut.
ART.talon = {
  frames = {
    { [[\\  ||  //]],
      [[ \\ || //]],
      [[  \\||//]],
      [[    ||]] },
    { [[]],
      [[  \\||//]],
      [[   )||(]],
      [[    ||]] },
  },
  parts = { ["\\"] = "t", ["/"] = "t", ["|"] = "a", [")"] = "t", ["("] = "t" },
}

-- A hooked raptor's beak, side on: it gapes, then bites shut.
ART.beak = {
  frames = {
    { [[ ._]],
      [[/  `-._]],
      [[\__    ▼]],
      [[   `--']] },
    { [[ ._]],
      [[/  `-._]],
      [[\______▼]] },
  },
  paint = {
    { [[ dd]], [[a  aaaa]], [[ddd    t]], [[   ddd]] },
    { [[ dd]], [[a  aaaa]], [[dddddddt]] },
  },
}

-- Jaws: open wide out of the bar, then snap shut.
ART.jaws = {
  frames = {
    { [[\▼▼▼▼▼/]],
      [[ \   /]],
      [[ /   \]],
      [[/▲▲▲▲▲\]] },
    { [[ _____]],
      [[<▼▼▼▼▼>]],
      [[<▲▲▲▲▲>]] },
  },
  parts = { ["▼"] = "t", ["▲"] = "t", _ = "d", ["<"] = "d", [">"] = "d" },
}

-- Two fangs dripping venom.
ART.fangs = {
  frames = {
    { [[\_   _/]],
      [[  ▼ ▼]],
      [[  ! !]],
      [[  . .]] },
    { [[\_   _/]],
      [[  ▼ ▼]],
      [[  : :]],
      [[]],
      [[  ' ']] },
  },
  parts = { ["▼"] = "t", ["!"] = "x", [":"] = "x", ["."] = "x", ["'"] = "x", _ = "d" },
}

-- A scorpion's tail, the sting curled over.
ART.sting = {
  frames = {
    { [[ ,-.]],
      [[(   \]],
      [[ \  |]],
      [[  ) |]] },
    { [[  ,-.]],
      [[ (   ▼]],
      [[  \  |]],
      [[  ( /]] },
  },
  parts = { [","] = "t", ["▼"] = "t" },
}

-- A crab's or scorpion's pincer: open, then clamped.
ART.pincer = {
  frames = {
    { [[(\ /)]],
      [[ \ /]],
      [[  |]] },
    { [[ (|)]],
      [[  V]],
      [[  |]] },
  },
  parts = { ["("] = "t", [")"] = "t", ["|"] = "d" },
}

-- Claw marks raked across the air: drawn in one stroke, then gone.
ART.rake = {
  frames = {
    { [[    / / /]], [[]], [[]] },
    { [[    / / /]], [[   / / /]], [[]] },
    { [[    / / /]], [[   / / /]], [[  / / /]] },
    { [[]], [[   / / /]], [[  / / /]] },
    { [[]], [[]], [[  / / /]] },
  },
  parts = { ["/"] = "t" },
}

-- A skeleton's hand: finger bones over the two forearm bones.
ART.bonehand = {
  frames = {
    { [[! ! ! !]],
      [[| | | |]],
      [[ \|||/]],
      [[  )|(]] },
    { [[ . . .]],
      [[(||||]],
      [[ \|||/]],
      [[  )|(]] },
  },
  parts = { ["!"] = "t", ["."] = "t", [":"] = "d" },
}

-- A reaper's scythe: the long blade hooks off the top of the haft.
ART.scythe = {
  frames = {
    { [[ ____]],
      [[|    `--._]],
      [[|]],
      [[|]] },
  },
  paint = { { [[ aaaa]], [[d    tttt]], [[d]], [[d]] } },
}

-- Ice: a cluster of crystal spikes bursting up, small, then full.
ART.shard = {
  frames = {
    { [[  ▲]],
      [[  █]],
      [[▲ █ ▲]] },
    { [[  ▲]],
      [[▲ █ ▲]],
      [[█ █ █]] },
  },
  parts = { ["▲"] = "h", ["█"] = "a" },
}

-- A stone fist rising out of the ground; a rune lights on its back.
ART.stonefist = {
  frames = {
    { [[ _______]],
      [[|_|_|_|_|]],
      [[|       |]],
      [[ \_____/]] },
    { [[ _______]],
      [[|_|_|_|_|]],
      [[|  ‡    |]],
      [[ \_____/]] },
  },
  parts = { ["‡"] = "x", _ = "d" },
}

-- A standing stone carved with a glowing rune.
ART.menhir = {
  frames = {
    { [[ _]], [[| |]], [[|†|]], [[|_|]] },
    { [[ _]], [[| |]], [[|‡|]], [[|_|]] },
  },
  parts = { ["†"] = "x", ["‡"] = "x", _ = "d" },
}

-- A dragon's wing, beating (the left wing; the right one is mirrored).
ART.wing = {
  frames = {
    { [[/\]],
      [[| \]],
      [[|  \_]],
      [[|/\/\\_]] },
    { [[ ___]],
      [[|   `-._]],
      [[ \/\/\/\]] },
    { [[__]],
      [[  `--.._]],
      [[   \/\/\]],
      [[    \/]] },
  },
  parts = { ["/"] = "d", ["\\"] = "d" },
}

-- An angel's wing of layered feathers (left; mirrored on the right).
ART.angelwing = {
  frames = {
    { [[\\\]],
      [[ \\\\]],
      [[  \\\\\_]],
      [[   `\\\\\']] },
    { [[]],
      [[_\\\]],
      [[\\\\\\]],
      [[ `\\\\\']] },
  },
  parts = { ["`"] = "h", ["'"] = "d", _ = "d" },
}

-- A cog turning.
ART.gear = {
  frames = {
    { [[#|#]], [[-@-]], [[#|#]] },
    { [[\#/]], [[#@#]], [[/#\]] },
  },
  parts = { ["@"] = "x", ["#"] = "d" },
}

-- A piston pumping.
ART.piston = {
  frames = {
    { "[=]", [[ |]], [[ |]], [[ |]] },
    { "[=]", [[ |]], [[ |]] },
    { "[=]", [[ |]] },
  },
  parts = { ["="] = "x" },
}

-- A jet of steam.
ART.steam = {
  frames = { { [[ ~]], [[~ ~]] }, { [[~ ~]], [[ ~]] }, { [[ ~]], [[ ~ ~]] } },
}

-- A sword, point up.
ART.sword = {
  frames = {
    { [[ ▲]], [[ |]], [[-+-]], [[ |]] },
  },
  paint = { { [[ t]], [[ a]], [[dxd]], [[ d]] } },
}

-- A double-headed axe.
ART.axe = {
  frames = {
    { [[ _.|._]], [[(  |  )]], [[ `-|-']], [[   |]] },
  },
  paint = { { [[ tt tt]], [[t  d  t]], [[ tt tt]], [[   d]] } },
}

-- A war hammer.
ART.hammer = {
  frames = {
    { [=[ [###]]=], [=[ [###]]=], [[   ||]], [[   ||]] },
  },
  paint = { { [[ taaat]], [[ taaat]], [[   dd]], [[   dd]] } },
}

-- A spear, point up.
ART.spear = {
  frames = { { [[ ▲]], [[/|\]], [[ |]], [[ |]] } },
  paint = { { [[ t]], [[tat]], [[ d]], [[ d]] } },
}

-- A warglaive: two curved blades on one grip, spinning.
ART.glaive = {
  frames = {
    { [[\_     _/]],
      [[  \_ _/]],
      [=[   [=]]=] },
    { [[ _/   \_]],
      [=[/  [=]  \]=] },
  },
  parts = { ["="] = "x", ["["] = "d", ["]"] = "d", ["\\"] = "t", ["/"] = "t" },
}

-- A dagger in flight.
ART.dagger = {
  frames = { { [[--|===>]] } },
  paint = { { [[ddxtttt]] } },
}

-- A dagger, point up.
ART.dirk = {
  frames = { { [[ ▲]], [[ |]], [[-+-]], [[ ']] } },
  paint = { { [[ t]], [[ a]], [[dxd]], [[ d]] } },
}

-- A cross of light.
ART.cross = {
  frames = { { [[ |]], [[-+-]], [[ |]], [[ |]] }, { [[ :]], [[-+-]], [[ :]], [[ |]] } },
  parts = { ["+"] = "h" },
}

-- A star that flares.
ART.star = {
  frames = { { [[ .]], [[-☆-]], [[ ']] }, { [[ |]], [[-★-]], [[ |]] }, { [[\ /]], [[ ★]], [[/ \]] } },
  parts = { ["☆"] = "h", ["★"] = "h" },
}

---------------------------------------------------------------------------
-- Compile a figure with a palette: one cell per character position used by
-- any frame; per frame, which glyph it shows (0 = nothing).
---------------------------------------------------------------------------
local function compileFigure(def, palette)
  local frames = def.frames
  local f = { n = 0, col = {}, row = {}, frames = {}, any = {}, w = 0, h = 0,
              tone = {}, shim = {}, bright = {}, cramp = {}, flick = {} }
  local at = {}
  for _, rows in ipairs(frames) do
    if #rows > f.h then f.h = #rows end
    for r, line in ipairs(rows) do
      local cs = utf8chars(line)
      if #cs > f.w then f.w = #cs end
      for c, ch in ipairs(cs) do
        if ch ~= " " then
          local key = r * 100 + c
          if not at[key] then
            f.n = f.n + 1
            at[key] = f.n
            f.col[f.n], f.row[f.n] = c, r
          end
        end
      end
    end
  end
  assert(f.n <= 64, "figure has too many cells")
  local flickChars = {}
  if def.flick then for _, ch in ipairs(utf8chars(def.flick)) do flickChars[ch] = true end end
  -- fire on a figure flickers through fire glyphs
  f.flickSet = compileSet(def.flickSet or "(){}^'")
  for fi, rows in ipairs(frames) do
    local fr = {}
    for k = 1, f.n do fr[k] = 0 end
    for r, line in ipairs(rows) do
      for c, ch in ipairs(utf8chars(line)) do
        if ch ~= " " then
          local k = at[r * 100 + c]
          fr[k] = glyph(ch)
          if f.any[k] == nil then f.any[k] = fr[k] end
          if flickChars[ch] then f.flick[k] = true end
        end
      end
    end
    f.frames[fi] = fr
  end
  f.nf = #frames
  f.parts = {}
  for k = 1, f.n do
    local r, c = f.row[k], f.col[k]
    local part
    if def.paint then
      for fi = 1, #def.paint do
        local prow = def.paint[fi][r]
        if prow then
          local pc = utf8chars(prow)[c]
          if pc and pc ~= " " then part = pc break end
        end
      end
    end
    if not part and def.parts then
      for fi = 1, f.nf do
        local line = frames[fi][r]
        local ch = line and utf8chars(line)[c]
        if ch and def.parts[ch] then part = def.parts[ch] break end
      end
    end
    part = part or "a"
    f.parts[k] = part
    if part == "f" then f.flick[k] = true end
    local role = palette[part] or palette.a
    f.cramp[k] = role.ramp
    -- the part's own tone, darkening down the figure where asked
    local depthDown = (f.h > 1) and (r - 1) / (f.h - 1) or 0
    f.tone[k] = role.t + role.grad * depthDown
    f.shim[k] = role.shim
    f.bright[k] = role.bright
    if f.flick[k] == nil then f.flick[k] = false end
  end
  return f
end
Themes.compileFigure = compileFigure

local function compilePalette(p)
  local out = {}
  for part, spec in pairs(p) do
    out[part] = { ramp = compileRamp(spec.ramp), t = spec.t or 0.25, grad = spec.grad or 0,
                  shim = spec.shim or 0, bright = spec.bright or 1 }
  end
  assert(out.a, "a palette needs a body colour (a)")
  return out
end

---------------------------------------------------------------------------
-- Palettes: the colour of each part, per look. Ramps run bright to dark.
---------------------------------------------------------------------------
local P = {}
Themes.PALETTES = P

P.hellfire = {
  a = { ramp = { "ffe6c8", "e8a070", "c0502a", "7a1a0c", "2a0604" }, t = 0.1, grad = 0.55, shim = 0.08 },
  d = { ramp = { "c06040", "7a2a1a", "3a0c08" }, t = 0.2 },
  e = { ramp = { "fffbe0", "ffe14a", "ff9a1a" }, t = 0.1, shim = 0.15 },
  m = { ramp = { "fff4c0", "ffb02a", "ff5a10", "a01a08" }, t = 0.25, shim = 0.2 },
  t = { ramp = { "fff8e8", "e8d8b0", "a08a60" }, t = 0.05 },
  f = { ramp = { "fff6d0", "ffd24a", "ff7a1a", "d1220f", "4a0505" }, t = 0.35, shim = 0.25 },
  h = { ramp = { "ffffff", "fff2a0", "ffb030" }, t = 0.05, shim = 0.1 },
  x = { ramp = { "ff4a20", "a01008" }, t = 0.2 },
}
P.felfire = {
  a = { ramp = { "dcefd0", "9ab890", "4a6a48", "1a2a1a" }, t = 0.15, grad = 0.35 },
  d = { ramp = { "9a5aff", "5a2aa8", "24104a" }, t = 0.25 },
  e = { ramp = { "ffffff", "e6ff8a", "8aff2a" }, t = 0.1, shim = 0.15 },
  m = { ramp = { "f4ffd0", "aaff3a", "3cc81a", "0f4a0a" }, t = 0.25, shim = 0.2 },
  t = { ramp = { "f4fff0", "c8e0b8", "7a9a70" }, t = 0.05 },
  f = { ramp = { "f4ffe0", "b8ff4a", "4ae01a", "1a7a10", "062a06" }, t = 0.35, shim = 0.25 },
  h = { ramp = { "ffffff", "eaffb0", "9aff4a" }, t = 0.05 },
  x = { ramp = { "c07aff", "6a2ac0" }, t = 0.2 },
}
P.bone = {
  a = { ramp = { "f6efdc", "d8ccb0", "9a8e74", "4a4436" }, t = 0.15, grad = 0.3 },
  d = { ramp = { "8a8270", "5a5446", "2a2820" }, t = 0.3 },
  e = { ramp = { "e8fff4", "7dffc0", "1ab87a" }, t = 0.15, shim = 0.2 },
  m = { ramp = { "b8ffd8", "4ad89a", "107050" }, t = 0.3, shim = 0.2 },
  t = { ramp = { "fffdf2", "e8dcc0" }, t = 0.0 },
  f = { ramp = { "e0fff0", "6affc0", "1aa878", "08402e" }, t = 0.3, shim = 0.25 },
  h = { ramp = { "ffffff", "c8ffe8" }, t = 0.0 },
  x = { ramp = { "c8f0ff", "7ab8d8" }, t = 0.2 },
}
P.rime = {
  a = { ramp = { "f4fbff", "bfe6ff", "6aaee0", "1e4a80" }, t = 0.12, grad = 0.35 },
  d = { ramp = { "6aa0d0", "2a5a90", "0e2448" }, t = 0.25 },
  e = { ramp = { "ffffff", "c8f8ff", "5ae0ff" }, t = 0.05, shim = 0.2 },
  m = { ramp = { "e0faff", "7ad8ff", "2a7ac8" }, t = 0.25, shim = 0.15 },
  t = { ramp = { "ffffff", "e0f4ff" }, t = 0.0 },
  f = { ramp = { "ffffff", "c8f0ff", "6ac0f0", "2a60a8", "0a1a3a" }, t = 0.3, shim = 0.2 },
  h = { ramp = { "ffffff", "e8fcff" }, t = 0.0 },
  x = { ramp = { "9ae8ff", "3a90d0" }, t = 0.15, shim = 0.15 },
}
P.fang = {
  a = { ramp = { "f0cc8a", "c48a4a", "7a5028", "3a2614" }, t = 0.2, grad = 0.3 },
  d = { ramp = { "8a5a30", "4a2e18", "20140a" }, t = 0.25 },
  e = { ramp = { "fffbe0", "ffd84a", "e09a10" }, t = 0.05, shim = 0.15 },
  m = { ramp = { "ff8a6a", "c8302a", "6a1010" }, t = 0.2 },
  t = { ramp = { "ffffff", "f4ecd8", "c8b898" }, t = 0.0 },
  f = { ramp = { "ffe8c8", "ff7a4a", "c8201c", "4a0808" }, t = 0.2 },
  h = { ramp = { "ffffff", "ffe8b0" }, t = 0.0 },
  x = { ramp = { "e8302a", "8a1010" }, t = 0.1 },
}
P.brute = {
  a = { ramp = { "d8a070", "a06a40", "604024", "2a1c10" }, t = 0.2, grad = 0.3 },
  d = { ramp = { "7a5030", "40281a", "1c100a" }, t = 0.25 },
  e = { ramp = { "fff0c0", "ff8a3a", "c83a10" }, t = 0.1, shim = 0.15 },
  m = { ramp = { "ff7a5a", "b02a1a", "4a0a08" }, t = 0.25 },
  t = { ramp = { "fffdf0", "eadcb8", "b8a880" }, t = 0.0 },
  f = { ramp = { "f0dcc0", "b89a78", "6a5a48" }, t = 0.2 },
  h = { ramp = { "ffffff", "fff0d0" }, t = 0.0 },
  x = { ramp = { "ffb0a0", "e0402a", "801810" }, t = 0.2 },
}
P.venom = {
  a = { ramp = { "c8a0f0", "8a5ab8", "4a2a70", "1e1030" }, t = 0.25, grad = 0.25 },
  d = { ramp = { "6a3a9a", "3a1a5a", "160a26" }, t = 0.2 },
  e = { ramp = { "ffe0e0", "ff3a4a", "a00a1a" }, t = 0.1, shim = 0.2 },
  m = { ramp = { "e0ff8a", "8ae02a", "2a6a0a" }, t = 0.2 },
  t = { ramp = { "f8f4ff", "d0c8e8", "8a80a8" }, t = 0.0 },
  f = { ramp = { "f0ffb0", "b6ff3a", "5ab010", "1a4004" }, t = 0.2, shim = 0.15 },
  h = { ramp = { "ffffff", "f0ffd0" }, t = 0.0 },
  x = { ramp = { "e8ffa0", "a8f02a", "4a9a10" }, t = 0.1, shim = 0.2 },
}
P.gale = {
  a = { ramp = { "e8eef8", "b0bcd4", "6a7898", "2a3248" }, t = 0.2, grad = 0.25 },
  d = { ramp = { "8090b0", "4a5470", "1e2434" }, t = 0.2 },
  e = { ramp = { "fff8d0", "ffcc33", "d08a10" }, t = 0.05, shim = 0.15 },
  m = { ramp = { "ffd8a0", "d08a40" }, t = 0.2 },
  t = { ramp = { "fff4d8", "e0c890" }, t = 0.1 },
  f = { ramp = { "f4fbff", "c0e0f8", "7ab0e0", "2a5a90" }, t = 0.2 },
  h = { ramp = { "ffffff", "e8f6ff" }, t = 0.0 },
  x = { ramp = { "a8d8ff", "4a8ac8" }, t = 0.1 },
}
P.tide = {
  a = { ramp = { "ffb08a", "ff6a3a", "c03a20", "5a1a10" }, t = 0.2, grad = 0.2 },
  d = { ramp = { "6ab0a0", "2a6a60", "0a2a2a" }, t = 0.2 },
  e = { ramp = { "ffffff", "fff0a0", "e0c040" }, t = 0.05, shim = 0.1 },
  m = { ramp = { "ffd0c0", "e07060" }, t = 0.2 },
  t = { ramp = { "ffe0d0", "ff8a5a", "c84a2a" }, t = 0.1 },
  f = { ramp = { "e8ffff", "8ae8ff", "2aa8d8", "0a3a6a" }, t = 0.2 },
  h = { ramp = { "ffffff", "d8fbff" }, t = 0.0 },
  x = { ramp = { "8ae8ff", "2a8ab8" }, t = 0.1 },
}
P.marsh = {
  a = { ramp = { "c8e08a", "8ab048", "4a7028", "1e3010" }, t = 0.2, grad = 0.25 },
  d = { ramp = { "6a8a3a", "3a5020", "18200a" }, t = 0.2 },
  e = { ramp = { "fffbd0", "ffe24a", "c8a010" }, t = 0.05, shim = 0.15 },
  m = { ramp = { "ff8a6a", "a83020" }, t = 0.2 },
  t = { ramp = { "ffffff", "f0ecd8", "c8c0a0" }, t = 0.0 },
  f = { ramp = { "e8ffff", "8ae8ff", "2aa8d8", "0a3a6a" }, t = 0.2 },
  h = { ramp = { "ffffff", "d8fbff" }, t = 0.0 },
  x = { ramp = { "8ae8ff", "2a8ab8" }, t = 0.1 },
}
P.wild = {
  a = { ramp = { "c8c0a0", "8a8468", "4a4836", "1e1e16" }, t = 0.25, grad = 0.25 },
  d = { ramp = { "6a6a50", "3a3a2a", "16160e" }, t = 0.3 },
  e = { ramp = { "fffbd0", "ffe24a", "e0a010" }, t = 0.05, shim = 0.2 },
  m = { ramp = { "ff9a6a", "b0402a" }, t = 0.2 },
  t = { ramp = { "ffffff", "f0e8d0" }, t = 0.0 },
  f = { ramp = { "e8f0c0", "a8c070", "5a7038" }, t = 0.2 },
  h = { ramp = { "ffffff", "fff8d8" }, t = 0.0 },
  x = { ramp = { "b0e070", "5a8a30" }, t = 0.1 },
}
P.mote = {
  a = { ramp = { "fff8c8", "ffd8f0", "c8b8f0", "6a6a9a" }, t = 0.15, grad = 0.4 },
  d = { ramp = { "e8d0ff", "a890d8" }, t = 0.2 },
  e = { ramp = { "ffffff", "fff4b0" }, t = 0.05 },
  m = { ramp = { "ffd0e8", "e090c0" }, t = 0.2 },
  t = { ramp = { "ffffff", "fff0f8" }, t = 0.05 },
  f = { ramp = { "fffde0", "fff0a0", "e8c870", "8a7040" }, t = 0.2, shim = 0.2 },
  h = { ramp = { "ffffff", "fffbe8" }, t = 0.0 },
  x = { ramp = { "b8f0ff", "6ac0e8" }, t = 0.1 },
}
P.tempest = {
  a = { ramp = { "eef2f8", "b8c4d8", "7a8aa8", "343c54" }, t = 0.2, grad = 0.3 },
  d = { ramp = { "8a96b0", "4a5470", "1a2030" }, t = 0.25 },
  e = { ramp = { "ffffff", "d8f0ff", "8ac8ff" }, t = 0.05, shim = 0.2 },
  m = { ramp = { "e8f4ff", "a8c8f0" }, t = 0.2 },
  t = { ramp = { "ffffff", "e0f0ff" }, t = 0.0 },
  f = { ramp = { "ffffff", "d8eeff", "9ac8ff", "6a6aff", "2a206a" }, t = 0.15, shim = 0.3 },
  h = { ramp = { "ffffff", "e8f8ff", "b8d8ff" }, t = 0.0, shim = 0.3 },
  x = { ramp = { "c8b8ff", "7a6ae0" }, t = 0.1 },
}
P.monolith = {
  a = { ramp = { "d8cfbc", "aca290", "766e60", "3a3630" }, t = 0.2, grad = 0.3 },
  d = { ramp = { "8a8270", "565046", "26241e" }, t = 0.25 },
  e = { ramp = { "e8fff8", "7affd8", "1ab89a" }, t = 0.05, shim = 0.2 },
  m = { ramp = { "b8f0e0", "4ac8a8" }, t = 0.2 },
  t = { ramp = { "f4efe4", "d0c8b8" }, t = 0.05 },
  f = { ramp = { "e8e0d0", "b0a690", "786e5c" }, t = 0.2 },
  h = { ramp = { "ffffff", "d8fff0" }, t = 0.0 },
  x = { ramp = { "e8fff8", "7affd8", "1ab89a" }, t = 0.05, shim = 0.3 },
}
P.wyrmfire = {
  a = { ramp = { "ffd08a", "ff9a3a", "c8501a", "5a1a08" }, t = 0.2, grad = 0.3 },
  d = { ramp = { "c8401a", "7a1a08", "300804" }, t = 0.15 },
  e = { ramp = { "ffffff", "fff06a", "ffb010" }, t = 0.05, shim = 0.15 },
  m = { ramp = { "fff8d0", "ffb020", "ff4a10", "7a1a0a" }, t = 0.2, shim = 0.2 },
  t = { ramp = { "fffbe8", "ffe0a0", "c8a060" }, t = 0.0 },
  f = { ramp = { "fff8d0", "ffd040", "ff7a10", "c81a0a", "400604" }, t = 0.25, shim = 0.3 },
  h = { ramp = { "ffffff", "fff8c0" }, t = 0.0 },
  x = { ramp = { "ffe080", "e09020" }, t = 0.1 },
}
P.circuit = {
  a = { ramp = { "e0e8f0", "a8b8c8", "6a7a8a", "2a323c" }, t = 0.2, grad = 0.2 },
  d = { ramp = { "ffcf7a", "c8903a", "7a5418", "302008" }, t = 0.2 },
  e = { ramp = { "ffffff", "bff8ff", "3ae0ff" }, t = 0.05, shim = 0.2 },
  m = { ramp = { "d0fff4", "3affd0", "0a8a70" }, t = 0.2 },
  t = { ramp = { "ffffff", "e8f0f8" }, t = 0.0 },
  f = { ramp = { "f4f8fa", "c8d4dc", "8a98a4", "4a5460" }, t = 0.2 },
  h = { ramp = { "ffffff", "d8fbff" }, t = 0.0 },
  x = { ramp = { "e8fff8", "3affd0", "0a8a70" }, t = 0.05, shim = 0.25 },
}
P.warband = {
  a = { ramp = { "f4f8ff", "c0ccd8", "7a8a9a", "343c46" }, t = 0.15, grad = 0.3 },
  d = { ramp = { "d8a85a", "9a6a2a", "4a3010" }, t = 0.2 },
  e = { ramp = { "fff0c0", "ff9a3a", "c83a10" }, t = 0.1, shim = 0.15 },
  m = { ramp = { "ff7a5a", "a8201a" }, t = 0.2 },
  t = { ramp = { "ffffff", "e8f0ff", "aab8c8" }, t = 0.0 },
  f = { ramp = { "ffe8c0", "ff9a3a", "d8401a", "601008" }, t = 0.25, shim = 0.2 },
  h = { ramp = { "ffffff", "fff8e0" }, t = 0.0 },
  x = { ramp = { "ff6a4a", "c01a1a", "600808" }, t = 0.1 },
}
P.void = {
  a = { ramp = { "d8b8ff", "a87aff", "6a3ac8", "2a0e5a" }, t = 0.2, grad = 0.35 },
  d = { ramp = { "7a4ad0", "40208a", "180838" }, t = 0.2 },
  e = { ramp = { "fffff0", "f0ff7a", "c8d020" }, t = 0.05, shim = 0.2 },
  m = { ramp = { "ffb8f0", "ff6ad0", "a01a8a" }, t = 0.2 },
  t = { ramp = { "fff0ff", "e8c8ff" }, t = 0.05 },
  f = { ramp = { "f0e0ff", "c09aff", "7a4ae0", "2a0a6a" }, t = 0.2, shim = 0.2 },
  h = { ramp = { "ffffff", "f8f0ff" }, t = 0.0 },
  x = { ramp = { "ffb8f0", "ff6ad0", "a01a8a" }, t = 0.1, shim = 0.15 },
}
P.sigil = {
  a = { ramp = { "e0b880", "b07a48", "6a4424", "2a1a0c" }, t = 0.2, grad = 0.3 },
  d = { ramp = { "8a5a30", "4a2e14", "1e1206" }, t = 0.25 },
  e = { ramp = { "f0fff8", "7affe0", "1ab8a0" }, t = 0.05, shim = 0.2 },
  m = { ramp = { "fff0c0", "ffc040" }, t = 0.2 },
  t = { ramp = { "fff8e0", "e8d0a0" }, t = 0.0 },
  f = { ramp = { "fff4d0", "ffd070", "e09020", "6a3a08" }, t = 0.2, shim = 0.2 },
  h = { ramp = { "ffffff", "fff8d8" }, t = 0.0 },
  x = { ramp = { "fff4d0", "ffd070", "e09020" }, t = 0.05, shim = 0.25 },
}
P.radiant = {
  a = { ramp = { "ffffff", "fff4c8", "ffd870", "b08420" }, t = 0.1, grad = 0.35 },
  d = { ramp = { "ffe8a0", "e0b040", "8a6010" }, t = 0.2 },
  e = { ramp = { "ffffff", "e8f8ff" }, t = 0.0, shim = 0.1 },
  m = { ramp = { "fff8e0", "ffe090" }, t = 0.2 },
  t = { ramp = { "ffffff", "fffbe8" }, t = 0.0 },
  f = { ramp = { "ffffff", "fff6c8", "ffd860", "d8a020", "6a4a08" }, t = 0.2, shim = 0.2 },
  h = { ramp = { "ffffff", "fffbe0" }, t = 0.0, shim = 0.1 },
  x = { ramp = { "fff8d0", "ffcf40" }, t = 0.05 },
}
P.shade = {
  a = { ramp = { "f0ecff", "c0b0e8", "7a68a8", "302448" }, t = 0.15, grad = 0.25 },
  d = { ramp = { "6a5a8a", "3a2e54", "140e20" }, t = 0.25 },
  e = { ramp = { "ffe0e8", "ff3a6a", "a00a2a" }, t = 0.05, shim = 0.2 },
  m = { ramp = { "e0ff9a", "9aff4a", "3a8a10" }, t = 0.2 },
  t = { ramp = { "ffffff", "e8f0ff", "a8b8d0" }, t = 0.0 },
  f = { ramp = { "e0d8f0", "a898c8", "6a5a8a", "2a2040" }, t = 0.2, shim = 0.15 },
  h = { ramp = { "ffffff", "f0e8ff" }, t = 0.0 },
  x = { ramp = { "d8ff9a", "9aff4a", "3a8a10" }, t = 0.1 },
}
P.arcane = {
  a = { ramp = { "f8e8ff", "e0b0ff", "a86af0", "4a2aa8" }, t = 0.15, grad = 0.35 },
  d = { ramp = { "8a5ae0", "4a2a9a", "1e1048" }, t = 0.2 },
  e = { ramp = { "ffffff", "c8f0ff", "6ac8ff" }, t = 0.05, shim = 0.2 },
  m = { ramp = { "ffd0f4", "ff8ae8" }, t = 0.2 },
  t = { ramp = { "ffffff", "f4e8ff" }, t = 0.0 },
  f = { ramp = { "ffffff", "f0c8ff", "c07aff", "6a3ad0", "1e0e48" }, t = 0.2, shim = 0.25 },
  h = { ramp = { "ffffff", "e8f8ff" }, t = 0.0, shim = 0.1 },
  x = { ramp = { "ffd0f4", "ff8ae8", "c03ab0" }, t = 0.05, shim = 0.2 },
}
P.bloom = {
  a = { ramp = { "d8f08a", "9ac84a", "5a8a2a", "1e3410" }, t = 0.2, grad = 0.3 },
  d = { ramp = { "8ab04a", "4a6a20", "1a280a" }, t = 0.3 },
  e = { ramp = { "fffbd0", "ffd84a", "d09a10" }, t = 0.05, shim = 0.15 },
  m = { ramp = { "ffd0e8", "ff8ac8" }, t = 0.2 },
  t = { ramp = { "fff8e0", "e8d8a8" }, t = 0.05 },
  f = { ramp = { "f0ffd0", "b8f06a", "5ab02a", "1a4a0a" }, t = 0.2, shim = 0.15 },
  h = { ramp = { "ffffff", "fff4a0", "ffd84a" }, t = 0.1 },
  x = { ramp = { "ffe8f4", "ff8ac8", "d84a9a" }, t = 0.1, shim = 0.15 },
}
P.jade = {
  a = { ramp = { "e8fff4", "9affd0", "3ac88a", "0e4a30" }, t = 0.15, grad = 0.35 },
  d = { ramp = { "4aa880", "1e6a48", "0a2a1c" }, t = 0.25 },
  e = { ramp = { "ffffff", "fff0b0", "ffd860" }, t = 0.05 },
  m = { ramp = { "fff0c0", "ffd86a" }, t = 0.2 },
  t = { ramp = { "ffffff", "f0fff8" }, t = 0.0 },
  f = { ramp = { "f0fff8", "8affc8", "2ab880", "0a4a30" }, t = 0.2, shim = 0.2 },
  h = { ramp = { "ffffff", "f8fff4" }, t = 0.0 },
  x = { ramp = { "fff4c8", "ffd86a", "c89a20" }, t = 0.05, shim = 0.15 },
}
P.steel = {
  a = { ramp = { "ffffff", "d0dae8", "8a9ab0", "3a4458" }, t = 0.15, grad = 0.3 },
  d = { ramp = { "c89a4a", "8a6020", "3a2808" }, t = 0.2 },
  e = { ramp = { "fff0d0", "ffb04a" }, t = 0.1 },
  m = { ramp = { "ff7a5a", "a8201a" }, t = 0.2 },
  t = { ramp = { "ffffff", "eef4ff", "b0c0d8" }, t = 0.0 },
  f = { ramp = { "fff0e0", "ffb07a", "e0502a", "601808" }, t = 0.2, shim = 0.2 },
  h = { ramp = { "ffffff", "f8fbff" }, t = 0.0 },
  x = { ramp = { "ff6a4a", "c01a1a", "600808" }, t = 0.1 },
}

-- Call-out palettes, the same on every look so a call reads the same on
-- any mob: rage (a mob on you), blade (the kick and the break), dread (a
-- nemesis).
P.rage = {
  a = { ramp = { "ffffff", "ffc8b8", "ff4a30", "b0100a", "3a0202" }, t = 0.1, grad = 0.5, shim = 0.12 },
  d = { ramp = { "ff6a4a", "a0100a", "3a0202" }, t = 0.2 },
  e = { ramp = { "ffffff", "ffe0d0", "ff6a4a" }, t = 0.05, shim = 0.2 },
  m = { ramp = { "fff0e0", "ff7a4a", "d0200a" }, t = 0.2 },
  t = { ramp = { "ffffff", "fff0ea", "ffa890" }, t = 0.0 },
  f = { ramp = { "ffd8c8", "ff5a3a", "c0100a", "4a0202" }, t = 0.3, shim = 0.25 },
  h = { ramp = { "ffffff", "fff4f0" }, t = 0.0 },
  x = { ramp = { "ff3a2a", "8a0606" }, t = 0.2 },
}
P.blade = {
  a = { ramp = { "ffffff", "e8f4ff", "a8c8e8", "4a6a90" }, t = 0.1, grad = 0.35 },
  d = { ramp = { "8aa0c0", "4a5a78", "1a2030" }, t = 0.2 },
  e = { ramp = { "ffffff", "d8f0ff" }, t = 0.05 },
  m = { ramp = { "ffffff", "b8e0ff", "5aa0e0" }, t = 0.2 },
  t = { ramp = { "ffffff", "ffffff", "d8ecff" }, t = 0.0 },
  f = { ramp = { "ffffff", "c8e8ff", "6aa8e8", "1a3a6a" }, t = 0.2, shim = 0.2 },
  h = { ramp = { "ffffff", "ffffff" }, t = 0.0 },
  x = { ramp = { "ffffff", "8ac8ff" }, t = 0.1 },
}
P.dread = {
  a = { ramp = { "ffd8e0", "d0405a", "8a0a2a", "3a0412", "120006" }, t = 0.15, grad = 0.6, shim = 0.1 },
  d = { ramp = { "8a0a2a", "3a0412", "120006" }, t = 0.2 },
  e = { ramp = { "ffffff", "ff8aa0", "d0103a" }, t = 0.05, shim = 0.2 },
  m = { ramp = { "ffc0d0", "d0204a", "600418" }, t = 0.2 },
  t = { ramp = { "ffffff", "ffd8e0", "ff6a8a" }, t = 0.0 },
  f = { ramp = { "ffb0c0", "d0103a", "6a0418", "200008" }, t = 0.3, shim = 0.2 },
  h = { ramp = { "ffffff", "ffe8ee" }, t = 0.0 },
  x = { ramp = { "ff2a5a", "8a0020" }, t = 0.2 },
}

-- 0.74: beasts by family, and totems
P.boar = {
  a = { ramp = { "f4e2c0", "d8b880", "a07a40", "4a3418" }, t = 0.15, grad = 0.35 },
  d = { ramp = { "c0582a", "7a2a10", "300e06" }, t = 0.2 },
  e = { ramp = { "fff4c0", "ffb040", "d0501a" }, t = 0.05, shim = 0.15 },
  m = { ramp = { "ff9a5a", "c8401a", "5a1408" }, t = 0.2 },
  t = { ramp = { "ffffff", "fff4dc", "e0cc9a" }, t = 0.0 },
  f = { ramp = { "f8d8a8", "d08a48", "8a4a20", "3a1a08" }, t = 0.2 },
  h = { ramp = { "ffffff", "fff0c8" }, t = 0.0 },
  x = { ramp = { "ff6a2a", "a02a0a" }, t = 0.1 },
}
P.cat = {
  a = { ramp = { "e8e0ff", "b0a0f0", "6a50c8", "24185a" }, t = 0.15, grad = 0.3 },
  d = { ramp = { "6a4ac0", "34207a", "120a30" }, t = 0.2 },
  e = { ramp = { "ffffff", "b8fff4", "3ae0d0" }, t = 0.05, shim = 0.2 },
  m = { ramp = { "c8f8ff", "5ad0e8" }, t = 0.2 },
  t = { ramp = { "ffffff", "d8fff8", "7ae8e0" }, t = 0.0, shim = 0.15 },
  f = { ramp = { "d8d0ff", "8a70e0", "40289a", "140a40" }, t = 0.25 },
  h = { ramp = { "ffffff", "c8fff8" }, t = 0.0 },
  x = { ramp = { "7af0e8", "1a9ab0" }, t = 0.1 },
}
P.hyena = {
  a = { ramp = { "f8e0a0", "e0b058", "a87428", "4a300c" }, t = 0.2, grad = 0.3 },
  d = { ramp = { "6a4418", "3a240a", "180e04" }, t = 0.25 },
  e = { ramp = { "fffbd0", "ffd84a", "d09010" }, t = 0.05, shim = 0.15 },
  m = { ramp = { "e8c070", "a87428" }, t = 0.2 },
  t = { ramp = { "ffffff", "fff8e8", "e8d8b0" }, t = 0.0 },
  f = { ramp = { "f8e8b8", "d8b070", "8a6430", "3a2810" }, t = 0.2 },
  h = { ramp = { "ffffff", "fff4d0" }, t = 0.0 },
  x = { ramp = { "5a3a14", "2a1806" }, t = 0.1 },
}
P.crab = {
  a = { ramp = { "ffd0b0", "ff8050", "d8401e", "6a1408" }, t = 0.15, grad = 0.35 },
  d = { ramp = { "c03018", "70140a", "2a0604" }, t = 0.2 },
  e = { ramp = { "ffffff", "d8fff8", "7ae8e0" }, t = 0.05, shim = 0.15 },
  m = { ramp = { "ffb090", "e05a3a" }, t = 0.2 },
  t = { ramp = { "ffffff", "fff0e0", "ffc8a8" }, t = 0.0 },
  f = { ramp = { "f0ffff", "a8f0f0", "40b8c8", "0a4050" }, t = 0.2 },
  h = { ramp = { "ffffff", "fff4e8" }, t = 0.0 },
  x = { ramp = { "c8fff8", "4ad8d0" }, t = 0.1 },
}
P.tallstrider = {
  a = { ramp = { "f4d8f0", "d0a0d0", "8a5a98", "3a2048" }, t = 0.2, grad = 0.3 },
  d = { ramp = { "8a5a90", "4a2a58", "1c0e24" }, t = 0.2 },
  e = { ramp = { "fffbe0", "ffe08a", "e0a040" }, t = 0.05, shim = 0.15 },
  m = { ramp = { "ffd8a0", "e09a50" }, t = 0.2 },
  t = { ramp = { "fffbe8", "f0d8a0", "c8a060" }, t = 0.0 },
  f = { ramp = { "fff0d0", "f0c890", "c08a50", "5a3a18" }, t = 0.2 },
  h = { ramp = { "ffffff", "fff0d8" }, t = 0.0 },
  x = { ramp = { "ffc870", "d08a20" }, t = 0.1 },
}
P.birdofprey = {
  a = { ramp = { "f0e8dc", "c8b498", "8a6e50", "3a2c1e" }, t = 0.2, grad = 0.35 },
  d = { ramp = { "7a5c40", "44321e", "1a120a" }, t = 0.2 },
  e = { ramp = { "fffbe0", "ffd040", "e08a10" }, t = 0.05, shim = 0.15 },
  m = { ramp = { "ffe090", "e0a030" }, t = 0.2 },
  t = { ramp = { "ffffff", "fff0b0", "ffc030" }, t = 0.0, shim = 0.1 },
  f = { ramp = { "f4f6ff", "c0c8e0", "7a84a8", "2a3048" }, t = 0.2 },
  h = { ramp = { "ffffff", "fff4c0" }, t = 0.0 },
  x = { ramp = { "ffc030", "c07a08" }, t = 0.1 },
}
P.raptor = {
  a = { ramp = { "d8ffb0", "8ae050", "3a9a28", "10400c" }, t = 0.2, grad = 0.3 },
  d = { ramp = { "2a7a28", "124010", "061a06" }, t = 0.2 },
  e = { ramp = { "ffffff", "fff0a0", "ffc030" }, t = 0.05, shim = 0.15 },
  m = { ramp = { "ff8a6a", "d82a20" }, t = 0.2 },
  t = { ramp = { "ffffff", "fff0e8", "f0c8b0" }, t = 0.0 },
  f = { ramp = { "e8ffd0", "a0e070", "4a9a30", "143a0c" }, t = 0.2 },
  h = { ramp = { "ffffff", "ffe0d8" }, t = 0.0 },
  x = { ramp = { "ff4a30", "b01010" }, t = 0.1, shim = 0.15 },
}
P.scorpid = {
  a = { ramp = { "fff0b0", "f0c050", "b07a18", "4a2e06" }, t = 0.15, grad = 0.35 },
  d = { ramp = { "a86810", "5a3406", "241402" }, t = 0.2 },
  e = { ramp = { "ffffff", "ffb0a0", "ff3a2a" }, t = 0.05, shim = 0.2 },
  m = { ramp = { "ff6a4a", "b0180c" }, t = 0.2 },
  t = { ramp = { "ffffff", "fff4d0", "f0d080" }, t = 0.0 },
  f = { ramp = { "fff4c8", "e8c070", "a87a30", "4a320c" }, t = 0.2 },
  h = { ramp = { "ffffff", "fff8d8" }, t = 0.0 },
  x = { ramp = { "ff5a3a", "c0100a", "500404" }, t = 0.1, shim = 0.2 },
}
P.carrion = {
  a = { ramp = { "d8c8d8", "9a7a98", "5a3a5a", "221424" }, t = 0.2, grad = 0.35 },
  d = { ramp = { "4a2c4a", "26142a", "0c060e" }, t = 0.2 },
  e = { ramp = { "fff4e8", "f0c8a0", "c07a50" }, t = 0.05, shim = 0.1 },
  m = { ramp = { "e05a5a", "8a1a20" }, t = 0.2 },
  t = { ramp = { "fffcf4", "ece0cc", "b8a888" }, t = 0.0 },
  f = { ramp = { "e8dce0", "a890a0", "5a4458", "201420" }, t = 0.2 },
  h = { ramp = { "ffffff", "f4e8f0" }, t = 0.0 },
  x = { ramp = { "e0303a", "800a14" }, t = 0.1 },
}
P.windserpent = {
  a = { ramp = { "d0fff0", "5ae8c8", "1a9a90", "06403c" }, t = 0.2, grad = 0.35 },
  d = { ramp = { "1a8a80", "0a4a48", "021a1a" }, t = 0.2 },
  e = { ramp = { "ffffff", "fff8a0", "ffe02a" }, t = 0.05, shim = 0.3 },
  m = { ramp = { "fff8b0", "ffd82a" }, t = 0.2 },
  t = { ramp = { "ffffff", "fffcc0", "ffe84a" }, t = 0.0, shim = 0.2 },
  f = { ramp = { "e8fff8", "8af0d8", "2ab0a0", "0a4040" }, t = 0.2 },
  h = { ramp = { "ffffff", "fffbd0" }, t = 0.0 },
  x = { ramp = { "fff06a", "e0b010" }, t = 0.1, shim = 0.3 },
}
P.corehound = {
  a = { ramp = { "fff4c0", "ffc040", "f06010", "6a1404" }, t = 0.15, grad = 0.4, shim = 0.15 },
  d = { ramp = { "5a2418", "2e100a", "100404" }, t = 0.2 },
  e = { ramp = { "ffffff", "fff06a", "ff9a10" }, t = 0.05, shim = 0.25 },
  m = { ramp = { "fff8c8", "ffb020", "ff5008", "8a1004" }, t = 0.25, shim = 0.25 },
  t = { ramp = { "ffffff", "fff8c0", "ffd040" }, t = 0.0, shim = 0.2 },
  f = { ramp = { "fff8d0", "ffc030", "ff6008", "b01804", "3a0602" }, t = 0.35, shim = 0.3 },
  h = { ramp = { "ffffff", "fffbd0" }, t = 0.0 },
  x = { ramp = { "ff7a10", "a02004" }, t = 0.1, shim = 0.3 },
}
P.turtle = {
  a = { ramp = { "e0f0b8", "a8c070", "607a38", "223010" }, t = 0.2, grad = 0.35 },
  d = { ramp = { "5a6a30", "303a16", "121608" }, t = 0.2 },
  e = { ramp = { "ffffff", "c8fff0", "5ae0c8" }, t = 0.05, shim = 0.15 },
  m = { ramp = { "b8f0e0", "4ac0a8" }, t = 0.2 },
  t = { ramp = { "fffff0", "e8f0c8", "b8c890" }, t = 0.0 },
  f = { ramp = { "e8fff8", "8ae8d8", "2aa8a0", "0a3a3a" }, t = 0.2 },
  h = { ramp = { "ffffff", "e8ffd0" }, t = 0.0 },
  x = { ramp = { "8af0d8", "2aa890" }, t = 0.1 },
}
P.gorilla = {
  a = { ramp = { "f0ece4", "b4aea4", "625c54", "1e1c18" }, t = 0.2, grad = 0.35 },
  d = { ramp = { "4e4840", "2a2622", "0e0c0a" }, t = 0.2 },
  e = { ramp = { "fffbe0", "ffd84a", "e09a10" }, t = 0.05, shim = 0.15 },
  m = { ramp = { "ff8a5a", "c8301a" }, t = 0.2 },
  t = { ramp = { "ffffff", "f4f0e0", "c8c0a8" }, t = 0.0 },
  f = { ramp = { "ffe0a8", "e09a48", "8a4a18", "2a1408" }, t = 0.2 },
  h = { ramp = { "ffffff", "fff0d0" }, t = 0.0 },
  x = { ramp = { "ff6a3a", "c02a10" }, t = 0.1, shim = 0.15 },
}
P.idol = {
  a = { ramp = { "d8e4de", "8aa098", "46584f", "141c1a" }, t = 0.2, grad = 0.35 },
  d = { ramp = { "3e4c46", "222c28", "0c1210" }, t = 0.2 },
  e = { ramp = { "ffffff", "c8fff0", "40f0c0" }, t = 0.05, shim = 0.25 },
  m = { ramp = { "c8fff0", "40e0b8", "0a7a60" }, t = 0.2, shim = 0.2 },
  t = { ramp = { "ffffff", "d8fff4", "7af8d8" }, t = 0.0 },
  f = { ramp = { "e8fff8", "7af8d8", "1ab89a", "0a4a3a" }, t = 0.3, shim = 0.25 },
  h = { ramp = { "ffffff", "d8fff4" }, t = 0.0, shim = 0.3 },
  x = { ramp = { "7affd8", "1ab89a" }, t = 0.05, shim = 0.3 },
}

-- Stage C palettes
P.imp = {
  a = { ramp = { "fff0b0", "ffc23a", "e0700a", "6a2004" }, t = 0.12, grad = 0.4, shim = 0.08 },
  d = { ramp = { "c0500a", "6a1a04", "200602" }, t = 0.2 },
  e = { ramp = { "ffffff", "fff4c0", "ffd060" }, t = 0.05, shim = 0.20 },
  m = { ramp = { "ffd040", "ff7a10", "8a2204" }, t = 0.2, shim = 0.20 },
  t = { ramp = { "ffffff", "fff4c0", "ffd060" }, t = 0.0 },
  f = { ramp = { "fff8d0", "ffd040", "ff7a10", "8a2204" }, t = 0.25, shim = 0.20 },
  h = { ramp = { "ffffff", "fff8d0" }, t = 0.0, shim = 0.20 },
  x = { ramp = { "ff7a1a", "a02a04" }, t = 0.05, shim = 0.20 },
}
P.voidwalker = {
  a = { ramp = { "d8ccff", "9a7ae8", "4e2ea8", "180a40" }, t = 0.12, grad = 0.4, shim = 0.06 },
  d = { ramp = { "3a1a70", "1a0a34", "08020e" }, t = 0.2 },
  e = { ramp = { "ffffff", "d8e8ff", "9ac0ff" }, t = 0.05, shim = 0.15 },
  m = { ramp = { "9a7aff", "4a2aa0", "1a0a40" }, t = 0.2, shim = 0.15 },
  t = { ramp = { "ffffff", "d8e8ff", "9ac0ff" }, t = 0.0 },
  f = { ramp = { "e0d8ff", "9a7aff", "4a2aa0", "1a0a40" }, t = 0.25, shim = 0.15 },
  h = { ramp = { "ffffff", "e0f0ff" }, t = 0.0, shim = 0.15 },
  x = { ramp = { "7af0ff", "2a8ac0" }, t = 0.05, shim = 0.15 },
}
P.succubus = {
  a = { ramp = { "ffd8f4", "ff80d8", "c8209e", "4a0838" }, t = 0.12, grad = 0.4, shim = 0.06 },
  d = { ramp = { "7a1058", "3a0428", "140010" }, t = 0.2 },
  e = { ramp = { "ffffff", "fff0fa", "ffb0e8" }, t = 0.05, shim = 0.15 },
  m = { ramp = { "ff8ad8", "d02a9a", "4a0838" }, t = 0.2, shim = 0.15 },
  t = { ramp = { "ffffff", "fff0fa", "ffb0e8" }, t = 0.0 },
  f = { ramp = { "ffe0f4", "ff8ad8", "d02a9a", "4a0838" }, t = 0.25, shim = 0.15 },
  h = { ramp = { "ffffff", "fff0fa" }, t = 0.0, shim = 0.15 },
  x = { ramp = { "ff3a8a", "9a0a40" }, t = 0.05, shim = 0.15 },
}
P.doomguard = {
  a = { ramp = { "e8e0d8", "a8988a", "5a4a40", "201814" }, t = 0.12, grad = 0.4, shim = 0.08 },
  d = { ramp = { "2a1a14", "140c08", "060402" }, t = 0.2 },
  e = { ramp = { "ffffff", "f4ffe0", "c8ff6a" }, t = 0.05, shim = 0.20 },
  m = { ramp = { "c8ff4a", "5ae01a", "1a6a0a" }, t = 0.2, shim = 0.20 },
  t = { ramp = { "ffffff", "f4ffe0", "c8ff6a" }, t = 0.0 },
  f = { ramp = { "f4ffe0", "c8ff4a", "5ae01a", "1a6a0a" }, t = 0.25, shim = 0.20 },
  h = { ramp = { "ffffff", "f4ffe0" }, t = 0.0, shim = 0.20 },
  x = { ramp = { "8aff3a", "2a9a10" }, t = 0.05, shim = 0.20 },
}
P.zealot = {
  a = { ramp = { "fffbe8", "ffe48a", "d8a830", "5a3a08" }, t = 0.12, grad = 0.4, shim = 0.10 },
  d = { ramp = { "8a6010", "4a3004", "1a1002" }, t = 0.2 },
  e = { ramp = { "ffffff", "fffff0", "fff0b0" }, t = 0.05, shim = 0.25 },
  m = { ramp = { "fff4c0", "ffd060", "a06a10" }, t = 0.2, shim = 0.25 },
  t = { ramp = { "ffffff", "fffff0", "fff0b0" }, t = 0.0 },
  f = { ramp = { "ffffff", "fff4c0", "ffd060", "a06a10" }, t = 0.25, shim = 0.25 },
  h = { ramp = { "ffffff", "fffbe0" }, t = 0.0, shim = 0.25 },
  x = { ramp = { "ffffff", "ffe070" }, t = 0.05, shim = 0.25 },
}
P.cutthroat = {
  a = { ramp = { "e8f0f0", "a0b0b0", "4e5c5c", "141c1c" }, t = 0.12, grad = 0.4, shim = 0.04 },
  d = { ramp = { "2a3434", "141c1c", "060a0a" }, t = 0.2 },
  e = { ramp = { "ffffff", "f4ffe0", "c8ff6a" }, t = 0.05, shim = 0.10 },
  m = { ramp = { "c8ff6a", "6ac02a", "1a4a0a" }, t = 0.2, shim = 0.10 },
  t = { ramp = { "ffffff", "f4ffe0", "c8ff6a" }, t = 0.0 },
  f = { ramp = { "f0ffe0", "c8ff6a", "6ac02a", "1a4a0a" }, t = 0.25, shim = 0.10 },
  h = { ramp = { "ffffff", "f0fff0" }, t = 0.0, shim = 0.10 },
  x = { ramp = { "9aff3a", "3a9a10" }, t = 0.05, shim = 0.10 },
}
P.conjurer = {
  a = { ramp = { "eef8ff", "a8d0ff", "4a7ad0", "10204a" }, t = 0.12, grad = 0.4, shim = 0.10 },
  d = { ramp = { "2a3a6a", "121c3a", "060a18" }, t = 0.2 },
  e = { ramp = { "ffffff", "f0faff", "c8e8ff" }, t = 0.05, shim = 0.25 },
  m = { ramp = { "d0f4ff", "7ac8ff", "2a6ad0" }, t = 0.2, shim = 0.25 },
  t = { ramp = { "ffffff", "f0faff", "c8e8ff" }, t = 0.0 },
  f = { ramp = { "ffffff", "d0f4ff", "7ac8ff", "2a6ad0" }, t = 0.25, shim = 0.25 },
  h = { ramp = { "ffffff", "f0faff" }, t = 0.0, shim = 0.25 },
  x = { ramp = { "c8f0ff", "4aa0ff" }, t = 0.05, shim = 0.25 },
}
P.frostbolt = {
  a = { ramp = { "f0faff", "b0e0ff", "4a9ae8", "10306a" }, t = 0.12, grad = 0.4, shim = 0.10 },
  d = { ramp = { "2a5aa0", "10285a", "040c20" }, t = 0.2 },
  e = { ramp = { "ffffff", "f0faff", "c8ecff" }, t = 0.05, shim = 0.25 },
  m = { ramp = { "c8f0ff", "6ab8ff", "1a4ab0" }, t = 0.2, shim = 0.25 },
  t = { ramp = { "ffffff", "f0faff", "c8ecff" }, t = 0.0 },
  f = { ramp = { "ffffff", "c8f0ff", "6ab8ff", "1a4ab0" }, t = 0.25, shim = 0.25 },
  h = { ramp = { "ffffff", "f0faff" }, t = 0.0, shim = 0.25 },
  x = { ramp = { "c8f0ff", "4aa0ff" }, t = 0.05, shim = 0.25 },
}
P.murloc = {
  a = { ramp = { "d0fff0", "6ae8c0", "1a9a80", "063a30" }, t = 0.12, grad = 0.4, shim = 0.08 },
  d = { ramp = { "0a5048", "04201c", "020a08" }, t = 0.2 },
  e = { ramp = { "ffffff", "f0fff8", "b0fff0" }, t = 0.05, shim = 0.20 },
  m = { ramp = { "8af0d8", "2ab8a0", "0a4a40" }, t = 0.2, shim = 0.20 },
  t = { ramp = { "ffffff", "f0fff8", "b0fff0" }, t = 0.0 },
  f = { ramp = { "e8fff8", "8af0d8", "2ab8a0", "0a4a40" }, t = 0.25, shim = 0.20 },
  h = { ramp = { "ffffff", "e8fff8" }, t = 0.0, shim = 0.20 },
  x = { ramp = { "ff9a5a", "c0401a" }, t = 0.05, shim = 0.20 },
}
P.quilboar = {
  a = { ramp = { "fff0dc", "dcbc8c", "8a6a40", "3a2a14" }, t = 0.12, grad = 0.4, shim = 0.04 },
  d = { ramp = { "5a3a1a", "2a1a0a", "0e0804" }, t = 0.2 },
  e = { ramp = { "ffffff", "fffaf0", "f0e0c0" }, t = 0.05, shim = 0.10 },
  m = { ramp = { "e8b070", "a0602a", "3a1a08" }, t = 0.2, shim = 0.10 },
  t = { ramp = { "ffffff", "fffaf0", "f0e0c0" }, t = 0.0 },
  f = { ramp = { "fff0d0", "e8b070", "a0602a", "3a1a08" }, t = 0.25, shim = 0.10 },
  h = { ramp = { "ffffff", "fff4e0" }, t = 0.0, shim = 0.10 },
  x = { ramp = { "e04a20", "8a1a08" }, t = 0.05, shim = 0.10 },
}
P.harpy = {
  a = { ramp = { "f4e0ff", "c890ec", "7a3aa8", "2a0a40" }, t = 0.12, grad = 0.4, shim = 0.06 },
  d = { ramp = { "4a1a6a", "240a38", "0c0214" }, t = 0.2 },
  e = { ramp = { "ffffff", "fff4ff", "e8c8ff" }, t = 0.05, shim = 0.15 },
  m = { ramp = { "d0a0f0", "8a4ac0", "2a0a48" }, t = 0.2, shim = 0.15 },
  t = { ramp = { "ffffff", "fff4ff", "e8c8ff" }, t = 0.0 },
  f = { ramp = { "f8e8ff", "d0a0f0", "8a4ac0", "2a0a48" }, t = 0.25, shim = 0.15 },
  h = { ramp = { "ffffff", "faf0ff" }, t = 0.0, shim = 0.15 },
  x = { ramp = { "ffd84a", "b08010" }, t = 0.05, shim = 0.15 },
}
P.blaze = {
  a = { ramp = { "fffce0", "ffe060", "ff9a18", "9a3004" }, t = 0.12, grad = 0.4, shim = 0.12 },
  d = { ramp = { "d0500a", "7a1a04", "2a0602" }, t = 0.2 },
  e = { ramp = { "ffffff", "fffbe0", "fff0a0" }, t = 0.05, shim = 0.30 },
  m = { ramp = { "fff4a0", "ffc030", "ff7010" }, t = 0.2, shim = 0.30 },
  t = { ramp = { "ffffff", "fffbe0", "fff0a0" }, t = 0.0 },
  f = { ramp = { "ffffff", "fff4a0", "ffc030", "ff7010" }, t = 0.25, shim = 0.30 },
  h = { ramp = { "ffffff", "fffff0" }, t = 0.0, shim = 0.30 },
  x = { ramp = { "ffffff", "ffe080" }, t = 0.05, shim = 0.30 },
}
P.surge = {
  a = { ramp = { "f0fdff", "90e4ff", "2a9ae0", "0a3a6a" }, t = 0.12, grad = 0.4, shim = 0.12 },
  d = { ramp = { "0a4a8a", "06244a", "020c1c" }, t = 0.2 },
  e = { ramp = { "ffffff", "f4feff", "c8f4ff" }, t = 0.05, shim = 0.30 },
  m = { ramp = { "c8f4ff", "5ac8f0", "0a5aa0" }, t = 0.2, shim = 0.30 },
  t = { ramp = { "ffffff", "f4feff", "c8f4ff" }, t = 0.0 },
  f = { ramp = { "ffffff", "c8f4ff", "5ac8f0", "0a5aa0" }, t = 0.25, shim = 0.30 },
  h = { ramp = { "ffffff", "f4feff" }, t = 0.0, shim = 0.30 },
  x = { ramp = { "c8f8ff", "5ad0ff" }, t = 0.05, shim = 0.30 },
}
P.rubble = {
  a = { ramp = { "ece2d0", "b8a280", "6e5c44", "2a2014" }, t = 0.12, grad = 0.4, shim = 0.04 },
  d = { ramp = { "3e3022", "1c140c", "080604" }, t = 0.2 },
  e = { ramp = { "ffffff", "fff8e8", "f0dcb0" }, t = 0.05, shim = 0.10 },
  m = { ramp = { "ffb040", "d0600a", "4a1a04" }, t = 0.2, shim = 0.10 },
  t = { ramp = { "ffffff", "fff8e8", "f0dcb0" }, t = 0.0 },
  f = { ramp = { "fff0d0", "ffb040", "d0600a", "4a1a04" }, t = 0.25, shim = 0.10 },
  h = { ramp = { "fff8e0", "ffe0a0" }, t = 0.0, shim = 0.10 },
  x = { ramp = { "ffb040", "d0500a" }, t = 0.05, shim = 0.10 },
}
P.ghoul = {
  a = { ramp = { "e8f4c8", "b0d078", "5e7e32", "1c2c0a" }, t = 0.12, grad = 0.4, shim = 0.06 },
  d = { ramp = { "2e3e12", "161e08", "060a02" }, t = 0.2 },
  e = { ramp = { "ffffff", "f8ffe0", "e0f8a0" }, t = 0.05, shim = 0.15 },
  m = { ramp = { "d0f06a", "8ab02a", "2a4008" }, t = 0.2, shim = 0.15 },
  t = { ramp = { "ffffff", "f8ffe0", "e0f8a0" }, t = 0.0 },
  f = { ramp = { "f4ffd0", "d0f06a", "8ab02a", "2a4008" }, t = 0.25, shim = 0.15 },
  h = { ramp = { "fbffe8", "f0ffc0" }, t = 0.0, shim = 0.15 },
  x = { ramp = { "d0ff3a", "7aa010" }, t = 0.05, shim = 0.15 },
}
P.specter = {
  a = { ramp = { "f4fdff", "c0ecf8", "5e9eba", "1a3a4a" }, t = 0.12, grad = 0.4, shim = 0.12 },
  d = { ramp = { "2a5060", "12262e", "060e12" }, t = 0.2 },
  e = { ramp = { "ffffff", "f8feff", "d8f4ff" }, t = 0.05, shim = 0.30 },
  m = { ramp = { "d8f8ff", "8ad0e8", "2a5a70" }, t = 0.2, shim = 0.30 },
  t = { ramp = { "ffffff", "f8feff", "d8f4ff" }, t = 0.0 },
  f = { ramp = { "ffffff", "d8f8ff", "8ad0e8", "2a5a70" }, t = 0.25, shim = 0.30 },
  h = { ramp = { "ffffff", "f4fdff" }, t = 0.0, shim = 0.30 },
  x = { ramp = { "b0f4ff", "4ab0d0" }, t = 0.05, shim = 0.30 },
}
P.necro = {
  a = { ramp = { "dcffe8", "7af0a8", "1aa860", "063a20" }, t = 0.12, grad = 0.4, shim = 0.10 },
  d = { ramp = { "0a2a18", "04140a", "010604" }, t = 0.2 },
  e = { ramp = { "ffffff", "f0fff4", "b8ffd0" }, t = 0.05, shim = 0.25 },
  m = { ramp = { "8affc0", "2ac880", "0a5a30" }, t = 0.2, shim = 0.25 },
  t = { ramp = { "ffffff", "f0fff4", "b8ffd0" }, t = 0.0 },
  f = { ramp = { "e8fff4", "8affc0", "2ac880", "0a5a30" }, t = 0.25, shim = 0.25 },
  h = { ramp = { "ffffff", "f0fff4" }, t = 0.0, shim = 0.25 },
  x = { ramp = { "c88aff", "6a2ac0" }, t = 0.05, shim = 0.25 },
}
P.whelp = {
  a = { ramp = { "ffe8cc", "ffa060", "d0581a", "5a1a08" }, t = 0.12, grad = 0.4, shim = 0.06 },
  d = { ramp = { "7a2a0a", "3a1004", "120402" }, t = 0.2 },
  e = { ramp = { "ffffff", "fff6e8", "ffd8a0" }, t = 0.05, shim = 0.15 },
  m = { ramp = { "ffd040", "ff8010", "8a2a04" }, t = 0.2, shim = 0.15 },
  t = { ramp = { "ffffff", "fff6e8", "ffd8a0" }, t = 0.0 },
  f = { ramp = { "fffbe0", "ffd040", "ff8010", "8a2a04" }, t = 0.25, shim = 0.15 },
  h = { ramp = { "ffffff", "fff4d8" }, t = 0.0, shim = 0.15 },
  x = { ramp = { "ffd040", "c07a08" }, t = 0.05, shim = 0.15 },
}
P.drakonid = {
  a = { ramp = { "f4e4e0", "b48c88", "6a3a3a", "200a0a" }, t = 0.12, grad = 0.4, shim = 0.04 },
  d = { ramp = { "3a1210", "1c0806", "080202" }, t = 0.2 },
  e = { ramp = { "ffffff", "fff2e4", "ffd0a0" }, t = 0.05, shim = 0.10 },
  m = { ramp = { "ffd040", "ff8010", "d8300a" }, t = 0.2, shim = 0.10 },
  t = { ramp = { "ffffff", "fff2e4", "ffd0a0" }, t = 0.0 },
  f = { ramp = { "fffbe0", "ffd040", "ff8010", "d8300a" }, t = 0.25, shim = 0.10 },
  h = { ramp = { "ffffff", "fff4e8" }, t = 0.0, shim = 0.10 },
  x = { ramp = { "ff6a1a", "a02a04" }, t = 0.05, shim = 0.10 },
}

---------------------------------------------------------------------------
P.mend = {
  a = { ramp = { "ffffff", "f4ffd8", "c8f07a", "6ab83a", "1a4a10" }, t = 0.1, grad = 0.45, shim = 0.15 },
  d = { ramp = { "b8e890", "5a9a38", "1a3a10" }, t = 0.2 },
  e = { ramp = { "ffffff", "f8ffd0", "d8f060" }, t = 0.05, shim = 0.2 },
  m = { ramp = { "ffffe8", "d8f080", "7ac040" }, t = 0.2 },
  t = { ramp = { "ffffff", "fffff0", "f0ffc0" }, t = 0.0 },
  f = { ramp = { "ffffe0", "e0f890", "8ad04a", "2a6018" }, t = 0.3, shim = 0.2 },
  h = { ramp = { "ffffff", "fffff0" }, t = 0.0 },
  x = { ramp = { "f0ff9a", "8ac040" }, t = 0.15 },
}
P.ash = {
  a = { ramp = { "e8e8e4", "b0b0aa", "6a6a66", "2a2a28" }, t = 0.15, grad = 0.4 },
  d = { ramp = { "8a8a86", "4a4a48", "1a1a1a" }, t = 0.2 },
  e = { ramp = { "f0f0ec", "a0a09a" }, t = 0.05 },
  m = { ramp = { "d8d8d4", "8a8a86", "3a3a38" }, t = 0.2 },
  t = { ramp = { "ffffff", "d8d8d4" }, t = 0.0 },
  f = { ramp = { "d8d8d4", "8a8a86", "3a3a38", "101010" }, t = 0.3 },
  h = { ramp = { "ffffff", "e8e8e4" }, t = 0.0 },
  x = { ramp = { "c0c0bc", "5a5a58" }, t = 0.15 },
}
P.prize = {
  a = { ramp = { "fffbe8", "ffe39a", "f0b830", "a06a08", "3a2402" }, t = 0.1, grad = 0.45, shim = 0.15 },
  d = { ramp = { "e0a830", "8a5a08", "2a1a02" }, t = 0.2 },
  e = { ramp = { "ffffff", "fff0b0", "ffc830" }, t = 0.05, shim = 0.2 },
  m = { ramp = { "fff8d8", "ffd060", "c08a10" }, t = 0.2 },
  t = { ramp = { "ffffff", "fffbe8", "ffe8a8" }, t = 0.0 },
  f = { ramp = { "fff4c8", "ffcc40", "c08a10", "3a2402" }, t = 0.3, shim = 0.2 },
  h = { ramp = { "ffffff", "fffcf0" }, t = 0.0 },
  x = { ramp = { "ffd84a", "a07010" }, t = 0.15 },
}
P.bind = {
  a = { ramp = { "f4e8ff", "c8a0ff", "8a4ae0", "4a1a8a", "1a0636" }, t = 0.1, grad = 0.5, shim = 0.12 },
  d = { ramp = { "9a6ae0", "4a1a8a", "1a0636" }, t = 0.2 },
  e = { ramp = { "ffffff", "e8d8ff", "b080ff" }, t = 0.05, shim = 0.2 },
  m = { ramp = { "f0e0ff", "b080ff", "6a2ac0" }, t = 0.2 },
  t = { ramp = { "ffffff", "f8f0ff", "dcc8ff" }, t = 0.0 },
  f = { ramp = { "f0e0ff", "b080ff", "6a2ac0", "200840" }, t = 0.3, shim = 0.2 },
  h = { ramp = { "ffffff", "faf4ff" }, t = 0.0 },
  x = { ramp = { "c090ff", "5a1aa0" }, t = 0.15 },
}
P.hunt = {
  a = { ramp = { "fff4e0", "ffd08a", "f09a2a", "a05a0a", "3a1e02" }, t = 0.1, grad = 0.5, shim = 0.12 },
  d = { ramp = { "e09a3a", "8a4a0a", "2a1402" }, t = 0.2 },
  e = { ramp = { "ffffff", "ffe8b0", "ffb030" }, t = 0.05, shim = 0.2 },
  m = { ramp = { "fff0d0", "ffb84a", "c06a0a" }, t = 0.2 },
  t = { ramp = { "ffffff", "fff4e0", "ffd8a0" }, t = 0.0 },
  f = { ramp = { "fff0c8", "ffb040", "c0600a", "3a1a02" }, t = 0.3, shim = 0.2 },
  h = { ramp = { "ffffff", "fff8ec" }, t = 0.0 },
  x = { ramp = { "ffc04a", "a05a0a" }, t = 0.15 },
}

-- Layer defaults.
---------------------------------------------------------------------------
local DEFAULTS = {
  common = { rate = 0, n = 0, persistent = false, size = 12, alpha = 1, z0 = -1, z1 = 1,
             tint = 1, flick = 0 },
  figure = { motion = "rise", rate = 1, sizeVar = 0.12, life = 2.6, reach = 34, spread = 0.9,
             drift = 6, sway = 4, swayRate = 2, vy = 12, vz = 0, anim = 3, pingpong = false,
             mirror = true, facing = 1, speed = 40, hop = 2, lift = 0, radius = 28, spin = 1.6,
             height = 18, depth = 1.3, bob = 4, toward = 1.4, endShare = 0.3, loop = false,
             dissolve = "rain" },
  flame = { rate = 8, h0 = 4, h1 = 8, w0 = 2, w1 = 4, life = 1.0, sway = 4, freq = 7, edge = 1,
            flick = 0.35, alpha = 0.95, embers = 1.2 },
  tendril = { rate = 1, len0 = 8, len1 = 16, seg = 0.72, life = 3, curl = 1, up = 0.3,
              spread = 0.8, wave = 0.12, waveRate = 3, zcurl = 1, taper = 0.35, edge = 0,
              alpha = 0.95, dissolve = "none" },
  rain = { rate = 6, rate2 = 22, steps = 10, trail = 0.9, edge = 0, spread = 0.8, fan = 0.3,
           up = 0.3, z0 = -0.6, z1 = 0.8, curl = 0, zig = 0, instant = false, head = "ffffff" },
}

local function hexRGB(h)
  return tonumber(h:sub(1, 2), 16) / 255, tonumber(h:sub(3, 4), 16) / 255, tonumber(h:sub(5, 6), 16) / 255
end

local function compileLayer(spec, look, palette)
  local L = {}
  for k, v in pairs(DEFAULTS.common) do L[k] = v end
  local d = DEFAULTS[spec.type]
  assert(d, "unknown layer type " .. tostring(spec.type))
  for k, v in pairs(d) do L[k] = v end
  for k, v in pairs(spec) do L[k] = v end
  L.type = spec.type
  if L.type == "figure" then
    local figs = {}
    local pal = spec.palette and compilePalette(P[spec.palette]) or palette
    if spec.shapes then
      -- made fresh every time by Shapes.lua
      for _, name in ipairs(spec.shapes) do
        assert(not ns.Shapes or ns.Shapes.KINDS[name], "no shape " .. name)
      end
      L.kinds = spec.shapes
      L.pal = pal
      L.shapeSize = spec.shapeSize or 7
      -- made shapes gather out of the light instead of climbing out
      L.form = spec.motion == "claw"
    else
      for i, name in ipairs(spec.figures) do
        assert(ART[name], "no figure " .. name)
        figs[i] = compileFigure(ART[name], pal)
      end
    end
    L.figures = figs
    L.persistent = L.motion == "attach"
    -- climbs out of the bar, so needs a clear place on it
    L.climbs = L.motion == "claw" or L.motion == "rise" or L.motion == "lunge"
    if L.persistent then L.n = #L.anchors end
  elseif L.type == "flame" then
    L.ramp = compileRamp(spec.ramp or look.fire)
    L.baseSet = compileSet(spec.baseSet or "fireBase")
    L.midSet = compileSet(spec.midSet or "fireMid")
    L.tipSet = compileSet(spec.tipSet or "fireTip")
    L.emberSet = compileSet(spec.emberSet or look.embers or "embers")
    L.emberRamp = compileRamp(spec.emberRamp or look.emberRamp or look.fire)
  elseif L.type == "tendril" then
    L.ramp = compileRamp(spec.ramp)
    L.tipRamp = compileRamp(spec.tipRamp or spec.ramp)
    L.set = compileSet(spec.set or "matrix")
    L.tipSet = compileSet(spec.tipSet or spec.set or "matrix")
    if spec.pattern then
      L.pattern = compileSet(spec.pattern)
      if spec.accent then
        local acc = {}
        for k, ch in ipairs(utf8chars(spec.pattern)) do acc[k] = spec.accent:find(ch, 1, true) ~= nil end
        L.accent = acc
      end
    end
  elseif L.type == "rain" then
    L.set = compileSet(spec.set or look.rainSet or "matrix")
    L.ramp = compileRamp(spec.ramp or look.rain)
    L.headR, L.headG, L.headB = hexRGB(spec.head or "ffffff")
  end
  return L
end

---------------------------------------------------------------------------
-- The looks. Sizes and distances are for a bar 110 wide and scale with the
-- real bar, so a far-off wolf gets a small effect and a near ogre a bigger
-- one, always in proportion to its plate.
---------------------------------------------------------------------------
local LOOKS = {}
Themes.LOOKS = LOOKS

local FIRE = { "fff6d0", "ffd24a", "ff7a1a", "d1220f", "6a0a05", "2a0202" }
local FELFIRE = { "f4ffe0", "c8ff4a", "5ae01a", "1a8a10", "0a3a06", "021402" }
local SOULFIRE = { "e8fff4", "8affd0", "2ac894", "0a6a4a", "04281c" }
local FROSTFIRE = { "ffffff", "d0f4ff", "7ac8ff", "2a6ad0", "0e2a6a" }
local HOLYFIRE = { "ffffff", "fff8d0", "ffe070", "e0a020", "7a4a08" }
local DRAGONFIRE = { "fffbe0", "ffd040", "ff8010", "d8300a", "6a0e04" }
local ARCANEFIRE = { "ffffff", "f8d0ff", "c87aff", "6a3ad0", "200a50" }

-- Every look follows one plan, so it reads as part of the plate: the mob's
-- element hugs the whole bar as a tight aura, and its weapons, claws, fangs,
-- talons or beaks burst out of the bar's edges for a moment and sink back.
-- Nothing floats free, nothing climbs far, and no layer is filler.
local AURA = { type = "flame", edge = 4, rate = 30, h0 = 3, h1 = 5, w0 = 1, w1 = 3, size = 9, life = 0.8,
  z0 = -0.1, z1 = 0.8, embers = 0.8, sway = 2 }
local function aura(t)
  local out = {}
  for k, v in pairs(AURA) do out[k] = v end
  for k, v in pairs(t or {}) do out[k] = v end
  return out
end

-- Demons, warlocks: a hellfire aura round the bar, taloned hands tearing up
-- out of it, claw strikes at its ends, embers rising.
LOOKS.hellfire = {
  palette = "hellfire", fire = FIRE, rainSet = "fireMid", rain = { "fff0c0", "ff9a2a", "c8300a", "4a0804" },
  embers = "embers", emberRamp = { "fffbe0", "ffb030", "ff4a10", "6a0a04" },
  wakeSet = "#@%", wake = { "ffb030", "c8300a", "3a0402" }, strideLen = 16,
  layers = {
    aura(),
    { type = "flame", edge = 1, rate = 10, h0 = 3, h1 = 4, w0 = 1, w1 = 2, size = 9, z0 = -0.1, z1 = 0.4, life = 0.8,
      embers = 1.0 },
    { type = "figure", shapes = { "claw", "horns" }, motion = "claw", rate = 1.0, size = 5.5, life = 1.6,
      reach = 0, z0 = -0.3, z1 = 0.8, anim = 2.5, pingpong = true, dissolve = "embers" },
    { type = "figure", shapes = { "claw" }, motion = "flash", rate = 0.7, size = 4.5, life = 0.45, reach = 4,
      endShare = 1.0, z0 = -0.2, z1 = 1.0, dissolve = "none" },
    { type = "rain", rate = 3, rate2 = 18, steps = 4, edge = 1, up = 1.2, spread = 0.6, fan = 0.4, size = 8,
      head = "ffe0a0", z0 = -0.1, z1 = 0.6, trail = 0.6 },
  },
}

-- Demon hunters, fel creatures: fel fire round the bar, warglaives spinning
-- up out of it, claws, and leathery wings on its ends.
LOOKS.felfire = {
  palette = "felfire", fire = FELFIRE, rainSet = "fireMid", rain = { "f4ffd0", "8aff2a", "2a8a10", "0a2a04" },
  emberRamp = { "ffffff", "c8ff4a", "3ac81a", "0a3a06" },
  wakeSet = "#@%", wake = { "aaff3a", "2a8a10", "041a02" }, strideLen = 16,
  layers = {
    aura(),
    { type = "figure", shapes = { "glaive" }, motion = "claw", rate = 0.9, size = 4.5, life = 1.5, reach = 0,
      z0 = -0.3, z1 = 0.8, anim = 6, dissolve = "embers" },
    { type = "figure", shapes = { "claw", "talon" }, motion = "claw", rate = 0.7, size = 4.5, life = 1.6, reach = 0,
      z0 = -0.3, z1 = 0.8, anim = 2.5, pingpong = true, dissolve = "embers" },
    { type = "figure", shapes = { "feather" }, motion = "attach", size = 5, anim = 3, pingpong = true,
      anchors = { { -1, 3, false, -0.3 }, { 1, 3, true, -0.3 } }, lift = 3 },
    { type = "rain", rate = 3, rate2 = 20, steps = 4, edge = 1, up = 1.2, spread = 0.5, size = 8,
      head = "f4ffd0", z0 = -0.1, z1 = 0.4, trail = 0.6 },
  },
}

-- Undead: pale soul fire round the bar, bone hands clawing up out of it, a
-- reaper's scythe, grave dust falling off its underside.
LOOKS.bone = {
  palette = "bone", fire = SOULFIRE, rainSet = "bone", rain = { "e8fff4", "8affc8", "2a9a6a", "0a2a1c" },
  embers = "ash", emberRamp = { "f0ece0", "a8a08a", "4a4636" },
  wakeSet = "∴", wake = { "c8ffe0", "4ab884", "0a3020" }, strideLen = 20,
  layers = {
    aura({ baseSet = "@%#", midSet = "(){}", tipSet = "'`.,", rate = 20 }),
    { type = "figure", shapes = { "claw" }, motion = "claw", rate = 1.2, size = 4.5, life = 1.8, reach = 0,
      z0 = -0.3, z1 = 0.8, anim = 2, pingpong = true, dissolve = "rain" },
    { type = "figure", shapes = { "scythe" }, motion = "claw", rate = 0.5, size = 4.5, life = 1.8, reach = 0,
      z0 = -0.3, z1 = 0.6, dissolve = "rain" },
    { type = "rain", rate = 4, rate2 = 14, steps = 5, edge = 2, up = -1.2, spread = 0.4, fan = 0.2, size = 8,
      head = "e8fff4", z0 = -0.1, z1 = 0.5, trail = 0.9 },
  },
}

-- Death knights: frost round the bar, ice spikes and runeblades bursting
-- out of it, bone hands, rime blowing off.
LOOKS.rime = {
  palette = "rime", fire = FROSTFIRE, rainSet = "frost", rain = { "ffffff", "a8e4ff", "3a90d0", "0a2448" },
  embers = "frost", emberRamp = { "ffffff", "a8e8ff", "3a80c0" },
  wakeSet = "*", wake = { "e8fbff", "6ab8e8", "0e2a50" }, strideLen = 18,
  layers = {
    aura({ baseSet = "#*x", midSet = "*+x", tipSet = "'.°", rate = 20, life = 0.9 }),
    { type = "figure", shapes = { "shard" }, motion = "claw", rate = 1.2, size = 4.5, life = 1.6, reach = 0,
      z0 = -0.3, z1 = 0.8, anim = 3, dissolve = "rain" },
    { type = "figure", shapes = { "sword", "claw" }, motion = "claw", rate = 0.7, size = 4.5, life = 1.6,
      reach = 0, z0 = -0.3, z1 = 0.9, anim = 2, pingpong = true },
    { type = "rain", rate = 4, rate2 = 14, steps = 4, edge = 0, up = 0.6, spread = 0.9, size = 8,
      head = "ffffff", z0 = -0.1, z1 = 0.6, trail = 0.9 },
  },
}

-- Wolves, cats, hyenas, raptors, hunters: jaws snapping out of the bar,
-- claws, slashes at its ends, dust kicked off its underside.
LOOKS.fang = {
  palette = "fang", fire = { "ffe0b0", "e8a050", "a85a20", "4a2408" }, rainSet = "dust",
  rain = { "f0d8a8", "b08a50", "5a4024" }, embers = "dust", emberRamp = { "f0d8b0", "a8865a", "4a3420" },
  wakeSet = "∴", wake = { "e8c890", "8a6438", "2a1c0e" }, strideLen = 18, wakeMirror = true,
  layers = {
    { type = "figure", shapes = { "fangs" }, motion = "claw", rate = 0.9, size = 4.5, life = 1.4, reach = 0,
      z0 = -0.3, z1 = 0.9, anim = 4, dissolve = "embers" },
    { type = "figure", shapes = { "claw" }, motion = "claw", rate = 0.8, size = 4.5, life = 1.6, reach = 0,
      z0 = -0.3, z1 = 0.8, anim = 2.5, pingpong = true, dissolve = "embers" },
    { type = "figure", shapes = { "claw" }, motion = "flash", rate = 1.2, size = 5, life = 0.45, reach = 4,
      endShare = 0.7, z0 = -0.3, z1 = 1.1, dissolve = "none" },
    { type = "rain", rate = 3, rate2 = 18, steps = 4, edge = 2, up = -0.6, spread = 1.0, size = 8,
      head = "fff0d0", z0 = -0.1, z1 = 0.6, trail = 0.6 },
  },
}

-- Bears, boars, gorillas: heavy claws tearing up out of the bar, jaws, big
-- slashes, dust.
LOOKS.brute = {
  palette = "brute", fire = { "f0dcc0", "b89a78", "6a5a48", "2a2018" }, rainSet = "dust",
  rain = { "e8d0b0", "a08060", "4a3828" }, embers = "dust", emberRamp = { "e8d8c0", "a08868", "4a3c2c" },
  wakeSet = "∴", wake = { "d8b890", "8a6a48", "2a2014" }, strideLen = 24, wakeMirror = true,
  layers = {
    { type = "figure", shapes = { "claw" }, motion = "claw", rate = 1.1, size = 5, life = 1.7, reach = 0,
      z0 = -0.3, z1 = 0.9, anim = 2.5, pingpong = true, dissolve = "embers" },
    { type = "figure", shapes = { "fangs" }, motion = "claw", rate = 0.5, size = 5, life = 1.4, reach = 0,
      z0 = -0.3, z1 = 0.6, anim = 4, palette = "fang", dissolve = "embers" },
    { type = "figure", shapes = { "claw" }, motion = "flash", rate = 1.0, size = 5.5, life = 0.45, reach = 4,
      endShare = 0.7, z0 = -0.2, z1 = 1.1, dissolve = "none", palette = "fang" },
    { type = "rain", rate = 4, rate2 = 16, steps = 4, edge = 2, up = -0.4, spread = 1.2, fan = 0.6, size = 8,
      head = "fff0d8", z0 = -0.1, z1 = 0.7, trail = 0.6 },
  },
}

-- Spiders, scorpids, silithid, wasps: fangs dripping venom, stings and
-- pincers out of the bar, venom dripping off its underside.
LOOKS.venom = {
  palette = "venom", fire = { "f0ffb0", "b6ff3a", "5ab010", "1a4004" }, rainSet = "!:.'",
  rain = { "f0ffb0", "a8f02a", "4a9a10", "142a04" }, embers = "!:.'", emberRamp = { "e8ffa0", "8ae02a", "2a6a0a" },
  wakeSet = ":", wake = { "d8ff8a", "6ab01a", "1a3a04" }, strideLen = 10,
  layers = {
    { type = "figure", shapes = { "fangs" }, motion = "claw", rate = 0.9, size = 4.5, life = 1.8, reach = 0,
      anim = 2.5, z0 = -0.3, z1 = 0.9 },
    { type = "figure", shapes = { "pincer" }, motion = "claw", rate = 0.8, size = 4.5, life = 1.8,
      reach = 0, anim = 2, pingpong = true, z0 = -0.3, z1 = 0.4 },
    { type = "rain", rate = 5, rate2 = 15, steps = 5, edge = 2, up = -1.5, spread = 0.3, fan = 0.2, size = 8,
      head = "f0ffb0", z0 = -0.1, z1 = 0.4, trail = 0.9 },
  },
}

-- Bats, owls, carrion birds, wind serpents: talons rake up out of the bar,
-- a beak strikes off its ends, wind curls off it.
LOOKS.gale = {
  palette = "gale", fire = { "f4fbff", "c0e0f8", "7ab0e0", "2a5a90" }, rainSet = "~-'.,",
  rain = { "ffffff", "c8e4ff", "6aa8e0", "1e3c68" }, embers = "'.,`", emberRamp = { "f4fbff", "a8c8e8", "4a6a90" },
  wakeSet = "v", wake = { "e8f4ff", "8ab0d8", "2a3c5a" }, strideLen = 26,
  layers = {
    { type = "figure", shapes = { "talon" }, motion = "claw", rate = 1.1, size = 4.5, life = 1.5, reach = 0,
      z0 = -0.3, z1 = 0.9, anim = 3, dissolve = "rain" },
    { type = "figure", shapes = { "feather" }, motion = "flash", rate = 0.6, size = 4.5, life = 0.9, reach = 3,
      endShare = 1.0, z0 = -0.3, z1 = 0.6, anim = 4, dissolve = "rain" },
    { type = "rain", rate = 6, rate2 = 24, steps = 6, edge = 3, up = 0.2, spread = 0.4, fan = 0.0, curl = 1.4,
      size = 8, head = "ffffff", z0 = -0.1, z1 = 0.8, trail = 0.7 },
  },
}

-- Crabs, crocolisks, turtles, sea serpents: jaws breaking the surface,
-- pincers, water running off the bar.
LOOKS.tide = {
  palette = "tide", fire = { "e8ffff", "8ae8ff", "2aa8d8", "0a3a6a" }, rainSet = "water",
  rain = { "ffffff", "a8f0ff", "2aa8d8", "0a2a4a" }, embers = "water", emberRamp = { "ffffff", "8ae8ff", "2a7ab0" },
  wakeSet = "~", wake = { "c8f8ff", "4ab0d8", "0a2a48" }, strideLen = 16,
  layers = {
    { type = "figure", shapes = { "fangs" }, motion = "claw", rate = 0.7, size = 4.5, life = 1.6, reach = 0,
      anim = 3, z0 = -0.3, z1 = 0.6, palette = "marsh", dissolve = "rain" },
    { type = "figure", shapes = { "pincer" }, motion = "claw", rate = 0.9, size = 4.5, life = 1.6, reach = 0,
      anim = 2.5, pingpong = true, z0 = -0.3, z1 = 0.8, dissolve = "rain" },
    { type = "rain", rate = 7, rate2 = 15, steps = 5, edge = 2, up = -1.5, spread = 0.3, fan = 0.2, size = 8,
      head = "ffffff", z0 = -0.1, z1 = 0.4, trail = 0.9 },
    { type = "rain", rate = 3, rate2 = 18, steps = 3, edge = 1, up = 1.0, spread = 0.8, size = 8,
      head = "ffffff", z0 = -0.1, z1 = 0.5, trail = 0.6 },
  },
}

-- Other beasts: jaws, claws, slashes, thorned brambles out of the bar.
LOOKS.wild = {
  palette = "wild", fire = { "e8f0c0", "a8c070", "5a7038", "1e2810" }, rainSet = "leaf",
  rain = { "e8f8b0", "9ac850", "4a7020", "142008" }, embers = "dust", emberRamp = { "e0e8c0", "8a9a68", "3a4428" },
  wakeSet = "∴", wake = { "d8e0b0", "7a8a58", "1e2414" }, strideLen = 18, wakeMirror = true,
  layers = {
    { type = "figure", shapes = { "fangs" }, motion = "claw", rate = 0.7, size = 4.5, life = 1.4, reach = 0,
      z0 = -0.3, z1 = 0.9, anim = 4, palette = "fang", dissolve = "embers" },
    { type = "figure", shapes = { "claw" }, motion = "claw", rate = 0.6, size = 4.5, life = 1.6, reach = 0,
      z0 = -0.3, z1 = 0.8, anim = 2.5, pingpong = true, palette = "fang", dissolve = "embers" },
    { type = "figure", shapes = { "claw" }, motion = "flash", rate = 0.9, size = 4.5, life = 0.45, reach = 4,
      endShare = 0.7, z0 = -0.2, z1 = 1.1, dissolve = "none", palette = "fang" },
    { type = "tendril", rate = 1.4, len0 = 4, len1 = 7, size = 8, curl = 1.2, up = 0.6, edge = 4,
      set = "|/\\", pattern = "|>/|<\\", tipSet = "^", ramp = { "c8e890", "6a9a3a", "2a4014" },
      tipRamp = { "f0f8d0", "c8e890" }, accent = "<>", life = 2.2, z0 = -0.1, z1 = 0.4 },
  },
}

-- Elementals, shamans: lightning cracks out of the bar, sparks crackle round
-- it, wind coils off its top and ends.
LOOKS.tempest = {
  palette = "tempest", fire = { "ffffff", "d8eeff", "9ac8ff", "6a6aff", "2a206a" }, rainSet = "storm",
  rain = { "ffffff", "c8e8ff", "7aa8ff", "3a3aa8", "10103a" }, embers = "spark",
  emberRamp = { "ffffff", "c8e8ff", "7a8aff" }, wakeSet = "'", wake = { "c8e8ff", "6a8ad8", "1a2050" }, strideLen = 14,
  layers = {
    aura({ rate = 22, h0 = 2, h1 = 4, embers = 1.2 }),
    -- bolts: from the bar's ends out sideways, and up from behind the name
    { type = "rain", rate = 2.2, steps = 6, edge = 3, up = 0.2, spread = 0.5, fan = 0.9, size = 9, instant = true,
      zig = 1.1, trail = 0.35, head = "ffffff", set = "storm", ramp = { "ffffff", "d8f0ff", "8aa8ff", "4a3ad0" },
      z0 = -0.1, z1 = 1.0 },
    { type = "rain", rate = 1.4, steps = 7, edge = 1, up = 1.4, spread = 0.9, size = 9, instant = true,
      zig = 1.2, trail = 0.35, head = "ffffff", set = "storm", ramp = { "ffffff", "d8f0ff", "8aa8ff", "4a3ad0" },
      z0 = -0.1, z1 = 1.0 },
    { type = "rain", rate = 7, rate2 = 26, steps = 2, edge = 3, up = 0.5, spread = 0.8, size = 7, set = "spark",
      head = "ffffff", ramp = { "ffffff", "c8e8ff", "7aa8ff" }, z0 = -0.1, z1 = 0.8, trail = 0.5 },
    { type = "figure", shapes = { "bolt" }, motion = "claw", rate = 0.9, size = 5.5, life = 1.2, reach = 0,
      z0 = -0.2, z1 = 0.9, anim = 8, dissolve = "embers" },
    { type = "figure", shapes = { "bolt" }, motion = "flash", rate = 1.1, size = 5, life = 0.4, reach = 3,
      endShare = 0.6, z0 = -0.1, z1 = 0.8, dissolve = "rain" },
    { type = "tendril", rate = 1.4, len0 = 6, len1 = 10, size = 8, curl = 2.6, up = 0.8, edge = 4, wave = 0.04,
      set = "~-'", pattern = "~-~'", tipSet = "'", ramp = { "f4fbff", "a8c8f0", "4a6aa8" },
      tipRamp = { "ffffff", "d8f0ff" }, life = 2.0, z0 = -0.1, z1 = 1.0, zcurl = 2 },
  },
}

-- Giants and totems: stone fists and rune stones heave up out of the bar,
-- rock shards, grit pouring off it.
LOOKS.monolith = {
  palette = "monolith", fire = { "e8fff8", "7affd8", "1ab89a", "0a4a3a" }, rainSet = "dust",
  rain = { "e8e0d0", "b0a690", "6a6250", "2a261e" }, embers = "dust", emberRamp = { "e8e0d0", "a89e88", "4a443a" },
  wakeSet = "∴", wake = { "d8d0c0", "8a8270", "2a2620" }, strideLen = 30,
  layers = {
    { type = "figure", shapes = { "spike" }, motion = "claw", rate = 0.5, size = 4.5, life = 2.2, reach = 0,
      anim = 1.5, z0 = -0.3, z1 = 0.6, dissolve = "rain" },
    { type = "figure", shapes = { "spike", "shard" }, motion = "claw", rate = 0.8, size = 4.5, life = 2.2,
      reach = 0, anim = 2, z0 = -0.3, z1 = 0.4, dissolve = "rain" },
    { type = "rain", rate = 5, rate2 = 12, steps = 4, edge = 2, up = -1.4, spread = 0.4, size = 8,
      head = "f0ece0", z0 = -0.1, z1 = 0.3, trail = 0.9 },
  },
}

-- Dragonkin, evokers: wings beating from the bar's ends, dragonfire round
-- it, talons and fangs out of it.
LOOKS.wyrmfire = {
  palette = "wyrmfire", fire = DRAGONFIRE, rainSet = "fireMid", rain = { "fff8d0", "ffb020", "e04a10", "5a0e04" },
  emberRamp = { "ffffff", "ffd040", "ff6010", "6a0e04" }, wakeSet = "#%", wake = { "ffb030", "c8400a", "3a0802" },
  strideLen = 22,
  layers = {
    { type = "figure", shapes = { "feather" }, motion = "attach", size = 5, anim = 3.2, pingpong = true,
      anchors = { { -1, 3, false, -0.2 }, { 1, 3, true, -0.2 } }, lift = 4 },
    aura(),
    { type = "figure", shapes = { "talon", "fangs" }, motion = "claw", rate = 0.9, size = 4.5, life = 1.5,
      reach = 0, z0 = -0.3, z1 = 0.8, anim = 3, dissolve = "embers" },
    { type = "rain", rate = 3, rate2 = 20, steps = 4, edge = 1, up = 1.3, spread = 0.5, size = 8,
      head = "fff8d0", z0 = -0.1, z1 = 0.4, trail = 0.6 },
  },
}

-- Mechanical: cogs turn on the bar's ends, pistons pump off its top, steam
-- jets, circuit traces run along it.
LOOKS.circuit = {
  palette = "circuit", fire = { "f4f8fa", "c8d4dc", "8a98a4", "4a5460" }, rainSet = "binary",
  rain = { "f0fcff", "6ae0ff", "1a8ab8", "062a40" }, embers = "spark", emberRamp = { "ffffff", "bff8ff", "3ac8e0" },
  wakeSet = "=", wake = { "c8d4dc", "6a7a8a", "1e2630" }, strideLen = 14,
  layers = {
    { type = "figure", shapes = { "gear" }, motion = "attach", size = 4.5, anim = 6,
      anchors = { { -1, 3, false, 0.2 }, { 1, 3, true, 0.2 } }, lift = 0 },
    { type = "figure", shapes = { "gear" }, motion = "attach", size = 4, anim = 5, pingpong = true,
      anchors = { { -0.6, 1, false, -0.9 }, { 0.6, 1, false, -1.1 } }, lift = 0 },
    { type = "figure", shapes = { "bolt" }, motion = "rise", rate = 1.0, size = 4, life = 1.0, reach = 2,
      vy = 6, anim = 3, z0 = -0.3, z1 = 0.2, dissolve = "none" },
    { type = "tendril", rate = 1.6, len0 = 4, len1 = 8, size = 8, curl = 0, wave = 0, edge = 0, up = 0,
      set = "-|+", pattern = "--+||+", tipSet = "o", ramp = { "c8f4ff", "4ab8e0", "0a4a6a" },
      tipRamp = { "ffffff", "8ae8ff" }, accent = "+", life = 1.8, z0 = -0.1, z1 = 0.6, spread = 0.0 },
  },
}

-- Humanoids, ogres included: swords, axes, hammers and spears thrust up out
-- of the bar; sparks fly off steel.
LOOKS.warband = {
  palette = "warband", fire = { "ffe8c0", "ff9a3a", "d8401a", "601008" }, rainSet = "!|/\\",
  rain = { "fff0e0", "ffa070", "c83a1a", "4a0a04" }, embers = "embers", emberRamp = { "fff0d0", "ff9a3a", "a02a0a" },
  wakeSet = "∴", wake = { "d8c0a0", "8a6a48", "2a1c10" }, strideLen = 22, wakeMirror = true,
  layers = {
    { type = "figure", shapes = { "sword", "axe" }, motion = "claw", rate = 1.3, size = 4.5, life = 1.5,
      reach = 0, z0 = -0.3, z1 = 0.9, anim = 1, dissolve = "embers" },
    { type = "figure", shapes = { "hammer", "spear" }, motion = "claw", rate = 0.7, size = 4.5, life = 1.5,
      reach = 0, z0 = -0.3, z1 = 1.0, anim = 1, dissolve = "embers" },
    { type = "rain", rate = 3, rate2 = 26, steps = 3, edge = 1, up = 1.0, spread = 1.0, size = 7, set = "spark",
      head = "ffffff", ramp = { "ffffff", "ffd0a0", "ff7a2a" }, z0 = -0.1, z1 = 0.6, trail = 0.5 },
  },
}

-- Aberrations and the void: tentacles curl out of every edge, a maw opens
-- in the bar, void seeps off it.
LOOKS.void = {
  palette = "void", fire = { "f0e0ff", "c09aff", "7a4ae0", "2a0a6a" }, rainSet = "void",
  rain = { "f0e0ff", "c09aff", "6a3ac8", "1e0a48" }, embers = "void", emberRamp = { "ffffff", "d8b8ff", "7a4ae0" },
  wakeSet = "o", wake = { "e0c8ff", "8a5ae0", "200a48" }, strideLen = 16,
  layers = {
    { type = "tendril", rate = 1.2, len0 = 5, len1 = 9, size = 8, curl = 1.6, up = 0.4, wave = 0.16,
      edge = 0, set = "Oo", pattern = "OOoOo°oo°", tipSet = "~", ramp = { "d8b8ff", "8a4ae8", "3a148a" },
      tipRamp = { "ffd0f4", "ff6ad0" }, accent = "°", life = 2.6, z0 = -0.1, z1 = 1.0, zcurl = 1.6, taper = 0.45 },
    { type = "figure", shapes = { "tentacle" }, motion = "claw", rate = 1.1, size = 5.5, life = 2.0, reach = 0,
      z0 = -0.3, z1 = 0.8, anim = 1.6, pingpong = true, dissolve = "rain" },
    { type = "figure", shapes = { "fangs" }, motion = "claw", rate = 0.5, size = 5, life = 1.6, reach = 0,
      z0 = -0.3, z1 = 0.6, anim = 3, dissolve = "rain" },
    { type = "rain", rate = 3, rate2 = 12, steps = 4, edge = 0, up = 0.2, spread = 1.0, curl = 0.8, size = 8,
      head = "ffffff", z0 = -0.1, z1 = 0.8, trail = 0.8 },
  },
}

-- Paladins, priests: wings of light on the bar's ends, holy blades and
-- crosses rising out of it, rays.
LOOKS.radiant = {
  palette = "radiant", fire = HOLYFIRE, rainSet = "holy", rain = { "ffffff", "fff4c0", "ffd060", "a87010" },
  embers = "holy", emberRamp = { "ffffff", "fff4c0", "e0b040" }, wakeSet = "+", wake = { "fffbe0", "e0c060", "4a3a10" },
  strideLen = 20,
  layers = {
    { type = "figure", shapes = { "feather" }, motion = "attach", size = 5, anim = 1.6, pingpong = true,
      anchors = { { -1, 3, false, -0.4 }, { 1, 3, true, -0.4 } }, lift = 3 },
    aura({ baseSet = "|!", midSet = "|!:", tipSet = "'.", rate = 14, life = 1.0, embers = 0.4, sway = 1 }),
    { type = "figure", shapes = { "sword", "burst" }, motion = "claw", rate = 0.8, size = 4.5, life = 1.6, reach = 0,
      z0 = -0.3, z1 = 0.6, anim = 2, dissolve = "rain" },
    { type = "rain", rate = 4, rate2 = 16, steps = 5, edge = 1, up = 2.0, spread = 0.2, fan = 0.5, size = 8,
      head = "ffffff", z0 = -0.1, z1 = 0.6, trail = 0.8 },
  },
}

-- Rogues: daggers fly along the bar and stab up out of it, smoke coils off
-- it.
LOOKS.shade = {
  palette = "shade", fire = { "e0d8f0", "a898c8", "6a5a8a", "2a2040" }, rainSet = "smoke",
  rain = { "e8e0f8", "9a88c0", "4a3a6a", "18102a" }, embers = "smoke", emberRamp = { "e0d8f0", "8a7aa8", "2a2040" },
  wakeSet = ".", wake = { "c8b8e8", "6a5a8a", "1a1428" }, strideLen = 16,
  layers = {
    -- the daggers drawn big enough to read as blades beside the other looks
    { type = "figure", shapes = { "dagger" }, motion = "flash", rate = 1.2, size = 7.5, life = 0.65, reach = 2,
      endShare = 1.0, z0 = -0.1, z1 = 1.0, dissolve = "embers" },
    { type = "figure", shapes = { "dagger", "scythe" }, motion = "claw", rate = 1.0, size = 7, life = 1.2, reach = 0,
      z0 = -0.3, z1 = 0.9, anim = 1, dissolve = "embers" },
    { type = "tendril", rate = 1.6, len0 = 5, len1 = 9, size = 8, curl = 2.0, up = 0.8, wave = 0.1, edge = 4,
      set = "~-=", pattern = "~~-=~-", tipSet = "~", ramp = { "f4eeff", "b8a8e0", "5a4a80" },
      tipRamp = { "e8ffb0", "9aff4a" }, life = 2.2, z0 = -0.1, z1 = 0.6, taper = 0.5 },
  },
}

-- Mages: arcane fire round the bar, crystal shards out of it, stars wheel
-- close round it.
LOOKS.arcane = {
  palette = "arcane", fire = ARCANEFIRE, rainSet = "rune", rain = { "ffffff", "f0c8ff", "b06aff", "3a1a8a" },
  embers = "stars", emberRamp = { "ffffff", "e8c8ff", "8a5ae0" }, wakeSet = "☆", wake = { "f0e0ff", "a870f0", "2a1260" },
  strideLen = 20,
  layers = {
    aura({ baseSet = "*◇◆", midSet = "*+◇", tipSet = "'.·", rate = 18, life = 0.9 }),
    { type = "figure", shapes = { "shard" }, motion = "claw", rate = 0.9, size = 5.5, life = 1.6, reach = 0,
      z0 = -0.3, z1 = 0.8, anim = 3, dissolve = "rain" },
    { type = "figure", shapes = { "burst" }, motion = "orbit", rate = 1.2, size = 4, life = 3.0, radius = 6,
      height = 6, spin = 1.6, anim = 3, depth = 1.2, bob = 2 },
    { type = "rain", rate = 3, rate2 = 16, steps = 4, edge = 0, up = 0.6, spread = 1.0, curl = 0.6, size = 8,
      head = "ffffff", z0 = -0.1, z1 = 0.6, trail = 0.8 },
  },
}

-- Druids: thorned vines grow out of the bar, claws tear up out of it,
-- leaves fall.
LOOKS.bloom = {
  palette = "bloom", fire = { "f0ffd0", "b8f06a", "5ab02a", "1a4a0a" }, rainSet = "leaf",
  rain = { "f0ffd0", "a8e050", "4a8a20", "142a06" }, embers = "leaf", emberRamp = { "f0ffd0", "b8f06a", "4a8a20" },
  wakeSet = "%", wake = { "c8f08a", "5a9a2a", "142a06" }, strideLen = 18,
  layers = {
    { type = "tendril", rate = 2.2, len0 = 5, len1 = 10, size = 8, curl = 1.2, up = 0.7, wave = 0.08, edge = 4,
      set = "|/\\", pattern = "|>/|<\\", tipSet = "%&", ramp = { "c8e890", "6a9a3a", "1e3410" },
      tipRamp = { "f0ffd0", "b8f06a" }, accent = "<>", life = 2.6, z0 = -0.1, z1 = 0.8, taper = 0.3 },
    { type = "figure", shapes = { "vine", "claw" }, motion = "claw", rate = 1.0, size = 5.5, life = 1.6, reach = 0,
      z0 = -0.3, z1 = 0.8, anim = 2.5, pingpong = true, palette = "fang", dissolve = "embers" },
    { type = "rain", rate = 3, rate2 = 12, steps = 4, edge = 2, up = -1.0, spread = 0.8, size = 8,
      head = "f0ffd0", z0 = -0.1, z1 = 0.4, trail = 0.8 },
  },
}

-- Monks: jade and gold wind coiling off the bar, a spear thrust up out of
-- it.
LOOKS.jade = {
  palette = "jade", fire = { "f4fff8", "a8ffd8", "3ad898", "0e7a50", "04301e" }, rainSet = "~'.",
  rain = { "f4fff8", "8affc8", "2ab880", "0a3a24" }, embers = "~'.", emberRamp = { "ffffff", "a8ffd8", "3ac88a" },
  wakeSet = "~", wake = { "c8ffe8", "4ac898", "0a2a1c" }, strideLen = 18,
  layers = {
    { type = "tendril", rate = 2.0, len0 = 6, len1 = 10, size = 8, curl = 2.8, up = 0.8, wave = 0.04, edge = 4,
      set = "~-", pattern = "~-~-'", tipSet = "'", ramp = { "e8fff4", "5affb0", "0e6a48" },
      tipRamp = { "fff4c8", "ffd86a" }, life = 2.0, z0 = -0.1, z1 = 1.0, zcurl = 2, taper = 0.5 },
    { type = "tendril", rate = 1.2, len0 = 5, len1 = 8, size = 8, curl = -2.4, up = 0.6, wave = 0.05, edge = 3,
      set = "~-", pattern = "~-~'", tipSet = "°", ramp = { "fffbe8", "ffe08a", "c8a030" },
      tipRamp = { "ffffff", "e8fff4" }, life = 1.8, z0 = -0.1, z1 = 0.8, zcurl = 1.5, taper = 0.5 },
    { type = "figure", shapes = { "spear", "glaive" }, motion = "claw", rate = 1.0, size = 5, life = 1.4, reach = 0,
      z0 = -0.3, z1 = 0.8, anim = 1, dissolve = "rain" },
  },
}

-- Warriors: blades, axes and hammers thrust up out of the bar; sparks.
LOOKS.steel = {
  palette = "steel", fire = { "fff0e0", "ffb07a", "e0502a", "601808" }, rainSet = "!|/\\",
  rain = { "ffffff", "c8d4e8", "7a8aa8", "2a3040" }, embers = "spark", emberRamp = { "ffffff", "ffd0a0", "e06020" },
  wakeSet = "∴", wake = { "d0d8e8", "7a8498", "1e2230" }, strideLen = 22, wakeMirror = true,
  layers = {
    { type = "figure", shapes = { "sword", "axe", "hammer" }, motion = "claw", rate = 1.5, size = 4.5, life = 1.4,
      reach = 0, z0 = -0.3, z1 = 1.0, anim = 1, dissolve = "embers" },
    { type = "figure", shapes = { "spear" }, motion = "claw", rate = 0.5, size = 4.5, life = 1.4, reach = 0,
      z0 = -0.3, z1 = 0.8, anim = 1, dissolve = "embers" },
    { type = "rain", rate = 4, rate2 = 26, steps = 3, edge = 1, up = 1.0, spread = 1.0, size = 7, set = "spark",
      head = "ffffff", ramp = { "ffffff", "ffd0a0", "ff7a2a" }, z0 = -0.1, z1 = 0.6, trail = 0.5 },
  },
}

---------------------------------------------------------------------------
-- Beasts by family (0.74): every family a beast can belong to on Forever
-- gets its own look, so a boar, a cat, a vulture or a crab is known at a
-- glance. Each keeps the plan above (its element close round the bar, its
-- weapon out of it) but moves its own way: a boar charges along above the
-- name, a cat's claws rake, vultures circle, a raptor leaps at you, a core
-- hound's jaws hang under the bar.
---------------------------------------------------------------------------

-- Boars: ivory tusks heave up out of the bar and one charges across above
-- the name; dust kicked out from under it.
LOOKS.boar = {
  palette = "boar", fire = { "fff0d0", "e8a060", "a85a28", "4a2008" }, rainSet = "dust",
  rain = { "f8dcb0", "c8925a", "7a4a24", "2e1a0a" }, embers = "dust", emberRamp = { "f8e0c0", "c08a58", "5a3418" },
  wakeSet = "∴", wake = { "e8c8a0", "9a6a40", "2a1a0c" }, strideLen = 22, wakeMirror = true,
  layers = {
    { type = "figure", shapes = { "tusk" }, motion = "claw", rate = 1.0, size = 5, life = 1.4, reach = 0,
      z0 = -0.3, z1 = 0.9, anim = 3, pingpong = true, dissolve = "embers" },
    { type = "figure", shapes = { "tusk" }, motion = "crawl", rate = 0.25, size = 4, speed = 70, hop = 0.6,
      anim = 6, life = 3, z0 = -0.1, z1 = 0.4, facing = 1, dissolve = "rain" },
    { type = "rain", rate = 4, rate2 = 20, steps = 4, edge = 2, up = -0.5, spread = 1.1, fan = 0.8, size = 8,
      set = "dust", head = "fff0d8", z0 = -0.1, z1 = 0.7, trail = 0.6 },
  },
}

-- Cats: claw rakes ripping across the bar and off its ends, shadow curling
-- along its underside, a glint of night in its eyes' colour.
LOOKS.cat = {
  palette = "cat", fire = { "f0ecff", "b0a0f0", "6a50c8", "24185a" }, rainSet = "spark",
  rain = { "ffffff", "c8fff8", "6ad8e0", "1a4a6a" }, embers = "'.,`", emberRamp = { "ffffff", "c8fff8", "5ab8d0" },
  wakeSet = "'", wake = { "d8d0ff", "7a60d0", "1e1450" }, strideLen = 16,
  sign = { type = "figure", shapes = { "rake" }, motion = "claw", size = 5, life = 1.8, reach = 0, shapeSize = 5,
    z0 = -0.3, z1 = 0.6, anim = 3, dissolve = "rain" },
  layers = {
    { type = "figure", shapes = { "rake" }, motion = "flash", rate = 2.0, size = 6, life = 0.6, reach = 6,
      endShare = 0.6, z0 = -0.2, z1 = 1.0, dissolve = "rain" },
    { type = "figure", shapes = { "rake" }, motion = "claw", rate = 0.8, size = 6, life = 1.6, reach = 0,
      z0 = -0.3, z1 = 0.8, anim = 4, dissolve = "rain" },
    { type = "tendril", rate = 1.2, len0 = 5, len1 = 9, size = 8, curl = 1.6, up = -0.2, edge = 2, wave = 0.06,
      set = "~-'", pattern = "~-~'", tipSet = "'", ramp = { "c8b8ff", "6a50c8", "24185a" },
      tipRamp = { "ffffff", "b8fff4" }, life = 2.2, z0 = -0.1, z1 = 0.5 },
    { type = "rain", rate = 2, rate2 = 10, steps = 2, edge = 0, up = 0.3, spread = 1.0, size = 7, set = "spark",
      head = "ffffff", ramp = { "ffffff", "b8fff4", "3ae0d0" }, z0 = -0.1, z1 = 0.6, trail = 0.4 },
  },
}

-- Hyenas: bone-crushing jaws snapping up out of the bar, dust devils
-- spinning off its ends, spotted grit falling.
LOOKS.hyena = {
  palette = "hyena", fire = { "fff4d0", "e8c070", "a87428", "4a300c" }, rainSet = ".:;'",
  rain = { "f8e4b0", "c8964a", "6a4418", "2a1806" }, embers = "dust", emberRamp = { "f8e8c0", "c89a58", "5a3a14" },
  wakeSet = "∴", wake = { "e8c890", "8a6030", "2a1a08" }, strideLen = 18, wakeMirror = true,
  sign = { type = "figure", shapes = { "hackle" }, motion = "claw", size = 4.5, life = 1.4, reach = 0, shapeSize = 4,
    z0 = -0.3, z1 = 0.6, anim = 4, pingpong = true, dissolve = "embers" },
  layers = {
    { type = "figure", shapes = { "hackle" }, motion = "claw", rate = 1.0, size = 5, life = 1.4, reach = 0,
      z0 = -0.3, z1 = 0.9, anim = 5, pingpong = true, dissolve = "embers" },
    { type = "figure", shapes = { "hackle" }, motion = "flash", rate = 0.8, size = 4, life = 0.6, reach = 4,
      endShare = 1.0, z0 = -0.2, z1 = 0.9, anim = 6, dissolve = "embers" },
    { type = "tendril", rate = 1.0, len0 = 5, len1 = 9, size = 8, curl = 3.2, up = 1.0, edge = 3, wave = 0.05,
      set = ".:;'", pattern = ".:;:", tipSet = "'", ramp = { "f0d8a0", "a87830", "4a300c" },
      tipRamp = { "fff4d8", "e0b868" }, life = 1.8, z0 = -0.1, z1 = 0.6, zcurl = 2 },
    { type = "rain", rate = 3, rate2 = 14, steps = 4, edge = 2, up = -0.8, spread = 1.0, fan = 0.4, size = 8,
      set = ".:;'", head = "fff4d8", z0 = -0.1, z1 = 0.5, trail = 0.7 },
  },
}

-- Crabs: a pincer on each end of the bar, snapping, bubbles rising off its
-- top and sea water running off its underside.
LOOKS.crab = {
  palette = "crab", fire = { "ffe8e0", "ff9070", "d8401e", "6a1408" }, rainSet = "water",
  rain = { "ffffff", "a8f0f0", "40b8c8", "0a4050" }, embers = "°.o", emberRamp = { "ffffff", "c8fff8", "4ad8d0" },
  wakeSet = "~", wake = { "c8f8f8", "40b0c0", "0a3040" }, strideLen = 10,
  sign = { type = "figure", shapes = { "pincer" }, motion = "claw", size = 4.5, life = 1.4, reach = 0, shapeSize = 4,
    z0 = -0.3, z1 = 0.6, anim = 4, pingpong = true, dissolve = "rain" },
  layers = {
    { type = "figure", shapes = { "pincer" }, motion = "attach", size = 5, anim = 5, pingpong = true,
      anchors = { { -1, 3, true, 0.1 }, { 1, 3, false, 0.1 } }, lift = 1 },
    { type = "rain", rate = 4, rate2 = 14, steps = 3, edge = 1, up = 1.1, spread = 0.9, size = 7, set = "°.o",
      head = "ffffff", ramp = { "ffffff", "c8fff8", "4ad8d0" }, z0 = -0.1, z1 = 0.6, trail = 0.5 },
    { type = "rain", rate = 5, rate2 = 12, steps = 5, edge = 2, up = -1.4, spread = 0.4, fan = 0.2, size = 8,
      set = "water", head = "ffffff", z0 = -0.1, z1 = 0.4, trail = 0.9 },
  },
}

-- Tallstriders: long legs striding along above the name, a plume tossed up
-- off the bar's end, feathers drifting down.
LOOKS.tallstrider = {
  palette = "tallstrider", fire = { "fff4e8", "f0c8e0", "b080b8", "4a2a58" }, rainSet = "'`,",
  rain = { "fff8e0", "f0c890", "b07ab0", "3a2048" }, embers = "'`,", emberRamp = { "fff8e8", "f0c890", "a07090" },
  wakeSet = "v", wake = { "f0d8e8", "a070a8", "2a1830" }, strideLen = 34,
  sign = 1,
  layers = {
    { type = "figure", shapes = { "track" }, motion = "claw", rate = 0.8, size = 5, life = 2.2, reach = 0,
      z0 = -0.2, z1 = 0.6, anim = 1.4, dissolve = "rain" },
    { type = "figure", shapes = { "feather" }, motion = "flash", rate = 0.7, size = 4.5, life = 0.9, reach = 3,
      endShare = 1.0, z0 = -0.3, z1 = 0.6, anim = 4, dissolve = "rain" },
    { type = "rain", rate = 2, rate2 = 10, steps = 5, edge = 2, up = -0.5, spread = 1.0, fan = 0.5, curl = 0.8,
      size = 8, set = "'`,", head = "fffbe8", z0 = -0.1, z1 = 0.6, trail = 0.8 },
  },
}

-- Owls and hawks: a hooked beak stooping down off the bar's ends, talons
-- raking up out of it, silver down drifting off it.
LOOKS.birdofprey = {
  palette = "birdofprey", fire = { "f8f8ff", "c8ccdc", "8a8ea8", "2a2c40" }, rainSet = "'.,`",
  rain = { "ffffff", "d8dcec", "8a8ea8", "2a2c40" }, embers = "'.,`", emberRamp = { "ffffff", "fff0b0", "d0a040" },
  wakeSet = "v", wake = { "e8e0d0", "9a8468", "2a2014" }, strideLen = 26,
  sign = { type = "figure", shapes = { "beak" }, motion = "claw", size = 4.5, life = 1.6, reach = 0, shapeSize = 5,
    z0 = -0.3, z1 = 0.6, anim = 3, pingpong = true, dissolve = "rain" },
  layers = {
    { type = "figure", shapes = { "talon" }, motion = "claw", rate = 0.8, size = 4.5, life = 1.5, reach = 0,
      z0 = -0.3, z1 = 0.9, anim = 3, palette = "birdofprey", dissolve = "rain" },
    { type = "figure", shapes = { "beak" }, motion = "flash", rate = 0.9, size = 5, life = 0.7, reach = 4,
      endShare = 0.8, vy = -5, z0 = -0.2, z1 = 0.9, facing = -1, dissolve = "rain" },
    { type = "rain", rate = 3, rate2 = 12, steps = 5, edge = 3, up = -0.3, spread = 0.5, curl = 1.0, size = 8,
      set = "'.,`", head = "ffffff", z0 = -0.1, z1 = 0.7, trail = 0.7 },
  },
}

-- Raptors: the sickle claw leaps out of the bar and comes at you, sickle
-- slashes flash off its ends, blood-red streaks.
LOOKS.raptor = {
  palette = "raptor", fire = { "f0ffe0", "a0e070", "3a9a28", "10400c" }, rainSet = "!|/\\",
  rain = { "ffffff", "ffb0a0", "e0302a", "5a0808" }, embers = "embers", emberRamp = { "ffffff", "ff8a6a", "b01010" },
  wakeSet = "∴", wake = { "c8f0a0", "4a8a28", "10300a" }, strideLen = 20, wakeMirror = true,
  sign = { type = "figure", shapes = { "sickle" }, motion = "claw", size = 4.5, life = 1.5, reach = 0, shapeSize = 5,
    z0 = -0.3, z1 = 0.6, anim = 3, pingpong = true, dissolve = "embers" },
  layers = {
    { type = "figure", shapes = { "sickle" }, motion = "lunge", rate = 1.2, size = 5, life = 1.1, toward = 1.6,
      reach = 3, spread = 0.7, z0 = -0.1, z1 = 0.3, dissolve = "embers" },
    { type = "figure", shapes = { "sickle" }, motion = "flash", rate = 1.4, size = 4.5, life = 0.55, reach = 4,
      endShare = 1.0, z0 = -0.2, z1 = 0.9, dissolve = "none" },
    { type = "rain", rate = 2.5, rate2 = 16, steps = 3, edge = 3, up = 0.3, spread = 0.6, fan = 0.6, size = 7,
      set = "!|/\\", head = "ffffff", z0 = -0.1, z1 = 0.7, trail = 0.5 },
  },
}

-- Scorpids: a stinger arching up off each end of the bar, striking, red
-- venom dripping off its underside, sand blowing off its top.
LOOKS.scorpid = {
  palette = "scorpid", fire = { "fff8d8", "f0c870", "b07a18", "4a2e06" }, rainSet = "dust",
  rain = { "fff4d0", "e8c070", "a87a30", "3a2808" }, embers = "!:.'", emberRamp = { "ffe0d0", "ff4a3a", "800808" },
  wakeSet = ":", wake = { "f0d890", "a07a30", "2a1c06" }, strideLen = 12,
  sign = { type = "figure", shapes = { "stinger" }, motion = "claw", size = 4.5, life = 1.6, reach = 0, shapeSize = 5,
    z0 = -0.3, z1 = 0.6, anim = 3, pingpong = true, dissolve = "embers" },
  layers = {
    { type = "figure", shapes = { "stinger" }, motion = "attach", size = 5.5, anim = 2.2, pingpong = true,
      anchors = { { -1, 3, true, -0.2 }, { 1, 3, false, -0.2 } }, lift = 2 },
    { type = "rain", rate = 4, rate2 = 12, steps = 5, edge = 2, up = -1.5, spread = 0.3, fan = 0.2, size = 8,
      set = "!:.'", head = "ffd0c0", ramp = { "ffd0c0", "ff4a3a", "a00a0a", "300202" }, z0 = -0.1, z1 = 0.4,
      trail = 0.9 },
    { type = "rain", rate = 3, rate2 = 16, steps = 4, edge = 1, up = 0.4, spread = 1.0, curl = 0.6, size = 7,
      set = "dust", head = "fff8e0", z0 = -0.1, z1 = 0.5, trail = 0.6 },
  },
}

-- Carrion birds: vultures circling the plate on long fingered wings, grave
-- dust drifting down off the bar.
LOOKS.carrion = {
  palette = "carrion", fire = { "f0e8ec", "a890a0", "5a4458", "201420" }, rainSet = "ash",
  rain = { "f0e8e0", "a8988a", "5a4c44", "201814" }, embers = "ash", emberRamp = { "f0e8e0", "a8988a", "4a3c34" },
  wakeSet = "v", wake = { "d8c8d0", "7a5a78", "201420" }, strideLen = 28,
  sign = 1,
  layers = {
    { type = "figure", shapes = { "glide" }, motion = "orbit", rate = 0.45, size = 4.5, life = 6, radius = 28,
      height = 16, spin = 0.7, anim = 1.5, pingpong = true, depth = 1.2, bob = 3 },
    { type = "figure", shapes = { "talon" }, motion = "claw", rate = 0.6, size = 4.5, life = 1.5, reach = 0,
      z0 = -0.3, z1 = 0.8, anim = 3, dissolve = "rain" },
    { type = "rain", rate = 3, rate2 = 12, steps = 5, edge = 2, up = -1.0, spread = 0.8, fan = 0.3, size = 8,
      set = "ash", head = "fff8f0", z0 = -0.1, z1 = 0.5, trail = 0.9 },
  },
}

-- Wind serpents: a long feathered serpent riding the air round the plate,
-- lightning cracking off the bar's ends, sparks.
LOOKS.windserpent = {
  palette = "windserpent", fire = { "ffffff", "c8fff0", "5ae8c8", "0a5a50" }, rainSet = "storm",
  rain = { "ffffff", "fffcc0", "ffe02a", "8a6a04" }, embers = "spark", emberRamp = { "ffffff", "fff8a0", "e0c010" },
  wakeSet = "~", wake = { "c8fff0", "3ab8a8", "063a38" }, strideLen = 24,
  sign = { type = "figure", shapes = { "ribbon" }, motion = "orbit", size = 3.5, life = 6, radius = 18, shapeSize = 5,
    height = 10, spin = 1.2, anim = 3, loop = true, depth = 1.2, bob = 3 },
  layers = {
    { type = "figure", shapes = { "ribbon" }, motion = "orbit", rate = 0.6, size = 4, life = 4.5, radius = 20,
      height = 12, spin = 2.2, anim = 4, loop = true, depth = 1.3, bob = 4 },
    { type = "figure", shapes = { "bolt" }, motion = "flash", rate = 1.2, size = 4.5, life = 0.4, reach = 3,
      endShare = 1.0, z0 = -0.1, z1 = 0.8, dissolve = "rain" },
    { type = "rain", rate = 1.4, steps = 4, edge = 3, up = 0.3, spread = 0.5, fan = 0.6, size = 8, instant = true,
      zig = 1.1, trail = 0.35, head = "ffffff", set = "storm", ramp = { "ffffff", "fffcc0", "ffe02a", "a08008" },
      z0 = -0.1, z1 = 1.0 },
    { type = "rain", rate = 4, rate2 = 18, steps = 2, edge = 0, up = 0.6, spread = 0.9, size = 7, set = "spark",
      head = "ffffff", ramp = { "ffffff", "c8fff0", "3ae0c0" }, z0 = -0.1, z1 = 0.8, trail = 0.5 },
  },
}

-- Core hounds: magma seething round the bar, two heads' jaws hanging under
-- it, lava dripping off it.
LOOKS.corehound = {
  palette = "corehound", fire = { "fffbe0", "ffd040", "ff7010", "c02004", "3a0602" }, rainSet = "fireMid",
  rain = { "fff8d0", "ffb020", "e04a08", "4a0a02" }, embers = "embers", emberRamp = { "ffffff", "ffd040", "ff5010", "5a0a02" },
  wakeSet = "#%", wake = { "ffb030", "c03a08", "2a0402" }, strideLen = 20,
  sign = 2,
  layers = {
    aura({ baseSet = "=*+", midSet = "()^", tipSet = "'`.", rate = 24, h0 = 2, h1 = 4, embers = 1.4 }),
    { type = "figure", shapes = { "drip" }, motion = "hang", rate = 0.8, size = 5, life = 1.6, reach = 2,
      spread = 0.6, z0 = 0, z1 = 0.6, anim = 3, pingpong = true, dissolve = "embers" },
    { type = "rain", rate = 4, rate2 = 14, steps = 4, edge = 2, up = -1.3, spread = 0.4, fan = 0.2, size = 8,
      set = "fireMid", head = "ffffff", z0 = -0.1, z1 = 0.4, trail = 0.8 },
  },
}

-- Turtles: a plated shell heaves up out of the bar and settles, water
-- running off it, a bubble or two.
LOOKS.turtle = {
  palette = "turtle", fire = { "f0fff8", "a8e8d0", "3a9a88", "0a3a34" }, rainSet = "water",
  rain = { "ffffff", "a8f0e0", "2aa8a0", "0a3a3a" }, embers = "°.o", emberRamp = { "ffffff", "c8fff0", "4ac8b0" },
  wakeSet = "~", wake = { "c8f0e0", "3a9a88", "0a2a28" }, strideLen = 30,
  sign = { type = "figure", shapes = { "carapace" }, motion = "claw", size = 4.5, life = 2.4, reach = 0, shapeSize = 4,
    z0 = -0.3, z1 = 0.5, anim = 1.2, pingpong = true, spread = 0.6, dissolve = "rain" },
  layers = {
    { type = "figure", shapes = { "carapace" }, motion = "claw", rate = 0.5, size = 5, life = 2.6, reach = 0,
      z0 = -0.3, z1 = 0.6, anim = 1.2, pingpong = true, spread = 0.6, dissolve = "rain" },
    { type = "figure", shapes = { "beak" }, motion = "flash", rate = 0.9, size = 4.5, life = 0.5, reach = 3,
      endShare = 1.0, z0 = -0.2, z1 = 0.8, facing = -1, dissolve = "rain" },
    { type = "rain", rate = 6, rate2 = 14, steps = 5, edge = 2, up = -1.4, spread = 0.5, fan = 0.2, size = 8,
      set = "water", head = "ffffff", z0 = -0.1, z1 = 0.4, trail = 0.9 },
    { type = "rain", rate = 2, rate2 = 8, steps = 3, edge = 1, up = 1.0, spread = 0.7, size = 7, set = "°.o",
      head = "ffffff", ramp = { "ffffff", "c8fff0", "4ac8b0" }, z0 = -0.1, z1 = 0.5, trail = 0.5 },
  },
}

-- Gorillas: heavy blows landing on the bar, cracks running out and rock
-- thrown up, leaves shaken loose and falling.
LOOKS.gorilla = {
  palette = "gorilla", fire = { "f8f4ec", "c0bab0", "6a645c", "201e1a" }, rainSet = "dust",
  rain = { "f0e8d8", "b0a490", "5a5044", "1c1814" }, embers = "dust", emberRamp = { "fff0d8", "e0a050", "6a3a14" },
  wakeSet = "∴", wake = { "d8d0c4", "7a7064", "201c18" }, strideLen = 26, wakeMirror = true,
  sign = { type = "figure", shapes = { "quake" }, motion = "flash", size = 4.5, life = 1.3, reach = 0, shapeSize = 5,
    endShare = 0.0, spread = 0.6, z0 = -0.2, z1 = 0.6, dissolve = "embers" },
  layers = {
    { type = "figure", shapes = { "quake" }, motion = "flash", rate = 1.5, size = 5, life = 0.9, reach = 0,
      endShare = 0.0, spread = 0.7, z0 = -0.2, z1 = 0.8, dissolve = "embers" },
    { type = "figure", shapes = { "quake" }, motion = "flash", rate = 0.9, size = 4, life = 0.8, reach = 3,
      endShare = 1.0, z0 = -0.2, z1 = 0.7, dissolve = "embers" },
    { type = "rain", rate = 3, rate2 = 12, steps = 4, edge = 2, up = -0.9, spread = 1.1, fan = 0.6,
      size = 8, set = "dust", head = "fff0d8", z0 = -0.1, z1 = 0.6, trail = 0.7 },
  },
}

-- Totems: carved idols rise up out of the bar, runes lit, spirit fire low
-- round it and runes drifting up.
LOOKS.idol = {
  palette = "idol", fire = { "e8fff8", "7af8d8", "1ab89a", "0a4a3a" }, rainSet = "rune",
  rain = { "e8fff8", "7af8d8", "1ab89a", "0a3a30" }, embers = "*.'`", emberRamp = { "ffffff", "b8fff0", "3ae0c0" },
  wakeSet = "∴", wake = { "c8f0e0", "3a9a88", "0a2a28" }, strideLen = 30,
  sign = { type = "figure", shapes = { "idol" }, motion = "rise", size = 4, life = 2.4, reach = 2, shapeSize = 4,
    vy = 3, z0 = -0.3, z1 = 0.4, anim = 1.5, pingpong = true, sway = 1, dissolve = "rain" },
  layers = {
    aura({ baseSet = "*+.", midSet = "*+'", tipSet = "'.·", rate = 16, h0 = 2, h1 = 3, embers = 0.6 }),
    { type = "figure", shapes = { "idol" }, motion = "rise", rate = 0.5, size = 4.5, life = 2.4, reach = 2,
      vy = 3, z0 = -0.3, z1 = 0.4, anim = 1.5, pingpong = true, sway = 1, dissolve = "rain" },
    { type = "rain", rate = 2, rate2 = 8, steps = 3, edge = 1, up = 1.2, spread = 0.7, size = 7, set = "rune",
      head = "ffffff", z0 = -0.1, z1 = 0.5, trail = 0.6 },
  },
}

---------------------------------------------------------------------------
-- Stage C looks: demons by kind, humanoids by race and by calling,
-- elementals by element, the undead by kind, whelps and dragonspawn.
---------------------------------------------------------------------------

-- Imps: little firebolts whipping round the plate, a low flicker of fire on
-- it and sparks jumping off its ends.
LOOKS.imp = {
  palette = "imp", fire = { "fffbe0", "ffd84a", "ff8a1a", "c0300a", "4a0a02" }, rainSet = "spark",
  rain = { "fffbe0", "ffd040", "ff7a10", "6a1a04" }, embers = "embers", emberRamp = { "ffffff", "ffd84a", "ff6a10" },
  wakeSet = "'", wake = { "ffd84a", "c0500a", "3a0a02" }, strideLen = 14,
  sign = { type = "figure", shapes = { "firebolt" }, motion = "orbit", size = 3, life = 4, radius = 12, shapeSize = 5,
    height = 8, spin = 2.2, anim = 4, loop = true, depth = 1.1, bob = 2 },
  layers = {
    aura({ baseSet = "'.,", midSet = "^'`", tipSet = "'.", rate = 18, h0 = 2, h1 = 4, embers = 1.0 }),
    { type = "figure", shapes = { "firebolt" }, motion = "orbit", rate = 1.3, size = 3.5, life = 2.6, radius = 14,
      height = 10, spin = 2.8, anim = 5, loop = true, depth = 1.2, bob = 3 },
    { type = "figure", shapes = { "firebolt" }, motion = "flash", rate = 1.4, size = 3.5, life = 0.5, reach = 3,
      endShare = 1.0, z0 = -0.1, z1 = 0.8, anim = 5, loop = true, dissolve = "embers" },
  },
}

-- Voidwalkers: a cold violet murk round the plate, heavy iron cuffs hanging
-- from it with their broken links swinging.
LOOKS.voidwalker = {
  palette = "voidwalker", fire = { "e8e0ff", "9a7aff", "4a2aa0", "1a0a40", "06020e" }, rainSet = "smoke",
  rain = { "d8ccff", "8a6ae0", "3a1a8a", "0e0428" }, embers = "·.'", emberRamp = { "e8f4ff", "9ac0ff", "4a3ab0" },
  wakeSet = "~", wake = { "b8a8ff", "4a2aa0", "0e0428" }, strideLen = 26,
  sign = { type = "figure", shapes = { "cuff" }, motion = "hang", size = 4.5, life = 2.2, reach = 2, shapeSize = 5,
    spread = 0.5, z0 = 0, z1 = 0.5, anim = 2, pingpong = true, dissolve = "rain" },
  layers = {
    aura({ baseSet = "·.`", midSet = "·`", tipSet = ".·", rate = 20, h0 = 2, h1 = 4, embers = 0.5, sway = 3 }),
    { type = "figure", shapes = { "cuff" }, motion = "hang", rate = 0.7, size = 5, life = 2.0, reach = 2,
      spread = 0.6, z0 = 0, z1 = 0.6, anim = 2, pingpong = true, sway = 2, swayRate = 1.4, dissolve = "rain" },
    { type = "rain", rate = 2.5, rate2 = 10, steps = 5, edge = 2, up = -0.7, spread = 0.9, curl = 0.4, size = 8,
      set = "smoke", head = "e8e0ff", z0 = -0.1, z1 = 0.5, trail = 0.9 },
  },
}

-- Succubi: a rose haze on the plate, whips uncoiling off its ends and
-- cracking, wings lifting over the name.
LOOKS.succubus = {
  palette = "succubus", fire = { "ffe8f8", "ff9ae0", "e03aa8", "6a0a4a", "1a0212" }, rainSet = "·'.",
  rain = { "fff0fa", "ff9ae0", "c0208a", "3a0428" }, embers = "·'.", emberRamp = { "ffffff", "ffb0e8", "e03aa8" },
  wakeSet = "'", wake = { "ffb0e8", "c0208a", "3a0428" }, strideLen = 20,
  sign = { type = "figure", shapes = { "lash" }, motion = "flash", size = 4.5, life = 0.8, reach = 3, shapeSize = 5,
    endShare = 1.0, z0 = -0.1, z1 = 0.6, dissolve = "rain" },
  layers = {
    aura({ baseSet = "·'.", midSet = "'·", tipSet = "'·", rate = 16, h0 = 2, h1 = 3, embers = 0.6, sway = 3 }),
    { type = "figure", shapes = { "lash" }, motion = "flash", rate = 1.5, size = 5.5, life = 0.7, reach = 3,
      endShare = 1.0, z0 = -0.1, z1 = 0.8, dissolve = "rain" },
    { type = "figure", shapes = { "lash" }, motion = "claw", rate = 0.7, size = 5.5, life = 1.4, reach = 0,
      z0 = -0.3, z1 = 0.8, anim = 3, pingpong = true, dissolve = "rain" },
    { type = "rain", rate = 2, rate2 = 8, steps = 3, edge = 0, up = -0.4, spread = 1.0, size = 7, set = "·'.",
      head = "ffffff", z0 = -0.1, z1 = 0.6, trail = 0.6 },
  },
}

-- Doomguard and infernals: fel fire hugging the plate and a flame-edged
-- greatblade forming over it.
LOOKS.doomguard = {
  palette = "doomguard", fire = FELFIRE, rainSet = "embers",
  rain = { "f4ffe0", "c8ff4a", "5ae01a", "0a3a06" }, embers = "embers", emberRamp = { "f4ffe0", "c8ff4a", "3ab010" },
  wakeSet = "#", wake = { "c8ff4a", "3a9a10", "0a2a04" }, strideLen = 24,
  sign = { type = "figure", shapes = { "greatblade" }, motion = "claw", size = 5, life = 2.0, reach = 0, shapeSize = 4,
    z0 = -0.3, z1 = 0.6, anim = 2, pingpong = true, dissolve = "embers" },
  layers = {
    aura({ baseSet = "^*`", midSet = "^`.", rate = 26, h0 = 3, h1 = 5, embers = 1.2 }),
    { type = "figure", shapes = { "greatblade" }, motion = "claw", rate = 0.6, size = 6, life = 2.0, reach = 0,
      z0 = -0.3, z1 = 0.8, anim = 2, pingpong = true, dissolve = "embers" },
    { type = "rain", rate = 3, rate2 = 12, steps = 4, edge = 1, up = 1.1, spread = 0.8, size = 7, set = "embers",
      head = "ffffff", z0 = -0.1, z1 = 0.6, trail = 0.7 },
  },
}

-- Paladins and priests among the enemy: kite shields of gold rising over
-- the plate, light falling on it.
LOOKS.zealot = {
  palette = "zealot", fire = HOLYFIRE, rainSet = "holy",
  rain = { "ffffff", "fff4c0", "ffd060", "6a4a08" }, embers = "spark", emberRamp = { "ffffff", "fff4c0", "ffd060" },
  wakeSet = "+", wake = { "fff4c0", "d0a020", "3a2604" }, strideLen = 22,
  sign = { type = "figure", shapes = { "aegis" }, motion = "claw", size = 4.5, life = 2.0, reach = 0, shapeSize = 4,
    z0 = -0.3, z1 = 0.6, anim = 2, pingpong = true, dissolve = "rain" },
  layers = {
    aura({ baseSet = "'.·", midSet = "|'", tipSet = "'.", rate = 16, h0 = 2, h1 = 4, embers = 0.6 }),
    { type = "figure", shapes = { "aegis" }, motion = "claw", rate = 0.6, size = 5, life = 2.0, reach = 0,
      z0 = -0.3, z1 = 0.8, anim = 2, pingpong = true, dissolve = "rain" },
    { type = "rain", rate = 3, rate2 = 12, steps = 5, edge = 1, up = -1.0, spread = 0.9, size = 8, set = "holy",
      head = "ffffff", z0 = -0.1, z1 = 0.6, trail = 0.8 },
  },
}

-- Rogues among the enemy: knives fanned out off the plate's ends and over
-- it, poison running off and a drift of smoke.
LOOKS.cutthroat = {
  palette = "cutthroat", fire = { "f0fff0", "a8c8a8", "4a5a4a", "141c14" }, rainSet = "smoke",
  rain = { "e8f0f0", "8a9a9a", "3a4646", "0e1414" }, embers = "'.", emberRamp = { "f4ffe0", "c8ff6a", "4a9a10" },
  wakeSet = ".", wake = { "a8b8b8", "3a4646", "0e1414" }, strideLen = 22,
  sign = { type = "figure", shapes = { "knives" }, motion = "flash", size = 4, life = 0.8, reach = 3, shapeSize = 5,
    endShare = 1.0, z0 = -0.1, z1 = 0.6, dissolve = "none" },
  layers = {
    { type = "figure", shapes = { "knives" }, motion = "flash", rate = 1.8, size = 5.5, life = 0.6, reach = 3,
      endShare = 1.0, z0 = -0.1, z1 = 0.8, dissolve = "none" },
    { type = "figure", shapes = { "knives" }, motion = "flash", rate = 0.9, size = 5, life = 0.8, reach = 4,
      endShare = 0.0, spread = 0.6, z0 = -0.1, z1 = 0.6, dissolve = "none" },
    { type = "rain", rate = 2, rate2 = 9, steps = 4, edge = 2, up = -1.2, spread = 0.7, size = 7, set = "'.,",
      head = "f4ffe0", ramp = { "f4ffe0", "c8ff6a", "4a9a10", "0e2a04" }, z0 = -0.1, z1 = 0.4, trail = 0.7 },
    { type = "rain", rate = 2, rate2 = 8, steps = 6, edge = 0, up = 0.3, spread = 1.0, curl = 0.7, size = 8,
      set = "smoke", head = "c8d0d0", z0 = -0.1, z1 = 0.5, trail = 0.9 },
  },
}

-- Mages among the enemy: a staff forming over the plate, its stone lit,
-- frostbolts circling and frost falling.
LOOKS.conjurer = {
  palette = "conjurer", fire = FROSTFIRE, rainSet = "frost",
  rain = { "ffffff", "d0f4ff", "7ac8ff", "1a3a8a" }, embers = "frost", emberRamp = { "ffffff", "d0f4ff", "7ac8ff" },
  wakeSet = "*", wake = { "d0f4ff", "4a7ad0", "0e1a3a" }, strideLen = 22,
  sign = { type = "figure", shapes = { "stave" }, motion = "claw", size = 4.5, life = 2.0, reach = 0, shapeSize = 5,
    z0 = -0.3, z1 = 0.6, anim = 2, pingpong = true, dissolve = "rain" },
  layers = {
    aura({ baseSet = "*·.", midSet = "*'", tipSet = "'.", rate = 14, h0 = 2, h1 = 3, embers = 0.5 }),
    { type = "figure", shapes = { "stave" }, motion = "claw", rate = 0.6, size = 5.5, life = 2.0, reach = 0,
      z0 = -0.3, z1 = 0.8, anim = 2, pingpong = true, dissolve = "rain" },
    { type = "figure", shapes = { "firebolt" }, palette = "frostbolt", motion = "orbit", rate = 0.8, size = 3.5,
      life = 3.0, radius = 16, height = 10, spin = 2.0, anim = 4, loop = true, depth = 1.2, bob = 2 },
    { type = "rain", rate = 2.5, rate2 = 10, steps = 4, edge = 1, up = -0.8, spread = 0.9, size = 7, set = "frost",
      head = "ffffff", z0 = -0.1, z1 = 0.5, trail = 0.7 },
  },
}

-- Murlocs: sea-green fins standing up out of the plate, the sea running
-- off it.
LOOKS.murloc = {
  palette = "murloc", fire = { "e8fff8", "8af0d8", "2ab8a0", "0a4a40", "021410" }, rainSet = "water",
  rain = { "f0fffa", "8af0d8", "1a9a80", "063a30" }, embers = "°.", emberRamp = { "ffffff", "b0fff0", "2ab8a0" },
  wakeSet = "~", wake = { "8af0d8", "1a9a80", "063a30" }, strideLen = 16, wakeMirror = true,
  sign = { type = "figure", shapes = { "fin" }, motion = "claw", size = 4, life = 1.6, reach = 0, shapeSize = 4,
    z0 = -0.3, z1 = 0.6, anim = 3, pingpong = true, dissolve = "rain" },
  layers = {
    aura({ baseSet = "·.~", midSet = "·~", tipSet = "'.", rate = 18, h0 = 2, h1 = 3, embers = 0.4, sway = 3 }),
    { type = "figure", shapes = { "fin" }, motion = "claw", rate = 0.9, size = 4.5, life = 1.5, reach = 0,
      z0 = -0.3, z1 = 0.8, anim = 3, pingpong = true, dissolve = "rain" },
    { type = "rain", rate = 3, rate2 = 12, steps = 4, edge = 0, up = -1.2, spread = 0.8, size = 7, set = "water",
      head = "ffffff", z0 = -0.1, z1 = 0.5, trail = 0.8 },
  },
}

-- Quilboar: sprays of banded quills bristling out of the plate and off its
-- ends, dust kicked up.
LOOKS.quilboar = {
  palette = "quilboar", fire = { "fff0d8", "d8b080", "8a5a2a", "2a1608" }, rainSet = "dust",
  rain = { "fff0d8", "c8a070", "6a4a24", "1c1208" }, embers = "dust", emberRamp = { "fff0d8", "e0a060", "8a4a1a" },
  wakeSet = "∴", wake = { "d8b080", "6a4a24", "1c1208" }, strideLen = 22, wakeMirror = true,
  sign = { type = "figure", shapes = { "quill" }, motion = "claw", size = 4, life = 1.5, reach = 0, shapeSize = 5,
    z0 = -0.3, z1 = 0.6, anim = 3, pingpong = true, dissolve = "embers" },
  layers = {
    { type = "figure", shapes = { "quill" }, motion = "claw", rate = 0.9, size = 5, life = 1.5, reach = 0,
      z0 = -0.3, z1 = 0.8, anim = 3, pingpong = true, dissolve = "embers" },
    { type = "figure", shapes = { "quill" }, motion = "flash", rate = 0.9, size = 4, life = 0.6, reach = 3,
      endShare = 1.0, z0 = -0.2, z1 = 0.8, dissolve = "embers" },
    { type = "rain", rate = 3, rate2 = 12, steps = 4, edge = 2, up = -0.9, spread = 1.0, fan = 0.5, size = 8,
      set = "dust", head = "fff0d8", z0 = -0.1, z1 = 0.6, trail = 0.7 },
  },
}

-- Harpies: wings stooping over the plate and off its ends, claws at their
-- wrists, a violet wind driving across it.
LOOKS.harpy = {
  palette = "harpy", fire = { "faf0ff", "d0a0f0", "8a4ac0", "2a0a48" }, rainSet = "storm",
  rain = { "faf0ff", "d0a0f0", "7a3aa8", "200838" }, embers = "'.", emberRamp = { "ffffff", "e8c8ff", "a060e0" },
  wakeSet = "v", wake = { "d0a0f0", "7a3aa8", "200838" }, strideLen = 24,
  sign = { type = "figure", shapes = { "swoop" }, motion = "claw", size = 4.5, life = 1.6, reach = 0, shapeSize = 5,
    z0 = -0.3, z1 = 0.6, anim = 3, pingpong = true, dissolve = "rain" },
  layers = {
    { type = "figure", shapes = { "swoop" }, motion = "claw", rate = 0.8, size = 5.5, life = 1.6, reach = 0,
      z0 = -0.3, z1 = 0.8, anim = 3, pingpong = true, dissolve = "rain" },
    { type = "figure", shapes = { "swoop" }, motion = "flash", rate = 0.7, size = 4.5, life = 0.7, reach = 3,
      endShare = 1.0, z0 = -0.2, z1 = 0.8, dissolve = "rain" },
    { type = "rain", rate = 2, rate2 = 6, steps = 4, edge = 0, up = 0.1, spread = 1.0, fan = 0.8, curl = 0.3,
      size = 7, set = "storm", head = "ffffff", z0 = -0.1, z1 = 0.6, trail = 0.6 },
  },
}

-- Fire elementals: a tall white-gold blaze on the plate, tongues of flame
-- twisting up out of it.
LOOKS.blaze = {
  palette = "blaze", fire = { "ffffff", "fff4a0", "ffc030", "ff7010", "a02a04" }, rainSet = "embers",
  rain = { "ffffff", "fff0a0", "ffa020", "6a1a02" }, embers = "embers", emberRamp = { "ffffff", "fff4a0", "ffa020", "8a2a04" },
  wakeSet = "^", wake = { "fff4a0", "ff8a10", "4a0a02" }, strideLen = 20,
  sign = { type = "figure", shapes = { "tongue" }, motion = "rise", size = 4, life = 1.8, reach = 2, shapeSize = 5,
    vy = 3, z0 = -0.3, z1 = 0.4, anim = 3, loop = true, sway = 1.5, dissolve = "embers" },
  layers = {
    aura({ baseSet = "^*`", midSet = "^`*", rate = 32, h0 = 4, h1 = 6, embers = 1.4 }),
    { type = "figure", shapes = { "tongue" }, motion = "rise", rate = 1.0, size = 5, life = 1.6, reach = 2,
      vy = 4, z0 = -0.3, z1 = 0.6, anim = 3, loop = true, sway = 2, dissolve = "embers" },
  },
}

-- Water elementals: waves climbing out of the plate and curling over,
-- spray off their crests, water streaming down.
LOOKS.surge = {
  palette = "surge", fire = { "ffffff", "c8f4ff", "5ac8f0", "0a5aa0", "021a3a" }, rainSet = "water",
  rain = { "ffffff", "b0ecff", "3aa8e8", "0a3a6a" }, embers = "°.", emberRamp = { "ffffff", "c8f4ff", "5ac8f0" },
  wakeSet = "~", wake = { "b0ecff", "2a8ad0", "0a2a4a" }, strideLen = 24,
  sign = { type = "figure", shapes = { "wave" }, motion = "claw", size = 4.5, life = 1.8, reach = 0, shapeSize = 4,
    z0 = -0.3, z1 = 0.6, anim = 2.5, pingpong = true, dissolve = "rain" },
  layers = {
    aura({ baseSet = "·.~", midSet = "·~", tipSet = "'.", rate = 20, h0 = 2, h1 = 4, embers = 0.5, sway = 3 }),
    { type = "figure", shapes = { "wave" }, motion = "claw", rate = 0.8, size = 5.5, life = 1.8, reach = 0,
      z0 = -0.3, z1 = 0.8, anim = 2.5, pingpong = true, dissolve = "rain" },
    { type = "rain", rate = 3, rate2 = 12, steps = 5, edge = 0, up = -1.2, spread = 0.9, size = 7, set = "water",
      head = "ffffff", z0 = -0.1, z1 = 0.5, trail = 0.8 },
  },
}

-- Earth elementals: rubble circling the plate, fire in its cracks, stones
-- breaking off its ends and grit falling.
LOOKS.rubble = {
  palette = "rubble", fire = { "fff0d0", "ffb040", "d0600a", "4a1a04" }, rainSet = "dust",
  rain = { "f0e4d0", "b8a280", "6a5840", "1c140c" }, embers = "dust", emberRamp = { "fff0d0", "e0a050", "6a3a14" },
  wakeSet = "∴", wake = { "d8c8b0", "6a5840", "1c140c" }, strideLen = 28,
  sign = { type = "figure", shapes = { "chunk" }, motion = "orbit", size = 3.5, life = 6, radius = 14, shapeSize = 4,
    height = 10, spin = 0.8, anim = 1.5, pingpong = true, depth = 1.1, bob = 2 },
  layers = {
    { type = "figure", shapes = { "chunk" }, motion = "orbit", rate = 1.0, size = 5, life = 5, radius = 20,
      height = 12, spin = 0.9, anim = 1.5, pingpong = true, depth = 1.2, bob = 2 },
    { type = "figure", shapes = { "chunk" }, motion = "flash", rate = 1.0, size = 4, life = 0.9, reach = 3,
      endShare = 1.0, vy = -8, z0 = -0.2, z1 = 0.7, dissolve = "rain" },
    { type = "rain", rate = 3, rate2 = 12, steps = 4, edge = 2, up = -1.0, spread = 1.0, fan = 0.4, size = 8,
      set = "dust", head = "fff0d8", z0 = -0.1, z1 = 0.6, trail = 0.7 },
  },
}

-- Ghouls, zombies and abominations: a sick green reek on the plate and grave
-- rags hanging from it, stirring.
LOOKS.ghoul = {
  palette = "ghoul", fire = { "f4ffd0", "d0f06a", "8ab02a", "2a4008", "0a1202" }, rainSet = "smoke",
  rain = { "f0ffd0", "b0d070", "5a7a2a", "141e06" }, embers = "·.", emberRamp = { "f4ffd0", "c8e870", "6a8a20" },
  wakeSet = ":", wake = { "b0d070", "4a6a1a", "141e06" }, strideLen = 24, wakeMirror = true,
  sign = { type = "figure", shapes = { "blight" }, motion = "hang", size = 4.5, life = 2.0, reach = 2, shapeSize = 5,
    spread = 0.5, z0 = 0, z1 = 0.5, anim = 2, pingpong = true, dissolve = "rain" },
  layers = {
    aura({ baseSet = "·.:", midSet = "·:", tipSet = "·.", rate = 20, h0 = 2, h1 = 4, embers = 0.6, sway = 3 }),
    { type = "figure", shapes = { "blight" }, motion = "hang", rate = 0.8, size = 5, life = 2.0, reach = 2,
      spread = 0.7, z0 = 0, z1 = 0.6, anim = 2, pingpong = true, sway = 2, swayRate = 1.2, dissolve = "rain" },
    { type = "rain", rate = 2, rate2 = 8, steps = 5, edge = 0, up = 0.5, spread = 0.9, curl = 0.5, size = 8,
      set = "smoke", head = "f4ffd0", z0 = -0.1, z1 = 0.5, trail = 0.9 },
  },
}

-- Ghosts, wraiths and banshees: pale wisps rising slow off the plate and
-- drifting, a cold glow on it.
LOOKS.specter = {
  palette = "specter", fire = { "ffffff", "d8f8ff", "8ad0e8", "2a5a70", "0a1a22" }, rainSet = "°·.",
  rain = { "ffffff", "d8f8ff", "8ad0e8", "1a3a4a" }, embers = "°·", emberRamp = { "ffffff", "d8f8ff", "8ad0e8" },
  wakeSet = "·", wake = { "d8f8ff", "5a9ab8", "0a1a22" }, strideLen = 30,
  sign = { type = "figure", shapes = { "wisp" }, motion = "rise", size = 3.5, life = 2.6, reach = 2, shapeSize = 5,
    vy = 5, sway = 2.5, swayRate = 1.4, z0 = -0.3, z1 = 0.4, anim = 2, loop = true, dissolve = "rain" },
  layers = {
    aura({ baseSet = "·'.", midSet = "'·", tipSet = "·.", rate = 16, h0 = 2, h1 = 4, embers = 0.6, sway = 3 }),
    { type = "figure", shapes = { "wisp" }, motion = "rise", rate = 0.9, size = 4.5, life = 2.6, reach = 2,
      vy = 6, sway = 3, swayRate = 1.5, z0 = -0.3, z1 = 0.6, anim = 2, loop = true, dissolve = "rain" },
    { type = "rain", rate = 2, rate2 = 8, steps = 4, edge = 1, up = 1.0, spread = 0.8, size = 7, set = "°·.",
      head = "ffffff", z0 = -0.1, z1 = 0.5, trail = 0.7 },
  },
}

-- Necromancers and liches: a ward of the dead forming over the plate,
-- turning, soulfire low on it and bone-dust rising.
LOOKS.necro = {
  palette = "necro", fire = SOULFIRE, rainSet = "bone",
  rain = { "f0fff4", "8affc0", "1aa860", "063a20" }, embers = "·.'", emberRamp = { "ffffff", "8affc0", "2ac880" },
  wakeSet = "|", wake = { "8affc0", "1aa860", "04140a" }, strideLen = 24,
  sign = { type = "figure", shapes = { "sigil" }, motion = "claw", size = 4.5, life = 2.2, reach = 0, shapeSize = 5,
    z0 = -0.3, z1 = 0.6, anim = 1.5, pingpong = true, dissolve = "rain" },
  layers = {
    aura({ baseSet = "'.·", midSet = "|'", tipSet = "'.", rate = 18, h0 = 2, h1 = 4, embers = 0.6 }),
    { type = "figure", shapes = { "sigil" }, motion = "claw", rate = 0.5, size = 5.5, life = 2.2, reach = 0,
      z0 = -0.3, z1 = 0.8, anim = 1.5, pingpong = true, dissolve = "rain" },
    { type = "rain", rate = 2.5, rate2 = 10, steps = 4, edge = 1, up = 1.0, spread = 0.8, size = 7, set = "bone",
      head = "ffffff", z0 = -0.1, z1 = 0.6, trail = 0.7 },
  },
}

-- Whelps: small wings beating over the plate, little firebolts darting
-- round it.
LOOKS.whelp = {
  palette = "whelp", fire = DRAGONFIRE, rainSet = "embers",
  rain = { "fffbe0", "ffd040", "ff8010", "6a0e04" }, embers = "embers", emberRamp = { "ffffff", "ffd040", "ff6010" },
  wakeSet = "^", wake = { "ffa060", "c0400a", "3a0a02" }, strideLen = 16,
  sign = { type = "figure", shapes = { "batwing" }, motion = "claw", size = 3.5, life = 1.3, reach = 0, shapeSize = 5,
    z0 = -0.3, z1 = 0.6, anim = 6, pingpong = true, dissolve = "embers" },
  layers = {
    { type = "figure", shapes = { "batwing" }, motion = "claw", rate = 1.0, size = 4, life = 1.3, reach = 0,
      z0 = -0.3, z1 = 0.8, anim = 6, pingpong = true, dissolve = "embers" },
    { type = "figure", shapes = { "firebolt" }, motion = "orbit", rate = 0.9, size = 3, life = 2.4, radius = 12,
      height = 8, spin = 3.0, anim = 5, loop = true, depth = 1.1, bob = 2 },
    { type = "rain", rate = 2.5, rate2 = 10, steps = 3, edge = 1, up = 1.1, spread = 0.7, size = 7, set = "embers",
      head = "ffffff", z0 = -0.1, z1 = 0.5, trail = 0.6 },
  },
}

-- Dragonspawn and drakonids: dragonfire low on the plate, a halberd forming
-- over it and wings snapping open off its ends.
LOOKS.drakonid = {
  palette = "drakonid", fire = DRAGONFIRE, rainSet = "embers",
  rain = { "fffbe0", "ffd040", "ff8010", "6a0e04" }, embers = "embers", emberRamp = { "fffbe0", "ffb030", "d8300a" },
  wakeSet = "#", wake = { "ff8010", "8a1a04", "2a0402" }, strideLen = 26,
  sign = { type = "figure", shapes = { "halberd" }, motion = "claw", size = 5, life = 2.0, reach = 0, shapeSize = 6,
    z0 = -0.3, z1 = 0.6, anim = 2, pingpong = true, dissolve = "embers" },
  layers = {
    aura({ baseSet = "^*`", midSet = "^`.", rate = 22, h0 = 2, h1 = 4, embers = 1.0 }),
    { type = "figure", shapes = { "halberd" }, motion = "claw", rate = 0.6, size = 6, life = 2.0, reach = 0,
      z0 = -0.3, z1 = 0.8, anim = 2, pingpong = true, dissolve = "embers" },
    { type = "figure", shapes = { "batwing" }, motion = "flash", rate = 0.6, size = 5, life = 0.8, reach = 3,
      endShare = 1.0, z0 = -0.2, z1 = 0.8, anim = 4, dissolve = "embers" },
  },
}

---------------------------------------------------------------------------
-- Which look for which mob.
---------------------------------------------------------------------------
-- Creature types, as UnitCreatureType returns them on an English client.
-- Other languages fall through to the class lookup or a neutral look.
-- Critters and pets get nothing.
Themes.BY_CREATURE = {
  Demon = "hellfire", Undead = "bone", Elemental = "tempest", Giant = "monolith",
  Dragonkin = "wyrmfire", Mechanical = "circuit", Humanoid = "warband", Aberration = "void",
  ["Not specified"] = "void", ["Gas Cloud"] = "tempest", Totem = "idol", Beast = "wild",
}
Themes.NONE = { Critter = true, ["Wild Pet"] = true, ["Non-combat Pet"] = true }
-- Beast families (UnitCreatureFamily).
Themes.BY_FAMILY = {
  Wolf = "fang", Fox = "fang", Devilsaur = "fang", Cat = "cat", Hyena = "hyena", Raptor = "raptor",
  Bear = "brute", Rhino = "brute", Ravager = "brute", Clefthoof = "brute", Boar = "boar", Gorilla = "gorilla",
  Spider = "venom", Silithid = "venom", Wasp = "venom", ["Nether Ray"] = "venom", Scorpid = "scorpid",
  Bat = "gale", Dragonhawk = "gale", Owl = "birdofprey", ["Bird of Prey"] = "birdofprey",
  ["Carrion Bird"] = "carrion", ["Wind Serpent"] = "windserpent", Tallstrider = "tallstrider",
  Crocolisk = "tide", Serpent = "tide", Crab = "crab", Turtle = "turtle",
  ["Core Hound"] = "corehound", Felhunter = "felfire",
  -- demons carry a family too
  Imp = "imp", Voidwalker = "voidwalker", Succubus = "succubus", Doomguard = "doomguard", Felguard = "doomguard",
  Infernal = "doomguard",
}
-- Player classes (UnitClass's second return).
Themes.BY_CLASS = {
  WARRIOR = "steel", PALADIN = "radiant", HUNTER = "fang", ROGUE = "shade", PRIEST = "radiant",
  SHAMAN = "tempest", MAGE = "arcane", WARLOCK = "hellfire", DRUID = "bloom", DEATHKNIGHT = "rime",
  MONK = "jade", DEMONHUNTER = "felfire", EVOKER = "wyrmfire",
}

Themes.ORDER = { "hellfire", "felfire", "bone", "rime", "fang", "brute", "venom", "gale", "tide", "wild",
  "tempest", "monolith", "wyrmfire", "circuit", "warband", "void", "radiant", "shade", "arcane", "bloom",
  "jade", "steel", "boar", "cat", "hyena", "crab", "tallstrider", "birdofprey", "raptor", "scorpid", "carrion",
  "windserpent", "corehound", "turtle", "gorilla", "idol", "imp", "voidwalker", "succubus", "doomguard",
  "zealot", "cutthroat", "conjurer", "murloc", "quilboar", "harpy", "blaze", "surge", "rubble", "ghoul", "specter",
  "necro", "whelp", "drakonid" }

-- Creature types by their ID (UnitCreatureType's second return, where the
-- game gives one), so a client in another language still gets the right look.
Themes.TYPE_BY_ID = {
  [1] = "Beast", [2] = "Dragonkin", [3] = "Demon", [4] = "Elemental", [5] = "Giant", [6] = "Undead",
  [7] = "Humanoid", [8] = "Critter", [9] = "Mechanical", [10] = "Not specified", [11] = "Totem",
  [12] = "Non-combat Pet", [13] = "Gas Cloud", [14] = "Wild Pet", [15] = "Aberration",
}
-- Beast families by their ID (UnitCreatureFamily's second return, where given).
Themes.FAMILY_BY_ID = {
  [1] = "Wolf", [2] = "Cat", [3] = "Spider", [4] = "Bear", [5] = "Boar", [6] = "Crocolisk", [7] = "Carrion Bird",
  [8] = "Crab", [9] = "Gorilla", [11] = "Raptor", [12] = "Tallstrider", [15] = "Felhunter", [20] = "Scorpid",
  [21] = "Turtle", [24] = "Bat", [25] = "Hyena", [26] = "Owl", [27] = "Wind Serpent", [30] = "Dragonhawk",
  [31] = "Ravager", [34] = "Nether Ray", [35] = "Serpent", [39] = "Devilsaur", [41] = "Silithid", [43] = "Rhino",
  [44] = "Wasp", [45] = "Core Hound",
  [16] = "Voidwalker", [17] = "Succubus", [19] = "Doomguard", [23] = "Imp", [29] = "Felguard",
}

-- Within a creature type, the mob's name tells more: an elemental of fire
-- or of stone, a ghoul or a ghost. Read once, when its plate comes in, and
-- only on an English client (other names fall through to the type's look).
-- Each entry: a look and the words that call for it. A word matches a whole
-- word in the name; a word ending in * matches any word starting with it.
-- The first entry that matches wins.
Themes.BY_NAME = {
  Elemental = {
    { "tempest", { "whirlwind*", "cyclone*", "dust devil" } },
    { "surge", { "water*", "tide*", "tidal*", "wave*", "sea", "seas", "brine*", "aqua*", "torrent*", "whirlpool*", "ocean*",
      "deep*", "rain*", "geyser*", "bog*", "swamp*", "mud*", "ooze*" } },
    { "blaze", { "fire*", "flame*", "blaze*", "ember*", "inferno*", "magma*", "lava*", "pyro*", "scorch*",
      "burning", "cinder*", "smolder*", "searing", "molten*", "spark*", "ash*", "sulfur*" } },
    { "rime", { "ice*", "frost*", "snow*", "glacial*", "glacier*", "rime*", "hail*", "chill*", "winter*" } },
    { "rubble", { "earth*", "rock*", "stone*", "boulder*", "crag*", "granite*", "obsidian*", "rumbl*", "crystal*",
      "shale*", "gravel*", "pebble*", "landslide*", "avalanche*", "quake*", "tremor*", "basalt*", "slate*",
      "rubble*", "geode*", "ore*" } },
    { "tempest", { "air*", "wind*", "storm*", "gust*", "dust*", "thunder*", "lightning*", "tempest*", "zephyr*",
      "breeze*", "squall*", "sky*", "cloud*", "vortex*", "gale*" } },
  },
  Undead = {
    { "necro", { "necromancer*", "lich*", "necrolyte*", "deathspeaker*", "shadowcaster*", "darkcaster*",
      "bonecaller*", "deathcaller*", "ritualist*", "summoner*", "death knight*", "deathknight*", "dreadmage*" } },
    { "specter", { "ghost*", "spirit*", "wraith*", "banshee*", "phantom*", "spectr*", "specter*", "apparition*",
      "haunt*", "wail*", "shade*", "soul*", "eidolon*", "poltergeist*", "geist*", "spook*", "revenant*",
      "phantasm*", "wisp*", "shadow*" } },
    { "ghoul", { "ghoul*", "zombie*", "ghast*", "rotting", "rotted", "rot", "plague*", "flesh*", "abomination*",
      "putrid*", "fester*", "diseased", "blighted", "corpse*", "carrion*", "gravedigger*", "stitched", "patchwork",
      "rotting*", "bile*", "sludge*", "maggot*", "grub*", "ravenous" } },
  },
  Demon = {
    { "imp", { "imp", "imps", "imp's" } },
    { "voidwalker", { "voidwalker*", "void*" } },
    { "succubus", { "succubus", "succubi", "sayaad", "temptress*", "seductress*" } },
    { "doomguard", { "doomguard*", "infernal*", "felguard*", "doomlord*" } },
  },
  Humanoid = {
    { "murloc", { "murloc*", "mur'*" } },
    { "harpy", { "harpy", "harpies", "witchwing", "windfury", "bloodfury", "wind witch", "screecher*" } },
    { "quilboar", { "quilboar*", "razormane", "bristleback", "death's head", "deathshead" } },
  },
  Dragonkin = {
    { "whelp", { "whelp*", "hatchling*", "wyrmling*", "welp*", "broodling*", "dragonling*" } },
    { "drakonid", { "dragonspawn*", "drakonid*", "wyrmkin*", "wyrmguard*", "scalebane*", "flamescale*",
      "legionnaire*", "spellbinder*", "drakin*", "blackwing*", "wyrmcult*" } },
  },
}
-- Within a creature type, an NPC's class (UnitClass for the mob itself;
-- on the classic clients most mobs read as warriors, a few as paladins,
-- rogues or mages).
Themes.BY_NPC_CLASS = {
  Humanoid = { PALADIN = "zealot", PRIEST = "zealot", ROGUE = "cutthroat", MAGE = "conjurer", WARLOCK = "conjurer" },
  Undead = { MAGE = "necro", WARLOCK = "necro", PRIEST = "necro" },
}

-- Does a name (already in lower case) hold one of the words?
local function nameHas(low, words)
  for i = 1, #words do
    local w = words[i]
    local prefix = w:sub(-1) == "*"
    if prefix then w = w:sub(1, -2) end
    local from = 1
    while true do
      local a, b = low:find(w, from, true)
      if not a then break end
      local before = a == 1 and "" or low:sub(a - 1, a - 1)
      local after = low:sub(b + 1, b + 1)
      if not before:find("%a") and (prefix or not after:find("%a")) then return true end
      from = a + 1
    end
  end
  return false
end
Themes.nameHas = nameHas
-- the same names in lower case, so "Wind serpent" or "CORE HOUND" match too
local function lowerKeys(t)
  local out = {}
  for k, v in pairs(t) do out[k:lower()] = v end
  return out
end
local familyLower, typeLower

-- The look for a mob: class for players, then beast (or demon) family, then
-- within its creature type its name and its class (NPCs only), then the
-- type. Any of them may be nil (unreadable or secret). The family and type
-- are matched by their English name first (exactly, then in any case), then
-- by their ID, so a wrong or missing ID never changes what an English client
-- shows. Critters and pets get none (nil).
function Themes.pick(classFile, family, creatureType, typeId, familyId, name, npcClass)
  if classFile and Themes.BY_CLASS[classFile] then return Themes.BY_CLASS[classFile] end
  local byFamily, byType = Themes.BY_FAMILY, Themes.BY_CREATURE
  if not familyLower then familyLower, typeLower = lowerKeys(byFamily), lowerKeys(byType) end
  if type(family) == "string" then
    local look = byFamily[family] or familyLower[family:lower()]
    if look then return look end
  end
  if familyId and Themes.FAMILY_BY_ID[familyId] then
    local look = byFamily[Themes.FAMILY_BY_ID[familyId]]
    if look then return look end
  end
  local ct
  if type(creatureType) == "string" then
    if Themes.NONE[creatureType] or byType[creatureType] then ct = creatureType
    else
      local low = creatureType:lower()
      for k in pairs(Themes.NONE) do if k:lower() == low then ct = k end end
      if not ct and typeLower[low] then
        for k in pairs(byType) do if k:lower() == low then ct = k end end
      end
    end
  end
  if not ct and typeId then ct = Themes.TYPE_BY_ID[typeId] end
  if ct and Themes.NONE[ct] then return nil end
  -- then, within the type, by its name and by its class
  if ct and type(name) == "string" and name ~= "" and Themes.BY_NAME[ct] then
    local low = name:lower()
    local rules = Themes.BY_NAME[ct]
    for i = 1, #rules do
      if nameHas(low, rules[i][2]) then return rules[i][1] end
    end
  end
  if ct and type(npcClass) == "string" and Themes.BY_NPC_CLASS[ct] then
    local look = Themes.BY_NPC_CLASS[ct][npcClass]
    if look then return look end
  end
  if ct and byType[ct] then return byType[ct] end
  return "void"
end

-- Would this creature type's look depend on the mob's name? (If the name
-- can't be read yet, the mob is looked at again once it can be.)
function Themes.namedType(creatureType, typeId)
  local ct = creatureType
  if type(ct) ~= "string" or not Themes.BY_NAME[ct] then ct = typeId and Themes.TYPE_BY_ID[typeId] end
  return ct ~= nil and Themes.BY_NAME[ct] ~= nil
end

-- Call-outs: what Goblin Eye calls about a mob, played on that mob's plate.
-- Each is a figure layer of its own (slots 17 to 23, past any look's 16),
-- spawned when the call happens, not by a rate. They don't wait for a clear
-- place on the bar: a call is now.
--   aggro    it turns on you: jaws come out of the bar straight at you, red hot
--   onYou    while it stays on you: a snap at you every so often
--   castYou  its cast lands on you: a spear or a bolt flies out at you
--   kick     its cast can be kicked: a blade stands over the bar
--   broken   its cast is interrupted: the cast shatters off the bar's ends
--   nemesis  it has killed you before: dark horns rise out of the bar
local REACTIONS = {
  -- it turns on you: a maw gapes out of the plate and comes at you, slamming shut
  aggro = { edge = "warn", li = 25, count = 1, spec = { type = "figure", shapes = { "maw" }, palette = "rage",
    motion = "lunge", size = 8, life = 0.9, toward = 2.2, reach = 4, spread = 0.2, z0 = 0.1, z1 = 0.4,
    dissolve = "embers" } },
  -- and while it stays on you, it keeps snapping and raking
  onYou = { edge = "warn", li = 26, count = 1, spec = { type = "figure", shapes = { "maw", "claw" }, palette = "rage",
    motion = "lunge", size = 5.5, life = 0.7, toward = 1.6, reach = 3, spread = 0.6, z0 = 0, z1 = 0.4,
    dissolve = "embers" } },
  -- a cast lands on you: a spear or a bolt flies out at you
  castYou = { edge = "warn", li = 27, count = 1, spec = { type = "figure", shapes = { "spear", "bolt" }, palette = "rage",
    motion = "lunge", size = 6.5, life = 0.55, toward = 2.4, reach = 4, spread = 0.25, z0 = 0.2, z1 = 0.5,
    anim = 4, dissolve = "embers" } },
  -- it can be kicked now: a blade stands over the plate while the cast runs
  kick = { li = 28, count = 1, spec = { type = "figure", shapes = { "dagger" }, palette = "blade",
    motion = "flash", endShare = 0, spread = 0, reach = 3, size = 12, life = 1.1, vy = 0, hold = true, z0 = 0, z1 = 0.4,
    dissolve = "embers" } },
  -- the cast was broken: it shatters
  broken = { li = 29, count = 2, spec = { type = "figure", shapes = { "splinter" }, palette = "blade",
    motion = "flash", endShare = 0, spread = 0.25, reach = 5, size = 7, life = 0.7, vy = 10, fling = 90, z0 = 0, z1 = 0.6,
    dissolve = "embers" } },
  -- a nemesis: dark horns rise out of it
  nemesis = { li = 30, count = 1, spec = { type = "figure", shapes = { "horns" }, palette = "dread",
    motion = "claw", size = 7.5, life = 2.2, reach = 0, anim = 1.5, pingpong = true, spread = 0.3,
    z0 = -0.2, z1 = 0.3, dissolve = "embers" } },
  -- an enemy healer: a ring of mending light gathers over it, shafts rising
  healer = { li = 31, count = 1, spec = { type = "figure", shapes = { "halo" }, palette = "mend",
    motion = "claw", size = 9, life = 2.6, reach = 2, anim = 2.5, spread = 0.15, z0 = -0.2, z1 = 0.2,
    dissolve = "embers" } },
  -- out of mana: its light breaks into grey splinters
  drained = { li = 32, count = 2, spec = { type = "figure", shapes = { "splinter" }, palette = "ash",
    motion = "flash", endShare = 0, spread = 0.2, reach = 6, size = 7, life = 0.9, vy = 8, fling = 50,
    z0 = 0, z1 = 0.5, dissolve = "embers" } },
  -- loose on someone else: streaks dart off the side it's running to
  loose = { li = 33, count = 1, spec = { type = "figure", shapes = { "streak" }, palette = "hunt",
    motion = "flash", endShare = 0, spread = 0.1, reach = 4, size = 7.5, life = 1.4, vy = 4, fling = 65,
    toLoose = true, mirror = false, z0 = 0, z1 = 0.4, dissolve = "embers" } },
  -- on your pet: a claw rakes off the end of the bar
  onPet = { li = 34, edge = "warn", count = 1, spec = { type = "figure", shapes = { "claw", "talon" }, palette = "hunt",
    motion = "flash", endShare = 1, reach = 3, size = 6, life = 0.8, vy = 0, z0 = 0, z1 = 0.4,
    dissolve = "embers" } },
  -- more of your side on it: spears drive in from all round and close on it
  team = { li = 35, count = 1, spec = { type = "figure", shapes = { "converge" }, palette = "blade",
    motion = "claw", size = 8, life = 1.5, reach = 2, once = true, spread = 0.2, z0 = 0, z1 = 0.4,
    dissolve = "embers" } },
  -- the fight starts: two blades swing in and cross over it
  combat = { li = 36, count = 1, spec = { type = "figure", shapes = { "clash" }, palette = "steel",
    motion = "claw", size = 8, life = 1.3, reach = 1, once = true, spread = 0.15, z0 = 0, z1 = 0.4,
    dissolve = "embers" } },
  -- one for your quest: a gold stone stands over it, rays breathing
  quest = { li = 37, count = 1, spec = { type = "figure", shapes = { "seal" }, palette = "prize",
    motion = "claw", size = 6, life = 2.4, reach = 2, anim = 1.5, spread = 0.2, z0 = -0.1, z1 = 0.3,
    dissolve = "embers" } },
  -- rare, elite or a boss: great wings spread behind it, beating slowly
  rare = { li = 38, count = 1, spec = { type = "figure", shapes = { "pinions" }, palette = "radiant",
    motion = "claw", size = 9, life = 2.6, reach = 0, anim = 1.2, pingpong = true, spread = 0, z0 = -0.4, z1 = 0,
    dissolve = "embers" } },
  -- tagged by someone else: a chain hung across it snaps
  tapped = { li = 39, count = 1, spec = { type = "figure", shapes = { "chain" }, palette = "ash",
    motion = "claw", size = 7, life = 1.8, reach = 1, once = true, spread = 0, z0 = 0, z1 = 0.3,
    dissolve = "embers" } },
  -- a totem to kill first: it's cut across and marked, again and again
  totem = { li = 40, count = 1, spec = { type = "figure", shapes = { "mark" }, palette = "rage",
    motion = "claw", size = 6.5, life = 1.2, reach = 1.5, once = true, spread = 0, z0 = 0.1, z1 = 0.4,
    dissolve = "embers" } },
  -- a crowd control cast starting: a cord winds round it, tightening
  bind = { li = 41, count = 1, spec = { type = "figure", shapes = { "coil" }, palette = "bind",
    motion = "claw", size = 9, life = 1.6, reach = 1.5, once = true, spread = 0.2, z0 = 0, z1 = 0.4,
    dissolve = "embers" } },
  -- a heal starting: petals of light open over it
  bloom = { li = 42, count = 1, spec = { type = "figure", shapes = { "bloom" }, palette = "mend",
    motion = "claw", size = 8.5, life = 1.6, reach = 1.5, once = true, spread = 0.2, z0 = 0, z1 = 0.4,
    dissolve = "embers" } },
  -- a big cast starting: blades whirl round a swelling core
  vortex = { li = 43, count = 1, spec = { type = "figure", shapes = { "vortex" }, palette = "rage",
    motion = "claw", size = 7.5, life = 1.8, reach = 1.5, anim = 3, spread = 0.2, z0 = 0, z1 = 0.4,
    dissolve = "embers" } },
  -- an add joining a fight already going: a rift splits open and it's through
  add = { li = 44, count = 1, spec = { type = "figure", shapes = { "rift" }, palette = "dread",
    motion = "claw", size = 7.5, life = 1.5, reach = 1, once = true, spread = 0.2, z0 = 0, z1 = 0.4,
    dissolve = "embers" } },
  -- an enemy player turns up: a point driven down, the shock spreading
  arrive = { li = 45, count = 1, spec = { type = "figure", shapes = { "impact" }, palette = "blade",
    motion = "claw", size = 8, life = 1.3, reach = 0, once = true, spread = 0, z0 = 0, z1 = 0.3,
    dissolve = "embers" } },
  -- heavy burst on you: the ones on you rake you, cut after cut
  rend = { edge = "warn", li = 46, count = 1, spec = { type = "figure", shapes = { "rend" }, palette = "rage",
    motion = "claw", size = 7, life = 0.9, reach = 1.5, once = true, spread = 0.3, z0 = 0.1, z1 = 0.5,
    dissolve = "embers" } },
  -- one of yours went down: a dark crown rises behind every one still fighting
  fallen = { li = 47, count = 1, spec = { type = "figure", shapes = { "crest" }, palette = "dread",
    motion = "claw", size = 7.5, life = 2.2, reach = 0.5, once = true, spread = 0, z0 = -0.4, z1 = 0,
    dissolve = "embers" } },
  -- going for your healer: a talon rakes off the end of the bar
  onHealer = { li = 48, edge = "caution", count = 1, spec = { type = "figure", shapes = { "talon", "claw" },
    motion = "flash", endShare = 1, reach = 3, size = 6, life = 0.8, vy = 0, z0 = 0, z1 = 0.4,
    dissolve = "embers" } },
}
Themes.REACTIONS = REACTIONS

-- A call-out's warning edge (0.72, picked in game): the shape is the look's,
-- its points, teeth and blade edges burn red when it's aimed at you or your
-- pet, caution yellow when it's on your healer. Orange (KICK, loose) and gold
-- (your target, the quest stone) mean other things, so neither is used here.
Themes.EDGES = {
  warn = {
    t = { ramp = { "ff8a6a", "ff2a14", "c00a04", "4a0202" }, t = 0.15, shim = 0.15 },
    x = { ramp = { "ff4a2a", "b00804" }, t = 0.1 },
  },
  caution = {
    t = { ramp = { "fffac0", "fff04a", "d8c010", "4a3a02" }, t = 0.15, shim = 0.15 },
    x = { ramp = { "fff04a", "a89000" }, t = 0.1 },
  },
}

-- The quiet form (0.72: "have them all out and not lag me and not look so
-- busy"). Every mob that isn't your target or on you wears a small version of
-- its own look: a glint of its element hugging the bar, and now and then its
-- signature weapon or claw peeking out. Made from the look's own layers, so a
-- quiet wolf is still unmistakably a wolf. Slots past the call-outs.
local floor = math.floor
Themes.QUIET_LI = 49            -- 49 element, 50 signature, 51 the faint mark
local function quietCopy(L, k)
  local q = {}
  for a, b in pairs(L) do q[a] = b end
  q.rate = (L.rate or 0) * k
  q.quiet = true
  return q
end

local edgesC
local function edges()
  if not edgesC then
    edgesC = {}
    for name, p in pairs(Themes.EDGES) do
      local c = {}
      for part, spec in pairs(p) do
        c[part] = { ramp = compileRamp(spec.ramp), t = spec.t or 0.25, grad = spec.grad or 0,
                    shim = spec.shim or 0, bright = spec.bright or 1 }
      end
      edgesC[name] = c
    end
  end
  return edgesC
end

-- The full look, thinned (0.73.1: "it still looks busy with only two
-- mobs"). Half the pieces, with room between them: one flame, one pair of
-- pieces fixed on the bar, the two main climbing pieces at about half the
-- rate and one of each alive at a time, and lighter rain and tendrils. Slots stay where they are, so a look's
-- random stream and the quiet form made from it don't change.
local function thinFull(t)
  local flames, figs, fixed = 0, 0, 0
  for _, L in ipairs(t.layers) do
    if L.type == "figure" then
      -- drawn on a slightly smaller grid: a cleaner line, in fewer glyphs
      L.shapeSize = (L.shapeSize or 7) - 1
    end
    if L.type == "figure" and L.persistent then
      fixed = fixed + 1
      if fixed > 1 then L.n = 0 end
    elseif L.type == "figure" then
      figs = figs + 1
      L.rate = figs > 2 and 0 or (L.rate or 0) * 0.55
      -- one of each at a time: a piece has the room round it to be read
      L.most = 1
    elseif L.type == "flame" then
      flames = flames + 1
      L.rate = flames > 1 and 0 or (L.rate or 0) * 0.6
    elseif L.type == "tendril" then
      L.rate = (L.rate or 0) * 0.7
    elseif L.type == "rain" then
      L.rate = (L.rate or 0) * 0.6
      if L.rate2 then L.rate2 = L.rate2 * 0.6 end
    end
  end
end

local function compileQuiet(t)
  local element, sign
  for _, L in ipairs(t.layers) do
    if not element and L.type == "flame" then
      element = quietCopy(L, 0.2)
      element.h0 = L.h0 > 3 and L.h0 - 1 or L.h0
      element.h1 = L.h1 - 2 > element.h0 and L.h1 - 2 or element.h0
      element.w1 = L.w1 > 2 and 2 or L.w1
      element.embers = L.embers * 0.5
    end
  end
  if not element then
    for _, L in ipairs(t.layers) do
      if not element and L.type == "tendril" then
        element = quietCopy(L, 0.35)
        element.len0 = L.len0 > 4 and L.len0 - 2 or L.len0
        element.len1 = floor(L.len1 * 0.7) > element.len0 and floor(L.len1 * 0.7) or element.len0
      end
    end
  end
  if not element then
    for _, L in ipairs(t.layers) do
      if not element and L.type == "rain" then
        element = quietCopy(L, 0.4)
        element.steps = L.steps > 3 and L.steps - 1 or L.steps
        element.trail = L.trail * 0.8
      end
    end
  end
  -- a look can name its own signature (0.74): a layer of its own by number,
  -- or a piece written just for the quiet form, used as written. Otherwise
  -- the first piece that climbs out of the bar.
  local own = t.sign
  if type(own) == "number" then
    local L = t.layers[own]
    assert(L and L.type == "figure" and not L.persistent, "a look's sign is one of its moving figures")
    sign = quietCopy(L, 0.3)
    sign.shapeSize = (L.shapeSize or 7) - 2
    sign.size = L.size * 0.95
    sign.most = 1
  elseif own then
    assert(own.type == "figure" and not own.persistent, "a look's sign is a moving figure")
    sign = quietCopy(own, 0.3)
    -- one at a time: a long-lived piece (a vulture circling) never doubles up
    sign.most = 1
  end
  for _, L in ipairs(t.layers) do
    if not sign and L.type == "figure" and (L.motion == "claw" or L.motion == "rise") then
      -- drawn on a smaller grid: a smaller piece, in fewer glyphs
      sign = quietCopy(L, 0.3)
      sign.shapeSize = (L.shapeSize or 7) - 2
      sign.size = L.size * 0.95
    end
  end
  local li = Themes.QUIET_LI
  local q = { L = {}, li = {} }
  if element then
    q.L[#q.L + 1], q.li[#q.li + 1] = element, li
    t.byLayer[li] = element
    -- the same element, barely there: the rest of a pack standing together
    local mark = quietCopy(element, 0.3)
    q.mark, q.markLi = mark, li + 2
    t.byLayer[li + 2] = mark
  end
  if sign then
    q.L[#q.L + 1], q.li[#q.li + 1] = sign, li + 1
    t.byLayer[li + 1] = sign
  end
  q.n = #q.L
  return q
end

function Themes.compile(name)
  local look = LOOKS[name]
  assert(look, "no look " .. tostring(name))
  local palette = compilePalette(P[look.palette])
  -- blend: nil (solid behind the bar, glowing in front) unless a look sets one
  local t = { name = name, layers = {}, blend = look.blend }
  for i, spec in ipairs(look.layers) do t.layers[i] = compileLayer(spec, look, palette) end
  assert(#t.layers <= 16, "a look has at most 16 layers")
  t.rainSet = compileSet(look.rainSet or "matrix")
  t.rainRamp = compileRamp(look.rain)
  t.emberSet = compileSet(look.embers or "embers")
  t.emberRamp = compileRamp(look.emberRamp or look.rain)
  if look.wakeSet then
    t.wakeSet = compileSet(look.wakeSet)
    t.wakeRamp = compileRamp(look.wake)
  end
  t.strideLen = look.strideLen or 20
  t.wakeCount = look.wakeCount or 1
  t.wakeMirror = look.wakeMirror or false
  -- every layer by its slot: the look's own, then the call-outs past them
  t.byLayer = {}
  for i, L in ipairs(t.layers) do t.byLayer[i] = L end
  t.edges = edges()
  t.reactions = {}
  for key, r in pairs(REACTIONS) do
    -- the call-out is drawn in the look's own colours: the look hands off to
    -- it (0.72, picked in game), so its pieces become the call-out's shape
    local spec = {}
    for k, v in pairs(r.spec) do spec[k] = v end
    spec.palette = nil
    local pal = palette
    if r.edge then
      pal = {}
      for part, role in pairs(palette) do pal[part] = role end
      for part, role in pairs(t.edges[r.edge]) do pal[part] = role end
    end
    local L = compileLayer(spec, look, pal)
    L.react = true
    t.reactions[key] = { L = L, li = r.li, count = r.count }
    t.byLayer[r.li] = L
  end
  if type(look.sign) == "table" then
    t.sign = compileLayer(look.sign, look, palette)
  else
    t.sign = look.sign
  end
  t.quiet = compileQuiet(t)
  thinFull(t)
  return t
end

function Themes.compileAll()
  local out = {}
  for _, name in ipairs(Themes.ORDER) do out[name] = Themes.compile(name) end
  return out
end

---------------------------------------------------------------------------
-- Shared signal shapes and colours: the reticle, cast charges, tethers...
---------------------------------------------------------------------------
function Themes.fx()
  local fx = {}
  fx.castRamp = {
    compileRamp({ "ffffff", "e0f0ff", "8ab8ff", "3a5ad0" }),        -- plain cast
    compileRamp({ "ffffff", "f0d0ff", "c070ff", "5a1aa8" }),        -- crowd control
    compileRamp({ "ffffff", "d8ffd8", "6aff6a", "108a20" }),        -- heal
    compileRamp({ "ffffff", "ffe0a0", "ff6a2a", "a8100a" }),        -- lethal
    compileRamp({ "f0f0f0", "b8b8b8", "707070", "303030" }),        -- can't be interrupted
  }
  fx.castSet = {
    compileSet("matrix"), compileSet("◇◆*+"), compileSet("+†"), compileSet("!#*^"), compileSet("#"),
  }
  fx.fizzleRamp = compileRamp({ "c8c8c8", "808080", "383838" })
  fx.reticleRamp = compileRamp({ "ffffff", "ffe8a0", "ffc040" })
  fx.kickRamp = compileRamp({ "ffffff", "ffffff" })
  -- corners: top left, top right, bottom left, bottom right
  fx.bracketGlyph = { glyph("/"), glyph("\\"), glyph("\\"), glyph("/") }
  fx.healRamp = compileRamp({ "ffffff", "c8ffc8", "4ae04a", "0a6a10" })
  fx.oomRamp = compileRamp({ "c8d0e0", "7a88a0", "2a3040" })
  fx.healSet = compileSet("+")
  fx.teamRamp = compileRamp({ "ffffff", "b0f8ff", "3ac8ff", "0a4a8a" })
  fx.questRamp = compileRamp({ "ffffff", "fff0a0", "ffcc20", "8a6a08" })
  fx.rareRamp = compileRamp({ "ffffff", "e8eef8", "a8b4c8", "4a5468" })
  fx.glintSet = compileSet("*+'.")
  fx.beatRamp = compileRamp({ "ffd0d0", "ff2a3a", "8a0010", "2a0004" })
  fx.beatSet = compileSet("●")
  fx.youR, fx.youG, fx.youB = 1, 0.16, 0.12
  fx.nemR, fx.nemG, fx.nemB = 0.85, 0.02, 0.18
  return fx
end
