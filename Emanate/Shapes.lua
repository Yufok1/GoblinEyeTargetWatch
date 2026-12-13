-- Emanate shapes: claws, fangs, talons, horns, tentacles, vines, blades, shards, wings, bolts
-- and the like, drawn fresh every time one is made. Pure Lua 5.1, no WoW API.
--
-- A shape is laid out as strokes (curves that taper to a point) and filled
-- triangles in the figure's own space (u across, v up, in glyph sizes, the
-- root at 0,0 on the bar), then stamped into a grid of glyph cells. Each cell
-- gets a glyph by what covers it: solid blocks inside the mass, slanted
-- strokes along its edges, points at its tips; and a shade from how the light
-- falls on it. Every shape is made with its own random proportions, so no two
-- claws or swords are the same. Nothing here allocates once the module is
-- loaded: the grid and the figures are reused.

local _, parent = ...
parent = parent or {}
parent.Emanate = parent.Emanate or {}
local ns = parent.Emanate

local Shapes = {}
ns.Shapes = Shapes

local floor, sqrt, sin, cos, abs, atan2, pi = math.floor, math.sqrt, math.sin, math.cos, math.abs, math.atan2, math.pi
local min, max = math.min, math.max

local PX, PY = 0.56, 0.9          -- cell pitch in glyph sizes (as Core draws figures)
local GC, GR = 44, 18             -- grid: columns (centred on the root), rows up
local G = GC * GR
Shapes.MAXCELLS = 192             -- Core.MAXC
local NF = 3                      -- frames per shape

-- the grid, reused for every shape and frame
local cov, core, tx, ty, tw, tt, part, tip, dc = {}, {}, {}, {}, {}, {}, {}, {}, {}
for k = 1, G do cov[k], core[k], tx[k], ty[k], tw[k], tt[k], part[k], tip[k], dc[k] = 0, 0, 0, 0, 9, 0, 0, 0, 9 end
local touched, nTouched = {}, 0
local index = {}                  -- grid cell -> figure cell, per shape
for k = 1, G do index[k] = 0 end
local used, nUsed = {}, 0
for k = 1, G do touched[k], used[k] = 0, 0 end

-- parts, as the palettes name them
local P_A, P_D, P_T, P_H, P_X, P_F = 1, 2, 3, 4, 5, 6
local PART_NAME = { "a", "d", "t", "h", "x", "f" }

local glyphs                       -- glyph numbers, looked up once
local function g(c) return ns.Themes.glyph(c) end
local function initGlyphs()
  glyphs = {
    full = g("█"), dense = g("▓"), mid = g("▒"), light = g("░"),
    up = g("▲"), down = g("▼"), dia = g("◆"),
    vbar = g("|"), slash = g("/"), back = g("\\"), dash = g("-"),
    lt = g("<"), gt = g(">"), caret = g("^"), vee = g("v"),
    dot = g("·"), colon = g(":"),
  }
end

-- The glow styles: the sprite each glyph becomes (Sprites.lua). fig for a
-- shape's cells (outlines and ridges as lines of light, the body a faint
-- haze, points as bright spikes), dot for everything else (in "glow" only).
-- Built once, the first time a glow style is used.
local figMap, dotMap
function Shapes.styleMaps()
  if not figMap then
    if not glyphs then initGlyphs() end
    local SP = ns.SPRITES
    figMap, dotMap = {}, {}
    for gl = 1, ns.ATLAS_COUNT do figMap[gl], dotMap[gl] = SP.haze, SP.spark end
    figMap[glyphs.dash], figMap[glyphs.slash] = SP.dash, SP.slash
    figMap[glyphs.vbar], figMap[glyphs.back] = SP.vbar, SP.back
    figMap[glyphs.mid] = SP.glint
    figMap[glyphs.up], figMap[glyphs.down] = SP.up, SP.down
    figMap[glyphs.gt], figMap[glyphs.lt] = SP.right, SP.left
    for _, id in pairs(SP) do figMap[id], dotMap[id] = id, id end
  end
  return figMap, dotMap
end

local rand, rs                     -- the caller's random source
local function rnd() return rand(rs) end
local function rr(a, b) return a + (b - a) * rand(rs) end
local function ri(a, b) return a + floor(rand(rs) * (b - a + 1)) end

-- the shape's pose: a lean and a mirror, applied to every point
local lean, cl, sl, mir = 0, 1, 0, 1
local function xf(u, v)
  u = u * mir
  return u * cl - v * sl, u * sl + v * cl
end

local function reset()
  for j = 1, nTouched do
    local k = touched[j]
    cov[k], core[k], tw[k], tip[k], part[k], dc[k] = 0, 0, 9, 0, 0, 9
  end
  nTouched = 0
end

local function touch(k)
  if cov[k] == 0 and tw[k] == 9 and part[k] == 0 then
    nTouched = nTouched + 1
    touched[nTouched] = k
  end
end

-- The strokes themselves, kept beside the cells for the glow styles: each
-- shape is drawn there as a few dozen segments of light (Core draws each as
-- one sprite, rotated along it). A segment: its centre, length, angle,
-- thickness, which sprite (SEG_*) and part. Frame by frame, in drawing order,
-- so segment k is the same piece of the shape in every frame.
local SEG_LINE, SEG_POINT, SEG_FILL, SEG_WEDGE, SEG_ORB = 1, 2, 3, 4, 5
Shapes.SEG_LINE, Shapes.SEG_POINT, Shapes.SEG_FILL, Shapes.SEG_WEDGE, Shapes.SEG_ORB =
  SEG_LINE, SEG_POINT, SEG_FILL, SEG_WEDGE, SEG_ORB
local recFig, recFi, recN = nil, 1, 0
local THIN = 0.3                  -- half-widths under this are one line of light
local EDGE_IN, EDGE_W = 0.07, 0.16  -- a thick stroke's outline: how far in, how thick
local CORE_MIN, CORE_W = 0.45, 0.14 -- its middle line, on strokes at least this wide
local function seg(u0, v0, u1, v1, thick, kind, pt)
  if not recFig or recN >= Shapes.MAXCELLS then return end
  local du, dv = u1 - u0, v1 - v0
  local len = sqrt(du * du + dv * dv)
  if len < 0.02 then return end
  recN = recN + 1
  local fr = recFi
  recFig.sx[fr][recN], recFig.sy[fr][recN] = (u0 + u1) * 0.5, (v0 + v1) * 0.5
  recFig.sl[fr][recN], recFig.sa[fr][recN] = len, atan2(dv, du)
  recFig.sw[fr][recN], recFig.sk[fr][recN], recFig.sp[fr][recN] = thick, kind, pt > 0 and pt or P_A
end

-- Stamp a disc of half-width w at (u, v), heading (dx, dy), stroke position t.
local function stamp(u, v, w, dx, dy, t, pt, isTip)
  local c0 = floor((u - w - 0.6) / PX + GC / 2)
  local c1 = floor((u + w + 0.6) / PX + GC / 2)
  local r0 = floor((v - w - 0.6) / PY)
  local r1 = floor((v + w + 0.6) / PY)
  if c0 < 0 then c0 = 0 end
  if c1 > GC - 1 then c1 = GC - 1 end
  if r0 < 0 then r0 = 0 end
  if r1 > GR - 1 then r1 = GR - 1 end
  for r = r0, r1 do
    local cv = (r + 0.5) * PY
    for c = c0, c1 do
      local cu = (c + 0.5 - GC / 2) * PX
      local du, dv = cu - u, cv - v
      local d = sqrt(du * du + dv * dv)
      local a = (w + 0.38 - d) / 0.76
      if a > 0 then
        if a > 1 then a = 1 end
        local k = r * GC + c + 1
        touch(k)
        if a > cov[k] then cov[k] = a end
        local inner = w - d
        if inner > core[k] then core[k] = inner end
        if d < dc[k] then dc[k] = d end
        -- the stroke nearest the cell's centre names its heading and part
        if d - w < tw[k] - 0.0 then
          tw[k] = d - w
          tx[k], ty[k], tt[k] = dx, dy, t
          if pt > 0 then part[k] = pt end
          tip[k] = isTip and 1 or 0
        end
      end
    end
  end
end

-- A stroke: a quadratic curve from (u0,v0) through control (uc,vc) to (u1,v1),
-- half-width w0 at the root to w1 at the end. Parts: root part to tip part at
-- the given split. pointed: its end is a point (a tip glyph).
local function stroke(u0, v0, uc, vc, u1, v1, w0, w1, pRoot, pTip, split, pointed, bulge)
  u0, v0 = xf(u0, v0)
  uc, vc = xf(uc, vc)
  u1, v1 = xf(u1, v1)
  local len = sqrt((uc - u0) ^ 2 + (vc - v0) ^ 2) + sqrt((u1 - uc) ^ 2 + (v1 - vc) ^ 2)
  local n = floor(len / 0.22) + 2
  bulge = bulge or 0
  if recFig then
    -- a few straight pieces along the curve. A thin stroke is one line of
    -- light per piece; a thick one is drawn as the preview draws it: a faint
    -- body, a bright outline down each side and a hot line down the middle
    local wm = w0 > w1 and w0 or w1
    local piece = wm * 3 > 0.8 and wm * 3 or 0.8
    local nsg = floor(len / piece) + 1
    if nsg > 4 then nsg = 4 end
    local pu, pv, pw = u0, v0, w0
    local pdx, pdy = 2 * (uc - u0), 2 * (vc - v0)
    for j = 1, nsg do
      local t = j / nsg
      local a, b, c = (1 - t) * (1 - t), 2 * (1 - t) * t, t * t
      local qu, qv = a * u0 + b * uc + c * u1, a * v0 + b * vc + c * v1
      local qw = w0 + (w1 - w0) * t + bulge * sin(t * pi)
      if qw < 0.05 then qw = 0.05 end
      local qdx, qdy = 2 * (1 - t) * (uc - u0) + 2 * t * (u1 - uc), 2 * (1 - t) * (vc - v0) + 2 * t * (v1 - vc)
      local pt = (j - 0.5) / nsg < split and pRoot or pTip
      local last = j == nsg and (pointed or qw < pw * 0.45)
      if (pw > qw and pw or qw) < THIN then
        if last then seg(pu, pv, qu, qv, pw * 2, SEG_POINT, pt)
        else seg(pu, pv, qu, qv, pw + qw, SEG_LINE, pt) end
      else
        local ew = last and 0.02 or qw - EDGE_IN
        seg(pu, pv, qu, qv, pw + qw, last and SEG_WEDGE or SEG_FILL, pt)
        local pl = sqrt(pdx * pdx + pdy * pdy)
        local ql = sqrt(qdx * qdx + qdy * qdy)
        local pnu, pnv = pl > 0 and -pdy / pl or 0, pl > 0 and pdx / pl or 1
        local qnu, qnv = ql > 0 and -qdy / ql or 0, ql > 0 and qdx / ql or 1
        local pe = pw - EDGE_IN
        seg(pu + pnu * pe, pv + pnv * pe, qu + qnu * ew, qv + qnv * ew, EDGE_W, SEG_LINE, pt)
        seg(pu - pnu * pe, pv - pnv * pe, qu - qnu * ew, qv - qnv * ew, EDGE_W, SEG_LINE, pt)
        if pw > CORE_MIN then seg(pu, pv, qu, qv, CORE_W, last and SEG_POINT or SEG_LINE, pt) end
      end
      pu, pv, pw, pdx, pdy = qu, qv, qw, qdx, qdy
    end
  end
  for s = 0, n do
    local t = s / n
    local a, b, c = (1 - t) * (1 - t), 2 * (1 - t) * t, t * t
    local u = a * u0 + b * uc + c * u1
    local v = a * v0 + b * vc + c * v1
    local dx = 2 * (1 - t) * (uc - u0) + 2 * t * (u1 - uc)
    local dy = 2 * (1 - t) * (vc - v0) + 2 * t * (v1 - vc)
    local dl = sqrt(dx * dx + dy * dy)
    if dl > 0 then dx, dy = dx / dl, dy / dl end
    local w = w0 + (w1 - w0) * t + bulge * sin(t * pi)
    if w < 0.05 then w = 0.05 end
    stamp(u, v, w, dx, dy, t, t < split and pRoot or pTip, pointed and t > 0.9)
  end
end

-- A straight tapered spike, convenient for teeth, points and shards.
local function spike(u0, v0, ang, len, w, pRoot, pTip, split)
  local u1, v1 = u0 + cos(ang) * len, v0 + sin(ang) * len
  stroke(u0, v0, (u0 + u1) / 2, (v0 + v1) / 2, u1, v1, w, 0.04, pRoot, pTip, split or 0.55, true)
end

-- A filled triangle (for membranes and blade bodies).
local function tri(au, av, bu, bv, cu, cv, pt)
  au, av = xf(au, av)
  bu, bv = xf(bu, bv)
  cu, cv = xf(cu, cv)
  local c0 = floor(min(au, bu, cu) / PX + GC / 2)
  local c1 = floor(max(au, bu, cu) / PX + GC / 2)
  local r0 = floor(min(av, bv, cv) / PY)
  local r1 = floor(max(av, bv, cv) / PY)
  if c0 < 0 then c0 = 0 end
  if c1 > GC - 1 then c1 = GC - 1 end
  if r0 < 0 then r0 = 0 end
  if r1 > GR - 1 then r1 = GR - 1 end
  local area = (bu - au) * (cv - av) - (cu - au) * (bv - av)
  if area == 0 then return end
  if recFig then
    -- longest side as the base, filled by wedges narrowing to the far corner
    local lab = (bu - au) ^ 2 + (bv - av) ^ 2
    local lbc = (cu - bu) ^ 2 + (cv - bv) ^ 2
    local lca = (au - cu) ^ 2 + (av - cv) ^ 2
    local x0, y0, x1, y1, xa, ya, L2
    if lab >= lbc and lab >= lca then x0, y0, x1, y1, xa, ya, L2 = au, av, bu, bv, cu, cv, lab
    elseif lbc >= lca then x0, y0, x1, y1, xa, ya, L2 = bu, bv, cu, cv, au, av, lbc
    else x0, y0, x1, y1, xa, ya, L2 = cu, cv, au, av, bu, bv, lca end
    local base = sqrt(L2)
    local k = floor(base / 0.7) + 1
    if k > 3 then k = 3 end
    for j = 1, k do
      local t = (j - 0.5) / k
      seg(x0 + (x1 - x0) * t, y0 + (y1 - y0) * t, xa, ya, base / k * 1.3, SEG_WEDGE, pt)
    end
  end
  for r = r0, r1 do
    for c = c0, c1 do
      local hits = 0
      for sy = 0, 1 do
        for sx = 0, 1 do
          local pu = (c + 0.25 + sx * 0.5 - GC / 2) * PX
          local pv = (r + 0.25 + sy * 0.5) * PY
          local w1 = ((bu - pu) * (cv - pv) - (cu - pu) * (bv - pv)) / area
          local w2 = ((cu - pu) * (av - pv) - (au - pu) * (cv - pv)) / area
          if w1 >= 0 and w2 >= 0 and w1 + w2 <= 1 then hits = hits + 1 end
        end
      end
      if hits > 0 then
        local k = r * GC + c + 1
        touch(k)
        local a = hits / 4
        if a > cov[k] then cov[k] = a end
        if hits == 4 and core[k] < 0.5 then core[k] = 0.5 end
        if part[k] == 0 or tw[k] > 0 then part[k] = pt end
      end
    end
  end
end

-- A disc stamped on its own (a pommel, a hub, a sucker): an orb of light.
local function blob(u, v, w, dx, dy, t, pt, isTip)
  if recFig then seg(u - w * 0.5, v, u + w * 0.5, v, w * 2, SEG_ORB, pt) end
  stamp(u, v, w, dx, dy, t, pt, isTip)
end

---------------------------------------------------------------------------
-- The shapes. Each draws one frame at pose p (0, 0.5, 1) with the seeds it
-- was given (S1..S8, fixed for the shape so its frames match).
---------------------------------------------------------------------------
local S = {}
for i = 1, 24 do S[i] = 0 end
local function qp(a, b, c, t) return (1 - t) * (1 - t) * a + 2 * (1 - t) * t * b + t * t * c end

local make = {}

-- Claws: three to five thick hooked nails out of a knuckle, all curling the
-- same way, like a hand raking.
make.claw = function(p)
  local k = S[1] >= 4 and 4 or 3
  local H = S[2] * 1.05
  local d = S[9] > 0.5 and 1 or -1
  local w0 = S[10] * 1.05
  for i = 1, k do
    local f = (i - (k + 1) / 2) / ((k - 1) / 2)          -- -1 .. 1
    local u0 = f * S[3] * 1.3
    local len = H * (1 - abs(f) * 0.3) * (0.75 + S[4 + i] * 0.4)
    local lean = f * 0.18 * len
    local mu, mv = u0 + lean * 0.5 + d * len * 0.06, len * 0.6
    stroke(u0, 0, u0 + lean * 0.2, len * 0.32, mu, mv, w0, w0 * 0.72, P_D, P_A, 0.4, false)
    -- the hook: over and down, further as it rakes
    local hk = 0.42 + p * 0.22
    stroke(mu, mv, mu + d * len * 0.12 + lean * 0.4, len * 1.02, mu + d * len * hk + lean * 0.5,
      len * (0.86 - p * 0.12), w0 * 0.72, 0.03, P_A, P_T, 0.35, true)
  end
  -- the knuckles they grow from
  local span = S[3] * 1.3 + w0
  stroke(-span, 0.1, 0, -0.25, span, 0.1, w0 * 0.55, w0 * 0.55, P_D, P_D, 1, false)
end

