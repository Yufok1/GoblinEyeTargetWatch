local addonName, addon = ...

-- The addon's looks, picked under Options (Window: Look). Noir & Gold:
-- warm black, thin gold rules and corner ticks, Cinzel for set words
-- (titles, labels, tags) and Spectral for what people read. Night Glass:
-- cool smoked glass and steel hairlines in Barlow. Goblin Tech, the default
-- (addon.defaults.look): phosphor green on black in Rajdhani, numbers in
-- JetBrains Mono. Ghost:
-- little but light text and faint warm lines, in Manrope. Every look keeps
-- deep red for death and for an enemy on you; the background opacity option
-- applies to all of them. Everything sits in one table, addon.Noir, so other
-- files (TargetWatch.lua is at Lua's local limit) reach it without new locals.
-- The fonts are in Media\Fonts, cut down to Latin letters, under the SIL
-- Open Font License (the OFL files beside them). Barlow, Rajdhani and
-- Manrope lacked the → and ◆ the addon shows; those two come from JetBrains
-- Mono, scaled to each font's capitals.
local Noir = {}
addon.Noir = Noir

local WHITE = "Interface\\Buttons\\WHITE8X8"
local FONT_DIR = "Interface\\AddOns\\" .. addonName .. "\\Media\\Fonts\\"
Noir.fontDir = FONT_DIR

-- Each look: its colors (the same names in every look, named for Noir &
-- Gold's), its font file for each role and a size factor where a font runs
-- wider or narrower than Noir's (measured against it), how strong its rules
-- and borders are and how much of its corner ticks shows (0 to 1), and the
-- glyph on its ornaments and between names.
local looks = {}
Noir.looks = looks
Noir.lookOrder = { "noir", "glass", "tech", "ghost" }

looks.noir = {
    label = "Noir & Gold", lines = 1, corners = 1, ornament = "◆", sep = "◆",
    color = {
        gold = { 0.788, 0.643, 0.361 },        -- #c9a45c: rules, numbers, labels
        goldBright = { 0.910, 0.788, 0.478 },  -- #e8c97a: corner ticks, KICK, title
        goldPale = { 0.941, 0.863, 0.659 },    -- #f0dca8: text on gold-edged chips
        goldDark = { 0.541, 0.435, 0.271 },    -- #8a6f45: separators
        ivory = { 0.937, 0.902, 0.831 },       -- #efe6d4: body text
        ivoryBright = { 0.965, 0.933, 0.863 }, -- #f6eedc: names
        ivoryDim = { 0.86, 0.82, 0.74 },       -- quieter names, captions
        muted = { 0.659, 0.604, 0.514 },       -- #a89a83: quiet text
        soft = { 0.710, 0.655, 0.561 },        -- #b5a78f: summaries
        blood = { 0.847, 0.392, 0.310 },       -- #d8644f: death, on you
        bloodDeep = { 0.620, 0.165, 0.125 },   -- #9e2a20: YOU chips
        chipText = { 0.984, 0.914, 0.894 },    -- #fbe9e4: text on red chips
        chipInk = { 0.10, 0.07, 0.03 },        -- text on bright chips (KICK, strong tags)
        named = { 0.910, 0.510, 0.435 },       -- #e8826f: the killer among names
        ink = { 0.055, 0.043, 0.031 },         -- #0e0b08: ground
        inkTop = { 0.102, 0.078, 0.059 },      -- #1a140f: top of a surface
        surface = { 0.07, 0.055, 0.04 },       -- a cell's ground, strips, pack cards
        track = { 0.13, 0.105, 0.08 },         -- an empty bar in the list
        trackGrid = { 0.059, 0.047, 0.035 },   -- an empty bar in a cell
        castGround = { 0.09, 0.07, 0.05 },
        castText = { 0.98, 0.95, 0.89 },
        current = { 0.941, 0.827, 0.541 },     -- your target's rules, the hover sheen
        range = { 0.85, 0.72, 0.45 },
    },
    fonts = {
        display = "Cinzel-Bold.ttf", displayLight = "Cinzel-Regular.ttf", text = "Spectral-Regular.ttf",
        strong = "Spectral-SemiBold.ttf", italic = "Spectral-Italic.ttf",
        -- Cinzel lacks some Latin Extended letters: names with them use these.
        headlineAlt = "Spectral-SemiBold.ttf", bannerAlt = "Spectral-SemiBold.ttf",
    },
    size = {},
}

looks.glass = {
    label = "Night Glass", lines = 0.6, corners = 0, ornament = "•", sep = "•",
    color = {
        gold = { 0.70, 0.78, 0.81 }, goldBright = { 0.875, 0.957, 1.0 }, goldPale = { 0.88, 0.93, 0.95 },
        goldDark = { 0.40, 0.46, 0.48 }, ivory = { 0.875, 0.898, 0.902 }, ivoryBright = { 0.957, 0.965, 0.965 },
        ivoryDim = { 0.78, 0.82, 0.83 }, muted = { 0.553, 0.604, 0.616 }, soft = { 0.639, 0.678, 0.686 },
        blood = { 1.0, 0.435, 0.341 }, bloodDeep = { 0.78, 0.17, 0.13 }, chipText = { 1.0, 0.96, 0.95 },
        chipInk = { 0.03, 0.06, 0.08 }, named = { 1.0, 0.55, 0.45 },
        ink = { 0.035, 0.043, 0.047 }, inkTop = { 0.075, 0.09, 0.10 }, surface = { 0.045, 0.055, 0.06 },
        track = { 0.10, 0.12, 0.13 }, trackGrid = { 0.04, 0.05, 0.055 }, castGround = { 0.055, 0.07, 0.08 },
        castText = { 0.957, 0.965, 0.965 }, current = { 0.45, 0.80, 1.0 }, range = { 0.62, 0.82, 0.92 },
    },
    fonts = {
        display = "BarlowCondensed-SemiBold.ttf", displayLight = "BarlowCondensed-Medium.ttf",
        text = "Barlow-Regular.ttf", strong = "Barlow-SemiBold.ttf", italic = "Barlow-Italic.ttf",
        headlineAlt = "BarlowCondensed-Medium.ttf", bannerAlt = "BarlowCondensed-SemiBold.ttf",
    },
    size = { display = 1.08, text = 0.96, strong = 0.96, italic = 0.94, bannerAlt = 1.08 },
}

looks.tech = {
    label = "Goblin Tech", lines = 0.9, corners = 1, ornament = "◆", sep = "◆",
    color = {
        gold = { 0.40, 0.80, 0.30 }, goldBright = { 0.549, 1.0, 0.38 }, goldPale = { 0.847, 1.0, 0.796 },
        goldDark = { 0.30, 0.48, 0.32 }, ivory = { 0.839, 0.941, 0.816 }, ivoryBright = { 0.949, 0.984, 0.937 },
        ivoryDim = { 0.75, 0.86, 0.74 }, muted = { 0.435, 0.604, 0.478 }, soft = { 0.624, 0.761, 0.651 },
        blood = { 1.0, 0.353, 0.263 }, bloodDeep = { 0.78, 0.16, 0.11 }, chipText = { 1.0, 0.95, 0.93 },
        chipInk = { 0.02, 0.07, 0.02 }, named = { 1.0, 0.55, 0.40 },
        ink = { 0.024, 0.043, 0.027 }, inkTop = { 0.045, 0.08, 0.05 }, surface = { 0.03, 0.06, 0.035 },
        track = { 0.06, 0.11, 0.07 }, trackGrid = { 0.025, 0.045, 0.03 }, castGround = { 0.04, 0.075, 0.045 },
        castText = { 0.902, 0.961, 0.882 }, current = { 1.0, 0.690, 0.227 }, range = { 0.62, 0.85, 0.55 },
    },
    -- JetBrains Mono runs a quarter wider than Spectral, so it is kept to
    -- numbers and lines; names and the italic roles take narrow Rajdhani.
    fonts = {
        display = "Rajdhani-Bold.ttf", displayLight = "Rajdhani-SemiBold.ttf", text = "JetBrainsMono-Regular.ttf",
        strong = "Rajdhani-SemiBold.ttf", italic = "Rajdhani-SemiBold.ttf",
        headlineAlt = "Rajdhani-SemiBold.ttf", bannerAlt = "Rajdhani-Bold.ttf",
    },
    size = { display = 1.08, displayLight = 1.08, text = 0.85, strong = 1.03, italic = 1.03, headlineAlt = 1.08, bannerAlt = 1.08 },
}

looks.ghost = {
    label = "Ghost", lines = 0.35, corners = 0, ornament = "·", sep = "·",
    color = {
        gold = { 1.0, 0.886, 0.588 }, goldBright = { 1.0, 0.824, 0.478 }, goldPale = { 1.0, 0.93, 0.78 },
        goldDark = { 0.60, 0.56, 0.48 }, ivory = { 0.949, 0.961, 0.969 }, ivoryBright = { 1.0, 1.0, 1.0 },
        ivoryDim = { 0.84, 0.86, 0.87 }, muted = { 0.62, 0.64, 0.66 }, soft = { 0.75, 0.77, 0.78 },
        blood = { 1.0, 0.482, 0.40 }, bloodDeep = { 0.80, 0.20, 0.14 }, chipText = { 1.0, 1.0, 1.0 },
        chipInk = { 0.08, 0.06, 0.03 }, named = { 1.0, 0.54, 0.47 },
        ink = { 0.016, 0.024, 0.031 }, inkTop = { 0.035, 0.047, 0.06 }, surface = { 0.024, 0.035, 0.047 },
        track = { 0.07, 0.08, 0.09 }, trackGrid = { 0.03, 0.035, 0.04 }, castGround = { 0.03, 0.04, 0.05 },
        castText = { 1.0, 1.0, 1.0 }, current = { 1.0, 0.886, 0.588 }, range = { 0.85, 0.87, 0.88 },
    },
    fonts = {
        display = "Manrope-SemiBold.ttf", displayLight = "Manrope-Light.ttf", text = "Manrope-Regular.ttf",
        strong = "Manrope-SemiBold.ttf", italic = "Manrope-Light.ttf",
        headlineAlt = "Manrope-Light.ttf", bannerAlt = "Manrope-SemiBold.ttf",
    },
    size = { display = 0.97, text = 0.92, strong = 0.94, italic = 0.92, bannerAlt = 0.97 },
}

-- The colors in use: one table per name, changed in place by SetLook, so
-- code holding Noir.color.gold always paints the current look's.
local color = {}
for name, rgb in pairs(looks.noir.color) do color[name] = { rgb[1], rgb[2], rgb[3] } end
Noir.color = color
Noir.look, Noir.lookKey = looks.noir, "noir"

-- What was painted once, at creation, to be painted again in a new look:
-- region -> method -> { color, alpha, kind }. Kind "line" scales the alpha
-- by the look's line strength, "corner" by its corner ticks. Colors that
-- change with what happens (a row's name, an on-you ring) are set with
-- Noir.Set instead, and painted again by the refresh after a look changes.
local painted = setmetatable({}, { __mode = "k" })

local function strength(alpha, kind)
    if kind == "line" then return alpha * Noir.look.lines end
    if kind == "corner" then return alpha * Noir.look.corners end
    return alpha
end

function Noir.Set(region, method, c, alpha)
    region[method](region, c[1], c[2], c[3], alpha or 1)
end

function Noir.Paint(region, method, c, alpha, kind)
    local slot = painted[region] or {}
    painted[region] = slot
    if method == "SetColorTexture" then slot.gradient = nil end
    slot[method] = { c, alpha or 1, kind }
    region[method](region, c[1], c[2], c[3], strength(alpha or 1, kind))
end

-- A string's color code for a color, such as "c9a45c" (for |cff..).
function Noir.Hex(c)
    return ("%02x%02x%02x"):format(math.floor(c[1] * 255 + 0.5), math.floor(c[2] * 255 + 0.5), math.floor(c[3] * 255 + 0.5))
end

-- Fonts. SetFont says whether the file loaded (older clients say nothing;
-- then the font in use is checked). A font that can't load, such as a file
-- added while the game runs (WoW finds new files only after a restart),
-- falls back to WoW's own, so a missing file costs the look, never the text.
-- Every font object is kept with its role, so a look changes its file and
-- size, and every text using it follows.
local fontObjects = {}

local function applyFont(record, look)
    local object = record.object
    local file = look.fonts[record.role] or looks.noir.fonts[record.role]
    local size = math.floor(record.size * (look.size[record.role] or 1) + 0.5)
    local called, loaded = pcall(object.SetFont, object, FONT_DIR .. file, size, "")
    if called and loaded == nil then
        local got = object:GetFont()
        loaded = type(got) == "string" and got:lower():find(file:lower(), 1, true) ~= nil
    end
    if not (called and loaded) then
        object:SetFontObject(record.fallback)
        return false
    end
    return true
end

-- role: display, displayLight, text, strong, italic, headlineAlt or bannerAlt.
local function makeFont(name, role, size, fallback)
    local object = CreateFont(name)
    local record = { object = object, role = role, size = size, fallback = fallback or GameFontHighlight }
    object:SetFontObject(record.fallback)
    fontObjects[#fontObjects + 1] = record
    if not applyFont(record, Noir.look) then Noir.fontsMissing = true end
    return name
end
Noir.MakeFont = makeFont

Noir.font = {
    title = makeFont("GoblinEyeNoirTitle", "display", 13, GameFontNormal),
    label = makeFont("GoblinEyeNoirLabel", "display", 10, GameFontNormalSmall),
    chip = makeFont("GoblinEyeNoirChip", "display", 9, GameFontNormalSmall),
    chipLarge = makeFont("GoblinEyeNoirChipLarge", "display", 11, GameFontNormal),
    headline = makeFont("GoblinEyeNoirHeadline", "displayLight", 26, GameFontNormalHuge),
    headlineAlt = makeFont("GoblinEyeNoirHeadlineAlt", "headlineAlt", 25, GameFontNormalHuge),
    banner = makeFont("GoblinEyeNoirBanner", "display", 24, GameFontNormalHuge),
    bannerAlt = makeFont("GoblinEyeNoirBannerAlt", "bannerAlt", 24, GameFontNormalHuge),
    bannerDetail = makeFont("GoblinEyeNoirBannerDetail", "italic", 16, GameFontNormalLarge),
    name = makeFont("GoblinEyeNoirName", "strong", 13),
    text = makeFont("GoblinEyeNoirText", "text", 11, GameFontHighlightSmall),
    italic = makeFont("GoblinEyeNoirItalic", "italic", 11, GameFontHighlightSmall),
    button = makeFont("GoblinEyeNoirButton", "strong", 11, GameFontHighlightSmall),
    buttonItalic = makeFont("GoblinEyeNoirButtonItalic", "italic", 12, GameFontHighlightSmall),
    body = makeFont("GoblinEyeNoirBody", "text", 13),
    bodyBold = makeFont("GoblinEyeNoirBodyBold", "strong", 13),
    bodyItalic = makeFont("GoblinEyeNoirBodyItalic", "italic", 12, GameFontHighlightSmall),
    status = makeFont("GoblinEyeNoirStatus", "italic", 12, GameFontHighlightSmall),
    glyph = makeFont("GoblinEyeNoirGlyph", "text", 9, GameFontHighlightSmall),
}

local ornaments = {}

-- Switch to a look (a key of Noir.looks; anything else means the default):
-- its colors into Noir.color, its fonts into every font object, and every
-- painted region painted again. Returns true when the look changed. The
-- caller refreshes what Noir.Set painted.
function Noir.SetLook(key)
    if not looks[key] then key = looks[addon.defaults and addon.defaults.look] and addon.defaults.look or "noir" end
    if Noir.lookKey == key and Noir.lookApplied then return false end
    local look = looks[key]
    Noir.look, Noir.lookKey, Noir.lookApplied = look, key, true
    for name, rgb in pairs(look.color) do
        local c = color[name]
        c[1], c[2], c[3] = rgb[1], rgb[2], rgb[3]
    end
    Noir.fontsMissing = nil
    for _, record in ipairs(fontObjects) do
        if not applyFont(record, look) then Noir.fontsMissing = true end
    end
    for _, holder in ipairs(ornaments) do holder.diamond:SetText(look.ornament) end
    for region, slot in pairs(painted) do
        for method, p in pairs(slot) do
            if method == "gradient" then
                local c1, c2 = p[2], p[4]
                Noir.Gradient(region, p[1], c1[1], c1[2], c1[3], strength(p[3], p[6]), c2[1], c2[2], c2[3], strength(p[5], p[6]))
            else
                region[method](region, p[1][1], p[1][2], p[1][3], strength(p[2], p[3]))
            end
        end
    end
    return true
end

-- Cinzel has every Latin-1 letter but not all of Latin Extended, so a name
-- with any letter past Latin-1 (or one we may not read) is set in the alt
-- font (Spectral in Noir & Gold; the other looks' fonts have them all, and
-- their alt is the same font). kind: "headline" or "banner".
function Noir.NameFont(text, kind)
    local alt = kind == "banner" and Noir.font.bannerAlt or Noir.font.headlineAlt
    local main = kind == "banner" and Noir.font.banner or Noir.font.headline
    if issecretvalue(text) or type(text) ~= "string" then return alt end
    for lead in text:gmatch("[\192-\255]") do
        if lead ~= "\194" and lead ~= "\195" then return alt end
    end
    return main
end

function Noir.Text(parent, fontName, c, alpha, layer)
    local text = parent:CreateFontString(nil, layer or "OVERLAY", fontName)
    Noir.Paint(text, "SetTextColor", c, alpha or 1)
    text:SetShadowColor(0, 0, 0, 0.95)
    text:SetShadowOffset(1, -1)
    text:SetWordWrap(false)
    return text
end

-- A two-color gradient where the client allows it, the first color flat
-- otherwise. VERTICAL runs bottom to top, HORIZONTAL left to right.
function Noir.Gradient(tex, orientation, r1, g1, b1, a1, r2, g2, b2, a2)
    tex:SetTexture(WHITE)
    if CreateColor and tex.SetGradient and pcall(tex.SetGradient, tex, orientation,
        CreateColor(r1, g1, b1, a1), CreateColor(r2, g2, b2, a2)) then
        return true
    end
    tex:SetColorTexture(r1, g1, b1, math.max(a1, a2))
    return false
end

-- The same, kept to be painted again in a new look: c1 and c2 are colors
-- from Noir.color.
function Noir.PaintGradient(tex, orientation, c1, a1, c2, a2, kind)
    local slot = painted[tex] or {}
    painted[tex] = slot
    slot.SetColorTexture = nil
    slot.gradient = { orientation, c1, a1, c2, a2, kind }
    Noir.Gradient(tex, orientation, c1[1], c1[2], c1[3], strength(a1, kind), c2[1], c2[2], c2[3], strength(a2, kind))
end

-- The look's dark surface, lighter at the top.
function Noir.Surface(tex, alpha)
    local a = alpha or 0.96
    Noir.PaintGradient(tex, "VERTICAL", color.ink, a, color.inkTop, a)
end

-- A 1px rule round a frame, inset px in from its edge: four textures.
function Noir.Border(frame, inset, c, alpha, layer, sublevel)
    local d, edges = inset or 0, {}
    for i = 1, 4 do
        local t = frame:CreateTexture(nil, layer or "BORDER", nil, sublevel or 0)
        Noir.Paint(t, "SetColorTexture", c, alpha or 1, "line")
        edges[i] = t
    end
    edges[1]:SetPoint("TOPLEFT", d, -d)
    edges[1]:SetPoint("TOPRIGHT", -d, -d)
    edges[1]:SetHeight(1)
    edges[2]:SetPoint("BOTTOMLEFT", d, d)
    edges[2]:SetPoint("BOTTOMRIGHT", -d, d)
    edges[2]:SetHeight(1)
    edges[3]:SetPoint("TOPLEFT", d, -d - 1)
    edges[3]:SetPoint("BOTTOMLEFT", d, d + 1)
    edges[3]:SetWidth(1)
    edges[4]:SetPoint("TOPRIGHT", -d, -d - 1)
    edges[4]:SetPoint("BOTTOMRIGHT", -d, d + 1)
    edges[4]:SetWidth(1)
    return edges
end

function Noir.PaintBorder(edges, c, alpha)
    for _, t in ipairs(edges) do Noir.Paint(t, "SetColorTexture", c, alpha or 1, "line") end
end

function Noir.ShowBorder(edges, shown)
    for _, t in ipairs(edges) do t:SetShown(shown) end
end

-- L-shaped ticks on the four corners, 2px thick, size px long, laid over
-- the outer rule (shown as much as the look's corners say).
function Noir.Corners(frame, size, alpha)
    local c, n, ticks = color.goldBright, size or 10, {}
    for _, point in ipairs({ "TOPLEFT", "TOPRIGHT", "BOTTOMLEFT", "BOTTOMRIGHT" }) do
        local across = frame:CreateTexture(nil, "OVERLAY", nil, 6)
        Noir.Paint(across, "SetColorTexture", c, alpha or 1, "corner")
        across:SetPoint(point, frame, point, 0, 0)
        across:SetSize(n, 2)
        local down = frame:CreateTexture(nil, "OVERLAY", nil, 6)
        Noir.Paint(down, "SetColorTexture", c, alpha or 1, "corner")
        down:SetPoint(point, frame, point, 0, 0)
        down:SetSize(2, n)
        ticks[#ticks + 1] = across
        ticks[#ticks + 1] = down
    end
    return ticks
end

-- A soft shadow under a frame: rings of faint black, darker toward the
-- frame, a little lower than it, as if lit from above.
function Noir.Shadow(frame, size)
    local rings = {}
    for i = 1, size or 6 do
        local t = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
        t:SetColorTexture(0, 0, 0, 0.075)
        t:SetPoint("TOPLEFT", frame, "TOPLEFT", -i, i - 2)
        t:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", i, -i - 3)
        rings[i] = t
    end
    return rings
end

-- The full panel look on a frame: shadow, surface, an outer gold rule, a
-- faint inner rule a few px in, and corner ticks. Returns its parts.
function Noir.Panel(frame, opts)
    opts = opts or {}
    local parts = {}
    if opts.shadow ~= false then parts.shadow = Noir.Shadow(frame, opts.shadowSize) end
    parts.surface = frame:CreateTexture(nil, "BACKGROUND", nil, -7)
    parts.surface:SetAllPoints()
    Noir.Surface(parts.surface, opts.alpha)
    parts.outer = Noir.Border(frame, 0, color.gold, opts.edge or 0.38, "BORDER", 1)
    parts.inner = Noir.Border(frame, opts.innerInset or 4, color.gold, opts.inner or 0.16, "BORDER", 0)
    if opts.corners ~= false then parts.corners = Noir.Corners(frame, opts.cornerSize or 10) end
    return parts
end

-- A rule fading out both ways, as two textures, centred in width.
function Noir.Rule(parent, layer, alpha)
    local g, a = color.gold, alpha or 0.5
    local left = parent:CreateTexture(nil, layer or "ARTWORK")
    left:SetHeight(1)
    Noir.PaintGradient(left, "HORIZONTAL", g, 0, g, a, "line")
    local right = parent:CreateTexture(nil, layer or "ARTWORK")
    right:SetHeight(1)
    Noir.PaintGradient(right, "HORIZONTAL", g, a, g, 0, "line")
    return left, right
end

-- The same rule with the look's ornament (Noir's diamond) at its middle.
function Noir.Ornament(parent, width)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetSize(width or 200, 9)
    holder:EnableMouse(false)
    local diamond = Noir.Text(holder, Noir.font.glyph, color.gold)
    diamond:SetText(Noir.look.ornament)
    diamond:SetPoint("CENTER", 0, 0)
    local left, right = Noir.Rule(holder)
    left:SetPoint("LEFT", 0, 0)
    left:SetPoint("RIGHT", diamond, "LEFT", -6, 0)
    right:SetPoint("LEFT", diamond, "RIGHT", 6, 0)
    right:SetPoint("RIGHT", 0, 0)
    holder.diamond = diamond
    ornaments[#ornaments + 1] = holder
    return holder
end

-- A slow breathing fade on a texture or frame: full to low and back, while
-- it shows. Put it on a part inside whatever WoW's hidden values light (a
-- fill, a child frame), never on that frame itself: an animation's alpha
-- would replace the one painted from the hidden value.
function Noir.Pulse(region, low, seconds)
    if not region.CreateAnimationGroup then return nil end
    local group = region:CreateAnimationGroup()
    if not group then return nil end
    group:SetLooping("BOUNCE")
    local fade = group:CreateAnimation("Alpha")
    fade:SetFromAlpha(1)
    fade:SetToAlpha(low or 0.5)
    fade:SetDuration(seconds or 0.9)
    if fade.SetSmoothing then fade:SetSmoothing("IN_OUT") end
    group:Play()
    return group
end

-- An entrance: fade in while rising a few px into place.
function Noir.Entrance(frame, seconds, distance)
    if not frame.CreateAnimationGroup then return nil end
    local d, s = distance or 8, seconds or 0.4
    local group = frame:CreateAnimationGroup()
    if not group then return nil end
    local drop = group:CreateAnimation("Translation")
    drop:SetOffset(0, -d)
    drop:SetDuration(0.01)
    drop:SetOrder(1)
    local hide = group:CreateAnimation("Alpha")
    hide:SetFromAlpha(0)
    hide:SetToAlpha(0)
    hide:SetDuration(0.01)
    hide:SetOrder(1)
    local rise = group:CreateAnimation("Translation")
    rise:SetOffset(0, d)
    rise:SetDuration(s)
    rise:SetOrder(2)
    local fade = group:CreateAnimation("Alpha")
    fade:SetFromAlpha(0)
    fade:SetToAlpha(1)
    fade:SetDuration(s)
    fade:SetOrder(2)
    if rise.SetSmoothing then
        rise:SetSmoothing("OUT")
        fade:SetSmoothing("OUT")
    end
    return group
end

-- A texture growing from its left edge to full width.
function Noir.Grow(tex, seconds, delay)
    if not tex.CreateAnimationGroup then return nil end
    local group = tex:CreateAnimationGroup()
    local scale = group and group:CreateAnimation("Scale")
    if not scale then return nil end
    if scale.SetScaleFrom then
        scale:SetScaleFrom(0.02, 1)
        scale:SetScaleTo(1, 1)
    elseif scale.SetFromScale then
        scale:SetFromScale(0.02, 1)
        scale:SetToScale(1, 1)
    else
        return nil
    end
    scale:SetOrigin("LEFT", 0, 0)
    scale:SetDuration(seconds or 0.9)
    if delay and scale.SetStartDelay then scale:SetStartDelay(delay) end
    if scale.SetSmoothing then scale:SetSmoothing("OUT") end
    return group
end

-- The radar's backplate: one panel behind the header and the rows in view
-- (FitBackplate), with a gold rule under the header. It sits in a lower
-- strata than the window, so the header's text and the rows draw over it.
function Noir.Backplate(panel)
    local header = addon.HeaderHeight or 48
    local plate = CreateFrame("Frame", nil, panel)
    plate:SetFrameStrata("LOW")
    plate:SetPoint("TOPLEFT", panel, "TOPLEFT")
    plate:SetPoint("TOPRIGHT", panel, "TOPRIGHT")
    plate:SetHeight(header)
    plate:EnableMouse(false)
    plate.parts = Noir.Panel(plate, { inner = 0.12, innerInset = 3 })
    plate.ruleLeft, plate.ruleRight = Noir.Rule(plate, "ARTWORK", 0.45)
    plate.ruleLeft:SetPoint("TOPLEFT", plate, "TOPLEFT", 10, -(header - 2))
    plate.ruleLeft:SetPoint("TOPRIGHT", plate, "TOP", 0, -(header - 2))
    plate.ruleRight:SetPoint("TOPLEFT", plate, "TOP", 0, -(header - 2))
    plate.ruleRight:SetPoint("TOPRIGHT", plate, "TOPRIGHT", -10, -(header - 2))
    plate.ruleLeft:Hide()
    plate.ruleRight:Hide()
    Noir.backplate = plate
    return plate
end

-- How solid the backplate is (0 to 1, the window's background opacity):
-- at 0 only its gold rules and corner ticks are left over the world. Its
-- tint is a third of the cells' (it lies under them) and its shadow fades
-- with it.
function Noir.SetPlateOpacity(alpha)
    local plate = Noir.backplate
    if not plate then return end
    local a = math.max(0, math.min(1, alpha or 0))
    Noir.Surface(plate.parts.surface, 0.96 * a * 0.35)
    plate.parts.surface:SetShown(a > 0)
    for _, ring in ipairs(plate.parts.shadow or {}) do
        ring:SetColorTexture(0, 0, 0, 0.075 * a)
        ring:SetShown(a > 0)
    end
end

-- last: the highest row position in view (0 for none).
function Noir.FitBackplate(last)
    local plate, geo = Noir.backplate, addon.Geometry
    if not (plate and geo and geo.set) then return end
    local header = addon.HeaderHeight or 48
    local height = header
    if last and last > 0 then
        local lines = math.ceil(last / math.max(1, geo.cols or 1))
        height = header + 1 + (lines - 1) * geo.pitchY + geo.cellHeight + 7
    end
    if plate.fitted ~= height then
        plate.fitted = height
        plate:SetHeight(height)
        local rows = (last and last > 0) and true or false
        plate.ruleLeft:SetShown(rows)
        plate.ruleRight:SetShown(rows)
    end
end
