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

-- The damned: a screaming soul, arms thrown up.
ART.damned = {
  frames = {
    { [[\  ___  /]],
      [[ \(;O;)/]],
      [[  \|||/]],
      [[   |||]],
      [[   / \]] },
    { [[|  ___  |]],
      [[ \(;o;)/]],
      [[  /|||\]],
      [[   |||]],
      [[   | |]] },
    { [[\  ___  /]],
      [[ |(;0;)|]],
      [[  \|||/]],
      [[   |||]],
      [[  _/ \_]] },
  },
  parts = { [";"] = "e", O = "m", o = "m", ["0"] = "m", _ = "d" },
}

-- A taloned hand clawing up out of the bar: reaching, curling, gripping.
ART.claw = {
  frames = {
    { [[  .  .  .]],
      [[ /) /) /)]],
      [[( ( ( ( (]],
      [[ \ ' ' ' |]],
      [[  \     /]],
      [[   )   (]],
      [[   |   |]] },
    { [[ ,  ,  ,]],
      [[ )) )) ))]],
      [[( ( ( ( (]],
      [[ \ ' ' ' |]],
      [[  \     /]],
      [[   )   (]],
      [[   |   |]] },
    { [[]],
      [[ _  _  _]],
      [[(_)(_)(_)]],
      [[ \ ' ' ' |]],
      [[  \     /]],
      [[   )   (]],
      [[   |   |]] },
  },
  paint = {
    { [[  t  t  t]], [[ tt tt tt]], [[a a a a a]], [[ a d d d a]], [[  a     a]], [[   a   a]], [[   a   a]] },
    { [[ t  t  t]], [[ tt tt tt]], [[a a a a a]], [[ a d d d a]], [[  a     a]], [[   a   a]], [[   a   a]] },
    { [[]], [[ a  a  a]], [[aaaaaaaaa]], [[ a d d d a]], [[  a     a]], [[   a   a]], [[   a   a]] },
  },
}

-- A demon's face in a ring of fire: brows down, eyes burning, the jaw drops.
ART.infernoface = {
  frames = {
    { [[   (  )  (]],
      [[  ) .-''-. )]],
      [[ ( / \  / \ (]],
      [[  | (o)(o) |]],
      [[   \  /\  /]],
      [[    |vVVv|]],
      [[    `----']] },
    { [[   )  (  )]],
      [[  ( .-''-. (]],
      [[ ) / \  / \ )]],
      [[  | (O)(O) |]],
      [[   \  /\  /]],
      [[    |vVVv|]],
      [[    |    |]],
      [[    |^^^^|]] },
  },
  paint = {
    { [[   f  f  f]], [[  f dddddd f]], [[ f d d  d d f]], [[  a aea aea a]], [[   a  dd  a]],
      [[    atttta]], [[    dddddd]] },
    { [[   f  f  f]], [[  f dddddd f]], [[ f d d  d d f]], [[  a aea aea a]], [[   a  dd  a]],
      [[    atttta]], [[    a    a]], [[    atttta]] },
  },
}

-- A great skull crowned in fire; the jaw drops.
ART.bigskull = {
  frames = {
    { [[ )  (  )  (]],
      [[(  .-'''-.  )]],
      [[ ) /_\ /_\ (]],
      [[  |  @   @  |]],
      [[   \   ^   /]],
      [[    |"|"|"|]] },
    { [[ (  )  (  )]],
      [[)  .-'''-.  (]],
      [[ ( /_\ /_\ )]],
      [[  |  @   @  |]],
      [[   \   ^   /]],
      [[    |     |]],
      [[    |"|"|"|]] },
  },
  paint = {
    { [[ f  f  f  f]], [[f  ddddddd  f]], [[ f ddd ddd f]], [[  a  e   e  a]], [[   a   d   a]], [[    ttttttt]] },
    { [[ f  f  f  f]], [[f  ddddddd  f]], [[ f ddd ddd f]], [[  a  e   e  a]], [[   a   d   a]], [[    a     a]],
      [[    ttttttt]] },
  },
}

-- A horned head: eyes open, then the jaws open.
ART.horned = {
  frames = {
    { [[\_       _/]],
      [[  \_____/]],
      [[  ( o o )]],
      [[   \ w /]],
      [[    '-']] },
    { [[\_       _/]],
      [[  \_____/]],
      [[  ( O O )]],
      [[   |vvv|]],
      [[   |^^^|]] },
  },
  parts = { o = "e", O = "e", w = "t", v = "t", ["^"] = "t", _ = "d", ["'"] = "d", ["-"] = "d" },
}

-- A skull with fire licking off its crown; the jaw drops.
ART.fireskull = {
  frames = {
    { [[ ( ) ( )]],
      [[ .-'''-.]],
      [[/ @   @ \]],
      [[\   ^   /]],
      [[ |"|"|"|]] },
    { [[ ) ( ) (]],
      [[ .-'''-.]],
      [[/ @   @ \]],
      [[\   ^   /]],
      [[ |     |]],
      [[ |"|"|"|]] },
  },
  paint = {
    { [[ f f f f]], [[ ddddddd]], [[a e   e a]], [[a   d   a]], [[ ttttttt]] },
    { [[ f f f f]], [[ ddddddd]], [[a e   e a]], [[a   d   a]], [[ d     d]], [[ ttttttt]] },
  },
}

-- A skull: the jaw drops.
ART.skull = {
  frames = {
    { [[ .---.]],
      [[/ @ @ \]],
      [[\  ^  /]],
      [[ |"|"|]] },
    { [[ .---.]],
      [[/ @ @ \]],
      [[\  ^  /]],
      [[ |   |]],
      [[ |"|"|]] },
  },
  parts = { ["@"] = "e", ['"'] = "t", ["^"] = "d", ["."] = "d", ["-"] = "d" },
}

-- A skeleton's hand: finger bones over the two forearm bones.
ART.bonehand = {
  frames = {
    { [[! ! ! !]],
      [[| | | |]],
      [[ \|||/]],
      [[  )|(]],
      [[  |:|]],
      [[  |:|]] },
    { [[ . . .]],
      [[(||||]],
      [[ \|||/]],
      [[  )|(]],
      [[  |:|]],
      [[  |:|]] },
  },
  parts = { ["!"] = "t", ["."] = "t", [":"] = "d" },
}

-- A wraith: hood, burning eyes, a ragged tail.
ART.wraith = {
  frames = {
    { [[ .-"-.]],
      [[( o o )]],
      [[ \ O /]],
      [[ /   \]],
      [[ ~^~^~]] },
    { [[ .-"-.]],
      [[( - - )]],
      [[ \ o /]],
      [[ \   /]],
      [[ ^~^~^]] },
  },
  parts = { o = "e", ["-"] = "e", O = "m", ["~"] = "d", ["^"] = "d" },
}

-- A wolf's face: ears up, then a snarl.
ART.wolf = {
  frames = {
    { [[/\___/\]],
      [[( o o )]],
      [[ \ ^ /]],
      [[  \_/]] },
    { [[/\___/\]],
      [[( O O )]],
      [[ \vvv/]],
      [[  ^^^]] },
  },
  parts = { o = "e", O = "e", v = "t", ["^"] = "t", _ = "d" },
}

-- Jaws: open wide out of the bar, then snap shut.
ART.jaws = {
  frames = {
    { [[\VVVVV/]],
      [[ \   /]],
      [[ /   \]],
      [[/^^^^^\]] },
    { [[ _____]],
      [[<VVVVV>]],
      [[<^^^^^>]] },
  },
  parts = { V = "t", ["^"] = "t", _ = "d", ["<"] = "d", [">"] = "d" },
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

-- A bear's head.
ART.bear = {
  frames = {
    { [[(\_____/)]],
      [[ / o o \]],
      [[ \  0  /]],
      [[  '-v-']] },
    { [[(\_____/)]],
      [[ / O O \]],
      [[ | vvv |]],
      [[  \^^^/]] },
  },
  parts = { o = "e", O = "e", ["0"] = "m", v = "t", ["^"] = "t", _ = "d", ["'"] = "d", ["-"] = "d" },
}

-- A boar: tusks and a snout.
ART.boar = {
  frames = {
    { [[ /\   /\]],
      [[( o   o )]],
      [[ )(o_o)(]],
      [[ '|   |']] },
    { [[ /\   /\]],
      [[( O   O )]],
      [[ )(o_o)(]],
      [[ (|   |)]] },
  },
  paint = {
    { [[ dd   dd]], [[a e   e a]], [[ adxdxda]], [[ tt   tt]] },
    { [[ dd   dd]], [[a e   e a]], [[ adxdxda]], [[ tt   tt]] },
  },
}

-- A spider: legs step as it runs.
ART.spider = {
  frames = {
    { [[\  __  /]],
      [[ \(oo)/]],
      [[ /(  )\]],
      [[/  ""  \]] },
    { [[|  __  |]],
      [[ \(oo)/]],
      [[ |(  )|]],
      [[ \ "" /]] },
  },
  parts = { o = "e", ['"'] = "t", _ = "d" },
}

-- A spider dropping on its thread.
ART.dropspider = {
  frames = {
    { [[   |]],
      [[   |]],
      [[\ (oo) /]],
      [[ \(  )/]],
      [[ /    \]] },
    { [[   |]],
      [[   |]],
      [[| (oo) |]],
      [[ \(  )/]],
      [[ |    |]] },
  },
  paint = {
    { [[   x]], [[   x]], [[a deed a]], [[ ad  da]], [[ a    a]] },
    { [[   x]], [[   x]], [[a deed a]], [[ ad  da]], [[ a    a]] },
  },
}

-- Fangs dripping venom.
ART.fangs = {
  frames = {
    { [[\_   _/]],
      [[  V V]],
      [[  ! !]],
      [[  . .]] },
    { [[\_   _/]],
      [[  V V]],
      [[  : :]],
      [[]],
      [[  ' ']] },
  },
  parts = { V = "t", ["!"] = "x", [":"] = "x", ["."] = "x", ["'"] = "x", _ = "d" },
}

-- A scorpion's tail, the sting curled over.
ART.sting = {
  frames = {
    { [[ ,-.]],
      [[(   \]],
      [[ \  |]],
      [[  ) |]],
      [[ (  /]] },
    { [[  ,-.]],
      [[ (   v]],
      [[  \  |]],
      [[  ( /]],
      [[   )]] },
  },
  parts = { [","] = "t", v = "t" },
}

-- A bat: wings up, out, down.
ART.bat = {
  frames = {
    { [[/\ ^v^ /\]] },
    { [[__\^v^/__]] },
    { [[  \^v^/]], [[ /     \]] },
  },
  parts = { v = "e", ["^"] = "e", _ = "d" },
}

-- An owl that blinks.
ART.owl = {
  frames = {
    { [[{o,o}]], [[|)__)]], [[-"-"-]] },
    { [[{-,-}]], [[|)__)]], [[-"-"-]] },
  },
  paint = {
    { [[aetea]], [[ad__d]], [[ttttt]] },
    { [[addda]], [[ad__d]], [[ttttt]] },
  },
}

-- A bird, wings beating.
ART.bird = {
  frames = { { [[\v/]] }, { [[-v-]] }, { [[/v\]] } },
  parts = { v = "t" },
}

-- A crab, claws snapping.
ART.crab = {
  frames = {
    { [[(\/)(o,,o)(\/)]], [[   /// \\\]] },
    { [[(/\)(o,,o)(/\)]], [[   \\\ ///]] },
  },
  paint = {
    { [[ttttaeddeatttt]], [[   ddd ddd]] },
    { [[ttttaeddeatttt]], [[   ddd ddd]] },
  },
}

-- A crocodile's jaws breaking the surface.
ART.croc = {
  frames = {
    { [[     __]],
      [[ ___/ o\___]],
      [[<vvvvvvvvv_)]] },
    { [[     __]],
      [[ ___/ O\___]],
      [[<vvvvvvvvv \]],
      [[ ^^^^^^^^^_)]] },
  },
  parts = { o = "e", O = "e", v = "t", ["^"] = "t", _ = "d" },
}

-- A fish leaping.
ART.fish = {
  frames = { { [[><((('>]] }, { [[><(((°>]] } },
  parts = { ["'"] = "e", ["°"] = "e", ["<"] = "d", [">"] = "t" },
}

-- Eyes opening in the dark, then closing.
ART.eyes = {
  frames = {
    { [[ _   _]] },
    { [[(-) (-)]] },
    { [[(o) (o)]] },
    { [[(O) (O)]] },
    { [[(o) (o)]] },
    { [[(-) (-)]] },
  },
  parts = { o = "e", O = "e", ["-"] = "d", _ = "d" },
}

-- A butterfly.
ART.butterfly = {
  frames = { { [[}i{]] }, { [[)i(]] }, { [[|i|]] } },
  parts = { i = "d" },
}

-- A storm cloud with lightning inside it.
ART.cloud = {
  frames = {
    { [[  .--.]],
      [[.(    ).]],
      [[(___.__)]] },
    { [[  .--.]],
      [[.( /\ ).]],
      [[(__/.__)]],
      [[   /]] },
  },
  parts = { ["/"] = "h", ["\\"] = "h" },
}

-- A stone fist rising out of the ground; a rune lights on its back.
ART.stonefist = {
  frames = {
    { [[ _______]],
      [[|_|_|_|_|]],
      [[|       |]],
      [[ \_____/]],
      [[  |   |]],
      [[  |   |]] },
    { [[ _______]],
      [[|_|_|_|_|]],
      [[|  ‡    |]],
      [[ \_____/]],
      [[  |   |]],
      [[  |   |]] },
  },
  parts = { ["‡"] = "x", _ = "d" },
}

-- A standing stone carved with a glowing rune.
ART.menhir = {
  frames = {
    { [[ _]], [[| |]], [[|†|]], [[| |]], [[|_|]] },
    { [[ _]], [[| |]], [[|‡|]], [[| |]], [[|_|]] },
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

-- A dragon's head, breathing fire.
ART.dragon = {
  frames = {
    { [[   __/\__]],
      [[  /  o   \__]],
      [[ <  vvvv____>]],
      [[  \_^^^^/]] },
    { [[   __/\__]],
      [[  /  O   \__]],
      [[ <  vvvv    ~~]],
      [[  \_^^^^__~~~]] },
  },
  parts = { o = "e", O = "e", v = "t", ["^"] = "t", ["~"] = "f", _ = "d" },
  flick = "~",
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

-- A puff of steam.
ART.steam = {
  frames = { { [[ o]], [[o O]] }, { [[o 0]], [[ O]] }, { [[ O]], [[0 o]] } },
}

-- A sword.
ART.sword = {
  frames = {
    { [[ /\]], [[ ||]], [[ ||]], [[ ||]], [[-++-]], [[ ||]] },
  },
  paint = { { [[ tt]], [[ aa]], [[ aa]], [[ aa]], [[dxxd]], [[ dd]] } },
}

-- A double-headed axe.
ART.axe = {
  frames = {
    { [[ _.|._]], [[(  |  )]], [[ `-|-']], [[   |]], [[   |]] },
  },
  paint = { { [[ tt tt]], [[t  d  t]], [[ tt tt]], [[   d]], [[   d]] } },
}

-- A war hammer.
ART.hammer = {
  frames = {
    { [=[ [###]]=], [=[ [###]]=], [[   ||]], [[   ||]], [[   ||]] },
  },
  paint = { { [[ taaat]], [[ taaat]], [[   dd]], [[   dd]], [[   dd]] } },
}

-- A war banner on a pole.
ART.banner = {
  frames = {
    { [[|>>>]], [[|>>]], [[|>]], [[|]], [[|]] },
    { [[|>>]], [[|>>>]], [[|>]], [[|]], [[|]] },
  },
  parts = { [">"] = "x", ["|"] = "d" },
}

-- An eye that opens.
ART.eye = {
  frames = {
    { [[ ___]], [[(___)]] },
    { [[ .-.]], [[(-o-)]], [[ '-']] },
    { [[ .-.]], [[( ◎ )]], [[ '-']] },
    { [[ .-.]], [[( O )]], [[ '-']] },
  },
  parts = { o = "e", ["◎"] = "e", O = "e", ["-"] = "d", ["'"] = "d", ["."] = "d", _ = "d" },
}

-- A totem pole; its top face blinks.
ART.totem = {
  frames = {
    { [[ _^_]], [[(o.o)]], [[ |=|]], [[(O_O)]], [[ |=|]] },
    { [[ _^_]], [[(-.-)]], [[ |=|]], [[(O_O)]], [[ |=|]] },
  },
  parts = { o = "e", O = "e", ["-"] = "e", ["="] = "x", _ = "d", ["^"] = "x" },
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

-- A cross of light.
ART.cross = {
  frames = { { [[ |]], [[-+-]], [[ |]], [[ |]] }, { [[ :]], [[-+-]], [[ :]], [[ |]] } },
  parts = { ["+"] = "h" },
}

-- A dagger.
ART.dagger = {
  frames = { { [[--|===>]] } },
  paint = { { [[ddxtttt]] } },
}

-- A star that twinkles.
ART.star = {
  frames = { { [[ .]], [[-☆-]], [[ ']] }, { [[ |]], [[-★-]], [[ |]] }, { [[\ /]], [[ ★]], [[/ \]] } },
  parts = { ["☆"] = "h", ["★"] = "h" },
}

-- A flower opening.
ART.flower = {
  frames = {
    { [[ ,]], [[(@)]], [[ |]] },
    { [[\|/]], [[-@-]], [[/|\]] },
    { [[ _]], [[(@)]], [[ |/]] },
  },
  paint = {
    { [[ d]], [[xhx]], [[ d]] },
    { [[x x]], [[xhx]], [[ d]] },
    { [[ x]], [[xhx]], [[ dd]] },
  },
}

-- A crane, wings open.
ART.crane = {
  frames = { { [[ \  /]], [[  \/]], [[ _/\_]] }, { [[__  __]], [[  \/]], [[ _/\_]] } },
  parts = { _ = "d" },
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

---------------------------------------------------------------------------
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
    for i, name in ipairs(spec.figures) do
      assert(ART[name], "no figure " .. name)
      figs[i] = compileFigure(ART[name], pal)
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

-- Demons, warlocks: the damned clawing out of a burning pit.
LOOKS.hellfire = {
  palette = "hellfire", fire = FIRE, rainSet = "fireMid", rain = { "fff0c0", "ff9a2a", "c8300a", "4a0804" },
  embers = "embers", emberRamp = { "fffbe0", "ffb030", "ff4a10", "6a0a04" },
  wakeSet = "#@%", wake = { "ffb030", "c8300a", "3a0402" }, strideLen = 16,
  layers = {
    { type = "flame", rate = 16, h0 = 3, h1 = 7, w0 = 2, w1 = 3, size = 12, z0 = -1.4, z1 = 0.9, life = 0.9, embers = 1.6 },
    { type = "flame", rate = 8, h0 = 3, h1 = 5, w0 = 1, w1 = 2, size = 11, edge = 3, z0 = -0.6, z1 = 0.6, life = 0.7 },
    { type = "figure", figures = { "damned", "damned", "infernoface", "bigskull", "fireskull" }, motion = "rise",
      rate = 1.2, size = 12, life = 3.0, reach = 30, vy = 11, z0 = -0.5, z1 = 0.8, anim = 3.5, flick = 0.35 },
    { type = "figure", figures = { "claw" }, motion = "claw", rate = 1.1, size = 12, life = 2.2, reach = 22,
      z0 = -0.4, z1 = 1.0, anim = 2.5, pingpong = true, dissolve = "embers" },
    { type = "rain", rate = 5, rate2 = 18, steps = 8, edge = 0, up = 0.2, spread = 1.0, fan = 0.5, size = 10,
      head = "ffe0a0", z0 = -0.8, z1 = 0.8, trail = 0.8 },
    { type = "figure", figures = { "horned", "infernoface" }, motion = "lunge", rate = 0.25, size = 12, life = 1.8,
      reach = 18, z0 = -0.6, z1 = -0.2, toward = 1.5, flick = 0.35 },
    { type = "rain", rate = 3, rate2 = 20, steps = 7, edge = 1, up = 1.4, spread = 0.5, fan = 0.4, size = 11,
      head = "fff4c0", z0 = -0.4, z1 = 0.4, trail = 0.7 },
  },
}

-- Demon hunters, fel creatures: the same pit, burning fel green, with wings.
LOOKS.felfire = {
  palette = "felfire", fire = FELFIRE, rainSet = "fireMid", rain = { "f4ffd0", "8aff2a", "2a8a10", "0a2a04" },
  emberRamp = { "ffffff", "c8ff4a", "3ac81a", "0a3a06" },
  wakeSet = "#@%", wake = { "aaff3a", "2a8a10", "041a02" }, strideLen = 16,
  layers = {
    { type = "flame", rate = 24, h0 = 5, h1 = 10, w0 = 2, w1 = 4, size = 12, z0 = -1.4, z1 = 0.9, embers = 1.6 },
    { type = "flame", rate = 8, h0 = 3, h1 = 5, w0 = 1, w1 = 2, size = 11, edge = 3, z0 = -0.6, z1 = 0.6, life = 0.7 },
    { type = "figure", figures = { "damned", "infernoface", "horned" }, motion = "rise", rate = 1.1, size = 12,
      life = 2.8, reach = 24, vy = 9, z0 = -1.3, z1 = 0.6, anim = 3.5, flick = 0.35 },
    { type = "figure", figures = { "claw" }, motion = "claw", rate = 1.2, size = 12, life = 2.2, reach = 22,
      z0 = -0.8, z1 = 1.0, anim = 2.5, pingpong = true, dissolve = "embers" },
    { type = "figure", figures = { "wing" }, motion = "attach", size = 12, anim = 3, pingpong = true,
      anchors = { { -1, 3, false, -0.3 }, { 1, 3, true, -0.3 } }, lift = 6 },
    { type = "rain", rate = 3, rate2 = 20, steps = 7, edge = 1, up = 1.4, spread = 0.5, size = 11,
      head = "f4ffd0", z0 = -0.4, z1 = 0.4, trail = 0.7 },
  },
}

-- Undead: skulls rise and drop their jaws, bone hands claw up, wraiths
-- drift, all in pale soul fire.
LOOKS.bone = {
  palette = "bone", fire = SOULFIRE, rainSet = "bone", rain = { "e8fff4", "8affc8", "2a9a6a", "0a2a1c" },
  embers = "ash", emberRamp = { "f0ece0", "a8a08a", "4a4636" },
  wakeSet = "∴", wake = { "c8ffe0", "4ab884", "0a3020" }, strideLen = 20,
  layers = {
    { type = "flame", rate = 12, h0 = 3, h1 = 7, w0 = 1, w1 = 3, size = 11, z0 = -1.4, z1 = 0.6, life = 1.1,
      baseSet = "@%#", midSet = "(){}", tipSet = "'`.,", embers = 0.8 },
    { type = "figure", figures = { "skull", "skull", "wraith" }, motion = "rise", rate = 1.2, size = 12,
      life = 3.0, reach = 26, vy = 8, z0 = -1.4, z1 = 0.5, anim = 2.2 },
    { type = "figure", figures = { "bonehand" }, motion = "claw", rate = 1.4, size = 12, life = 2.4, reach = 24,
      z0 = -0.8, z1 = 1.0, anim = 2, pingpong = true, dissolve = "rain" },
    { type = "rain", rate = 5, rate2 = 16, steps = 9, edge = 2, up = -1.2, spread = 0.4, fan = 0.2, size = 11,
      head = "e8fff4", z0 = -0.5, z1 = 0.5, trail = 1.0 },
  },
}

-- Death knights: skulls and bone hands in ice, frost rising, stars of rime.
LOOKS.rime = {
  palette = "rime", fire = FROSTFIRE, rainSet = "frost", rain = { "ffffff", "a8e4ff", "3a90d0", "0a2448" },
  embers = "frost", emberRamp = { "ffffff", "a8e8ff", "3a80c0" },
  wakeSet = "*", wake = { "e8fbff", "6ab8e8", "0e2a50" }, strideLen = 18,
  layers = {
    { type = "flame", rate = 14, h0 = 3, h1 = 7, w0 = 1, w1 = 3, size = 11, z0 = -1.4, z1 = 0.6, life = 1.2,
      baseSet = "#*x", midSet = "*+x", tipSet = "'.°", embers = 1.0 },
    { type = "figure", figures = { "skull", "fireskull" }, motion = "rise", rate = 1.0, size = 12, life = 3.0,
      reach = 26, vy = 8, z0 = -1.4, z1 = 0.5, anim = 2.2, flick = 0.25 },
    { type = "figure", figures = { "bonehand", "claw" }, motion = "claw", rate = 1.3, size = 12, life = 2.4,
      reach = 24, z0 = -0.8, z1 = 1.0, anim = 2, pingpong = true },
    { type = "figure", figures = { "star" }, motion = "orbit", rate = 0.8, size = 11, life = 3, radius = 22,
      height = 10, spin = 1.2, anim = 2 },
    { type = "rain", rate = 4, rate2 = 14, steps = 8, edge = 1, up = 1.0, spread = 0.9, size = 11,
      head = "ffffff", z0 = -0.6, z1 = 0.6, trail = 1.1 },
  },
}

-- Wolves, cats, hyenas, raptors: snarling heads, snapping jaws, claw rakes,
-- eyes in the dark.
LOOKS.fang = {
  palette = "fang", fire = { "ffe0b0", "e8a050", "a85a20", "4a2408" }, rainSet = "dust",
  rain = { "f0d8a8", "b08a50", "5a4024" }, embers = "dust", emberRamp = { "f0d8b0", "a8865a", "4a3420" },
  wakeSet = "∴", wake = { "e8c890", "8a6438", "2a1c0e" }, strideLen = 18, wakeMirror = true,
  layers = {
    { type = "figure", figures = { "wolf" }, motion = "rise", rate = 0.8, size = 12, life = 2.6, reach = 24,
      vy = 6, z0 = -1.2, z1 = 0.5, anim = 1.6 },
    { type = "figure", figures = { "jaws" }, motion = "claw", rate = 0.9, size = 12, life = 1.6, reach = 18,
      z0 = -0.6, z1 = 1.0, anim = 4, dissolve = "embers" },
    { type = "figure", figures = { "rake" }, motion = "flash", rate = 1.2, size = 12, life = 0.45, reach = 26,
      z0 = -0.3, z1 = 1.1, endShare = 0.5, dissolve = "none" },
    { type = "figure", figures = { "eyes" }, motion = "flash", rate = 0.7, size = 11, life = 1.6, reach = 30,
      z0 = -1.6, z1 = -0.8, endShare = 0.6, palette = "wild" },
    { type = "rain", rate = 3, rate2 = 18, steps = 6, edge = 2, up = -0.6, spread = 1.0, size = 10,
      head = "fff0d0", z0 = -0.3, z1 = 0.6, trail = 0.6 },
  },
}

-- Bears, boars, gorillas: big heads, fists and claws, dust.
LOOKS.brute = {
  palette = "brute", fire = { "f0dcc0", "b89a78", "6a5a48", "2a2018" }, rainSet = "dust",
  rain = { "e8d0b0", "a08060", "4a3828" }, embers = "dust", emberRamp = { "e8d8c0", "a08868", "4a3c2c" },
  wakeSet = "∴", wake = { "d8b890", "8a6a48", "2a2014" }, strideLen = 24, wakeMirror = true,
  layers = {
    { type = "figure", figures = { "bear", "boar" }, motion = "rise", rate = 0.7, size = 12, life = 2.6,
      reach = 22, vy = 5, z0 = -1.2, z1 = 0.4, anim = 1.5 },
    { type = "figure", figures = { "claw" }, motion = "claw", rate = 1.1, size = 12, life = 1.9,
      reach = 20, z0 = -0.7, z1 = 1.0, anim = 2.5, pingpong = true, dissolve = "embers" },
    { type = "figure", figures = { "rake" }, motion = "flash", rate = 1.0, size = 13, life = 0.45, reach = 24,
      z0 = -0.2, z1 = 1.1, endShare = 0.5, dissolve = "none", palette = "fang" },
    { type = "rain", rate = 4, rate2 = 16, steps = 5, edge = 2, up = -0.4, spread = 1.2, fan = 0.6, size = 10,
      head = "fff0d8", z0 = -0.3, z1 = 0.7, trail = 0.6 },
  },
}

-- Spiders, scorpids, silithid, wasps: spiders run along the bar and drop on
-- threads, fangs drip venom, stings curl up, silk hangs.
LOOKS.venom = {
  palette = "venom", fire = { "f0ffb0", "b6ff3a", "5ab010", "1a4004" }, rainSet = "!:.'",
  rain = { "f0ffb0", "a8f02a", "4a9a10", "142a04" }, embers = "!:.'", emberRamp = { "e8ffa0", "8ae02a", "2a6a0a" },
  wakeSet = ":", wake = { "d8ff8a", "6ab01a", "1a3a04" }, strideLen = 10,
  layers = {
    { type = "figure", figures = { "spider" }, motion = "crawl", rate = 1.2, size = 11, speed = 46, anim = 7,
      hop = 1, z0 = -1.0, z1 = 0.8, facing = 1, mirror = false },
    { type = "figure", figures = { "dropspider" }, motion = "hang", rate = 0.6, size = 11, life = 3, reach = 26,
      anim = 5, z0 = -0.8, z1 = 0.6, sway = 6, swayRate = 1.5, dissolve = "none" },
    { type = "figure", figures = { "fangs" }, motion = "claw", rate = 0.8, size = 12, life = 2.0, reach = 16,
      anim = 2.5, z0 = -0.6, z1 = 0.9 },
    { type = "figure", figures = { "sting" }, motion = "claw", rate = 0.6, size = 12, life = 2.2, reach = 20,
      anim = 2, pingpong = true, z0 = -1.2, z1 = 0.2 },
    { type = "tendril", rate = 1.2, len0 = 6, len1 = 12, size = 10, curl = 0.4, up = 0.2, wave = 0.05,
      edge = 2, set = "|", pattern = "|||:", tipSet = ".", ramp = { "f0f0ff", "a8a0c8", "4a4060" },
      tipRamp = { "e8ffa0", "a8f02a", "4a9a10" }, accent = ":", life = 2.5, z0 = -0.6, z1 = 0.6, taper = 0.2 },
  },
}

-- Bats, owls, carrion birds, wind serpents: bats wheel round the bar, an owl
-- blinks on its end, wind curls off it.
LOOKS.gale = {
  palette = "gale", fire = { "f4fbff", "c0e0f8", "7ab0e0", "2a5a90" }, rainSet = "~-'.,",
  rain = { "ffffff", "c8e4ff", "6aa8e0", "1e3c68" }, embers = "'.,`", emberRamp = { "f4fbff", "a8c8e8", "4a6a90" },
  wakeSet = "v", wake = { "e8f4ff", "8ab0d8", "2a3c5a" }, strideLen = 26,
  layers = {
    { type = "figure", figures = { "bat", "bat", "bird" }, motion = "orbit", rate = 1.6, size = 11, life = 3.2,
      radius = 24, height = 16, spin = 1.8, anim = 9, depth = 1.4, bob = 6 },
    { type = "figure", figures = { "owl" }, motion = "flash", rate = 0.35, size = 12, life = 3.0, reach = 14,
      endShare = 1.0, loop = true, anim = 0.8, z0 = -0.3, z1 = 0.3, dissolve = "rain" },
    { type = "rain", rate = 7, rate2 = 24, steps = 9, edge = 3, up = 0.2, spread = 0.4, fan = 0.0, curl = 1.4,
      size = 11, head = "ffffff", z0 = -0.8, z1 = 0.8, trail = 0.8 },
  },
}

-- Crabs, crocolisks, turtles, sea serpents: crabs scuttle, jaws break the
-- surface, fish leap, water runs off the bar.
LOOKS.tide = {
  palette = "tide", fire = { "e8ffff", "8ae8ff", "2aa8d8", "0a3a6a" }, rainSet = "water",
  rain = { "ffffff", "a8f0ff", "2aa8d8", "0a2a4a" }, embers = "water", emberRamp = { "ffffff", "8ae8ff", "2a7ab0" },
  wakeSet = "~", wake = { "c8f8ff", "4ab0d8", "0a2a48" }, strideLen = 16,
  layers = {
    { type = "figure", figures = { "crab" }, motion = "crawl", rate = 0.7, size = 10, speed = 30, anim = 5,
      z0 = -0.8, z1 = 0.8, mirror = false },
    { type = "figure", figures = { "croc" }, motion = "claw", rate = 0.6, size = 11, life = 2.2, reach = 12,
      anim = 3, z0 = -0.8, z1 = 0.6, palette = "marsh", dissolve = "rain" },
    { type = "figure", figures = { "fish" }, motion = "crawl", rate = 0.9, size = 11, speed = 60, hop = 22,
      anim = 2.2, z0 = -1.0, z1 = 0.9, facing = -1, mirror = false, dissolve = "rain" },
    { type = "rain", rate = 8, rate2 = 15, steps = 8, edge = 2, up = -1.5, spread = 0.3, fan = 0.2, size = 11,
      head = "ffffff", z0 = -0.4, z1 = 0.4, trail = 1.0 },
  },
}

-- Other beasts: eyes in the dark, jaws, claw rakes, brambles.
LOOKS.wild = {
  palette = "wild", fire = { "e8f0c0", "a8c070", "5a7038", "1e2810" }, rainSet = "leaf",
  rain = { "e8f8b0", "9ac850", "4a7020", "142008" }, embers = "dust", emberRamp = { "e0e8c0", "8a9a68", "3a4428" },
  wakeSet = "∴", wake = { "d8e0b0", "7a8a58", "1e2414" }, strideLen = 18, wakeMirror = true,
  layers = {
    { type = "figure", figures = { "eyes" }, motion = "flash", rate = 1.6, size = 11, life = 1.8, reach = 34,
      z0 = -1.6, z1 = 0.2, endShare = 0.5 },
    { type = "figure", figures = { "jaws" }, motion = "claw", rate = 0.7, size = 12, life = 1.6, reach = 16,
      z0 = -0.6, z1 = 1.0, anim = 4, palette = "fang", dissolve = "embers" },
    { type = "figure", figures = { "rake" }, motion = "flash", rate = 0.9, size = 12, life = 0.45, reach = 24,
      z0 = -0.2, z1 = 1.1, endShare = 0.5, dissolve = "none", palette = "fang" },
    { type = "tendril", rate = 1.0, len0 = 6, len1 = 11, size = 10, curl = 1.2, up = 0.6, edge = 4,
      set = "|/\\", pattern = "|/%|\\&", tipSet = "%&", ramp = { "c8e890", "6a9a3a", "2a4014" },
      tipRamp = { "e8ffb0", "a8d860" }, accent = "%&", life = 3, z0 = -1.2, z1 = 0.4 },
  },
}

-- Critters: a butterfly and a few glowing motes. Gentle; it's a rabbit.
LOOKS.mote = {
  palette = "mote", fire = { "fffde0", "fff0a0", "e8c870", "8a7040" }, rainSet = "·°.'",
  rain = { "fffbe0", "ffe8a0", "c8a860" }, embers = "·°.", emberRamp = { "ffffff", "fff0b0", "c8b070" },
  wakeSet = "·", wake = { "fff8d0", "c8b880", "4a4430" }, strideLen = 14,
  layers = {
    { type = "figure", figures = { "butterfly" }, motion = "orbit", rate = 0.7, size = 10, life = 4, radius = 18,
      height = 12, spin = 1.1, anim = 6, bob = 6 },
    { type = "rain", rate = 1.5, rate2 = 8, steps = 4, edge = 1, up = 1.2, spread = 1.0, size = 9,
      set = "·°.'", head = "fffbe0", z0 = -0.4, z1 = 0.4, trail = 1.2 },
  },
}

-- Elementals: storm clouds over the bar, lightning out of it, whirlwinds.
LOOKS.tempest = {
  palette = "tempest", fire = { "ffffff", "d8eeff", "9ac8ff", "6a6aff", "2a206a" }, rainSet = "storm",
  rain = { "ffffff", "c8e8ff", "7aa8ff", "3a3aa8", "10103a" }, embers = "spark",
  emberRamp = { "ffffff", "c8e8ff", "7a8aff" }, wakeSet = "'", wake = { "c8e8ff", "6a8ad8", "1a2050" }, strideLen = 14,
  layers = {
    { type = "figure", figures = { "cloud" }, motion = "rise", rate = 0.7, size = 12, life = 3.2, reach = 20,
      vy = 4, anim = 3, z0 = -1.4, z1 = 0.3 },
    { type = "rain", rate = 2.2, steps = 9, edge = 0, up = 0.4, spread = 1.6, size = 12, instant = true,
      zig = 1.1, trail = 0.35, head = "ffffff", set = "storm", ramp = { "ffffff", "d8f0ff", "8aa8ff", "4a3ad0" },
      z0 = -0.4, z1 = 1.0 },
    { type = "tendril", rate = 1.4, len0 = 10, len1 = 18, size = 10, curl = 2.6, up = 0.8, edge = 4, wave = 0.04,
      set = "~-'", pattern = "~-~'", tipSet = "'", ramp = { "f4fbff", "a8c8f0", "4a6aa8" },
      tipRamp = { "ffffff", "d8f0ff" }, life = 2.4, z0 = -1.2, z1 = 1.0, zcurl = 2 },
  },
}

-- Giants: stone fists and standing stones rise with glowing runes.
LOOKS.monolith = {
  palette = "monolith", fire = { "e8fff8", "7affd8", "1ab89a", "0a4a3a" }, rainSet = "dust",
  rain = { "e8e0d0", "b0a690", "6a6250", "2a261e" }, embers = "dust", emberRamp = { "e8e0d0", "a89e88", "4a443a" },
  wakeSet = "∴", wake = { "d8d0c0", "8a8270", "2a2620" }, strideLen = 30,
  layers = {
    { type = "figure", figures = { "stonefist" }, motion = "claw", rate = 0.5, size = 12, life = 3.0, reach = 22,
      anim = 1.5, z0 = -1.0, z1 = 0.6, dissolve = "rain" },
    { type = "figure", figures = { "menhir" }, motion = "claw", rate = 0.8, size = 12, life = 3.4, reach = 14,
      anim = 2, z0 = -1.5, z1 = 0.4, dissolve = "rain" },
    { type = "figure", figures = { "star" }, motion = "orbit", rate = 0.6, size = 10, life = 3.5, radius = 26,
      height = 10, spin = 0.9, anim = 2, palette = "sigil" },
    { type = "rain", rate = 5, rate2 = 12, steps = 6, edge = 2, up = -1.4, spread = 0.4, size = 10,
      head = "f0ece0", z0 = -0.3, z1 = 0.3, trail = 0.9 },
  },
}

-- Dragonkin, evokers: wings beat from the bar's ends, a dragon's head
-- breathes fire, flame pours off the top.
LOOKS.wyrmfire = {
  palette = "wyrmfire", fire = DRAGONFIRE, rainSet = "fireMid", rain = { "fff8d0", "ffb020", "e04a10", "5a0e04" },
  emberRamp = { "ffffff", "ffd040", "ff6010", "6a0e04" }, wakeSet = "#%", wake = { "ffb030", "c8400a", "3a0802" },
  strideLen = 22,
  layers = {
    { type = "figure", figures = { "wing" }, motion = "attach", size = 17, anim = 3.2, pingpong = true,
      anchors = { { -1, 3, false, -0.2 }, { 1, 3, true, -0.2 } }, lift = 14 },
    { type = "flame", rate = 18, h0 = 4, h1 = 9, w0 = 2, w1 = 4, size = 12, z0 = -1.2, z1 = 0.8, embers = 1.4 },
    { type = "figure", figures = { "dragon" }, motion = "lunge", rate = 0.35, size = 11, life = 2.0, reach = 16,
      z0 = -0.5, z1 = -0.1, toward = 1.3 },
    { type = "rain", rate = 3, rate2 = 20, steps = 7, edge = 1, up = 1.3, spread = 0.5, size = 11,
      head = "fff8d0", z0 = -0.4, z1 = 0.4, trail = 0.7 },
  },
}

-- Mechanical: cogs turn on the bar, pistons pump off its top, steam vents,
-- circuit traces run out of it.
LOOKS.circuit = {
  palette = "circuit", fire = { "f4f8fa", "c8d4dc", "8a98a4", "4a5460" }, rainSet = "binary",
  rain = { "e8fff8", "3affd0", "0a8a70", "042a22" }, embers = "spark", emberRamp = { "ffffff", "bff8ff", "3ac8e0" },
  wakeSet = "=", wake = { "c8d4dc", "6a7a8a", "1e2630" }, strideLen = 14,
  layers = {
    { type = "figure", figures = { "gear" }, motion = "attach", size = 13, anim = 6,
      anchors = { { -1, 3, false, 0.2 }, { 1, 3, true, 0.2 }, { -0.45, 1, false, -0.6 }, { 0.45, 1, true, -0.6 } },
      lift = 2 },
    { type = "figure", figures = { "piston" }, motion = "attach", size = 11, anim = 5, pingpong = true,
      anchors = { { -0.15, 1, false, -0.9 }, { 0.2, 1, false, -1.1 } }, lift = 1 },
    { type = "figure", figures = { "steam" }, motion = "rise", rate = 1.4, size = 10, life = 1.8, reach = 18,
      vy = 14, anim = 3, z0 = -1.2, z1 = 0.2, dissolve = "none" },
    { type = "tendril", rate = 1.4, len0 = 8, len1 = 14, size = 10, curl = 0, wave = 0, edge = 0, up = 0,
      set = "-|+", pattern = "--+||+", tipSet = "o", ramp = { "a8fff0", "3ac8a8", "0a4a3a" },
      tipRamp = { "ffffff", "8affe8" }, accent = "+", life = 2.2, z0 = -1.0, z1 = 0.6, spread = 0.0 },
    { type = "rain", rate = 4, rate2 = 22, steps = 8, edge = 0, up = 0.2, spread = 0.6, size = 10,
      head = "e8fff8", z0 = -0.5, z1 = 0.7, trail = 0.8 },
  },
}

-- Humanoids, ogres included: blades and fists thrust up out of the bar,
-- banners fly on its ends.
LOOKS.warband = {
  palette = "warband", fire = { "ffe8c0", "ff9a3a", "d8401a", "601008" }, rainSet = "!|/\\",
  rain = { "fff0e0", "ffa070", "c83a1a", "4a0a04" }, embers = "embers", emberRamp = { "fff0d0", "ff9a3a", "a02a0a" },
  wakeSet = "∴", wake = { "d8c0a0", "8a6a48", "2a1c10" }, strideLen = 22, wakeMirror = true,
  layers = {
    { type = "figure", figures = { "sword", "axe", "sword" }, motion = "claw", rate = 1.5, size = 12, life = 1.8,
      reach = 18, z0 = -1.2, z1 = 0.9, anim = 1, dissolve = "embers" },
    { type = "figure", figures = { "hammer" }, motion = "claw", rate = 0.8, size = 12, life = 1.8, reach = 18,
      z0 = -0.5, z1 = 1.0, anim = 1, dissolve = "embers" },
    { type = "figure", figures = { "banner" }, motion = "attach", size = 11, anim = 3,
      anchors = { { -1, 1, false, -0.5 }, { 1, 1, false, -0.5 } } },
    { type = "flame", rate = 6, h0 = 2, h1 = 4, w0 = 1, w1 = 2, size = 10, z0 = -1.2, z1 = 0.2, life = 0.8 },
  },
}

-- Aberrations and the void: tentacles curl out of every edge, eyes open in
-- the dark around it.
LOOKS.void = {
  palette = "void", fire = { "f0e0ff", "c09aff", "7a4ae0", "2a0a6a" }, rainSet = "void",
  rain = { "f0e0ff", "c09aff", "6a3ac8", "1e0a48" }, embers = "void", emberRamp = { "ffffff", "d8b8ff", "7a4ae0" },
  wakeSet = "o", wake = { "e0c8ff", "8a5ae0", "200a48" }, strideLen = 16,
  layers = {
    { type = "tendril", rate = 3.2, len0 = 10, len1 = 20, size = 11, curl = 1.6, up = 0.4, wave = 0.16,
      edge = 0, set = "Oo", pattern = "OOoOo°oo°", tipSet = "~", ramp = { "d8b8ff", "8a4ae8", "3a148a" },
      tipRamp = { "ffd0f4", "ff6ad0" }, accent = "°", life = 3.2, z0 = -1.4, z1 = 1.0, zcurl = 1.6, taper = 0.45 },
    { type = "figure", figures = { "eye" }, motion = "flash", rate = 1.2, size = 11, life = 2.2, reach = 30,
      z0 = -1.6, z1 = 0.4, endShare = 0.5, anim = 2.5, dissolve = "rain" },
    { type = "rain", rate = 3, rate2 = 12, steps = 7, edge = 0, up = 0.2, spread = 1.0, curl = 0.8, size = 10,
      head = "ffffff", z0 = -0.8, z1 = 0.8, trail = 1.0 },
  },
}

-- Totems: a totem pole rises, runes and stones orbit, kanji rise.
LOOKS.sigil = {
  palette = "sigil", fire = { "fff4d0", "ffd070", "e09020", "6a3a08" }, rainSet = "kanji",
  rain = { "fff4d0", "ffc850", "b07018", "3a1e04" }, embers = "rune", emberRamp = { "fff8e0", "ffd070", "a86a10" },
  wakeSet = "†", wake = { "fff0c0", "c08a30", "3a2208" }, strideLen = 20,
  layers = {
    { type = "figure", figures = { "totem" }, motion = "claw", rate = 0.5, size = 11, life = 3.4, reach = 14,
      anim = 1.2, z0 = -1.0, z1 = 0.4 },
    { type = "figure", figures = { "star" }, motion = "orbit", rate = 0.6, size = 10, life = 3.5,
      radius = 24, height = 12, spin = 1.0, anim = 2 },
    -- standing stones go round on the ground, below the bar
    { type = "figure", figures = { "menhir" }, motion = "orbit", ground = true, rate = 0.5, size = 7, life = 4.5,
      radius = 22, depth = 0.8, spin = 0.6, anim = 2 },
    { type = "rain", rate = 5, rate2 = 14, steps = 8, edge = 1, up = 1.2, spread = 0.8, size = 11,
      head = "fffbe8", z0 = -0.6, z1 = 0.6, trail = 1.0 },
  },
}

-- Paladins, priests: angel wings on the ends, crosses of light rising, rays.
LOOKS.radiant = {
  palette = "radiant", fire = HOLYFIRE, rainSet = "holy", rain = { "ffffff", "fff4c0", "ffd060", "a87010" },
  embers = "holy", emberRamp = { "ffffff", "fff4c0", "e0b040" }, wakeSet = "+", wake = { "fffbe0", "e0c060", "4a3a10" },
  strideLen = 20,
  layers = {
    { type = "figure", figures = { "angelwing" }, motion = "attach", size = 13, anim = 1.6, pingpong = true,
      anchors = { { -1, 3, false, -0.4 }, { 1, 3, true, -0.4 } }, lift = 10 },
    { type = "figure", figures = { "cross" }, motion = "rise", rate = 0.9, size = 11, life = 2.6, reach = 22,
      vy = 10, anim = 2, z0 = -1.2, z1 = 0.6 },
    { type = "flame", rate = 10, h0 = 3, h1 = 7, w0 = 1, w1 = 2, size = 11, z0 = -1.4, z1 = 0.6,
      baseSet = "|!", midSet = "|!:", tipSet = "'.", life = 1.2, embers = 0.6, sway = 1.5 },
    { type = "rain", rate = 5, rate2 = 16, steps = 10, edge = 1, up = 2.0, spread = 0.2, fan = 0.5, size = 11,
      head = "ffffff", z0 = -0.6, z1 = 0.6, trail = 1.0 },
  },
}

-- Rogues: daggers fly along the bar, eyes in the shadow, smoke coils.
LOOKS.shade = {
  palette = "shade", fire = { "e0d8f0", "a898c8", "6a5a8a", "2a2040" }, rainSet = "smoke",
  rain = { "e8e0f8", "9a88c0", "4a3a6a", "18102a" }, embers = "smoke", emberRamp = { "e0d8f0", "8a7aa8", "2a2040" },
  wakeSet = ".", wake = { "c8b8e8", "6a5a8a", "1a1428" }, strideLen = 16,
  layers = {
    { type = "figure", figures = { "dagger" }, motion = "crawl", rate = 1.8, size = 12, speed = 120, hop = 0,
      anim = 1, z0 = -0.6, z1 = 1.0, lift = 6, dissolve = "embers" },
    { type = "figure", figures = { "eyes" }, motion = "flash", rate = 1.3, size = 11, life = 1.8, reach = 30,
      z0 = -1.6, z1 = 0.0, endShare = 0.6 },
    { type = "tendril", rate = 2.0, len0 = 8, len1 = 14, size = 11, curl = 2.0, up = 0.8, wave = 0.1, edge = 4,
      set = "~-=", pattern = "~~-=~-", tipSet = "~", ramp = { "f4eeff", "b8a8e0", "5a4a80" },
      tipRamp = { "e8ffb0", "9aff4a" }, life = 2.6, z0 = -1.4, z1 = 0.6, taper = 0.5 },
  },
}

-- Mages: stars wheel round the bar, an eye opens, arcane fire.
LOOKS.arcane = {
  palette = "arcane", fire = ARCANEFIRE, rainSet = "rune", rain = { "ffffff", "f0c8ff", "b06aff", "3a1a8a" },
  embers = "stars", emberRamp = { "ffffff", "e8c8ff", "8a5ae0" }, wakeSet = "☆", wake = { "f0e0ff", "a870f0", "2a1260" },
  strideLen = 20,
  layers = {
    { type = "figure", figures = { "star" }, motion = "orbit", rate = 2.0, size = 11, life = 3.4, radius = 24,
      height = 12, spin = 1.6, anim = 3, depth = 1.5 },
    { type = "figure", figures = { "eye" }, motion = "flash", rate = 0.5, size = 11, life = 2.0, reach = 28,
      z0 = -1.2, z1 = 0.2 },
    { type = "flame", rate = 12, h0 = 3, h1 = 7, w0 = 1, w1 = 3, size = 11, z0 = -1.4, z1 = 0.6,
      baseSet = "*◇◆", midSet = "*+◇", tipSet = "'.·", life = 1.1, embers = 1.0 },
    { type = "rain", rate = 4, rate2 = 16, steps = 8, edge = 0, up = 0.6, spread = 1.0, curl = 0.6, size = 11,
      head = "ffffff", z0 = -0.6, z1 = 0.6, trail = 1.0 },
  },
}

-- Druids: vines with leaves and flowers grow out of the bar, an owl blinks.
LOOKS.bloom = {
  palette = "bloom", fire = { "f0ffd0", "b8f06a", "5ab02a", "1a4a0a" }, rainSet = "leaf",
  rain = { "f0ffd0", "a8e050", "4a8a20", "142a06" }, embers = "leaf", emberRamp = { "f0ffd0", "b8f06a", "4a8a20" },
  wakeSet = "%", wake = { "c8f08a", "5a9a2a", "142a06" }, strideLen = 18,
  layers = {
    { type = "tendril", rate = 2.4, len0 = 9, len1 = 18, size = 11, curl = 1.2, up = 0.7, wave = 0.08, edge = 4,
      set = "|/\\", pattern = "|/%|\\&|/@", tipSet = "@*", ramp = { "c8e890", "6a9a3a", "1e3410" },
      tipRamp = { "ffe8f4", "ff8ac8" }, accent = "%&@", life = 3.4, z0 = -1.3, z1 = 0.8, taper = 0.3 },
    { type = "figure", figures = { "flower" }, motion = "claw", rate = 0.9, size = 11, life = 2.6, reach = 10,
      anim = 1.5, z0 = -0.8, z1 = 0.8 },
    { type = "figure", figures = { "owl" }, motion = "flash", rate = 0.25, size = 12, life = 3.0, reach = 12,
      endShare = 1.0, loop = true, anim = 0.8, z0 = -0.3, z1 = 0.3, palette = "gale" },
  },
}

-- Monks: jade swirls, cranes, fists.
LOOKS.jade = {
  palette = "jade", fire = { "f4fff8", "a8ffd8", "3ad898", "0e7a50", "04301e" }, rainSet = "~'.",
  rain = { "f4fff8", "8affc8", "2ab880", "0a3a24" }, embers = "~'.", emberRamp = { "ffffff", "a8ffd8", "3ac88a" },
  wakeSet = "~", wake = { "c8ffe8", "4ac898", "0a2a1c" }, strideLen = 18,
  layers = {
    { type = "tendril", rate = 2.2, len0 = 10, len1 = 18, size = 10, curl = 2.8, up = 0.8, wave = 0.04, edge = 4,
      set = "~-", pattern = "~-~-'", tipSet = "'", ramp = { "e8fff4", "5affb0", "0e6a48" },
      tipRamp = { "fff4c8", "ffd86a" }, life = 2.4, z0 = -1.4, z1 = 1.0, zcurl = 2, taper = 0.5 },
    { type = "figure", figures = { "crane" }, motion = "orbit", rate = 0.6, size = 11, life = 3.6, radius = 26,
      height = 18, spin = 1.0, anim = 2.5 },
    { type = "tendril", rate = 1.4, len0 = 6, len1 = 12, size = 10, curl = -2.4, up = 0.6, wave = 0.05, edge = 3,
      set = "~-", pattern = "~-~'", tipSet = "°", ramp = { "fffbe8", "ffe08a", "c8a030" },
      tipRamp = { "ffffff", "e8fff4" }, life = 2.0, z0 = -0.8, z1 = 0.8, zcurl = 1.5, taper = 0.5 },
  },
}

-- Warriors: blades and steel, sparks, banners.
LOOKS.steel = {
  palette = "steel", fire = { "fff0e0", "ffb07a", "e0502a", "601808" }, rainSet = "!|/\\",
  rain = { "ffffff", "c8d4e8", "7a8aa8", "2a3040" }, embers = "spark", emberRamp = { "ffffff", "ffd0a0", "e06020" },
  wakeSet = "∴", wake = { "d0d8e8", "7a8498", "1e2230" }, strideLen = 22, wakeMirror = true,
  layers = {
    { type = "figure", figures = { "sword", "axe", "hammer" }, motion = "claw", rate = 1.8, size = 12, life = 1.6,
      reach = 18, z0 = -1.3, z1 = 1.0, anim = 1, dissolve = "embers" },
    { type = "figure", figures = { "banner" }, motion = "attach", size = 11, anim = 3,
      anchors = { { -1, 1, false, -0.5 }, { 1, 1, false, -0.5 } }, palette = "warband" },
    { type = "flame", rate = 8, h0 = 3, h1 = 5, w0 = 1, w1 = 2, size = 10, z0 = -1.2, z1 = 0.4, life = 0.8 },
  },
}

---------------------------------------------------------------------------
-- Which look for which mob.
---------------------------------------------------------------------------
-- Creature types, as UnitCreatureType returns them on an English client.
-- Other languages fall through to the class lookup or a neutral look.
Themes.BY_CREATURE = {
  Demon = "hellfire", Undead = "bone", Elemental = "tempest", Giant = "monolith",
  Dragonkin = "wyrmfire", Mechanical = "circuit", Humanoid = "warband", Aberration = "void",
  ["Not specified"] = "void", ["Gas Cloud"] = "tempest", Totem = "sigil", Critter = "mote",
  Beast = "wild", ["Wild Pet"] = "mote", ["Non-combat Pet"] = "mote",
}
-- Beast families (UnitCreatureFamily).
Themes.BY_FAMILY = {
  Wolf = "fang", Cat = "fang", Hyena = "fang", Raptor = "fang", Fox = "fang", Devilsaur = "fang",
  Bear = "brute", Boar = "brute", Gorilla = "brute", Rhino = "brute", Ravager = "brute", Clefthoof = "brute",
  Spider = "venom", Scorpid = "venom", Silithid = "venom", Wasp = "venom", ["Nether Ray"] = "venom",
  Bat = "gale", Owl = "gale", ["Carrion Bird"] = "gale", ["Wind Serpent"] = "gale", Dragonhawk = "gale",
  Crocolisk = "tide", Turtle = "tide", Crab = "tide", Serpent = "tide",
  ["Core Hound"] = "hellfire", Felhunter = "felfire",
}
-- Player classes (UnitClass's second return).
Themes.BY_CLASS = {
  WARRIOR = "steel", PALADIN = "radiant", HUNTER = "fang", ROGUE = "shade", PRIEST = "radiant",
  SHAMAN = "tempest", MAGE = "arcane", WARLOCK = "hellfire", DRUID = "bloom", DEATHKNIGHT = "rime",
  MONK = "jade", DEMONHUNTER = "felfire", EVOKER = "wyrmfire",
}

Themes.ORDER = { "hellfire", "felfire", "bone", "rime", "fang", "brute", "venom", "gale", "tide", "wild",
  "mote", "tempest", "monolith", "wyrmfire", "circuit", "warband", "void", "sigil", "radiant", "shade",
  "arcane", "bloom", "jade", "steel" }

-- The look for a mob: class for players, then beast family, then creature
-- type. Any of them may be nil (unreadable or secret).
function Themes.pick(classFile, family, creatureType)
  if classFile and Themes.BY_CLASS[classFile] then return Themes.BY_CLASS[classFile] end
  if family and Themes.BY_FAMILY[family] then return Themes.BY_FAMILY[family] end
  if creatureType and Themes.BY_CREATURE[creatureType] then return Themes.BY_CREATURE[creatureType] end
  return "void"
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
  fx.tetherRamp = compileRamp({ "ffffff", "ffb0a0", "ff3a2a", "8a0a0a" })
  fx.looseRamp = compileRamp({ "fff0d0", "ffb04a", "c86a10", "4a2004" })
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