-- Talons: a raptor's foot. Three toes and a hind one, each a jointed digit
-- ending in a hard hooked claw.
make.talon = function(p)
  local H = S[2] * 1.05
  local T = S[10]
  stroke(0, 0, 0, H * 0.15, 0, H * 0.28, T * 1.5, T * 1.7, P_D, P_D, 1, false)
  local ku, kv = 0, H * 0.28
  for i = 1, 4 do
    local f = i - 2                                         -- -1, 0, 1, and the hind toe
    local a
    if i == 4 then a = pi / 2 + (S[9] > 0.5 and 1 or -1) * (1.25 + p * 0.2)
    else a = pi / 2 + f * (0.62 - p * 0.22) * S[3] * 0.75 end
    local len = H * (i == 4 and 0.32 or 0.48) * (0.9 + S[4 + i] * 0.2) * (f == 0 and 1.12 or 1)
    local eu, ev = ku + cos(a) * len, kv + sin(a) * len
    -- the toe, in two joints
    local ju, jv = ku + cos(a + 0.1) * len * 0.55, kv + sin(a + 0.1) * len * 0.55
    stroke(ku, kv, (ku + ju) / 2, (kv + jv) / 2, ju, jv, T * 1.05, T * 0.95, P_D, P_A, 1, false)
    stroke(ju, jv, (ju + eu) / 2, (jv + ev) / 2, eu, ev, T * 0.95, T * 0.8, P_A, P_A, 1, false)
    -- the claw hooks over the end, curling outward and down
    local side = (i == 4) and (cos(a) > 0 and 1 or -1) or (f == 0 and (S[9] > 0.5 and 1 or -1) or f)
    local cl = len * (0.62 + p * 0.12)
    local cu, cv = eu + cos(a) * cl * 0.7, ev + sin(a) * cl * 0.7
    stroke(eu, ev, cu, cv, cu + side * cl * 0.55, cv - cl * 0.35, T * 0.8, 0.03, P_A, P_T, 0.2, true)
  end
end

-- Horns: a pair of ridged demon horns sweeping out and up, tips turning in.
make.horns = function(p)
  local H = S[2] * 1.15
  local T = S[10] * 2.1
  local sp = S[3] * 0.55
  for s2 = -1, 1, 2 do
    local b = s2 * sp
    local reach = H * (0.34 + S[5] * 0.1) * (0.92 + p * 0.08)
    local mu, mv = b + s2 * reach, H * (0.55 + S[6] * 0.1)
    stroke(b, 0, b + s2 * reach * 0.75, H * 0.12, mu, mv, T, T * 0.62, P_D, P_A, 0.6, false)
    local tu, tv = b + s2 * reach * (0.55 - p * 0.15), H * (1.2 + S[7] * 0.15)
    stroke(mu, mv, mu + s2 * reach * 0.25, H * 1.0, tu, tv, T * 0.62, 0.03, P_A, P_T, 0.45, true)
    -- ridges across the sweep
    for j = 1, 4 do
      local t = j / 5
      local a, bb, c = (1 - t) * (1 - t), 2 * (1 - t) * t, t * t
      local u = a * b + bb * (b + s2 * reach * 0.75) + c * mu
      local v = a * 0 + bb * H * 0.12 + c * mv
      local w = T * (1 - t * 0.38) * 0.72
      local nu, nv = -(H * 0.12 * 2 * (1 - t) + (mv - H * 0.12) * 2 * t), 0
      nv = (s2 * reach * 0.75 * 2 * (1 - t) + (mu - b - s2 * reach * 0.75) * 2 * t)
      local nl = sqrt(nu * nu + nv * nv)
      if nl > 0 then nu, nv = nu / nl, nv / nl end
      stroke(u - nu * w, v - nv * w, u, v + 0.1, u + nu * w, v + nv * w, 0.12, 0.12, P_H, P_H, 1, false)
    end
  end
end

-- A tentacle: a thick tapering arm writhing up out of the bar in an S,
-- suckers along its inner side. One or two.
local function arm(p, thorny)
  local n = S[1] >= 3 and 2 or 1
  local H = S[2] * 1.2
  for j = 1, n do
    local u0 = n == 1 and 0 or (j == 1 and -1 or 1) * S[3] * 0.7
    local s2 = ((j + (S[9] > 0.5 and 1 or 0)) % 2 == 0) and 1 or -1
    local amp = H * (0.22 + S[5] * 0.1)
    local ph = (p - 0.5) * 2                              -- -1 .. 1, the writhe
    local T = S[10] * 1.9 * (n == 2 and 0.85 or 1)
    local p1u, p1v = u0 + s2 * amp * (0.5 + ph * 0.5), H * 0.36
    local p2u, p2v = u0 - s2 * amp * (0.6 - ph * 0.4), H * 0.72
    local p3u, p3v = u0 + s2 * amp * (0.9 + ph * 0.3), H * (1.0 + S[6] * 0.1)
    stroke(u0, 0, u0 + s2 * amp * 0.2, H * 0.18, p1u, p1v, T, T * 0.78, P_D, P_A, 0.5, false)
    stroke(p1u, p1v, p1u + (p1u - u0) * 0.5, H * 0.56, p2u, p2v, T * 0.78, T * 0.5, P_A, P_A, 1, false)
    stroke(p2u, p2v, p2u + (p2u - p1u) * 0.5, H * 0.9, p3u, p3v, T * 0.5, 0.03, P_A, P_T, 0.5, true)
    if thorny then
      -- thorns along it, and a leaf or two
      for k2 = 1, 5 do
        local t = k2 / 6
        local seg = k2 <= 2 and 1 or (k2 <= 4 and 2 or 3)
        local au, av, cu, cv, bu, bv
        if seg == 1 then au, av, cu, cv, bu, bv = u0, 0, u0 + s2 * amp * 0.2, H * 0.18, p1u, p1v
        elseif seg == 2 then au, av, cu, cv, bu, bv = p1u, p1v, p1u + (p1u - u0) * 0.5, H * 0.56, p2u, p2v
        else au, av, cu, cv, bu, bv = p2u, p2v, p2u + (p2u - p1u) * 0.5, H * 0.9, p3u, p3v end
        local tt = (k2 % 2 == 0) and 0.6 or 0.35
        local u, v = qp(au, cu, bu, tt), qp(av, cv, bv, tt)
        local side = (k2 % 2 == 0) and 1 or -1
        local w = T * (1 - t * 0.6)
        if k2 == 3 then
          local lu, lv = u + side * T * 2.2, v + T * 1.2
          tri(u, v, lu, lv, u + side * T * 0.6, v + T * 1.9, P_X)
          stroke(u, v, (u + lu) / 2, (v + lv) / 2 + 0.3, lu, lv, 0.12, 0.03, P_X, P_X, 1, true)
        else
          stroke(u + side * w * 0.6, v, u + side * w * 1.2, v + 0.15, u + side * (w + 0.75), v + 0.45, 0.22, 0.03, P_T, P_T, 1, true)
        end
      end
    else
      -- suckers on the inside of the first two bends
      for k2 = 1, 4 do
        local t = k2 / 5
        local qu = k2 <= 2 and p1u or p2u
        local qv = k2 <= 2 and p1v or p2v
        local ou = (k2 % 2 == 0) and 0.35 or -0.35
        blob(qu + ou * T * 0.6, qv + (t - 0.5) * T * 1.4, 0.22, 0, 1, 0.5, P_H, false)
      end
    end
  end
end
make.tentacle = function(p) arm(p, false) end
-- A vine: a thorny stem coiling up, a leaf on it.
make.vine = function(p) arm(p, true) end

-- Jaws: two rows of uneven fangs, opening and snapping shut.
make.jaws = function(p)
  local W, n = S[3] * 1.8, S[1] + 2
  local gap = S[2] * (0.4 + (1 - p) * 0.6)
  for i = 1, n do
    local f = n > 1 and (i - 1) / (n - 1) or 0.5
    local u = -W + f * 2 * W
    local side = (f - 0.5) * 2
    local big = (i == 1 or i == n) and 1.25 or (0.7 + S[4 + (i % 8)] * 0.35)
    local tl = gap * 0.7 * big
    -- an upper fang, hooked a little toward the middle
    stroke(u, gap + tl * 0.3, u - side * 0.3, gap - tl * 0.25, u - side * 0.6, gap + tl * 0.3 - tl,
      0.5 * big + 0.15, 0.04, P_A, P_T, 0.45, true)
    -- a lower one between them
    if i < n then
      local u2 = u + W / (n - 1)
      stroke(u2, 0, u2 + side * 0.2, tl * 0.35, u2 + side * 0.45, tl * 0.75,
        0.45 * big + 0.12, 0.04, P_A, P_T, 0.45, true)
    end
  end
end

-- A maw: a beast's mouth seen from the front, the jaws gaping and then
-- slamming shut. Two jaw lines meeting at the hinges, the upper one hung
-- with uneven fangs and two long canines, the lower set between them, so
-- the teeth lock together as it shuts.
make.maw = function(p)
  local H = S[2] * 0.95
  local W = S[3] * 1.4 + H * 0.3
  local T = S[10] * 0.42
  local base = H * 0.3
  local gap = H * (0.66 * (1 - p) + 0.04)
  local top = base + gap
  local lift = H * 0.26                      -- how far the jaws bow at the middle
  -- the jaws: thin gum lines, the upper arching up, the lower dipping down
  stroke(-W, top, 0, top + lift * 2, W, top, T, T, P_D, P_D, 1, false)
  stroke(-W * 0.88, base, 0, base - lift * 2, W * 0.88, base, T * 0.8, T * 0.8, P_D, P_D, 1, false)
  for i = -1, 1, 2 do
    -- past the teeth they run back toward the hinge, and don't meet
    stroke(i * W, top, i * W * 1.14, top + H * 0.02, i * W * 1.24, top - gap * 0.3, T, 0.03, P_D, P_T, 0.6, true)
    stroke(i * W * 0.88, base, i * W * 1.0, base + H * 0.03, i * W * 1.06, base + gap * 0.3, T * 0.8, 0.03, P_D, P_T, 0.6, true)
  end
  local n = S[1] + 3                         -- upper teeth, 5 .. 7
  for k = 1, n do
    local t = 0.08 + 0.84 * (k - 1) / (n - 1)
    local side = (t - 0.5) * 2
    local u = qp(-W, 0, W, t)
    local v = qp(top, top + lift * 2, top, t)
    local canine = (k == 2 or k == n - 1)
    local big = canine and 1.75 or (0.75 + S[4 + (k % 8)] * 0.45)
    local len = H * 0.32 * big
    -- hangs down, hooked a little back toward the hinge
    stroke(u, v, u + side * len * 0.14, v - len * 0.5, u - side * len * 0.06, v - len,
      (canine and 0.55 or 0.4) * (0.8 + S[10] * 0.3), 0.03, P_A, P_T, 0.45, true)
    if k < n then
      -- a lower tooth set between each pair, pointing up
      local t2 = t + 0.42 / (n - 1)
      local side2 = (t2 - 0.5) * 2
      local u2 = qp(-W * 0.88, 0, W * 0.88, t2)
      local v2 = qp(base, base - lift * 2, base, t2)
      local low = (k == 1 or k == n - 1) and 1.45 or (0.6 + S[4 + ((k + 3) % 8)] * 0.4)
      local l2 = H * 0.26 * low
      stroke(u2, v2, u2 - side2 * l2 * 0.12, v2 + l2 * 0.5, u2 + side2 * l2 * 0.05, v2 + l2,
        0.36 * (0.8 + S[10] * 0.3), 0.03, P_A, P_T, 0.45, true)
    end
  end
end

-- Splinters: a thing breaking. Jagged slivers bursting out from a point,
-- each turned its own way, flying further apart frame by frame.
make.splinter = function(p)
  local R = S[2] * 0.55
  local cy = R * 1.1
  local n = S[1] + 4                         -- 6 .. 8 slivers
  for k = 1, n do
    local a = S[9] * 6.28 + (k + S[4 + (k % 8)] * 0.6) / n * 2 * pi
    local d = R * (0.15 + p * 0.85) * (0.7 + S[4 + ((k + 2) % 8)] * 0.6)
    local u, v = cos(a) * d, cy + sin(a) * d
    local len = R * (0.5 + S[4 + ((k + 5) % 8)] * 0.5)
    local tw = a + (S[4 + (k % 8)] - 0.5) * 1.2 + p * (k % 2 == 0 and 0.6 or -0.6)
    local du, dv = cos(tw) * len * 0.5, sin(tw) * len * 0.5
    -- a sliver: thick in its middle, sharp at both ends, a little bent
    stroke(u - du, v - dv, u + dv * 0.15, v - du * 0.15, u + du, v + dv,
      0.04, 0.04, P_A, P_T, 0.5, true, 0.13 + S[10] * 0.08)
  end
  if p < 0.3 then blob(0, cy, 0.7, 0, 1, 0, P_H, false) end
end

-- A halo: a ring of light seen from a little above, its back half dim and
-- its front bright, short rays standing up off it, motes rising through it.
make.halo = function(p)
  local R = S[3] * 1.1 + S[2] * 0.35
  local ry = R * 0.32
  local cy = ry + S[2] * 0.15
  local n = 8
  local da = 2 * pi / n
  local k = 1 / cos(da / 2)
  local ph = S[9] * 6.28
  for i = 0, n - 1 do
    local a0, a1 = ph + i * da, ph + (i + 1) * da
    local am = (a0 + a1) / 2
    local front = sin(am) < 0
    stroke(cos(a0) * R, cy + sin(a0) * ry, cos(am) * R * k, cy + sin(am) * ry * k,
      cos(a1) * R, cy + sin(a1) * ry, 0.1, 0.1, front and P_A or P_D, front and P_A or P_D, 1, false)
  end
  -- thin shafts of light rising off the whole ring, breathing
  local nr = S[1] * 2 + 6
  for i = 1, nr do
    local a = ph + (i - 0.5) / nr * 2 * pi
    local u, v = cos(a) * R, cy + sin(a) * ry
    local len = S[2] * (0.35 + S[4 + (i % 8)] * 0.35) * (0.6 + ((p + i * 0.37) % 1) * 0.6)
    local front = sin(a) < 0
    stroke(u, v, u, v + len * 0.5, u * 1.04, v + len, 0.07, 0.03, front and P_A or P_D, P_T, 0.5, true)
  end
  -- motes drifting up through it
  for i = 1, 3 do
    local t = (p + i / 3) % 1
    blob((S[4 + i] - 0.5) * R * 0.8, cy + (t - 0.2) * S[2] * 0.7, 0.16, 0, 1, 0, P_H, false)
  end
end

-- A streak: something running off fast. Three comet trails, staggered,
-- thin at the tail and swelling to a hard point at the head, which leads.
make.streak = function(p)
  local L = S[2] * 1.3
  local H = S[2] * 0.3
  for i = 1, 3 do
    local v = H * (0.6 + (i - 1) * 0.9) + (S[4 + i] - 0.5) * H * 0.4
    local lead = (i == 2 and 0.35 or 0) * L + S[6 + i] * L * 0.12
    local len = L * (0.6 + S[4 + ((i + 3) % 8)] * 0.3) * (0.8 + p * 0.3)
    local hu = lead
    local tu = hu - len
    local bow = (i - 2) * H * 0.25
    -- the trail: a hair of light thickening toward the head
    stroke(tu, v + bow, (tu + hu) * 0.5, v - bow * 0.5, hu - 0.6, v, 0.03, 0.16 + S[10] * 0.08, P_D, P_A, 0.7, false)
    -- the head: a short hard point
    stroke(hu - 0.6, v, hu, v + 0.03, hu + 1.1, v, 0.16 + S[10] * 0.08, 0.03, P_A, P_T, 0.4, true)
  end
end

-- Converging spears: everyone's on it. Three to five spears driving in from
-- above and both sides at one point over the plate, closing on it.
make.converge = function(p)
  local R = S[2] * 0.95
  local cy = R * 0.75
  local k = S[1] + 1                         -- 3 .. 5 spears
  local gap = R * (0.42 - p * 0.24)          -- how far the points still stand off
  for i = 1, k do
    local f = (i - 1) / (k - 1)
    local a = pi * (0.08 + f * 0.84) + (S[4 + i] - 0.5) * 0.18
    local ca, sa = cos(a), sin(a)
    local len = R * (0.75 + S[4 + ((i + 3) % 8)] * 0.3)
    local tu, tv = ca * gap, cy + sa * gap
    local hu, hv = ca * (gap + R * 0.32), cy + sa * (gap + R * 0.32)
    local bu, bv = ca * (gap + len), cy + sa * (gap + len)
    -- the shaft, then the head: a hard leaf point
    stroke(bu, bv, (bu + hu) * 0.5, (bv + hv) * 0.5, hu, hv, 0.06, 0.08, P_D, P_A, 0.5, false)
    stroke(hu, hv, (hu + tu) * 0.5 - sa * 0.05, (hv + tv) * 0.5 + ca * 0.05, tu, tv,
      0.2 + S[10] * 0.08, 0.03, P_A, P_T, 0.3, true, 0.08)
  end
  if p > 0.6 then blob(0, cy, 0.22 + (p - 0.6) * 0.5, 0, 1, 0, P_H, false) end
end

-- Crossed blades: the fight is on. Two long swords swinging in from either
-- side until they meet and cross over the plate, a spark where they bite.
make.clash = function(p)
  local H = S[2] * 1.2
  local sp = S[3] * 0.9
  local sw = -0.3 + p * 0.72                  -- leaning out, swinging in until they cross
  for s2 = -1, 1, 2 do
    local a = pi / 2 - s2 * sw                -- leaning in from its own side
    local ca, sa = cos(a), sin(a)
    local gu, gv = -s2 * sp, H * 0.08         -- the guard
    -- the grip and pommel below the guard
    stroke(gu - ca * H * 0.16, gv - sa * H * 0.16, gu - ca * H * 0.08, gv - sa * H * 0.08, gu, gv,
      0.12, 0.12, P_D, P_D, 1, false)
    blob(gu - ca * H * 0.18, gv - sa * H * 0.18, 0.18, ca, sa, 0, P_D, false)
    -- the crossguard
    stroke(gu + sa * H * 0.12, gv - ca * H * 0.12, gu, gv + 0.05, gu - sa * H * 0.12, gv + ca * H * 0.12,
      0.08, 0.08, P_D, P_D, 1, false)
    -- the blade: a long straight taper with a fuller down it
    local eu, ev = gu + ca * H, gv + sa * H
    stroke(gu, gv, (gu + eu) * 0.5, (gv + ev) * 0.5, eu, ev, 0.22 + S[10] * 0.06, 0.03, P_A, P_T, 0.8, true)
    stroke(gu + ca * 0.3, gv + sa * 0.3, gu + ca * H * 0.4, gv + sa * H * 0.4, gu + ca * H * 0.7, gv + sa * H * 0.7,
      0.04, 0.03, P_H, P_H, 1, false)
  end
  -- where they bite
  if sw > 0.1 then
    local cy = H * 0.08 + sp / math.tan(sw)
    if cy < H * 0.9 then
      blob(0, cy, 0.25 + (p - 0.5) * 0.4, 0, 1, 0, P_H, false)
      for j = 1, 4 do
        local a = S[9] * 6.28 + j * 1.57 + p
        spike(0, cy, a, S[2] * 0.12 * (0.6 + S[4 + j] * 0.6), 0.06, P_A, P_T, 0.3)
      end
    end
  end
end

-- A seal: a thing worth having. A cut gem standing on its point, a smaller
-- one inside it, short rays of light round it breathing.
-- the stone's corners, top round to the right
local function cornerU(j, wd) j = j % 4 return (j == 1 and wd) or (j == 3 and -wd) or 0 end
local function cornerV(j, R) j = j % 4 return (j == 0 and R) or (j == 2 and -R) or 0 end
make.seal = function(p)
  local R = S[2] * 0.52
  local cy = R * 1.25
  local wd = R * (0.62 + S[5] * 0.12)
  -- the outer stone, then the inner one
  local r2 = 0.45
  for j = 0, 3 do
    local u0, v0, u1, v1 = cornerU(j, wd), cy + cornerV(j, R), cornerU(j + 1, wd), cy + cornerV(j + 1, R)
    local pt = j < 2 and P_A or P_D
    stroke(u0, v0, (u0 + u1) * 0.5, (v0 + v1) * 0.5, u1, v1, 0.1, 0.1, pt, pt, 1, false)
  end
  for j = 0, 3 do
    local u0, v0, u1, v1 = cornerU(j, wd) * r2, cy + cornerV(j, R) * r2, cornerU(j + 1, wd) * r2, cy + cornerV(j + 1, R) * r2
    stroke(u0, v0, (u0 + u1) * 0.5, (v0 + v1) * 0.5, u1, v1, 0.07, 0.07, P_H, P_H, 1, false)
  end
  -- facets from the inner stone out to the corners
  for j = 0, 3 do
    local u, v = cornerU(j, wd), cornerV(j, R)
    stroke(u * r2, cy + v * r2, u * 0.7, cy + v * 0.7, u * 0.95, cy + v * 0.95, 0.04, 0.03, P_D, P_A, 1, false)
  end
  -- rays round it, breathing
  local n = 8
  for j = 1, n do
    local a = (j - 0.5) / n * 2 * pi
    local ca, sa = cos(a), sin(a)
    local r0 = R * 1.25
    local len = R * (0.3 + ((p + j * 0.29) % 1) * 0.35) * (j % 2 == 0 and 1 or 0.6)
    stroke(ca * r0 * 0.8, cy + sa * r0, ca * (r0 + len * 0.5) * 0.8, cy + sa * (r0 + len * 0.5),
      ca * (r0 + len) * 0.8, cy + sa * (r0 + len), 0.06, 0.02, P_A, P_T, 0.4, true)
  end
end

-- Pinions: something above the rest. A great pair of wings spreading wide
-- behind the plate, long flight feathers fanning out as they open.
make.pinions = function(p)
  local H = S[2] * 0.9
  local spread = 0.55 + p * 0.35
  for s2 = -1, 1, 2 do
    local ru, rv = s2 * S[3] * 0.35, H * 0.25
    -- the leading edge: shoulder to wrist to tip
    local wu, wv = ru + s2 * H * 0.55 * spread, H * (0.75 + p * 0.1)
    local tu, tv = wu + s2 * H * 0.65 * spread, H * (1.05 + S[5] * 0.15)
    stroke(ru, rv, ru + s2 * H * 0.2, H * 0.7, wu, wv, 0.2, 0.15, P_D, P_A, 0.5, false)
    stroke(wu, wv, wu + s2 * H * 0.3, wv + H * 0.12, tu, tv, 0.15, 0.03, P_A, P_T, 0.6, true)
    -- the flight feathers hanging off it, fanning out and down
    local nf = 5 + (S[1] > 3 and 1 or 0)
    for j = 1, nf do
      local t = (j - 0.5) / nf
      local bu, bv
      if t < 0.5 then
        local q = t * 2
        bu, bv = qp(ru, ru + s2 * H * 0.2, wu, q), qp(rv, H * 0.7, wv, q)
      else
        local q = (t - 0.5) * 2
        bu, bv = qp(wu, wu + s2 * H * 0.3, tu, q), qp(wv, wv + H * 0.12, tv, q)
      end
      local fa = -pi / 2 + s2 * (0.15 + t * 1.15 * spread)
      local len = H * (0.45 + t * 0.35) * (0.85 + S[4 + (j % 8)] * 0.3)
      local eu, ev = bu + cos(fa) * len, bv + sin(fa) * len
      stroke(bu, bv, (bu + eu) * 0.5 + s2 * len * 0.06, (bv + ev) * 0.5, eu, ev,
        0.13, 0.03, P_A, P_T, 0.55, true, 0.06)
    end
  end
end

-- A chain: not yours. A slack run of iron links hung across the plate,
-- flat and edge-on by turns, giving way in the middle as it goes.
make.chain = function(p)
  local W = S[2] * 1.25
  local sag = S[2] * 0.25
  local n = 9
  local brk = p > 0.45                         -- it has snapped
  local drop = brk and (p - 0.45) * S[2] * 1.1 or 0
  local step = W * 2 / (n - 1)
  for i = 1, n do
    local t = (i - 1) / (n - 1)
    local u = -W + t * 2 * W
    local v = S[2] * 0.6 - sag * (1 - (2 * t - 1) * (2 * t - 1))
    local side = t < 0.5 and -1 or 1
    if brk then v = v - drop * (1 - abs(2 * t - 1)) end
    local tilt = side * (1 - abs(2 * t - 1)) * 0.45 + (brk and side * (1 - abs(2 * t - 1)) * 0.6 or 0)
    local ct, st = cos(tilt), sin(tilt)
    if brk and i == (n + 1) / 2 then
      -- the link that broke: two open hooks hanging off either side
      for s2 = -1, 1, 2 do
        local hu, hv = u + s2 * step * 0.45, v
        stroke(hu, hv, hu - s2 * step * 0.1, hv - step * 0.35, hu - s2 * step * 0.32, hv - step * 0.2,
          0.1, 0.03, P_A, P_T, 0.6, true)
      end
    elseif i % 2 == 1 then
      -- flat: an oval ring, its near side bright
      local a2, b2 = step * 0.72, step * 0.38
      for q = 0, 3 do
        local a0, a1 = q * pi / 2, (q + 1) * pi / 2
        local am = (a0 + a1) / 2
        local x0, y0 = cos(a0) * a2, sin(a0) * b2
        local xm, ym = cos(am) * a2 * 1.41, sin(am) * b2 * 1.41
        local x1, y1 = cos(a1) * a2, sin(a1) * b2
        stroke(u + x0 * ct - y0 * st, v + x0 * st + y0 * ct, u + xm * ct - ym * st, v + xm * st + ym * ct,
          u + x1 * ct - y1 * st, v + x1 * st + y1 * ct, 0.11, 0.11, q >= 2 and P_A or P_D, q >= 2 and P_A or P_D, 1, false)
      end
    else
      -- edge-on: a thick bar through its neighbours' eyes
      local a2 = step * 0.78
      stroke(u - a2 * ct, v - a2 * st, u, v + 0.02, u + a2 * ct, v + a2 * st, 0.17, 0.17, P_A, P_A, 1, false)
      stroke(u - a2 * 0.6 * ct, v - a2 * 0.6 * st, u, v, u + a2 * 0.6 * ct, v + a2 * 0.6 * st, 0.05, 0.05, P_H, P_H, 1, false)
    end
  end
end

-- A mark: kill this one. Two cuts slashed across each other, drawn out
-- longer as they're made, inside four hard corner brackets closing in.
make.mark = function(p)
  local R = S[2] * 0.55
  local cy = R * 1.25
  local len = R * (0.8 + p * 0.45)
  for s2 = -1, 1, 2 do
    local a = pi / 4 * s2 + (S[4 + (s2 + 2)] - 0.5) * 0.25
    local ca, sa = cos(a), sin(a)
    -- a cut: sharp at both ends, widest a little past its middle, bowed
    stroke(-ca * len, cy - sa * len, -sa * len * 0.08, cy + ca * len * 0.08, ca * len, cy + sa * len,
      0.03, 0.03, P_A, P_T, 0.5, true, 0.16 + S[10] * 0.08)
  end
  local br = R * (1.5 - p * 0.3)
  local arm = R * 0.42
  for j = 0, 3 do
    local su = (j == 0 or j == 3) and 1 or -1
    local sv = j < 2 and 1 or -1
    local u, v = su * br, cy + sv * br
    stroke(u - su * arm, v, u, v, u, v - sv * arm, 0.09, 0.09, P_D, P_D, 1, false)
  end
  blob(0, cy, 0.14 + p * 0.14, 0, 1, 0, P_H, false)
end

-- A coil: being bound. A cord wound round and round an upright, front
-- turns bright and back turns dim, drawing tighter as it binds.
make.coil = function(p)
  local H = S[2] * 1.05
  local R = S[2] * (0.5 - p * 0.14)
  local turns = 3
  local n = 30
  local ph = S[9] * 6.28
  local pu, pv, pa
  for k = 0, n do
    local t = k / n
    local a = ph + t * turns * 2 * pi
    local r = R * (0.75 + 0.25 * sin(t * pi))
    local u, v = cos(a) * r, H * (0.1 + t * 0.85) + sin(a) * R * 0.18
    if k > 0 then
      local front = sin((a + pa) * 0.5) < 0
      local pt = front and P_A or P_D
      stroke(pu, pv, (pu + u) * 0.5, (pv + v) * 0.5, u, v, front and 0.14 or 0.1, front and 0.14 or 0.1,
        pt, pt, 1, false)
    end
    pu, pv, pa = u, v, a
  end
  -- the knots that close it, top and bottom
  blob(0, H * 0.1, 0.2, 0, 1, 0, P_H, false)
  blob(0, H * 0.95, 0.2 + p * 0.1, 0, 1, 0, P_H, false)
end

-- A bloom: a heal gathering. Slender petals of light opening upward out of
-- one point, a bright heart, motes lifting off it.
make.bloom = function(p)
  local H = S[2] * 0.95
  local n = 5 + (S[1] > 3 and 2 or 0)
  local open = 0.35 + p * 0.55
  for i = 1, n do
    local f = (i - (n + 1) / 2) / ((n - 1) / 2)       -- -1 .. 1
    local a = pi / 2 + f * open * 1.1
    local len = H * (0.8 - abs(f) * 0.25) * (0.85 + S[4 + (i % 8)] * 0.3)
    local ca, sa = cos(a), sin(a)
    local eu, ev = ca * len, H * 0.1 + sa * len
    -- a petal: a leaf, swelling then closing to a point, curling out a little
    stroke(0, H * 0.1, ca * len * 0.5 - sa * len * 0.1 * f, H * 0.1 + sa * len * 0.5 + ca * len * 0.1 * f,
      eu, ev, 0.04, 0.03, P_D, P_T, 0.35, true, 0.09 + S[10] * 0.06)
    stroke(ca * len * 0.15, H * 0.1 + sa * len * 0.15, ca * len * 0.4, H * 0.1 + sa * len * 0.4,
      ca * len * 0.7, H * 0.1 + sa * len * 0.7, 0.03, 0.02, P_H, P_H, 1, false)
  end
  blob(0, H * 0.14, 0.18 + p * 0.1, 0, 1, 0, P_H, false)
  for i = 1, 3 do
    local t = (p + i / 3) % 1
    blob((S[4 + i] - 0.5) * H * 0.6, H * (0.4 + t * 0.7), 0.13, 0, 1, 0, P_H, false)
  end
end

-- A vortex: a big cast winding up. Curved blades whirling round a core
-- that swells as the power gathers.
make.vortex = function(p)
  local R = S[2] * 0.62
  local cy = R * 1.15
  local n = S[1] + 3                         -- 5 .. 7 blades
  local spin = S[9] * 6.28 + p * 1.3
  for i = 1, n do
    local a0 = spin + (i - 1) / n * 2 * pi
    local r0 = R * (1.05 - p * 0.15)
    local r1 = R * (0.3 - p * 0.1)
    local a1 = a0 + 1.5
    local am = a0 + 0.8
    local front = sin(am) < 0
    -- a blade: wide at its outer root, sweeping in to a point at the core
    stroke(cos(a0) * r0, cy + sin(a0) * r0 * 0.55, cos(am) * R * 0.75, cy + sin(am) * R * 0.75 * 0.55,
      cos(a1) * r1, cy + sin(a1) * r1 * 0.55, 0.2 + S[10] * 0.06, 0.03,
      front and P_A or P_D, P_T, 0.6, true)
  end
  blob(0, cy, 0.35 + p * 0.35, 0, 1, 0, P_H, false)
end

-- A rift: something new coming through. A jagged crack splitting open
-- down the middle, its two edges pulled apart, shards flying from the gap.
make.rift = function(p)
  local H = S[2] * 1.15
  local gap = S[2] * (0.04 + p * 0.16)
  local n = 6
  local pu, pv
  for k = 0, n do
    local t = k / n
    local v = H * (0.05 + t * 0.95)
    local zig = ((k % 2 == 0) and 1 or -1) * S[2] * (0.08 + S[4 + (k % 8)] * 0.08) * (1 - abs(2 * t - 1) * 0.5)
    local w = gap * (1 - abs(2 * t - 1))       -- widest in the middle
    if k > 0 then
      for s2 = -1, 1, 2 do
        stroke(pu + s2 * pv, (t - 1 / n) * H * 0.95 + H * 0.05, (pu + zig) * 0.5 + s2 * (pv + w) * 0.5,
          ((t - 1 / n) + t) * 0.5 * H * 0.95 + H * 0.05, zig + s2 * w, v, 0.09, 0.09,
          s2 < 0 and P_A or P_D, s2 < 0 and P_A or P_D, 1, false)
      end
    end
    pu, pv = zig, w
  end
  -- the light inside the gap
  if p > 0.2 then
    stroke(0, H * 0.2, (S[5] - 0.5) * 0.2, H * 0.5, 0, H * 0.85, 0.04, 0.04, P_H, P_H, 1, false)
  end
  -- shards thrown out of it
  for j = 1, 4 do
    local a = (j % 2 == 0 and 0 or pi) + (S[4 + j] - 0.5) * 1.2
    local d = gap * 2 + S[2] * 0.15 * (0.5 + p)
    local v = H * (0.3 + S[5 + j % 4] * 0.4)
    spike(cos(a) * d, v + sin(a) * d * 0.4, a, S[2] * 0.14, 0.07, P_A, P_T, 0.4)
  end
end

-- An impact: someone has arrived. A heavy point driven down onto the
-- plate, the shock spreading out from where it struck in flattened rings,
-- cracks running off along the ground.
make.impact = function(p)
  local H = S[2] * 1.1
  local hit = H * (0.55 - p * 0.45)          -- where the point is
  stroke(0, hit + H * 0.75, 0, hit + H * 0.4, 0, hit, 0.12, 0.03, P_D, P_T, 0.4, true, 0.12)
  -- the shock: rings widening and flattening
  for r = 1, 2 do
    local R = S[2] * (0.25 + p * 0.55) * (r == 1 and 1 or 0.6)
    local ry = R * 0.25
    local nseg = 8
    for i = 0, nseg - 1 do
      local a0, a1 = i / nseg * 2 * pi, (i + 1) / nseg * 2 * pi
      local am = (a0 + a1) / 2
      local front = sin(am) < 0
      if p > 0.2 or r == 2 then
        stroke(cos(a0) * R, ry + sin(a0) * ry, cos(am) * R * 1.08, ry + sin(am) * ry * 1.08,
          cos(a1) * R, ry + sin(a1) * ry, 0.07, 0.07, front and P_A or P_D, front and P_A or P_D, 1, false)
      end
    end
  end
  -- cracks along the ground
  for j = 1, 4 do
    local side = j % 2 == 0 and 1 or -1
    local len = S[2] * (0.3 + p * 0.5) * (0.7 + S[4 + j] * 0.5)
    local u0 = side * S[2] * 0.1
    stroke(u0, 0.1, u0 + side * len * 0.5, 0.1 + (S[6 + j % 3] - 0.5) * 0.5, u0 + side * len,
      0.1 + (S[5 + j % 3] - 0.5) * 0.4, 0.06, 0.02, P_A, P_T, 0.5, true)
  end
end

-- Rend: you're being torn into. Three raking cuts slashed across the plate
-- one after another, wide in the middle and sharp at both ends.
make.rend = function(p)
  local L = S[2] * 0.75
  local cy = S[2] * 0.7
  local k = 1 + floor(p * 2 + 0.01)          -- 1, 2, 3 cuts
  local a = 0.75 + (S[9] - 0.5) * 0.3
  local ca, sa = cos(a), sin(a)
  for i = 1, 3 do
    if i <= k then
      local off = (i - 2) * S[2] * 0.28
      local cu, cv = off, cy + (S[4 + i] - 0.5) * 0.4
      local len = L * (0.85 + S[5 + i] * 0.3)
      stroke(cu - ca * len, cv - sa * len, cu - sa * len * 0.1, cv + ca * len * 0.1, cu + ca * len, cv + sa * len,
        0.03, 0.03, P_A, P_T, 0.5, true, 0.14 + S[10] * 0.1)
    end
  end
end

-- A crest: your side lost someone, and they come on harder. A ragged crown
-- of dark spikes rising behind the plate, the middle ones tallest.
make.crest = function(p)
  local H = S[2] * 1.05 * (0.6 + p * 0.4)
  local W = S[2] * 0.85
  local n = 7
  for i = 1, n do
    local f = (i - (n + 1) / 2) / ((n - 1) / 2)       -- -1 .. 1
    local u = f * W
    local h = H * (1 - abs(f) * 0.55) * (0.8 + S[4 + (i % 8)] * 0.35)
    local lean = f * 0.25 * h
    -- a spike: thick at its root, a notch partway, a hard point
    stroke(u, 0, u + lean * 0.3 + (S[5 + (i % 7)] - 0.5) * 0.3, h * 0.5, u + lean, h,
      0.26 * S[10] + 0.1, 0.03, P_D, P_T, 0.5, true)
    local nu, nv = u + lean * 0.4, h * 0.45
    spike(nu, nv, pi / 2 + (f >= 0 and -0.9 or 0.9), h * 0.18, 0.07, P_A, P_T, 0.4)
  end
  -- the band they stand on
  stroke(-W * 1.1, 0.15, 0, -0.1, W * 1.1, 0.15, 0.12, 0.12, P_D, P_A, 0.5, false)
end

-- Fangs: two long curved serpent fangs, dripping.
make.fangs = function(p)
  local H, sp = S[2], S[3] * 0.9
  for i = -1, 1, 2 do
    local u0 = i * sp
    local len = H * (0.9 + S[5 + (i + 1) / 2] * 0.2)
    stroke(u0, len, u0 + i * 0.6, len * 0.45, u0 - i * len * 0.18 * (0.5 + p), 0,
      S[10] * 1.1, 0.04, P_A, P_T, 0.5, true)
    if S[9] > 0.4 then
      local dv = (p * len * 0.5)
      blob(u0 - i * len * 0.18 * (0.5 + p), -dv * 0.2, 0.25, 0, -1, 1, P_X, false)
    end
  end
  stroke(-sp - 1, H * 1.05, 0, H * 1.25, sp + 1, H * 1.05, S[10] * 0.9, S[10] * 0.9, P_D, P_D, 1, false)
end

-- A pincer: a crab's claw. A heavy upper jaw, toothed on the inside, and a
-- smaller fixed one, opening and closing.
-- a filled crescent between an outer and an inner curve that meet at a point
local function crescent(ou0, ov0, ouc, ovc, iu0, iv0, iuc, ivc, tu, tv, pt)
  local n = 6
  local pou, pov, piu, piv = ou0, ov0, iu0, iv0
  for k = 1, n do
    local t = k / n
    local nou, nov = qp(ou0, ouc, tu, t), qp(ov0, ovc, tv, t)
    local niu, niv = qp(iu0, iuc, tu, t), qp(iv0, ivc, tv, t)
    tri(pou, pov, nou, nov, piu, piv, pt)
    tri(nou, nov, niu, niv, piu, piv, pt)
    pou, pov, piu, piv = nou, nov, niu, niv
  end
  stroke(ou0, ov0, ouc, ovc, tu, tv, 0.14, 0.03, P_A, P_T, 0.7, true)
  stroke(iu0, iv0, iuc, ivc, tu, tv, 0.11, 0.03, P_A, P_T, 0.7, true)
end
make.pincer = function(p)
  local H, T = S[2] * 1.1, S[10] * 1.6
  stroke(0, 0, 0, H * 0.15, 0, H * 0.3, T, T * 1.15, P_D, P_D, 1, false)       -- the arm
  stroke(-H * 0.12, H * 0.42, 0, H * 0.3, H * 0.14, H * 0.42, T * 1.3, T * 1.3, P_D, P_A, 0.5, false)  -- the palm
  local o = 0.15 + p * 0.45                                    -- how far it opens
  -- the upper jaw, heavy, toothed on its inside
  local tu, tv = -H * (0.02 + o * 0.25), H * 1.15
  crescent(-H * 0.2, H * 0.45, -H * 0.62, H * 0.85, H * 0.02, H * 0.55, -H * 0.22, H * 0.88, tu, tv, P_A)
  for k = 1, 3 do
    local t = 0.25 + k * 0.17
    local u, v = qp(H * 0.02, -H * 0.22, tu, t), qp(H * 0.55, H * 0.88, tv, t)
    stroke(u, v, u + 0.25, v - 0.05, u + 0.5, v - 0.2, 0.2, 0.03, P_T, P_T, 1, true)
  end
  -- the fixed finger
  local fu, fv = H * (0.2 + o * 0.2), H * (0.95 - o * 0.2)
  crescent(H * 0.22, H * 0.45, H * 0.42, H * 0.7, H * 0.06, H * 0.52, H * 0.16, H * 0.72, fu, fv, P_A)
end

-- A faceted point: a prism of half-width w from (u0, 0) along angle a, its
-- shoulders at sh of the length, its tip offset sideways by off. Filled, hard
-- bright edges, a ridge up the middle.
local fU, fV, fCa, fSa = 0, 0, 1, 0
local function at2(along, side) return fU + fCa * along - fSa * side, fV + fSa * along + fCa * side end
local function facet(u0, v0, a, len, w, sh, off, ridge)
  fU, fV, fCa, fSa = u0, v0, cos(a), sin(a)
  local l0u, l0v = at2(0, -w)
  local r0u, r0v = at2(0, w)
  local l1u, l1v = at2(len * sh, -w * 0.92)
  local r1u, r1v = at2(len * sh, w * 0.92)
  local tu, tv = at2(len, off)
  tri(l0u, l0v, r0u, r0v, r1u, r1v, P_A)
  tri(l0u, l0v, r1u, r1v, l1u, l1v, P_A)
  tri(l1u, l1v, r1u, r1v, tu, tv, P_A)
  stroke(l0u, l0v, (l0u + l1u) / 2, (l0v + l1v) / 2, l1u, l1v, 0.13, 0.13, P_D, P_A, 0.5, false)
  stroke(r0u, r0v, (r0u + r1u) / 2, (r0v + r1v) / 2, r1u, r1v, 0.13, 0.13, P_D, P_A, 0.5, false)
  stroke(l1u, l1v, (l1u + tu) / 2, (l1v + tv) / 2, tu, tv, 0.13, 0.03, P_A, P_T, 0.5, true)
  stroke(r1u, r1v, (r1u + tu) / 2, (r1v + tv) / 2, tu, tv, 0.13, 0.03, P_A, P_T, 0.5, true)
  if ridge then
    local mu, mv = at2(len * sh, off * sh)
    local bu, bv = at2(0, 0)
    stroke(bu, bv, (bu + mu) / 2, (bv + mv) / 2, mu, mv, 0.09, 0.09, P_H, P_H, 1, false)
    stroke(mu, mv, (mu + tu) / 2, (mv + tv) / 2, tu, tv, 0.09, 0.03, P_H, P_H, 1, true)
  end
end

-- Shards: a cluster of crystals bursting out of the bar, growing.
make.shard = function(p)
  local n = S[1] + 1
  local grow = 0.75 + p * 0.25
  for i = 1, n do
    local f = (i - (n + 1) / 2) / max(1, (n - 1) / 2)
    local a = pi / 2 + f * 0.6 * S[3] * 0.6 + (S[4 + (i % 8)] - 0.5) * 0.25
    local len = S[2] * 1.1 * (1.1 - abs(f) * 0.45) * (0.75 + S[5 + (i % 7)] * 0.4) * grow
    local w = 0.42 + S[4 + ((i + 3) % 8)] * 0.3
    facet(f * S[3] * 0.55, 0, a, len, w, 0.72, (S[5 + ((i + 1) % 7)] - 0.5) * w, true)
  end
end

-- Spires of stone: broad, jagged, blunt-tipped, rising.
make.spike = function(p)
  local n = S[1] + 1
  for i = 1, n do
    local f = (i - (n + 1) / 2) / max(1, (n - 1) / 2)
    local u0 = f * S[3] * 1.15
    local len = S[2] * 1.1 * (1.05 - abs(f) * 0.45) * (0.6 + S[4 + (i % 8)] * 0.5) * (0.82 + p * 0.18)
    local a = pi / 2 + f * 0.28 + (S[5 + (i % 7)] - 0.5) * 0.3
    local w = S[10] * (1.3 + S[4 + ((i + 2) % 8)] * 0.8)
    facet(u0, 0, a, len, w, 0.45 + S[5 + ((i + 3) % 7)] * 0.25, (S[4 + ((i + 5) % 8)] - 0.5) * w * 1.2, false)
    -- a crack of light up its face
    local cu = u0 + cos(a) * len * 0.15
    stroke(cu, len * 0.1, cu + w * 0.3, len * 0.3, cu - w * 0.1, len * 0.5, 0.08, 0.05, P_H, P_H, 1, false)
  end
end

-- A wing: three to five finger bones with membrane between, flapping.
make.wing = function(p)
  local n, R = S[1] + 2, S[2] * 0.95
  local spread = 0.8 + p * 0.55
  local lu, lv
  -- the arm
  local au, av = R * 0.32, R * 0.42 + p * 0.4
  stroke(0, 0, au * 0.3, av * 0.7, au, av, S[10] * 1.1, S[10] * 0.8, P_D, P_A, 0.5, false)
  for i = 1, n do
    local f = (i - 1) / (n - 1)
    local a = pi * 0.12 + f * spread - p * 0.2
    local len = R * (1 - f * 0.4) * (0.9 + S[4 + i] * 0.2)
    local eu, ev = au + cos(a) * len, av + sin(a) * len
    stroke(au, av, (au + eu) * 0.5 + cos(a + 0.4) * 0.4, (av + ev) * 0.5 + sin(a + 0.4) * 0.4, eu, ev,
      S[10] * 0.7, 0.05, P_A, P_T, 0.8, true)
    -- the membrane's trailing edge sags between finger tips
    local pu, pv = lu or 0, lv or 0
    local mu, mv = (eu + pu) * 0.5, (ev + pv) * 0.5
    local su, sv = au + (mu - au) * 0.62, av + (mv - av) * 0.62
    stroke(pu, pv, su, sv, eu, ev, 0.22, 0.22, P_D, P_D, 1, false)
    lu, lv = eu, ev
  end
  stroke(au, av, au - 0.4, av + 0.9, au - 0.2, av + 1.6, S[10] * 0.8, 0.05, P_A, P_T, 0.5, true)
end

-- A feathered wing: rows of long feathers along an arm, fanned by the pose.
make.feather = function(p)
  local R = S[2] * 1.3
  local n = 7
  for i = 1, n do
    local f = (i - 1) / (n - 1)
    local a = pi * 0.3 + f * pi * (0.4 + p * 0.15)
    local len = R * (1.05 - f * 0.4) * (0.9 + S[4 + (i % 8)] * 0.2)
    local su, sv = cos(a) * R * 0.25, sin(a) * R * 0.25
    stroke(su, sv, su + cos(a - 0.15) * len * 0.5, sv + sin(a - 0.15) * len * 0.5,
      su + cos(a - 0.3) * len, sv + sin(a - 0.3) * len, S[10] * 1.2, 0.08, P_A, P_T, 0.75, true)
  end
  
end

-- Blades of every kind: a grip, often a guard, and a blade or a head, with
-- their own length, curve, width and point. kind: 1 sword, 2 dagger,
-- 3 axe, 4 hammer, 5 spear, 6 glaive, 7 scythe. Blades are filled shapes
-- with hard bright edges, so they read as steel, not as sticks.
local wca, wsa = 1, 0
local function r(u, v) return u * wca - v * wsa, u * wsa + v * wca end
-- a straight line between two points already turned by r
local function line(u0, v0, u1, v1, w0, w1, p0, p1, split, pointed)
  stroke(u0, v0, (u0 + u1) / 2, (v0 + v1) / 2, u1, v1, w0, w1, p0, p1, split or 1, pointed)
end
local function rtri(au, av, bu, bv, cu, cv, pt)
  au, av = r(au, av); bu, bv = r(bu, bv); cu, cv = r(cu, cv)
  tri(au, av, bu, bv, cu, cv, pt)
end
local function rline(u0, v0, u1, v1, w0, w1, p0, p1, split, pointed)
  u0, v0 = r(u0, v0); u1, v1 = r(u1, v1)
  line(u0, v0, u1, v1, w0, w1, p0, p1, split, pointed)
end
local function rcurve(u0, v0, uc, vc, u1, v1, w0, w1, p0, p1, split, pointed)
  u0, v0 = r(u0, v0); uc, vc = r(uc, vc); u1, v1 = r(u1, v1)
  stroke(u0, v0, uc, vc, u1, v1, w0, w1, p0, p1, split or 1, pointed)
end
local EDGE = 0.13
  -- one bearded axe bit (kept out of weapon so no closure is made per call)
local function axeBit(H, dir, R)
    local s0u, s0v = dir * 0.2, H * 1.0
    local e0u, e0v = dir * R, H * 1.16
    local ecu, ecv = dir * R * 1.28, H * 0.83
    local e1u, e1v = dir * R * 0.9, H * 0.5
    local s1u, s1v = dir * 0.2, H * 0.78
    local mu, mv = dir * R * 1.1, H * 0.83
    rtri(s0u, s0v, e0u, e0v, s1u, s1v, P_A)
    rtri(e0u, e0v, mu, mv, s1u, s1v, P_A)
    rtri(mu, mv, e1u, e1v, s1u, s1v, P_A)
    rcurve(e0u, e0v, ecu, ecv, e1u, e1v, EDGE * 1.2, EDGE * 1.2, P_T, P_T)       -- the edge
    rline(s0u, s0v, e0u, e0v, EDGE, EDGE, P_A, P_A)
    rcurve(s1u, s1v, dir * R * 0.45, H * 0.72, e1u, e1v, EDGE, 0.03, P_A, P_A, 1, true)   -- the beard
  end

local function weapon(p, kind)
  local H = S[2] * (kind == 2 and 0.8 or 1.25)
  local sw = (p - 0.5) * 0.22 + S[4] * 0.3             -- a little swing, and a tilt of its own
  wca, wsa = cos(sw), sin(sw)
  local T = S[10]
  if kind <= 2 then
    local g = H * (kind == 2 and 0.26 or 0.2)
    -- grip, pommel
    rline(0, 0, 0, g, T * 0.6, T * 0.6, P_D, P_D)
    local pu, pv = r(0, -0.1)
    blob(pu, pv, T * 0.95, 0, 1, 0, P_X, false)
    -- the guard: quillons curving toward the blade
    local gw = H * (kind == 2 and 0.2 or (0.22 + S[5] * 0.1))
    local q = 0.2 + S[9] * 0.5
    rcurve(0, g, -gw * 0.6, g - 0.1, -gw, g + q, T * 0.75, 0.12, P_X, P_X, 1, true)
    rcurve(0, g, gw * 0.6, g - 0.1, gw, g + q, T * 0.75, 0.12, P_X, P_X, 1, true)
    -- the blade
    local bl = kind == 2 and H * (0.62 + S[6] * 0.12) or H * (0.95 + S[6] * 0.3)
    local bw = kind == 2 and (0.5 + S[7] * 0.15) or (0.46 + S[7] * 0.2)
    local dx = (S[8] > 0.7) and bl * 0.12 * (S[9] > 0.5 and 1 or -1) or 0     -- a sabre's curve
    local b0 = g + 0.1
    local l0u, l0v, r0u, r0v = -bw, b0, bw, b0
    local l1u, l1v = -bw * 0.82 + dx * 0.55, b0 + bl * 0.78
    local r1u, r1v = bw * 0.82 + dx * 0.55, b0 + bl * 0.78
    local tu, tv = dx, b0 + bl
    rtri(l0u, l0v, r0u, r0v, r1u, r1v, P_A)
    rtri(l0u, l0v, r1u, r1v, l1u, l1v, P_A)
    rtri(l1u, l1v, r1u, r1v, tu, tv, P_A)
    rcurve(l0u, l0v, -bw + dx * 0.2, b0 + bl * 0.4, l1u, l1v, EDGE, EDGE, P_T, P_T)
    rline(l1u, l1v, tu, tv, EDGE, 0.03, P_T, P_T, 1, true)
    rcurve(r0u, r0v, bw + dx * 0.2, b0 + bl * 0.4, r1u, r1v, EDGE, EDGE, P_T, P_T)
    rline(r1u, r1v, tu, tv, EDGE, 0.03, P_T, P_T, 1, true)
    -- the fuller down its middle
    rcurve(0, b0 + 0.15, dx * 0.15, b0 + bl * 0.35, dx * 0.4, b0 + bl * 0.66, 0.1, 0.06, P_H, P_H)
  elseif kind == 3 or kind == 4 then
    local top = H * 1.05
    rline(0, 0, 0, top, T * 0.62, T * 0.62, P_D, P_D)
    local pu, pv = r(0, -0.1)
    blob(pu, pv, T * 0.8, 0, 1, 0, P_X, false)
    if kind == 3 then
      local R = H * (0.36 + S[5] * 0.12)
      local dir = S[9] > 0.5 and 1 or -1
      axeBit(H, dir, R)
      if S[1] >= 4 then axeBit(H, -dir, R * 0.85)
      elseif S[1] == 3 then rcurve(-dir * 0.2, H * 0.92, -dir * R * 0.5, H * 0.95, -dir * R * 0.75, H * 0.78, T * 0.7, 0.03, P_A, P_T, 0.5, true)
      end
      rline(0, top, 0, top + H * 0.14, T * 0.6, 0.03, P_A, P_T, 0.4, true)
    else
      local hw, hh = H * (0.24 + S[5] * 0.08), H * (0.11 + S[6] * 0.04)
      local cy = top
      rtri(-hw, cy - hh, hw, cy - hh, hw, cy + hh, P_A)
      rtri(-hw, cy - hh, hw, cy + hh, -hw, cy + hh, P_A)
      rline(-hw, cy - hh, hw, cy - hh, EDGE, EDGE, P_T, P_T)
      rline(-hw, cy + hh, hw, cy + hh, EDGE, EDGE, P_T, P_T)
      rline(-hw, cy - hh, -hw, cy + hh, EDGE * 1.4, EDGE * 1.4, P_T, P_T)
      rline(hw, cy - hh, hw, cy + hh, EDGE * 1.4, EDGE * 1.4, P_T, P_T)
      -- bands round the head, a spike on top, sometimes a pick behind
      rline(-hw * 0.45, cy - hh, -hw * 0.45, cy + hh, 0.09, 0.09, P_H, P_H)
      rline(hw * 0.45, cy - hh, hw * 0.45, cy + hh, 0.09, 0.09, P_H, P_H)
      rline(0, cy + hh, 0, cy + hh + H * 0.2, T * 0.55, 0.03, P_A, P_T, 0.4, true)
      if S[1] >= 3 then
        local d = S[9] > 0.5 and 1 or -1
        rcurve(d * hw, cy, d * (hw + H * 0.18), cy + 0.1, d * (hw + H * 0.3), cy - H * 0.14, hh * 1.2, 0.03, P_A, P_T, 0.5, true)
      end
    end
  else
    local top = H * (kind == 5 and 1.05 or 0.98)
    rline(0, 0, 0, top, T * 0.55, T * 0.55, P_D, P_D)
    if kind == 5 then
      -- the socket, then a long narrow leaf blade with a midrib
      rline(0, top - 0.25, 0, top + 0.35, T * 0.85, T * 0.7, P_X, P_X)
      local L, w = H * (0.55 + S[6] * 0.15), 0.46 + S[5] * 0.16
      local b0 = top + 0.35
      local wu, wv = w, b0 + L * 0.3
      rtri(0, b0, wu, wv, 0, b0 + L, P_A)
      rtri(0, b0, -wu, wv, 0, b0 + L, P_A)
      rcurve(0, b0, w * 0.9, b0 + L * 0.12, wu, wv, EDGE, EDGE, P_T, P_T)
      rcurve(wu, wv, w * 0.55, b0 + L * 0.62, 0, b0 + L, EDGE, 0.03, P_T, P_T, 1, true)
      rcurve(0, b0, -w * 0.9, b0 + L * 0.12, -wu, wv, EDGE, EDGE, P_T, P_T)
      rcurve(-wu, wv, -w * 0.55, b0 + L * 0.62, 0, b0 + L, EDGE, 0.03, P_T, P_T, 1, true)
      rline(0, b0 + 0.1, 0, b0 + L * 0.78, 0.09, 0.05, P_H, P_H)
      if S[9] > 0.5 then                                   -- lugs below the blade
        rline(0, top - 0.1, H * 0.13, top - 0.35, T * 0.5, 0.03, P_X, P_X, 1, true)
        rline(0, top - 0.1, -H * 0.13, top - 0.35, T * 0.5, 0.03, P_X, P_X, 1, true)
      end
    elseif kind == 6 then
      -- a long single edge sweeping to a point, a straight back with a spur
      local d = S[9] > 0.5 and 1 or -1
      local b0 = top - 0.1
      local L = H * (0.55 + S[6] * 0.12)
      local tu, tv = d * H * 0.08, b0 + L
      local e0u, e0v = d * H * 0.17, b0 + 0.1
      local ecu, ecv = d * H * 0.34, b0 + L * 0.5
      local emu, emv = d * H * 0.24, b0 + L * 0.55
      local k0u, k0v = -d * 0.25, b0
      local kcu, kcv = -d * 0.35, b0 + L * 0.6
      rtri(k0u, k0v, e0u, e0v, emu, emv, P_A)
      rtri(k0u, k0v, emu, emv, kcu * 0.5, b0 + L * 0.6, P_A)
      rtri(kcu * 0.5, b0 + L * 0.6, emu, emv, tu, tv, P_A)
      rcurve(e0u, e0v, ecu, ecv, tu, tv, EDGE * 1.2, 0.03, P_T, P_T, 1, true)
      rcurve(k0u, k0v, kcu, kcv, tu, tv, EDGE, 0.03, P_A, P_T, 0.7, true)
      rline(k0u, b0 + L * 0.3, -d * H * 0.2, b0 + L * 0.42, T * 0.5, 0.03, P_A, P_T, 0.4, true)
      rline(-d * 0.3, b0 - 0.1, d * (H * 0.2), b0 - 0.1, T * 0.6, T * 0.6, P_X, P_X)
    else
      local d = S[9] > 0.5 and 1 or -1
      local hu, hv = 0, top
      local tu, tv = -d * H * 0.75, H * 0.72
      local cu, cv = -d * H * 0.4, H * 1.2
      rcurve(hu, hv, cu, cv, tu, tv, T * 1.6, 0.03, P_A, P_T, 0.6, true)
      rcurve(hu, hv - 0.2, cu * 0.95, cv - 0.55, tu * 0.92, tv + 0.05, EDGE, 0.03, P_T, P_T, 1, true)
    end
  end
end
make.sword = function(p) weapon(p, 1) end
make.dagger = function(p) weapon(p, 2) end
make.axe = function(p) weapon(p, 3) end
make.hammer = function(p) weapon(p, 4) end
make.spear = function(p) weapon(p, 5) end
make.glaive = function(p) weapon(p, 6) end
make.scythe = function(p) weapon(p, 7) end

-- A cog: a thick rim with square teeth, spokes and a hub, turning.
make.gear = function(p)
  local R, n = S[2] * 0.55, S[1] * 2 + 6
  local rot = p * (2 * pi / n) * 0.66 + S[9]
  local cy = R * 1.25 + 0.6
  local rw = R * 0.16
  local seg = 16
  for i = 0, seg - 1 do
    local a0, a1 = i / seg * 2 * pi, (i + 1) / seg * 2 * pi
    local am = (a0 + a1) / 2
    stroke(cos(a0) * R, cy + sin(a0) * R, cos(am) * R * 1.02, cy + sin(am) * R * 1.02, cos(a1) * R,
      cy + sin(a1) * R, rw, rw, P_A, P_A, 1, false)
  end
  for i = 0, n - 1 do
    local a = rot + i / n * 2 * pi
    local ca, sa = cos(a), sin(a)
    stroke(ca * R, cy + sa * R, ca * R * 1.15, cy + sa * R * 1.15, ca * R * 1.3, cy + sa * R * 1.3,
      R * 0.11, R * 0.1, P_A, P_T, 0.5, false)
  end
  local ns = S[1] + 2
  for i = 0, ns - 1 do
    local a = rot * 0.5 + i / ns * 2 * pi
    stroke(cos(a) * R * 0.2, cy + sin(a) * R * 0.2, cos(a) * R * 0.5, cy + sin(a) * R * 0.5,
      cos(a) * R * 0.85, cy + sin(a) * R * 0.85, 0.16, 0.16, P_D, P_D, 1, false)
  end
  blob(0, cy, R * 0.2, 0, 1, 0, P_X, false)
end

-- Lightning: a jagged bolt with a fork, new on every frame.
make.bolt = function(p)
  local H = S[2] * 1.4
  local u, v = 0, 0
  local n = 6
  for i = 1, n do
    local nu = u + (rnd() - 0.5) * H * 0.45
    local nv = v + H / n
    stroke(u, v, (u + nu) / 2, (v + nv) / 2, nu, nv, S[10] * 0.65, S[10] * 0.5, P_A, P_A, 1, false)
    if i == 3 or (i == 5 and rnd() < 0.5) then
      local fu = nu + (rnd() < 0.5 and -1 or 1) * H * 0.3
      stroke(nu, nv, (nu + fu) / 2, nv + H * 0.08, fu, nv + H * 0.22, S[10] * 0.45, 0.05, P_A, P_T, 0.5, true)
    end
    u, v = nu, nv
  end
  blob(u, v, S[10] * 0.9, 0, 1, 1, P_H, false)
end

-- A burst of light: rays of uneven length round a white core, pulsing.
make.burst = function(p)
  local R, n = S[2] * 0.6, S[1] * 2 + 4
  local cy = R * 1.1
  for i = 0, n - 1 do
    local a = S[9] * 6.28 + i / n * 2 * pi
    local len = R * (0.55 + S[4 + (i % 8)] * 0.6) * (0.8 + p * 0.3) * (i % 2 == 0 and 1.15 or 0.7)
    spike(cos(a) * R * 0.25, cy + sin(a) * R * 0.25, a, len, S[10] * 0.8, P_A, P_T, 0.4)
  end
  blob(0, cy, S[10] * 1.8 + p * 0.3, 0, 1, 0, P_H, false)
end

---------------------------------------------------------------------------
-- Beasts by family (0.74): a shape for each kind of animal, so a boar, a
-- cat or a vulture is known at a glance by what comes out of its plate.
---------------------------------------------------------------------------

-- Tusks: a boar's pair, ivory, thick at the jaw and curving up and in to
-- hard points, ringed where they grow. They thrust up as it gores.
make.tusk = function(p)
  local H = S[2] * (0.95 + p * 0.12)
  local T = S[10] * 1.15
  local sp = S[3] * 0.95
  for s2 = -1, 1, 2 do
    -- two apart, each bowing out and hooking back in at the tip: no jaw
    -- between them, so they read as ivory and not as one bent bar
    local b = s2 * sp
    local ou = b + s2 * H * (0.42 + S[5] * 0.08)
    local tu, tv = b - s2 * H * (0.16 + p * 0.06), H * (1.0 + S[6] * 0.08)
    stroke(b, 0, ou, H * 0.4, tu, tv, T, 0.03, P_D, P_T, 0.62, true, 0.12)
    -- one ring at its root, where it leaves the jaw
    local u, v = qp(b, ou, tu, 0.12), qp(0, H * 0.4, tv, 0.12)
    stroke(u - T * 0.85, v - 0.05, u, v + 0.12, u + T * 0.85, v - 0.05, 0.08, 0.08, P_H, P_H, 1, false)
  end
end

-- Rake marks: a big cat's swipe. Three or four long thin cuts side by side,
-- curving the same way, each drawn out from where the claws bit in.
make.rake = function(p)
  local k = S[1] >= 3 and 4 or 3
  local H = S[2] * 1.15
  local gap = S[3] * 0.55
  local d = S[9] > 0.5 and 1 or -1
  local reach = 0.35 + p * 0.65                 -- how far the cut has run
  for i = 1, k do
    local f = i - (k + 1) / 2
    local u0, v0 = f * gap - d * H * 0.28, H * 0.1 + abs(f) * 0.15
    local u1, v1 = f * gap + d * H * 0.3, H * (1.0 + S[4 + i] * 0.12) - abs(f) * 0.3
    local cu, cv = (u0 + u1) * 0.5 - d * H * 0.12, (v0 + v1) * 0.5 + H * 0.08
    local eu, ev = qp(u0, cu, u1, reach), qp(v0, cv, v1, reach)
    local mu, mv = qp(u0, cu, u1, reach * 0.5), qp(v0, cv, v1, reach * 0.5)
    -- thin at the start, widest a third along, sharp at the end
    stroke(u0, v0, mu, mv, eu, ev, 0.05, 0.03, P_A, P_T, 0.5, true, 0.16 + S[10] * 0.1)
  end
end

-- A stinger: a scorpid's tail. Five segments curving up and over, each
-- smaller than the last, and the bulb and its hooked barb at the end. It
-- curls further over as it strikes.
make.stinger = function(p)
  local H = S[2] * 1.15
  local T = S[10] * 0.95
  local curl = 0.55 + p * 0.85
  local u, v, a = 0, 0, pi / 2 + 0.25
  local n = 5
  for i = 1, n do
    local len = H * 0.27 * (1 - (i - 1) * 0.1)
    local w = T * (1 - (i - 1) * 0.13)
    local na = a - curl * 0.32 * (i == 1 and 0.4 or 1)
    local nu, nv = u + cos(na) * len, v + sin(na) * len
    -- a segment: swollen in its middle, pinched at the joints
    stroke(u, v, (u + nu) * 0.5, (v + nv) * 0.5, nu, nv, w * 0.7, w * 0.62, P_D, P_A, 0.5, false, w * 0.4)
    -- a hard ridge along its back
    stroke(u, v, (u + nu) * 0.5 - sin(na) * w * 0.4, (v + nv) * 0.5 + cos(na) * w * 0.4, nu, nv,
      0.06, 0.06, P_H, P_H, 1, false)
    u, v, a = nu, nv, na
  end
  -- the bulb, then the barb hooking out and down from it
  local bu, bv = u + cos(a) * T * 0.7, v + sin(a) * T * 0.7
  stroke(u, v, bu, bv, bu + cos(a) * T * 0.6, bv + sin(a) * T * 0.6, T * 0.75, T * 0.5, P_A, P_A, 1, false, T * 0.3)
  local hu, hv = bu + cos(a) * T * 0.9, bv + sin(a) * T * 0.9
  local ba = a - 1.3 - p * 0.3
  stroke(hu, hv, hu + cos(a - 0.6) * H * 0.18, hv + sin(a - 0.6) * H * 0.18,
    hu + cos(ba) * H * 0.3, hv + sin(ba) * H * 0.3, T * 0.4, 0.03, P_A, P_X, 0.3, true)
end

-- A beak: a bird of prey striking. The upper bill curving down into a hard
-- hook, the lower one shorter beneath it, opening as it stoops, and a ruff
-- of feathers where it joins.
make.beak = function(p)
  local L = S[2] * 1.05
  local T = S[10] * 1.25
  local open = 0.05 + p * 0.22
  local bu, bv = -L * 0.45, L * 0.45                -- where the bill leaves the head
  -- the upper bill: back along the top, over and down into the hook
  local tu, tv = L * 0.55, L * (0.22 - open * 0.2)
  stroke(bu, bv + T * 0.6, L * 0.15, bv + T * 1.1, tu, tv, T, 0.03, P_A, P_T, 0.7, true, 0.15)
  stroke(bu, bv + T * 0.2, L * 0.05, bv + T * 0.35, L * 0.35, bv - T * 0.2, 0.08, 0.06, P_H, P_H, 1, false)
  -- the lower bill, opening under it
  local lu, lv = L * 0.22, bv - T * 0.6 - open * L * 0.8
  stroke(bu, bv - T * 0.4, (bu + lu) * 0.5, bv - T * 0.5 - open * L * 0.3, lu, lv, T * 0.55, 0.03, P_D, P_T, 0.6, true)
  -- the ruff: short feathers swept back from the base
  for i = 1, 4 do
    local f = (i - 2.5) / 1.5
    local fu, fv = bu - T * 0.2, bv + f * T * 1.2
    stroke(fu, fv, fu - L * 0.18, fv + f * T * 0.6, fu - L * (0.36 + S[4 + i] * 0.12), fv + f * T * 1.1 - T * 0.2,
      0.16, 0.03, P_D, P_T, 0.4, true)
  end
end

-- A sickle claw: a raptor's killing claw. One great recurved claw raised on
-- its toe above two small ones, swinging down and through as it slashes.
make.sickle = function(p)
  local H = S[2] * 1.1
  local T = S[10] * 1.1
  local d = S[9] > 0.5 and 1 or -1
  -- the foot, and the two small forward toes
  stroke(0, 0, 0, H * 0.12, d * H * 0.05, H * 0.25, T * 1.1, T, P_D, P_D, 1, false)
  for i = 1, 2 do
    local tu = d * H * (0.18 + i * 0.1)
    stroke(d * H * 0.05, H * 0.2, tu, H * 0.22, tu + d * H * 0.1, H * 0.06, T * 0.55, 0.03, P_D, P_T, 0.5, true)
  end
  -- the raised toe, then the sickle: a long hooked crescent, arcing over
  local a = pi / 2 + d * (0.35 - p * 0.9)
  local ku, kv = d * H * 0.02 + cos(a) * H * 0.32, H * 0.25 + sin(a) * H * 0.32
  stroke(d * H * 0.05, H * 0.25, (d * H * 0.05 + ku) * 0.5, (H * 0.25 + kv) * 0.5 + 0.1, ku, kv, T * 0.85, T * 0.8, P_D, P_A, 0.5, false)
  local ca = a - d * 0.9
  local cu, cv = ku + cos(ca) * H * 0.55, kv + sin(ca) * H * 0.55
  local ea = ca - d * 1.25
  local eu, ev = cu + cos(ea) * H * 0.42, cv + sin(ea) * H * 0.42
  stroke(ku, kv, cu, cv, eu, ev, T * 0.85, 0.03, P_A, P_T, 0.45, true, 0.12)
  -- the inner edge, bright
  stroke(ku, kv, cu - cos(ca) * T * 0.3, cv - sin(ca) * T * 0.3, eu, ev, 0.06, 0.03, P_H, P_H, 1, false)
end

-- A stride: a tallstrider's long legs, stepping. Each leg a long thigh, a
-- backward knee and a long shin down to a spread three-toed foot; the two
-- scissor past each other as it walks.
make.track = function(p)
  -- a strider's tracks: three-toed prints, left and right, pressed in one
  -- after another as it walks (one more each frame)
  local H = S[2] * 0.55
  local T = S[10] * 0.42
  local n = 3
  local gap = S[2] * 0.62
  for k = 1, n do
    local show = p * n * 1.2 - (k - 1)
    if show > 0 then
      local grow = min(1, show + 0.4)
      local side = (k % 2 == 0) and 1 or -1
      local u, v = (k - (n + 1) / 2) * gap, H * 0.35 + side * H * 0.3
      for t = -1, 1 do
        local a = t * 0.6 + (S[3 + k] - 0.5) * 0.12
        local len = H * (t == 0 and 1.0 or 0.78) * grow
        stroke(u, v, u + sin(a) * len * 0.5, v + cos(a) * len * 0.5, u + sin(a) * len, v + cos(a) * len,
          T, 0.03, P_A, P_T, 0.5, true)
      end
      -- the heel, and the short toe behind it
      blob(u, v, T * 1.2, 0, 1, 0, P_D, false)
      stroke(u, v, u, v - H * 0.12, u + side * H * 0.05, v - H * 0.3, T * 0.7, 0.03, P_D, P_T, 0.6, true)
    end
  end
end

-- A glider: a vulture circling high. Long broad wings held flat and a
-- little bowed, the long primaries spread like fingers at their tips, a
-- short fanned tail. Seen from below, no head to speak of.
make.glide = function(p)
  local W = S[2] * 1.45
  local T = S[10] * 0.7
  local cy = S[2] * 0.42
  local flex = (p - 0.5) * 0.18                  -- the wings flex as it rides the air
  for s2 = -1, 1, 2 do
    local mu, mv = s2 * W * 0.48, cy + W * (0.1 + flex)
    local eu, ev = s2 * W, cy + W * (0.02 + flex * 1.6)
    -- the leading edge and the trailing edge, meeting at the wrist
    stroke(0, cy + T * 0.4, mu * 0.5, mv + T * 0.6, mu, mv, T * 1.1, T * 0.8, P_D, P_A, 0.5, false)
    stroke(mu, mv, (mu + eu) * 0.5, (mv + ev) * 0.5 + T * 0.3, eu - s2 * W * 0.1, ev, T * 0.8, T * 0.5, P_A, P_A, 1, false)
    tri(0, cy - T * 0.5, mu, mv, s2 * W * 0.4, cy - W * 0.08, P_D)
    -- the primaries: five long feathers fanned at the tip
    for k = 1, 5 do
      local a = (s2 > 0 and 0 or pi) + s2 * (-0.55 + k * 0.17)
      local ru, rv = eu - s2 * W * (0.1 + k * 0.025), ev - k * T * 0.25
      local len = W * (0.18 + S[4 + k] * 0.05)
      stroke(ru, rv, ru + cos(a) * len * 0.5, rv + sin(a) * len * 0.5, ru + cos(a) * len, rv + sin(a) * len,
        0.14, 0.03, P_A, P_T, 0.5, true)
    end
  end
  -- the body and the short fanned tail
  stroke(0, cy + T * 1.2, 0, cy, 0, cy - W * 0.12, T * 0.9, T * 0.7, P_D, P_D, 1, false)
  for k = -1, 1 do
    stroke(0, cy - W * 0.1, k * W * 0.04, cy - W * 0.16, k * W * 0.08, cy - W * 0.24, 0.14, 0.04, P_D, P_T, 0.6, true)
  end
end

-- A ribbon: a wind serpent's body in flight, a long slender wave from a
-- pointed head to a finned tail, the wave running along it frame by frame,
-- feathered fins standing off its back.
make.ribbon = function(p)
  local L = S[2] * 1.8
  local A = S[2] * 0.22
  local T = S[10] * 0.65
  local n = 8
  local pu, pv
  local base = A * 1.3
  for i = 0, n do
    local t = i / n
    local u = -L * 0.5 + t * L
    local v = base + sin(t * 2 * pi * 1.1 + p * 2 * pi * 0.5 + S[9] * 3) * A * (0.5 + t * 0.6)
    if pu then
      local w0 = T * (0.35 + 0.65 * (1 - abs(t - 0.6) / 0.6))
      stroke(pu, pv, (pu + u) * 0.5, (pv + v) * 0.5, u, v, w0, w0 * 0.92, P_A, P_A, 1, false)
      if i % 2 == 0 and i < n then
        -- a fin of three feathers standing off its back
        local du, dv = u - pu, v - pv
        local dl = sqrt(du * du + dv * dv)
        local nu, nv = -dv / dl, du / dl
        if nv < 0 then nu, nv = -nu, -nv end
        local fl = A * (0.9 + S[4 + (i % 8)] * 0.4)
        stroke(u, v, u + nu * fl * 0.5 - du * 0.4, v + nv * fl * 0.5 - dv * 0.4, u + nu * fl - du * 0.9,
          v + nv * fl - dv * 0.9, 0.16, 0.03, P_D, P_T, 0.4, true)
      end
    end
    pu, pv = u, v
  end
  -- the head: a long pointed snout leading
  stroke(pu, pv, pu + L * 0.08, pv + A * 0.15, pu + L * 0.18, pv, T * 0.7, 0.03, P_A, P_T, 0.5, true)
  -- the tail: a fork of two thin plumes
  local tu, tv = -L * 0.5, base + sin(p * 2 * pi * 0.5 + S[9] * 3) * A * 0.5
  for s2 = -1, 1, 2 do
    stroke(tu, tv, tu - L * 0.08, tv + s2 * A * 0.3, tu - L * 0.18, tv + s2 * A * 0.7, 0.14, 0.03, P_D, P_T, 0.5, true)
  end
end

-- Twin jaws: a core hound's two heads, as fangs hanging from the bar's
-- underside, two rows set apart and turned a little outward, closing.
-- Drawn root-up (the bar is at the top) so it can hang under the bar.
make.drip = function(p)
  -- molten rock running off the bar's ends: two drips a side, one short
  -- and one long, each swelling to a hot bead at its foot and letting a
  -- drop fall (root up, for hang). Round ends and uneven lengths, so they
  -- read as something running, not as a row of teeth.
  local H = S[2] * 0.95
  local T = S[10] * 0.5
  local top = H * 1.05
  for s2 = -1, 1, 2 do
    local cu = s2 * (S[3] * 0.75 + H * 0.28)
    for k = 1, 2 do
      local u = cu + s2 * (k - 1.5) * H * 0.42 + (S[5 + k] - 0.5) * H * 0.1
      local long = (k == 2) == (s2 > 0)
      local len = H * (long and 0.62 or 0.28) * (0.8 + S[3 + k] * 0.3) * (0.7 + p * 0.3)
      local wob = (S[8 + k] - 0.5) * T
      stroke(u, top, u + wob, top - len * 0.5, u - wob * 0.5, top - len, T * 0.9, T * 0.55, P_D, P_A, 0.6, false)
      blob(u - wob * 0.5, top - len, T * 0.95, 0, 1, 0, P_H, false)
      local dv = top - len - H * 0.12 - p * H * 0.32 * (0.5 + S[11 + k] * 0.5)
      blob(u - wob * 0.5, dv, T * 0.55, 0, 1, 0, P_T, true)
    end
  end
end

-- Hackles: a hyena's mane bristling up along its back. A low arch, and a
-- row of short spikes standing up from it, tallest at the middle, rising
-- with the frames.
make.hackle = function(p)
  local n = S[1] >= 3 and 9 or 7
  local W = S[2] * 1.2
  local T = S[10] * 0.5
  local hump = S[2] * 0.3
  local rise = 0.5 + p * 0.5
  stroke(-W, 0.1, 0, hump, W, 0.1, T * 0.7, T * 0.7, P_D, P_D, 1, false)
  for k = 1, n do
    local t = (k - 0.5) / n
    local u, v = qp(-W, 0, W, t), qp(0.1, hump, 0.1, t)
    local mid = 1 - abs(t - 0.5) * 1.4
    local len = S[2] * (0.3 + 0.5 * mid) * rise * (0.8 + S[4 + (k % 8)] * 0.4)
    local a = (t - 0.5) * 0.9 + (S[12] - 0.5) * 0.2
    local tu, tv = u + sin(a) * len, v + cos(a) * len
    stroke(u, v, (u + tu) * 0.5 + T * 0.25, (v + tv) * 0.5, tu, tv, T * 0.9, 0.03, P_A, P_T, 0.55, true)
  end
end

-- A carapace: a turtle's shell seen from the side. A low dome of plates,
-- the seams between them, a ridge of knobs along its crown and a saw-edged
-- rim. It rises out of the bar and settles.
make.carapace = function(p)
  local W = S[2] * 0.95 + S[3] * 0.3
  local H = S[2] * 0.62 * (0.9 + p * 0.1)
  local T = S[10] * 0.32
  local v0 = H * 0.12
  -- the dome
  stroke(-W, v0, 0, v0 + H * 2.0, W, v0, T, T, P_A, P_A, 1, false)
  -- the rim, its saw edge pointing down and back
  stroke(-W * 1.05, v0, 0, v0 - H * 0.08, W * 1.05, v0, T * 0.8, T * 0.8, P_D, P_D, 1, false)
  for k = 1, 6 do
    local u = -W + (k - 0.5) / 6 * 2 * W
    stroke(u - 0.2, v0, u, v0 - 0.15, u + 0.25, v0 - H * 0.18, 0.18, 0.03, P_D, P_T, 0.5, true)
  end
  -- the seams: plates of the dome
  for k = 1, 4 do
    local t = k / 5
    local u = qp(-W, 0, W, t)
    local v = qp(v0, v0 + H * 2.0, v0, t)
    stroke(u, v, u * 0.85, (v + v0) * 0.55, u * 0.7, v0 + H * 0.12, 0.08, 0.08, P_D, P_D, 1, false)
  end
  stroke(-W * 0.72, v0 + H * 0.42, 0, v0 + H * 1.05, W * 0.72, v0 + H * 0.42, 0.08, 0.08, P_D, P_D, 1, false)
  -- the crown: a row of low knobs, catching the light
  for k = 1, 3 do
    local t = 0.3 + k * 0.1
    local u, v = qp(-W, 0, W, t), qp(v0, v0 + H * 2.0, v0, t)
    stroke(u - 0.25, v, u, v + 0.2, u + 0.1, v + H * 0.22 + 0.2, 0.2, 0.03, P_H, P_T, 0.6, true)
  end
end

-- A quake: a heavy blow landing. Cracks running out from where it struck,
-- along the ground and forking, and chips of rock thrown up and out.
make.quake = function(p)
  local W = S[2] * 1.3
  local T = S[10] * 0.3
  local run = 0.4 + p * 0.6
  for s2 = -1, 1, 2 do
    local u, v = 0, 0.15
    local n = 4
    for k = 1, n do
      local nu = u + s2 * W / n * run * (0.8 + S[4 + k] * 0.4)
      local nv = 0.15 + (S[5 + k] - 0.4) * 0.5
      stroke(u, v, (u + nu) * 0.5, (v + nv) * 0.5 + 0.1, nu, nv, T * (1 - k * 0.15), T * (1 - (k + 1) * 0.15) + 0.03,
        P_A, P_T, 1, k == n)
      if k == 2 then
        -- a fork up the face of the blow
        stroke(nu, nv, nu + s2 * W * 0.08, nv + S[2] * 0.2, nu + s2 * W * 0.12 * run, nv + S[2] * 0.4 * run,
          T * 0.6, 0.03, P_A, P_T, 0.6, true)
      end
      u, v = nu, nv
    end
  end
  -- chips flung up and out
  local nc = S[1] + 2
  for k = 1, nc do
    local a = pi / 2 + ((k - 0.5) / nc - 0.5) * 2.2
    local d = S[2] * (0.3 + p * 0.6) * (0.6 + S[4 + (k % 8)] * 0.5)
    local u, v = cos(a) * d, 0.4 + sin(a) * d
    local tw = a + S[4 + ((k + 3) % 8)] * 2
    stroke(u - cos(tw) * 0.3, v - sin(tw) * 0.3, u, v + 0.05, u + cos(tw) * 0.35, v + sin(tw) * 0.35,
      0.22, 0.08, P_D, P_A, 0.5, false)
  end
  -- the impact itself, a hard flash, only as it lands
  if p < 0.3 then stroke(-W * 0.2, 0.2, 0, 0.5, W * 0.2, 0.2, 0.25, 0.25, P_H, P_H, 1, false) end
end

-- An idol: a carved totem. A tapering post of stacked carved blocks, notched
-- and banded, a pair of spread wings at its head, a rune glowing in each
-- block that brightens as it calls up its power.
make.idol = function(p)
  -- a totem: one solid carved stake narrowing to a point, with bands of
  -- light round it that climb as it stands. No wings, eyes or face: those
  -- made it a figure; and no open sides: those made it a ladder.
  local H = S[2] * 1.3
  local W = S[10] * 1.9 + 0.45
  -- the shaft, straight-sided (a cone read as a tree), then its point
  local sw = W * 0.7
  stroke(0, 0, (S[11] - 0.5) * W * 0.15, H * 0.4, 0, H * 0.78, sw, sw * 0.9, P_D, P_A, 0.8, false)
  stroke(0, H * 0.74, 0, H * 0.87, 0, H, sw * 0.95, 0.04, P_A, P_T, 0.4, true)
  local n = 3
  local lit = 1 + floor(p * n + 0.01)
  for k = 1, n do
    local v = H * (0.12 + (k - 1) * 0.24)
    local w = sw * 1.25
    local part = k <= lit and P_H or P_X
    stroke(-w, v - 0.05, 0, v + 0.12, w, v - 0.05, 0.11, 0.11, part, part, 1, false)
  end
end


---------------------------------------------------------------------------
-- Stage C: demons, humanoids by kind and class, elementals, the undead and
-- dragonkin. Same rules as the beasts: no faces, no rows of teeth.
---------------------------------------------------------------------------

-- A dragon's wing: a long arm to the wrist, three long finger bones
-- spread back from it, and the membrane filled between them with a
-- scalloped trailing edge. Filled, so it reads as a wing and not a hand.
make.batwing = function(p)
  local R = S[2] * 1.2
  local open = 0.55 + p * 0.45
  local wu, wv = R * 0.38, R * (0.42 + p * 0.18)
  stroke(0, 0, wu * 0.2, wv * 0.7, wu, wv, S[10] * 0.9, S[10] * 0.55, P_D, P_A, 0.5, false)
  local tips = {}
  for i = 1, 3 do
    local f = (i - 1) / 2
    local a = pi * (0.45 + f * 0.42 * open) + 0.1
    local len = R * (1.0 - f * 0.25) * (0.9 + S[4 + i] * 0.2)
    local eu, ev = wu + cos(a) * len, wv + sin(a) * len
    tips[i * 2 - 1], tips[i * 2] = eu, ev
    stroke(wu, wv, wu + cos(a + 0.12) * len * 0.5, wv + sin(a + 0.12) * len * 0.5, eu, ev,
      0.2, 0.04, P_A, P_T, 0.85, true)
  end
  -- the membrane: between the fingers, and from the last one back to the root
  local pu, pv = tips[1], tips[2]
  for i = 2, 3 do
    local eu, ev = tips[i * 2 - 1], tips[i * 2]
    tri(wu, wv, pu, pv, eu, ev, P_D)
    local mu, mv = (pu + eu) * 0.5, (pv + ev) * 0.5
    local su, sv = wu + (mu - wu) * 0.78, wv + (mv - wv) * 0.78
    stroke(pu, pv, su, sv, eu, ev, 0.1, 0.1, P_A, P_A, 1, false)
    pu, pv = eu, ev
  end
  tri(wu, wv, pu, pv, 0, 0, P_D)
  stroke(pu, pv, pu * 0.4 + wu * 0.2, pv * 0.25, 0, 0, 0.1, 0.1, P_A, P_A, 1, false)
  -- a thumb claw at the wrist
  stroke(wu, wv, wu + R * 0.08, wv + R * 0.14, wu + R * 0.02, wv + R * 0.24, 0.16, 0.03, P_A, P_X, 0.5, true)
end

-- A comet of fire (or frost, or a pale spirit): a round hot head and a tail
-- of three tapering strands that wave behind it. dir: which way it flies
-- (1 along u, for orbit; 2 up, for rise, the tail hanging below).
local function comet(p, dir, tailLen, soft)
  local L = S[2] * tailLen
  local R = S[10] * 0.7 + 0.25
  local hu, hv
  if dir == 1 then hu, hv = L * 0.3, L * 0.22 else hu, hv = 0, L * 0.95 end
  for k = -1, 1 do
    local len = L * (0.78 - abs(k) * 0.22) * (0.85 + S[5 + k + 1] * 0.3)
    local wob = sin(p * 2 * pi + k * 1.7 + S[9] * 6) * R * (soft and 1.4 or 0.9)
    local off = k * R * 0.5
    local u0, v0, uc, vc, u1, v1
    if dir == 1 then
      u0, v0 = hu - R * 0.3, hv + off
      uc, vc = hu - len * 0.5, hv + off * 1.5 + wob
      u1, v1 = hu - len, hv + off * 0.8 - wob * 0.5
    else
      u0, v0 = hu + off, hv - R * 0.3
      uc, vc = hu + off * 1.5 + wob, hv - len * 0.5
      u1, v1 = hu + off * 0.8 - wob * 0.5, hv - len
    end
    local tw = soft and R * (0.4 - abs(k) * 0.12) or R * (0.8 - abs(k) * 0.25)
    stroke(u0, v0, uc, vc, u1, v1, tw, 0.04, P_F, P_D, 0.45, true)
  end
  if soft then R = R * 0.7 end
  blob(hu, hv, R * 1.05, 1, 0, 0, P_A, false)
  blob(hu + (dir == 1 and R * 0.25 or 0), hv + (dir == 1 and R * 0.1 or R * 0.25), R * 0.5, 1, 0, 0, P_H, false)
end
make.firebolt = function(p) comet(p, 1, 1.05, false) end
make.wisp = function(p)
  -- a spirit: one long pale streamer rising in a slow S, thin and fading
  -- toward the top, a cold mote of light drifting just above it. No head.
  local H = S[2] * 1.45
  local A = S[2] * 0.14
  local m = 6
  local pu, pv = 0, 0
  for i = 1, m do
    local t = i / m
    local u = sin(t * 2 * pi * 0.75 + p * 2 * pi + S[9] * 4) * A * (0.3 + t)
    local v = t * H
    stroke(pu, pv, (pu + u) * 0.5, (pv + v) * 0.5, u, v, 0.1 - t * 0.05, 0.1 - t * 0.06,
      i <= 2 and P_D or P_A, i >= m - 1 and P_T or P_A, 0.5, i == m)
    pu, pv = u, v
  end
  blob(pu + A * 0.3, pv + H * 0.1, 0.18 + p * 0.05, 0, 1, 0, P_H, false)
end


-- An iron bracer, the kind a voidwalker wears: a manacle round nothing
-- with a short broken chain swinging under it. Root up, for hang.
make.cuff = function(p)
  -- a manacle seen from a little above: a band of iron round nothing, its
  -- back edge dim, its front edge lit, and a short broken chain hanging
  -- from it, swinging. Root up (the bar is at the top), for hang.
  local W = S[2] * 0.42 + 0.5
  local E = W * 0.38                     -- how round it looks from above
  local T = S[10] * 0.55 + 0.3           -- the band's depth
  local cv = S[2] * 1.15 - E
  stroke(-W, cv, 0, cv + E * 2, W, cv, 0.14, 0.14, P_D, P_D, 1, false)              -- back edge
  stroke(-W, cv, 0, cv - E * 2, W, cv, 0.2, 0.2, P_H, P_H, 1, false)               -- front edge
  stroke(-W, cv - T, 0, cv - T - E * 2, W, cv - T, 0.2, 0.2, P_A, P_A, 1, false)    -- its lower rim
  stroke(-W, cv, -W, cv - T * 0.5, -W, cv - T, 0.16, 0.16, P_A, P_A, 1, false)
  stroke(W, cv, W, cv - T * 0.5, W, cv - T, 0.16, 0.16, P_A, P_A, 1, false)
  blob(-W * 0.45, cv - E * 0.8 - T * 0.5, 0.17, 0, 1, 0, P_X, false)
  blob(W * 0.45, cv - E * 0.8 - T * 0.5, 0.17, 0, 1, 0, P_X, false)
  -- the chain: a long link, a short one turned across, and half a link
  local sw = (p - 0.5) * T * 1.4
  local u, v = 0, cv - T - E
  local L1 = T * 1.3
  stroke(u - 0.18, v, u - 0.2 + sw * 0.3, v - L1 * 0.5, u - 0.18 + sw * 0.5, v - L1, 0.1, 0.1, P_A, P_A, 1, false)
  stroke(u + 0.18, v, u + 0.16 + sw * 0.3, v - L1 * 0.5, u + 0.18 + sw * 0.5, v - L1, 0.1, 0.1, P_A, P_A, 1, false)
  local u2, v2 = u + sw * 0.5, v - L1 - 0.1
  stroke(u2, v2, u2 + sw * 0.2, v2 - T * 0.35, u2 + sw * 0.4, v2 - T * 0.7, 0.2, 0.2, P_D, P_D, 1, false)
  local u3, v3 = u2 + sw * 0.4, v2 - T * 0.8
  stroke(u3 - 0.25, v3, u3 - 0.2, v3 - T * 0.6, u3 + 0.05 + sw * 0.2, v3 - T * 0.85, 0.12, 0.04, P_A, P_T, 0.6, true)
end
-- A lash: a whip uncoiling off the bar and cracking straight, a spark at
-- its end on the crack.
make.lash = function(p)
  local L = S[2] * 1.45
  local T = 0.07 + S[10] * 0.03
  local n = 7
  -- the grip: a short dark handle bound in the accent, a pommel at its end
  local gu, gv = -L * 0.16, -L * 0.1
  stroke(gu, gv, gu * 0.5, gv * 0.5, 0, 0, 0.13, 0.11, P_D, P_X, 0.6, false)
  blob(gu, gv, 0.16, 0, 1, 0, P_X, false)
  local pu, pv = 0, 0
  local reach = 0.5 + p * 0.5
  local wave = 1 - p * 0.65
  for i = 1, n do
    local t = i / n
    local u = t * L * reach
    local v = sin(t * pi * (1.7 - p * 0.7) + S[9] * 2) * L * 0.2 * wave * (0.35 + t) + t * L * 0.18
    local w0, w1 = T * (1 - (i - 1) / n * 0.85), T * (1 - i / n * 0.85)
    stroke(pu, pv, (pu + u) * 0.5, (pv + v) * 0.5, u, v, w0, w1 + 0.02, i <= 2 and P_D or P_A,
      i >= n - 1 and P_T or P_A, 0.5, i == n)
    pu, pv = u, v
  end
  if p > 0.7 then
    for k = 0, 2 do
      local a = S[12] * 6 + k * 2.1
      spike(pu, pv, a, L * 0.09 * (0.7 + S[13 + k] * 0.6), 0.07, P_H, P_T, 0.5)
    end
    blob(pu, pv, 0.22, 0, 1, 0, P_H, false)
  end
end

-- A greatblade: a broad two-handed sword with a wavy edge, too big for any
-- man, flames running up its edges.
make.greatblade = function(p)
  local H = S[2] * 1.4
  local sw = (p - 0.5) * 0.16 + S[4] * 0.25
  wca, wsa = cos(sw), sin(sw)
  local T = S[10]
  local g = H * 0.22
  rline(0, 0, 0, g, T * 0.7, T * 0.7, P_D, P_D)
  local pu, pv = r(0, -0.15)
  blob(pu, pv, T * 1.05, 0, 1, 0, P_X, false)
  local gw = H * 0.3
  rline(-gw, g, gw, g, T * 0.8, T * 0.8, P_X, P_X)
  rline(-gw, g, -gw * 1.1, g + 0.5, T * 0.6, 0.05, P_X, P_T, 0.6, true)
  rline(gw, g, gw * 1.1, g + 0.5, T * 0.6, 0.05, P_X, P_T, 0.6, true)
  local bl = H * (1.05 + S[6] * 0.2)
  local bw = 0.62 + S[7] * 0.18
  local b0 = g + 0.15
  -- the broad body, then the long point
  rtri(-bw, b0, bw, b0, bw * 0.85, b0 + bl * 0.8, P_A)
  rtri(-bw, b0, bw * 0.85, b0 + bl * 0.8, -bw * 0.85, b0 + bl * 0.8, P_A)
  rtri(-bw * 0.85, b0 + bl * 0.8, bw * 0.85, b0 + bl * 0.8, 0, b0 + bl, P_A)
  -- wavy edges: a flamberge
  local nw = 4
  for s2 = -1, 1, 2 do
    local lu, lv = s2 * bw, b0
    for i = 1, nw do
      local t = i / nw
      local eu = s2 * (bw - (bw * 0.15) * t) * (i == nw and 1 or 1)
      local ev = b0 + bl * 0.8 * t
      local bump = s2 * 0.22 * (i % 2 == 0 and 1 or -1)
      rcurve(lu, lv, (lu + eu) * 0.5 + bump, (lv + ev) * 0.5, eu, ev, EDGE, EDGE, P_T, P_T)
      lu, lv = eu, ev
    end
    rline(lu, lv, 0, b0 + bl, EDGE, 0.03, P_T, P_T, 1, true)
    -- a lick of fire off the edge, climbing with the pose
    local fv = b0 + bl * (0.2 + p * 0.45 + S[8 + s2 + 1] * 0.1)
    local fu = s2 * bw * 0.95
    rcurve(fu, fv, fu + s2 * 0.5, fv + 0.5, fu + s2 * 0.2, fv + 1.2, 0.2, 0.03, P_F, P_F, 1, true)
  end
  rline(0, b0 + 0.2, 0, b0 + bl * 0.75, 0.12, 0.08, P_H, P_H)
end

-- A halberd: a long haft, a broad axe bit on one side, a hook on the other
-- and a spike on top.
make.halberd = function(p)
  local H = S[2] * 1.35
  local sw = (p - 0.5) * 0.22 + S[4] * 0.3
  wca, wsa = cos(sw), sin(sw)
  local T = S[10]
  local top = H * 1.05
  rline(0, 0, 0, top, T * 0.5, T * 0.5, P_D, P_D)
  rline(0, H * 0.35, 0, H * 0.42, T * 0.75, T * 0.75, P_X, P_X)
  local dir = S[9] > 0.5 and 1 or -1
  axeBit(H * 0.95, dir, H * 0.34)
  rcurve(-dir * 0.15, H * 0.9, -dir * H * 0.2, H * 0.95, -dir * H * 0.28, H * 0.8, T * 0.55, 0.03, P_A, P_T, 0.5, true)
  rline(0, top, 0, top + H * 0.3, T * 0.6, 0.03, P_A, P_T, 0.4, true)
  rline(0, top + 0.05, 0, top + H * 0.22, 0.08, 0.05, P_H, P_H)
end

-- A stave: a long staff, its head two curved prongs cradling a bright
-- stone. The stone flares with the pose.
make.stave = function(p)
  local H = S[2] * 1.35
  local sw = (p - 0.5) * 0.12 + S[4] * 0.3
  wca, wsa = cos(sw), sin(sw)
  local T = S[10]
  local top = H * 0.95
  rline(0, 0, 0, top, T * 0.45, T * 0.5, P_D, P_D)
  rline(0, top * 0.62, 0, top * 0.68, T * 0.7, T * 0.7, P_X, P_X)
  local R = H * 0.17
  local cu, cv = 0, top + R * 1.1
  for s2 = -1, 1, 2 do
    rcurve(0, top, s2 * R * 1.6, top + R * 0.6, s2 * R * 0.5, top + R * 2.4, T * 0.5, 0.04, P_A, P_T, 0.7, true)
  end
  local ou, ov = r(cu, cv)
  blob(ou, ov, R * (0.55 + p * 0.2), 0, 1, 0, P_X, false)
  blob(ou, ov + R * 0.1, R * (0.3 + p * 0.15), 0, 1, 0, P_H, false)
  -- motes of its light thrown off the stone
  for k = 1, 2 do
    local a = S[11 + k] * 2 * pi + p * 2
    local d = R * (1.2 + p * 0.9)
    local mu, mv = r(cu + cos(a) * d, cv + sin(a) * d)
    blob(mu, mv, 0.14, 0, 1, 0, P_T, true)
  end
end

-- Thrown knives: three slim blades fanned from one hand, points out.
make.knives = function(p)
  -- thrown knives: three slim blades in flight side by side, a little
  -- apart, points up and out; each its own, not one hand's fan
  local L = S[2] * 0.8
  for k = -1, 1 do
    local a = pi * 0.5 - k * (0.12 + p * 0.06) + S[4] * 0.3
    local ca, sa = cos(a), sin(a)
    local nu, nv = -sa, ca
    local ou, ov = k * L * 0.6, (1 - abs(k)) * L * 0.18 + p * L * 0.1
    local g1u, g1v = ou + ca * L * 0.22, ov + sa * L * 0.22
    stroke(ou, ov, (ou + g1u) * 0.5, (ov + g1v) * 0.5, g1u, g1v, 0.16, 0.16, P_D, P_D, 1, false)
    stroke(g1u - nu * 0.3, g1v - nv * 0.3, g1u, g1v, g1u + nu * 0.3, g1v + nv * 0.3, 0.1, 0.1, P_X, P_X, 1, false)
    local tl = L * (1.0 + S[5 + k + 1] * 0.15)
    local tu, tv = ou + ca * tl, ov + sa * tl
    local mu, mv = ou + ca * L * 0.62, ov + sa * L * 0.62
    tri(g1u + nu * 0.24, g1v + nv * 0.24, g1u - nu * 0.24, g1v - nv * 0.24, mu + nu * 0.26, mv + nv * 0.26, P_A)
    tri(g1u - nu * 0.24, g1v - nv * 0.24, mu - nu * 0.26, mv - nv * 0.26, mu + nu * 0.26, mv + nv * 0.26, P_A)
    tri(mu + nu * 0.26, mv + nv * 0.26, mu - nu * 0.26, mv - nv * 0.26, tu, tv, P_A)
    stroke(mu + nu * 0.26, mv + nv * 0.26, (mu + tu) * 0.5 + nu * 0.15, (mv + tv) * 0.5 + nv * 0.15, tu, tv,
      0.09, 0.03, P_T, P_T, 1, true)
    stroke(g1u, g1v, mu, mv, mu + (tu - mu) * 0.4, mv + (tv - mv) * 0.4, 0.06, 0.05, P_H, P_H, 1, false)
  end
end

-- A kite shield: a broad top narrowing to a point, a bright rim, a boss
-- and a raised ridge down it. It rises out of the bar like a wall.
make.aegis = function(p)
  local H = S[2] * 1.2
  local W = H * (0.4 + S[5] * 0.06)
  local tilt = (p - 0.5) * 0.12 + S[4] * 0.2
  wca, wsa = cos(tilt), sin(tilt)
  local top, mid, bot = H, H * 0.55, 0
  rtri(-W, top, W, top, W * 0.95, mid, P_A)
  rtri(-W, top, W * 0.95, mid, -W * 0.95, mid, P_A)
  rtri(-W * 0.95, mid, W * 0.95, mid, 0, bot, P_A)
  rcurve(-W, top, 0, top + H * 0.06, W, top, EDGE * 1.3, EDGE * 1.3, P_T, P_T)
  rcurve(W, top, W * 1.04, (top + mid) * 0.5, W * 0.95, mid, EDGE * 1.3, EDGE * 1.3, P_T, P_T)
  rcurve(-W, top, -W * 1.04, (top + mid) * 0.5, -W * 0.95, mid, EDGE * 1.3, EDGE * 1.3, P_T, P_T)
  rcurve(W * 0.95, mid, W * 0.6, H * 0.2, 0, bot, EDGE * 1.3, 0.04, P_T, P_T, 1, true)
  rcurve(-W * 0.95, mid, -W * 0.6, H * 0.2, 0, bot, EDGE * 1.3, 0.04, P_T, P_T, 1, true)
  rline(0, top - 0.25, 0, H * 0.12, 0.14, 0.06, P_X, P_X)
  local bu, bv = r(0, H * 0.66)
  blob(bu, bv, 0.32 + p * 0.08, 0, 1, 0, P_H, false)
end

-- A dorsal fin: long spines fanned up and back, webbed between, raised
-- and lowered with the pose.
make.fin = function(p)
  local R = S[2] * 1.05
  local n = 5
  local lu, lv
  for i = 1, n do
    local f = (i - 1) / (n - 1)
    local a = pi * (0.42 + f * (0.32 + p * 0.12))
    local len = R * (1.05 - abs(f - 0.3) * 0.55) * (0.9 + S[4 + i] * 0.2)
    local bu = -f * R * 0.45
    local eu, ev = bu + cos(a) * len, sin(a) * len
    stroke(bu, 0, bu + cos(a - 0.12) * len * 0.5, sin(a - 0.12) * len * 0.5, eu, ev, 0.2, 0.03, P_D, P_T, 0.7, true)
    if lu then
      -- the web: sagging between the spine tips, filled below
      local su, sv = (eu + lu) * 0.5 + 0.1, (ev + lv) * 0.5 - R * 0.12
      stroke(lu, lv, su, sv, eu, ev, 0.12, 0.12, P_A, P_A, 1, false)
      tri(bu + R * 0.45 / (n - 1), 0, lu, lv, eu, ev, P_A)
      tri(bu + R * 0.45 / (n - 1), 0, bu, 0, eu, ev, P_A)
    end
    lu, lv = eu, ev
  end
end

-- Quills: a spray of long straight spines, each with a dark band below its
-- pale point, bristling outward with the pose.
make.quill = function(p)
  -- a spray of long fine quills, pale with dark roots, bristling wider
  -- with the pose. Uneven, so it reads as a hide, not a bundle.
  local R = S[2] * 1.25
  local n = 7
  for i = 1, n do
    local f = (i - 0.5) / n
    local a = pi * (0.12 + f * 0.76) + (S[5 + (i % 5)] - 0.5) * 0.18
    a = pi * 0.5 + (a - pi * 0.5) * (0.8 + p * 0.3)
    local len = R * (0.55 + S[12 + i] * 0.5) * (1 - abs(f - 0.5) * 0.5)
    local ca, sa = cos(a), sin(a)
    local u0, v0 = ca * 0.25, sa * 0.15
    local mu, mv = u0 + ca * len * 0.3, v0 + sa * len * 0.3
    local eu, ev = u0 + ca * len, v0 + sa * len
    stroke(u0, v0, (u0 + mu) * 0.5, (v0 + mv) * 0.5, mu, mv, 0.14, 0.12, P_D, P_D, 1, false)
    stroke(mu, mv, (mu + eu) * 0.5 + sa * 0.08, (mv + ev) * 0.5 - ca * 0.08, eu, ev, 0.12, 0.03, P_A, P_T, 0.7, true)
  end
end

-- A harpy's wing in a stoop: a short arm swept back, long separated flight
-- feathers trailing, and a hooked claw at the wrist.
make.swoop = function(p)
  -- a harpy's wing raised: one solid swept shape, its leading edge a lit
  -- line, its trailing edge cut in a row of long primaries laid edge to
  -- edge (no gaps between them, so it reads as a wing, not a hand), and a
  -- hooked claw at the wrist
  local R = S[2] * 1.15
  local au, av = 0, 0
  local sp = 0.8 + p * 0.25
  local wu, wv = R * 0.38, R * 0.55              -- the wrist
  stroke(au, av, wu * 0.4, wv * 0.7, wu, wv, 0.14, 0.12, P_A, P_H, 1, false)
  local n = 8
  local a0, a1 = pi * (0.35 - 0.1 * sp), pi * (0.35 + 0.45 * sp)
  local prevu, prevv, pbu, pbv
  for i = 0, n - 1 do
    local t = i / (n - 1)
    local a = a0 + (a1 - a0) * t
    local L = R * (0.95 - t * 0.45) * (0.9 + S[12 + i] * 0.15)
    local bu, bv = wu + (au - wu) * t * 0.9, wv + (av - wv) * t * 0.9
    local tu, tv = bu + cos(a) * L, bv + sin(a) * L
    if prevu then
      tri(bu, bv, prevu, prevv, tu, tv, P_D)
      tri(bu, bv, pbu, pbv, prevu, prevv, P_D)
    end
    stroke(bu, bv, (bu + tu) * 0.5, (bv + tv) * 0.5, tu, tv, 0.07, 0.03, P_A, P_T, 0.5, true)
    prevu, prevv, pbu, pbv = tu, tv, bu, bv
  end
  stroke(wu, wv, wu + R * 0.12, wv + R * 0.1, wu + R * 0.2, wv - R * 0.02, 0.1, 0.03, P_D, P_X, 0.5, true)
end

-- Flame tongues: two or three tall flames twisting round each other,
-- swaying with the pose. Fire rising out of the bar, not fire on it.
make.tongue = function(p)
  local H = S[2] * 1.35
  local n = S[1] >= 3 and 3 or 2
  for k = 1, n do
    local o = (k - (n + 1) / 2) * 0.55
    local ph = p * 2 * pi + k * 2.1 + S[9] * 4
    local h = H * (1 - abs(o) * 0.25) * (0.85 + S[4 + k] * 0.25)
    local w = S[10] * (0.95 - abs(o) * 0.3)
    local s1 = sin(ph) * H * 0.12
    local s2 = sin(ph + 1.8) * H * 0.14
    stroke(o, 0, o + s1, h * 0.45, o - s1 * 0.4 + s2 * 0.3, h * 0.72, w, w * 0.6, P_F, P_A, 0.5, false, w * 0.25)
    stroke(o - s1 * 0.4 + s2 * 0.3, h * 0.72, o + s2, h * 0.86, o + s2 * 0.6, h, w * 0.6, 0.03, P_A, P_T, 0.4, true)
    stroke(o, 0.1, o + s1 * 0.9, h * 0.4, o - s1 * 0.3 + s2 * 0.3, h * 0.68, w * 0.35, w * 0.2, P_H, P_H, 1, false)
  end
end

-- A wave: water climbing out of the bar and curling over at the crest,
-- spray thrown off its lip.
make.wave = function(p)
  -- a spout of water: three fine jets climbing together out of the bar,
  -- and at the top falling away to each side in arcs that break to drops
  local H = S[2] * 1.2
  local top = H * (0.72 + p * 0.15)
  local sw = (S[9] - 0.5) * 0.4
  for k = -1, 1 do
    local o = k * 0.22
    stroke(o * 1.6, 0, sw + o, top * 0.5, sw * 0.5 + o * 0.5, top - abs(k) * 0.3, 0.09, 0.07,
      k == 0 and P_H or P_A, P_A, 0.5, false)
  end
  local hu, hv = sw * 0.5, top
  for k = 1, 4 do
    local s2 = k <= 2 and -1 or 1
    local f = (k % 2 == 1) and 1 or 0.6
    local du = s2 * H * (0.22 + f * 0.18) * (0.8 + S[11 + k] * 0.4)
    local eu, ev = hu + du, hv - H * (0.1 + f * 0.25) * (0.6 + p * 0.6)
    stroke(hu, hv, hu + du * 0.6, hv + H * 0.16 * f, eu, ev, 0.08, 0.04, P_A, P_T, 0.6, false)
    blob(eu + du * 0.1, ev - H * (0.06 + p * 0.1), 0.1 + S[15 + k] * 0.05, 0, 1, 0, P_T, true)
  end
  blob(hu, hv + 0.1, 0.22, 0, 1, 0, P_H, false)
end

-- Rubble: a few angular stones with lit faces, tumbling as one.
make.chunk = function(p)
  local R = S[2] * 0.42
  local n = S[1] >= 3 and 3 or 2
  for k = 1, n do
    local cu = (k - (n + 1) / 2) * R * 1.35 + (S[4 + k] - 0.5) * R * 0.3
    local cv = R * (0.9 + S[8 + k] * 0.5)
    local rad = R * (0.7 + S[12 + k] * 0.4) * (k == 2 and 1.15 or 0.9)
    local a0 = S[16 + k] * 2 * pi + p * 0.6 * (k % 2 == 0 and 1 or -1)
    local m = 5
    local pu, pv
    local fu, fv
    for i = 0, m do
      local a = a0 + i / m * 2 * pi
      local d = rad * (0.75 + S[(i + k) % 12 + 5] * 0.4)
      local u, v = cu + cos(a) * d, cv + sin(a) * d * 0.85
      if pu then
        tri(cu, cv, pu, pv, u, v, (i <= 2) and P_A or P_D)
        stroke(pu, pv, (pu + u) * 0.5, (pv + v) * 0.5, u, v, 0.1, 0.1, i <= 2 and P_H or P_D,
          i <= 2 and P_H or P_D, 1, false)
      else fu, fv = u, v end
      pu, pv = u, v
    end
    -- a vein of fire in the crack
    stroke(cu - rad * 0.4, cv - rad * 0.1, cu, cv + rad * 0.15, cu + rad * 0.35, cv - rad * 0.25, 0.08, 0.05, P_X, P_X, 1, false)
  end
end

-- Grave rags: torn strips of shroud hanging from the bar, ragged and
-- forked at their ends, stirring. Root up, for hang.
make.blight = function(p)
  -- grave rags: a few long thin strips of shroud hanging from the bar,
  -- far apart and of very different lengths, wavering, with ragged blunt
  -- ends (no points: a row of points reads as teeth). Root up, for hang.
  local H = S[2] * 1.2
  local top = H * 1.05
  local n = 3
  for k = 1, n do
    local u = (k - 2) * H * 0.42 + (S[4 + k] - 0.5) * H * 0.15
    local len = H * (0.3 + ((k + floor(S[9] * 3)) % 3) * 0.28 + S[8 + k] * 0.12)
    local ph = p * 2 * pi + k * 1.9 + S[13] * 5
    local w = S[10] * 0.1 + 0.05
    local pu, pv = u, top
    local m = 4
    for i = 1, m do
      local t = i / m
      local nu = u + sin(ph + t * 3.5) * H * 0.1 * t
      local nv = top - len * t
      stroke(pu, pv, (pu + nu) * 0.5 + sin(ph + t * 5) * 0.1, (pv + nv) * 0.5, nu, nv,
        w, w * (i == m and 1.2 or 1), i == 1 and P_D or P_A, P_A, 0.5, false)
      pu, pv = nu, nv
    end
    -- the frayed end: two short threads splaying
    stroke(pu, pv, pu - 0.15, pv - 0.2, pu - 0.25, pv - 0.45, 0.07, 0.05, P_T, P_T, 1, false)
    stroke(pu, pv, pu + 0.12, pv - 0.25, pu + 0.18, pv - 0.4, 0.07, 0.05, P_T, P_T, 1, false)
  end
end

-- A ward of the dead: a broken ring of four arcs turning, a mark between
-- each pair, and a cold light at its heart.
make.sigil = function(p)
  -- a ward of the dead: three arcs of a broken spiral, each a turn further
  -- out than the last, turning slowly, souls drawn along it
  local R = S[2] * 0.55
  local cu, cv = 0, R * 1.3
  local a0 = S[12] * 2 * pi + p * pi * 0.3
  for k = 0, 2 do
    local r0 = R * (0.45 + k * 0.3)
    local a1 = a0 + k * 2.3
    local a2 = a1 + 2.0
    local am = (a1 + a2) * 0.5
    local k2 = 1 / cos((a2 - a1) * 0.5)
    local r1 = r0 * 1.12
    stroke(cu + cos(a1) * r0, cv + sin(a1) * r0 * 0.8, cu + cos(am) * r1 * k2, cv + sin(am) * r1 * 0.8 * k2,
      cu + cos(a2) * r1 * 1.1, cv + sin(a2) * r1 * 0.88, 0.17, 0.04, P_A, P_T, 0.7, true)
    local mu, mv = cu + cos(a1 - 0.3) * r0 * 0.95, cv + sin(a1 - 0.3) * r0 * 0.76
    blob(mu, mv, 0.13, 0, 1, 0, P_X, false)
  end
end

Shapes.KINDS = {}
for name in pairs(make) do Shapes.KINDS[name] = true end

---------------------------------------------------------------------------
-- Glyphs from what covers a cell.
---------------------------------------------------------------------------
local function at(cc, rr2)
  if cc < 0 or cc >= GC or rr2 < 0 or rr2 >= GR then return 0 end
  return cov[rr2 * GC + cc + 1]
end

local function edgeGlyph(k, c, r)
  -- the edge runs across the way the cover falls off: look at the neighbours
  local gx = (at(c + 1, r) - at(c - 1, r)) / PX
  local gy = (at(c, r + 1) - at(c, r - 1)) / PY
  local dx, dy
  if gx * gx + gy * gy < 0.4 or core[k] <= 0 then
    dx, dy = tx[k], ty[k]                  -- a thin stroke: its own heading
  else
    dx, dy = -gy, gx                       -- along the edge
  end
  local a = atan2(dy, dx)
  if a < 0 then a = a + pi end             -- 0 .. pi
  if a < pi / 8 or a > pi * 7 / 8 then return glyphs.dash
  elseif a < pi * 3 / 8 then return glyphs.slash
  elseif a < pi * 5 / 8 then return glyphs.vbar
  else return glyphs.back end
end

local function tipGlyph(k)
  local dx, dy = tx[k], ty[k]
  if dy > 0.55 then return glyphs.up end
  if dy < -0.55 then return glyphs.down end
  if dx > 0 then return dy > 0.2 and glyphs.slash or (dy < -0.2 and glyphs.back or glyphs.gt) end
  return dy > 0.2 and glyphs.back or (dy < -0.2 and glyphs.slash or glyphs.lt)
end

-- Drawn as luminous line work, not filled blocks: the outline of each mass
-- follows its edge with slanted strokes, a fine ridge line runs up the middle
-- of every blade, claw and bone, and the points are bright tips. Inside the
-- outline stays open, so the ground shows through and the shape reads as
-- light, the way the rain does.
local function covered(c, r)
  if c < 0 or c >= GC or r < 0 or r >= GR then return false end
  return cov[r * GC + c + 1] >= 0.3
end

-- kinds of cell, for their light: 1 outline, 2 the faint body inside it,
-- 3 a ridge line, 4 a point
local function cellGlyph(k, c, r)
  local a = cov[k]
  if a < 0.3 then return 0, 0 end
  if tip[k] == 1 and core[k] < 0.5 then return tipGlyph(k), 4 end
  local edge = not (covered(c - 1, r) and covered(c + 1, r) and covered(c, r - 1) and covered(c, r + 1))
  if edge then return edgeGlyph(k, c, r), 1 end
  -- inside: the ridge, where the cell sits on a stroke's centre line
  if dc[k] < 0.42 and core[k] > 0.4 then
    local dx, dy = tx[k], ty[k]
    local ang = atan2(dy, dx)
    if ang < 0 then ang = ang + pi end
    if ang < pi / 8 or ang > pi * 7 / 8 then return glyphs.dash, 3
    elseif ang < pi * 3 / 8 then return glyphs.slash, 3
    elseif ang < pi * 5 / 8 then return glyphs.vbar, 3
    else return glyphs.back, 3 end
  end
  if part[k] == P_H then return glyphs.mid, 3 end
  -- the body: a faint fine fill, so the shape glows like a spectral thing
  return glyphs.light, 2
end

-- How light falls on a cell (0 bright .. 1 dark): lit from above left, the
-- core of a mass brighter than its edges, roots darker than tips.
local function cellShade(k, c, r)
  local gx = (at(c + 1, r) - at(c - 1, r))
  local gy = (at(c, r + 1) - at(c, r - 1))
  -- the outward normal is -grad; light comes from (-0.6, 0.8)
  local lit = (gx * 0.6 - gy * 0.8) * 0.35
  local s = 0.42 - lit - core[k] * 0.12 - tt[k] * 0.18
  if s < 0 then s = 0 elseif s > 1 then s = 1 end
  return s
end

---------------------------------------------------------------------------
-- Make a shape into fig (a figure table Core draws), with the look's palette.
-- r: the caller's random function, called as r(state). Returns fig.
---------------------------------------------------------------------------
function Shapes.newFigure()
  local f = { n = 0, col = {}, row = {}, frames = {}, any = {}, w = 1, h = 1, nf = NF,
              tone = {}, shim = {}, bright = {}, cramp = {}, flick = {}, parts = {} }
  for i = 1, NF do
    local fr = {}
    for k = 1, Shapes.MAXCELLS do fr[k] = 0 end
    f.frames[i] = fr
  end
  for k = 1, Shapes.MAXCELLS do
    f.col[k], f.row[k], f.any[k], f.tone[k], f.shim[k], f.bright[k] = 0, 0, 0, 0, 0, 1
    f.cramp[k], f.flick[k], f.parts[k] = false, false, "a"
  end
  -- the strokes (see seg): per frame, and each segment's colour
  f.sn, f.sx, f.sy, f.sl, f.sa, f.sw, f.sk, f.sp = {}, {}, {}, {}, {}, {}, {}, {}
  f.ns, f.slift = 0, 0
  f.stone, f.sramp, f.sshim, f.sbright, f.sflick = {}, {}, {}, {}, {}
  for i = 1, NF do
    f.sn[i] = 0
    local a, b, c, d, e, g, h = {}, {}, {}, {}, {}, {}, {}
    for k = 1, Shapes.MAXCELLS do a[k], b[k], c[k], d[k], e[k], g[k], h[k] = 0, 0, 0, 0, 0, 0, 0 end
    f.sx[i], f.sy[i], f.sl[i], f.sa[i], f.sw[i], f.sk[i], f.sp[i] = a, b, c, d, e, g, h
  end
  for k = 1, Shapes.MAXCELLS do
    f.stone[k], f.sramp[k], f.sshim[k], f.sbright[k], f.sflick[k] = 0, false, 0, 1, false
  end
  return f
end

-- size: how big, in glyph sizes (about how tall a claw stands).
function Shapes.make(kind, fig, palette, randf, state, size)
  if not glyphs then initGlyphs() end
  rand, rs = randf, state
  local fn = make[kind]
  -- the shape's seeds: count, size, spread, and free variations
  S[1] = ri(2, 4)
  S[2] = (size or 7) * rr(0.8, 1.15)
  S[3] = rr(1.4, 2.4)
  S[4] = rr(-0.25, 0.25)
  for i = 5, 9 do S[i] = rnd() end
  S[10] = rr(0.55, 0.85)
  S[11] = rr(0, 0.35)
  for i = 12, 24 do S[i] = rnd() end
  lean = rr(-0.18, 0.18)
  cl, sl = cos(lean), sin(lean)
  mir = rnd() < 0.5 and -1 or 1
  -- draw each frame and collect its cells
  for j = 1, nUsed do index[used[j]] = 0 end
  nUsed = 0
  local n = 0
  local maxc = Shapes.MAXCELLS
  local minC, maxC, maxR = GC, -1, -1
  local nseg, lift = 0, 0
  for fi = 1, NF do
    reset()
    recFig, recFi, recN = fig, fi, 0
    fn((fi - 1) / (NF - 1))
    recFig = nil
    fig.sn[fi] = recN
    if recN > nseg then nseg = recN end
    -- how far a stroke's light reaches under the shape's foot: the figure is
    -- lifted by that much, so the strokes stay off the name under it
    local sy, sa, sl, sw = fig.sy[fi], fig.sa[fi], fig.sl[fi], fig.sw[fi]
    for k = 1, recN do
      local v = sy[k] - abs(sin(sa[k])) * sl[k] * 0.5 - sw[k] * 0.5
      if -v > lift then lift = -v end
    end
    local fr = fig.frames[fi]
    for k = 1, maxc do fr[k] = 0 end
    for j = 1, nTouched do
      local k = touched[j]
      local r = floor((k - 1) / GC)
      local c = (k - 1) - r * GC
      local gl, kind = cellGlyph(k, c, r)
      if gl > 0 then
        local idx = index[k]
        if idx == 0 and n < maxc then
          n = n + 1
          idx = n
          index[k] = n
          nUsed = nUsed + 1
          used[nUsed] = k
          fig.col[n], fig.row[n] = c, r
          fig.any[n] = gl
          local pn = PART_NAME[part[k] > 0 and part[k] or P_A]
          fig.parts[n] = pn
          local role = palette[pn] or palette.a
          fig.cramp[n] = role.ramp
          -- outlines and points burn brightest, the body inside is faint
          local sh = cellShade(k, c, r)
          if kind == 4 then fig.tone[n] = role.t * 0.3
          elseif kind == 3 then fig.tone[n] = role.t + sh * 0.15
          elseif kind == 1 then fig.tone[n] = role.t + sh * 0.3
          else fig.tone[n] = role.t + 0.3 + sh * 0.3 end
          fig.shim[n] = role.shim
          fig.bright[n] = role.bright
          fig.flick[n] = pn == "f"
          if c < minC then minC = c end
          if c > maxC then maxC = c end
          if r > maxR then maxR = r end
        end
        if idx > 0 then fr[idx] = gl end
      end
    end
  end
  reset()
  if n == 0 then return nil end
  -- each segment's colour, from its part (the same piece in every frame)
  for k = 1, nseg do
    local fr = 1
    while fr < NF and fig.sn[fr] < k do fr = fr + 1 end
    local pn = PART_NAME[fig.sp[fr][k]]
    local role = palette[pn] or palette.a
    local kind = fig.sk[fr][k]
    fig.sramp[k] = role.ramp
    fig.stone[k] = role.t + ((kind == SEG_FILL or kind == SEG_WEDGE) and 0.2 or 0)
    fig.sshim[k] = role.shim
    fig.sbright[k] = role.bright
    fig.sflick[k] = pn == "f"
  end
  fig.ns = nseg
  fig.slift = lift
  -- to Core's layout: columns from 1 at the left, rows from 1 at the top
  -- (so the bottom row, the root, sits on the bar). The root column stays
  -- at the figure's centre.
  local half = max(GC / 2 - minC, maxC + 1 - GC / 2)
  for k = 1, n do
    fig.col[k] = fig.col[k] - (GC / 2 - half) + 1
    fig.row[k] = maxR - fig.row[k] + 1
  end
  fig.w = floor(2 * half + 0.5)
  fig.h = maxR + 1
  fig.n = n
  fig.nf = NF
  return fig
end

Shapes.PX, Shapes.PY = PX, PY
