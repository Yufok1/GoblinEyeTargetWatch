local addonName, addon = ...
-- The window's measurements. They start as the list layout and change with
-- it (look.applyGeometry, outside combat): Targets.lua keeps them in addon.Geometry.
local geo = addon.Geometry
local maxRows, rowPitch, panelWidth = addon.MaxRows, addon.RowPitch, addon.PanelWidth
local rowPoint = addon.RowPoint
local rowHeight = geo.cellHeight
local headerHeight = addon.HeaderHeight
local settings
local nearby = {}
local tracked = {}
local maxTags = 99
local usedTags, nextTag = {}, 1
local heldPlayers = {}
local lastResortAt = 0
local lockedPlate, lockedPosition

local function clearHeldPlayers()
    for name, g in pairs(heldPlayers) do
        if g.id then usedTags[g.id] = nil end
        heldPlayers[name] = nil
    end
end
addon.ClearHeldPlayers = clearHeldPlayers

local function pruneHeldPlayers(now)
    for name, g in pairs(heldPlayers) do
        if now >= g.expiresAt then
            if g.id then usedTags[g.id] = nil end
            heldPlayers[name] = nil
        end
    end
end
local refresh, refreshPending

local function togglePin(plate, position)
    lastResortAt = 0
    if lockedPlate == plate then
        lockedPlate, lockedPosition = nil, nil
    else
        lockedPlate, lockedPosition = plate, position
    end
    refresh()
end

local anchor = CreateFrame("Frame", nil, UIParent)
-- Keep the title draggable anywhere on-screen, even when rows extend below it.
anchor:SetSize(panelWidth, headerHeight)
anchor:SetMovable(true)
anchor:SetClampedToScreen(true)
local panel = CreateFrame("Frame", "GoblinEyeTargetWatchFrame", anchor, "BackdropTemplate")
panel:SetSize(panelWidth, headerHeight)
panel:SetPoint("TOPLEFT", anchor, "TOPLEFT")
panel:EnableMouse(true)
panel:RegisterForDrag("LeftButton")
panel:SetBackdrop({
    bgFile = "Interface\\Buttons\\WHITE8X8",
    edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1,
})
-- The window itself is clear: Noir & Gold's backplate (Noir.lua) draws one
-- gold-ruled panel behind the header and the rows in view.
panel:SetBackdropColor(0, 0, 0, 0)
panel:SetBackdropBorderColor(0, 0, 0, 0)
panel:Hide()
local noir = addon.Noir
noir.Backplate(panel)

local function textAt(parent, font, point, x, y, width, align)
    local label = parent:CreateFontString(nil, "OVERLAY", font)
    label:SetPoint(point, parent, point, x, y)
    label:SetWidth(width)
    label:SetJustifyH(align)
    label:SetMaxLines(1)
    label:SetShadowColor(0, 0, 0, 1)
    label:SetShadowOffset(1, -1)
    return label
end

local title = textAt(panel, noir.font.title, "TOPLEFT", 12, -9, 100, "LEFT")
title:SetText("GOBLIN EYE")
noir.Paint(title, "SetTextColor", noir.color.goldBright)
-- Enemy count, plus "1v3", "+3 incoming" and "2 on healer" while they stand.
local status = textAt(panel, noir.font.status, "TOPLEFT", 12, -28, panelWidth - 24, "LEFT")
noir.Paint(status, "SetTextColor", noir.color.soft)

local function addBar(parent, x, y, width, height)
    local bar = CreateFrame("StatusBar", nil, parent)
    bar:SetPoint("TOPLEFT", x, y)
    bar:SetSize(width, height)
    bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
    local background = bar:CreateTexture(nil, "BACKGROUND")
    background:SetAllPoints()
    noir.Paint(background, "SetColorTexture", noir.color.track, 1)
    bar.bg = background
    return bar
end

-- Alert strip, just above the title: a red ON YOU block while enemy players
-- target you, and for four seconds the words the voice last said.
local alertStrip = CreateFrame("Frame", nil, panel, "BackdropTemplate")
alertStrip:SetSize(panelWidth, 20)
alertStrip:SetPoint("BOTTOMLEFT", panel, "TOPLEFT", 0, 2)
alertStrip:SetClampedToScreen(true)
alertStrip:EnableMouse(false)
alertStrip:SetBackdrop({bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1})
noir.Paint(alertStrip, "SetBackdropColor", noir.color.ink, 0.95)
noir.Paint(alertStrip, "SetBackdropBorderColor", noir.color.gold, 0.45, "line")
alertStrip.block = alertStrip:CreateTexture(nil, "ARTWORK")
alertStrip.block:SetPoint("TOPLEFT", 1, -1)
alertStrip.block:SetPoint("BOTTOMLEFT", 1, 1)
alertStrip.block:SetWidth(78)
noir.Paint(alertStrip.block, "SetColorTexture", noir.color.bloodDeep, 1)
alertStrip.count = alertStrip:CreateFontString(nil, "OVERLAY", noir.font.chipLarge)
alertStrip.count:SetPoint("CENTER", alertStrip.block, "CENTER")
noir.Paint(alertStrip.count, "SetTextColor", noir.color.chipText)
alertStrip.caption = textAt(alertStrip, noir.font.italic, "LEFT", 88, 0, panelWidth - 98, "LEFT")
alertStrip:Hide()
local caption = {text = nil, plain = nil, untilTime = 0}
local burstText, burstUntil = nil, 0

-- The voice reports each line it speaks, with the row it is about. keep:
-- a fuller line still up that starts with the same words ("Rare nearby
-- (Name)") stays, and only lasts longer.
function addon.ShowCaption(phrase, tier, label, keep)
    local now = GetTime()
    if keep and caption.plain and now < caption.untilTime and caption.plain:sub(1, #phrase) == phrase then
        caption.untilTime = now + 4
        return
    end
    caption.plain = phrase
    local color = tier == "warning" and "ff5a4a" or "ffb050"
    caption.text = ("|cff%s%s|r%s"):format(color, phrase, label and ("  |cff9aa6a8#" .. label .. "|r") or "")
    caption.untilTime = now + 4
end

local function updateAlertStrip(onYou)
    local now = GetTime()
    local bursting = now < burstUntil and burstText ~= nil
    local text = bursting and burstText or (now < caption.untilTime and caption.text or nil)
    if onYou == 0 and not text then
        alertStrip:Hide()
        return
    end
    if bursting then
        noir.Paint(alertStrip, "SetBackdropBorderColor", noir.color.blood, 1)
    else
        noir.Paint(alertStrip, "SetBackdropBorderColor", noir.color.gold, 0.45, "line")
    end
    alertStrip.block:SetShown(onYou > 0)
    alertStrip.count:SetShown(onYou > 0)
    alertStrip.count:SetText("ON YOU " .. onYou)
    alertStrip.caption:ClearAllPoints()
    alertStrip.caption:SetPoint("LEFT", alertStrip, "LEFT", onYou > 0 and 88 or 10, 0)
    alertStrip.caption:SetText(text or "")
    alertStrip:Show()
end

-- Your target when every row is taken (a full list in combat): its name,
-- health and cast sit just above the title strip until it gets a row.
local offList = CreateFrame("Frame", nil, panel, "BackdropTemplate")
offList:SetSize(panelWidth, 36)
offList:SetPoint("BOTTOMLEFT", alertStrip, "TOPLEFT", 0, 2)
offList:SetClampedToScreen(true)
offList:EnableMouse(false)
offList:SetBackdrop({
    bgFile = "Interface\\Buttons\\WHITE8X8",
    edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1,
})
noir.Paint(offList, "SetBackdropColor", noir.color.surface, 0.95)
noir.Paint(offList, "SetBackdropBorderColor", noir.color.current, 1)
offList.name = textAt(offList, noir.font.name, "TOPLEFT", 10, -4, 230, "LEFT")
noir.Paint(offList.name, "SetTextColor", noir.color.goldBright)
offList.range = textAt(offList, noir.font.text, "TOPRIGHT", -10, -5, 110, "RIGHT")
offList.health = addBar(offList, 10, -19, panelWidth - 20, 3)
offList.health:SetStatusBarColor(0.30, 0.85, 0.35)
offList.cast = addBar(offList, 10, -23, panelWidth - 20, 10)
offList.cast:SetStatusBarColor(0.85, 0.45, 0.12)
offList.castText = textAt(offList.cast, noir.font.italic, "LEFT", 4, 0, 175, "LEFT")
offList.castYou = textAt(offList.cast, "GameFontHighlightSmall", "RIGHT", -4, 0, 48, "RIGHT")
offList.castYou:SetText("→ YOU")
offList.castYou:SetTextColor(1, 0.25, 0.2)
offList.castYou:Hide()
offList.kick = CreateFrame("Frame", nil, offList.cast)
offList.kick:SetSize(34, 10)
offList.kick:SetPoint("RIGHT", offList.cast, "RIGHT", -3, 0)
offList.kick.bg = offList.kick:CreateTexture(nil, "BACKGROUND")
offList.kick.bg:SetAllPoints()
noir.Paint(offList.kick.bg, "SetColorTexture", noir.color.goldBright, 1)
offList.kickBar = CreateFrame("StatusBar", nil, offList.kick)
offList.kickBar:SetAllPoints()
offList.kickBar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
offList.kickBar:SetStatusBarColor(0.18, 0.18, 0.22, 0.88)
offList.kickBar:SetMinMaxValues(0, 1)
offList.kickBar:SetValue(0)
offList.kickBar:Hide()
offList.kick.label = offList.kick:CreateFontString(nil, "OVERLAY", noir.font.chip)
offList.kick.label:SetPoint("CENTER", 0, 0)
offList.kick.label:SetText("KICK")
noir.Paint(offList.kick.label, "SetTextColor", noir.color.chipInk)
offList.kick:Hide()
offList.cast:Hide()
offList:Hide()

-- Dedicated Focus strip: tracks your enemy focus (health, range, cast bar,
-- and KICK chip) above the radar whenever it isn't your current target.
local focusStrip = CreateFrame("Frame", nil, panel, "BackdropTemplate")
focusStrip:SetSize(panelWidth, 36)
focusStrip:SetPoint("BOTTOMLEFT", offList, "TOPLEFT", 0, 2)
focusStrip:SetClampedToScreen(true)
focusStrip:EnableMouse(false)
focusStrip:SetBackdrop({
    bgFile = "Interface\\Buttons\\WHITE8X8",
    edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1,
})
focusStrip:SetBackdropColor(0.045, 0.05, 0.06, 0.95)
focusStrip:SetBackdropBorderColor(0.45, 0.66, 0.88, 1)
focusStrip.name = textAt(focusStrip, noir.font.name, "TOPLEFT", 10, -4, 230, "LEFT")
focusStrip.name:SetTextColor(0.62, 0.80, 0.97)
focusStrip.range = textAt(focusStrip, noir.font.text, "TOPRIGHT", -10, -5, 110, "RIGHT")
focusStrip.health = addBar(focusStrip, 10, -19, panelWidth - 20, 3)
focusStrip.health:SetStatusBarColor(0.30, 0.85, 0.35)
focusStrip.cast = addBar(focusStrip, 10, -23, panelWidth - 20, 10)
focusStrip.cast:SetStatusBarColor(0.85, 0.45, 0.12)
focusStrip.castText = textAt(focusStrip.cast, noir.font.italic, "LEFT", 4, 0, 175, "LEFT")
focusStrip.castYou = textAt(focusStrip.cast, "GameFontHighlightSmall", "RIGHT", -4, 0, 48, "RIGHT")
focusStrip.castYou:SetText("→ YOU")
focusStrip.castYou:SetTextColor(1, 0.25, 0.2)
focusStrip.castYou:Hide()
focusStrip.kick = CreateFrame("Frame", nil, focusStrip.cast)
focusStrip.kick:SetSize(32, 10)
focusStrip.kick:SetPoint("RIGHT", focusStrip.cast, "RIGHT", -3, 0)
focusStrip.kick:EnableMouse(false)
local fKickFill = focusStrip.kick:CreateTexture(nil, "ARTWORK")
fKickFill:SetAllPoints()
noir.Paint(fKickFill, "SetColorTexture", noir.color.goldBright, 1)
local fKickText = focusStrip.kick:CreateFontString(nil, "OVERLAY", noir.font.chip)
fKickText:SetPoint("CENTER", 0, 0)
focusStrip.kick.label = fKickText
fKickText:SetText("KICK")
noir.Paint(fKickText, "SetTextColor", noir.color.chipInk)
fKickText:SetShadowOffset(0, 0)
focusStrip.kickBar = CreateFrame("StatusBar", nil, focusStrip.kick)
focusStrip.kickBar:SetPoint("BOTTOMLEFT", 0, 0)
focusStrip.kickBar:SetPoint("BOTTOMRIGHT", 0, 0)
focusStrip.kickBar:SetHeight(2)
focusStrip.kickBar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
noir.Paint(focusStrip.kickBar, "SetStatusBarColor", noir.color.chipInk, 0.95)
focusStrip.kickBar:Hide()
focusStrip.kick:Hide()
focusStrip.cast:Hide()
focusStrip:Hide()

-- Stack active strips cleanly above the title: alertStrip -> offList -> focusStrip.
local function stackStrips()
    local top = alertStrip:IsShown() and alertStrip or panel
    if offList.below ~= top then
        offList.below = top
        offList:ClearAllPoints()
        offList:SetPoint("BOTTOMLEFT", top, "TOPLEFT", 0, 2)
    end
    if offList:IsShown() then top = offList end
    if focusStrip.below ~= top then
        focusStrip.below = top
        focusStrip:ClearAllPoints()
        focusStrip:SetPoint("BOTTOMLEFT", top, "TOPLEFT", 0, 2)
    end
    addon.AnchorWatch(focusStrip:IsShown() and focusStrip or top, panelWidth)
end

-- Row text, in the look's faces by role (Noir.lua): in Noir & Gold,
-- Spectral for what is read and Cinzel for the tags. A size or two over
-- WoW's own, whose letters stand taller.
local function rowFont(name, size, role)
    return noir.MakeFont(name, role or "text", size)
end
local nameFont = rowFont("GoblinEyeRowName", 16, "strong")
local targetFont = rowFont("GoblinEyeRowTarget", 15, "italic")
local infoFont = rowFont("GoblinEyeRowInfo", 13)
local tagFont = rowFont("GoblinEyeRowTag", 10, "display")
local hpFont = rowFont("GoblinEyeRowHp", 12)

-- A row has three bands: name and who it's on; health and range; the cast
-- and a few gray tags. Color is kept for who the enemy is on.
local rowWidth, rowLeft, rowRight = geo.cellWidth, 40, 10
local healthWidth = 150
local infoLeft = rowLeft + healthWidth + 8
-- What the layouts need, in one table: this file is near Lua's limit of
-- 200 locals. The grid's cells are small, and so is their text. A cell is
-- filled with health in the enemy's color, like a raid frame; at fillAlpha
-- white text stays readable on it. The cast bar and the tags sit in the
-- bottom band, where look.applyGeometry puts them for the layout.
local look = {
    nameFont = noir.font.name,
    smallFont = noir.font.text,
    italicFont = noir.font.italic,
    chipFont = noir.font.chip,
    castFont = rowFont("GoblinEyeRowCast", 12, "italic"),
    -- How solid the cells' ground is, and their health fill: set from the
    -- background opacity option (addon.ApplyOpacity). The ground is
    -- see-through by default; the fill stays over half solid.
    bgAlpha = 0.19,
    fillAlpha = 0.52,
    ghostFill = 0.1,
    castLeft = rowLeft, castRight = rowRight, tagTop = -39, tagRight = rowRight, tagHeight = 14,
}
local function stripe(row, layer, sub, x, width)
    local t = row:CreateTexture(nil, layer, nil, sub)
    t:SetPoint("TOPLEFT", row.surface, "TOPLEFT", x, 0)
    t:SetPoint("BOTTOMLEFT", row.surface, "BOTTOMLEFT", x, 0)
    t:SetWidth(width)
    t:Hide()
    return t
end
local function wash(row, sub)
    local t = row:CreateTexture(nil, "BACKGROUND", nil, sub)
    t:SetAllPoints(row.surface)
    t:Hide()
    return t
end

-- A tag: a gold-edged chip in Cinzel (setTags colors it).
local function makeTag(row)
    local tag = CreateFrame("Frame", nil, row)
    tag:SetHeight(14)
    tag:EnableMouse(false)
    tag.fill = tag:CreateTexture(nil, "ARTWORK")
    tag.fill:SetAllPoints()
    tag.edges = noir.Border(tag, 0, noir.color.goldBright, 0.7, "ARTWORK", 1)
    tag.text = tag:CreateFontString(nil, "OVERLAY", tagFont)
    tag.text:SetPoint("CENTER", 0, 0)
    tag.text:SetShadowOffset(0, 0)
    tag:Hide()
    return tag
end

local function makeRow()
    local row = CreateFrame("Button", nil, panel)
    row:SetSize(rowWidth, rowHeight)
    row.surface = row:CreateTexture(nil, "BACKGROUND", nil, 0)
    row.surface:SetAllPoints()
    -- A gold hairline round every row; in the grid it frames the cell.
    row.hairline = noir.Border(row, 0, noir.color.gold, 0.4, "BORDER", 2)
    -- Who it's on: a wash across the row and a solid edge on the left.
    row.tint = wash(row, 1)
    row.targetEdge = stripe(row, "ARTWORK", 1, 0, 4)
    row.onYouTint = wash(row, 2)
    addon.Gradient(row.onYouTint, "HORIZONTAL", 0.70, 0.16, 0.12, 0.58, 0.70, 0.16, 0.12, 0.14)
    row.onYouEdge = stripe(row, "ARTWORK", 2, 0, 4)
    row.onYouEdge:SetColorTexture(0.80, 0.22, 0.17, 1)
    row.name = textAt(row, nameFont, "TOPLEFT", rowLeft, -4, 186, "LEFT")
    row.targetWord = textAt(row, targetFont, "TOPRIGHT", -rowRight, -4, 124, "RIGHT")
    row.marker = row:CreateTexture(nil, "OVERLAY")
    row.marker:SetSize(15, 15)
    row.marker:SetPoint("TOPRIGHT", -138, -4)
    row.marker:Hide()
    row.health = addBar(row, rowLeft, -25, healthWidth, 12)
    -- Over the health fill: light at the top, shade at the bottom, so the
    -- fill reads as lit glass whatever its color (a hidden one included).
    row.shade = row.health:CreateTexture(nil, "ARTWORK", nil, 1)
    row.shade:SetAllPoints()
    noir.Gradient(row.shade, "VERTICAL", 0, 0, 0, 0.34, 0, 0, 0, 0)
    -- Health as a number, inside the bar; level and class right after it.
    row.hpText = textAt(row.health, hpFont, "RIGHT", -3, 0, 60, "RIGHT")
    row.info = textAt(row, infoFont, "TOPLEFT", infoLeft, -24, 110, "LEFT")
    -- Mana, energy or rage: a thin strip directly under health.
    row.power = addBar(row, rowLeft, -37, healthWidth, 2)
    row.power:Hide()
    row.range = textAt(row, infoFont, "TOPRIGHT", -22, -23, 100, "RIGHT")
    -- Range trend: down while the gap closes, up while it opens.
    row.trend = row:CreateTexture(nil, "OVERLAY")
    row.trend:SetTexture("Interface\\Buttons\\UI-MicroStream-Yellow")
    row.trend:SetDesaturated(true)
    row.trend:SetSize(10, 10)
    row.trend:SetPoint("LEFT", row.range, "RIGHT", 2, 0)
    row.trend:Hide()
    -- Level, race and class: read in the row's tooltip.
    row.identity = textAt(row, "GameFontHighlightSmall", "TOPLEFT", rowLeft, -40, 200, "LEFT")
    row.identity:Hide()
    row.cast = addBar(row, rowLeft, -39, rowWidth - rowLeft - rowRight, 14)
    noir.Paint(row.cast.bg, "SetColorTexture", noir.color.castGround, 1)
    row.castEdges = noir.Border(row.cast, 0, noir.color.gold, 0.3, "OVERLAY", -2)
    row.castShade = row.cast:CreateTexture(nil, "ARTWORK", nil, 1)
    row.castShade:SetAllPoints()
    noir.Gradient(row.castShade, "VERTICAL", 0, 0, 0, 0.32, 0, 0, 0, 0)
    row.castText = textAt(row.cast, look.castFont, "LEFT", 4, 0, 200, "LEFT")
    noir.Paint(row.castText, "SetTextColor", noir.color.castText)
    -- The cast's own target is you (not the enemy's selected target).
    row.castYouFill = row.cast:CreateTexture(nil, "OVERLAY", nil, -1)
    row.castYouFill:SetPoint("TOPRIGHT", 0, 0)
    row.castYouFill:SetPoint("BOTTOMRIGHT", 0, 0)
    row.castYouFill:SetWidth(36)
    noir.Paint(row.castYouFill, "SetColorTexture", noir.color.bloodDeep, 1)
    row.castYouFill:Hide()
    row.castYou = textAt(row.cast, look.chipFont, "RIGHT", 0, 0, 36, "CENTER")
    row.castYou:SetText("YOU")
    noir.Paint(row.castYou, "SetTextColor", noir.color.chipText)
    row.castYou:Hide()
    -- Interrupt ready + in range chip on the cast bar (with optional CD strip fallback).
    row.kick = CreateFrame("Frame", nil, row.cast)
    row.kick:SetSize(38, 12)
    row.kick:SetPoint("RIGHT", row.cast, "RIGHT", -3, 0)
    row.kick:EnableMouse(false)
    local kickFill = row.kick:CreateTexture(nil, "ARTWORK")
    kickFill:SetAllPoints()
    noir.Paint(kickFill, "SetColorTexture", noir.color.goldBright, 1)
    -- The gold breathes while the kick is ready; the frame's own alpha is
    -- left to what WoW's hidden values paint.
    row.kick.pulse = noir.Pulse(kickFill, 0.6, 0.8)
    local kickText = row.kick:CreateFontString(nil, "OVERLAY", look.chipFont)
    kickText:SetPoint("CENTER", 0, 0)
    row.kick.label = kickText
    kickText:SetText("KICK")
    noir.Paint(kickText, "SetTextColor", noir.color.chipInk)
    kickText:SetShadowOffset(0, 0)
    row.kickBar = CreateFrame("StatusBar", nil, row.kick)
    row.kickBar:SetPoint("BOTTOMLEFT", 0, 0)
    row.kickBar:SetPoint("BOTTOMRIGHT", 0, 0)
    row.kickBar:SetHeight(2)
    row.kickBar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
    noir.Paint(row.kickBar, "SetStatusBarColor", noir.color.chipInk, 0.95)
    row.kickBar:Hide()
    row.kick:Hide()
    row.tags = { makeTag(row), makeTag(row), makeTag(row) }
    -- Targeting you: the row turns red and says YOU where the target goes.
    row.onYou = CreateFrame("Frame", nil, row)
    row.onYou:SetSize(124, 18)
    row.onYou:SetPoint("TOPRIGHT", row, "TOPRIGHT", -rowRight, -3)
    row.onYou:EnableMouse(false)
    row.onYouText = row.onYou:CreateFontString(nil, "OVERLAY", noir.font.chipLarge)
    row.onYouText:SetPoint("RIGHT", -5, 0)
    row.onYouText:SetText("YOU")
    noir.Paint(row.onYouText, "SetTextColor", noir.color.chipText)
    row.onYouText:SetShadowColor(0, 0, 0, 0.6)
    row.onYouText:SetShadowOffset(1, -1)
    -- YOU on a deep red chip that follows the word.
    row.onYouChip = row.onYou:CreateTexture(nil, "ARTWORK")
    row.onYouChip:SetPoint("TOPLEFT", row.onYouText, "TOPLEFT", -5, 1)
    row.onYouChip:SetPoint("BOTTOMRIGHT", row.onYouText, "BOTTOMRIGHT", 5, -1)
    noir.Paint(row.onYouChip, "SetColorTexture", noir.color.bloodDeep, 1)
    row.onYou:Hide()
    -- Targeting you, in the grid: a red rule inside the cell, like a raid
    -- frame's aggro border, with a red glow inside it that breathes. The
    -- glow is a child frame, so its pulse never touches the alpha WoW's
    -- hidden values paint on the ring. The list keeps both clear (layoutRow).
    row.onYouRing = CreateFrame("Frame", nil, row, "BackdropTemplate")
    row.onYouRing:SetPoint("TOPLEFT", row.surface, "TOPLEFT", 2, -2)
    row.onYouRing:SetPoint("BOTTOMRIGHT", row.surface, "BOTTOMRIGHT", -2, 2)
    row.onYouRing:EnableMouse(false)
    row.onYouRing:SetBackdrop({edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1})
    noir.Set(row.onYouRing, "SetBackdropBorderColor", noir.color.blood, 0)
    local glow = CreateFrame("Frame", nil, row.onYouRing)
    glow:SetAllPoints()
    glow:EnableMouse(false)
    for _, side in ipairs({ { "TOP", "VERTICAL", 0, 1 }, { "BOTTOM", "VERTICAL", 1, 0 },
        { "LEFT", "HORIZONTAL", 1, 0 }, { "RIGHT", "HORIZONTAL", 0, 1 } }) do
        local t = glow:CreateTexture(nil, "ARTWORK")
        if side[2] == "VERTICAL" then
            t:SetPoint(side[1] .. "LEFT", 1, side[1] == "TOP" and -1 or 1)
            t:SetPoint(side[1] .. "RIGHT", -1, side[1] == "TOP" and -1 or 1)
            t:SetHeight(7)
        else
            t:SetPoint("TOP" .. side[1], side[1] == "LEFT" and 1 or -1, -1)
            t:SetPoint("BOTTOM" .. side[1], side[1] == "LEFT" and 1 or -1, 1)
            t:SetWidth(7)
        end
        noir.Gradient(t, side[2], 0.70, 0.16, 0.12, 0.5 * side[3], 0.70, 0.16, 0.12, 0.5 * side[4])
    end
    glow.pulse = noir.Pulse(glow, 0.35, 0.9)
    row.onYouGlow = glow
    row.onYouRing:Hide()
    -- Your target: a pale gold rule with a fainter one just inside it.
    row.current = CreateFrame("Frame", nil, row, "BackdropTemplate")
    row.current:SetAllPoints(row.surface)
    row.current:EnableMouse(false)
    row.current:SetBackdrop({edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1})
    noir.Paint(row.current, "SetBackdropBorderColor", noir.color.current, 1)
    row.currentInner = noir.Border(row.current, 2, noir.color.current, 0.55, "OVERLAY")
    row.current:Hide()
    row:Hide()
    return row
end

-- Links.lua paints a row in its armor color (and your target in brown);
-- the radar keeps armor on the number and a thin edge, and names in ivory
-- on the look's dark ground (its colors set by addon.ApplyLook).
local restyleRow, showRowTip
local surfaceBottom = CreateColor and CreateColor(0.05, 0.04, 0.03, 0.97)
local surfaceTop = CreateColor and CreateColor(0.09, 0.07, 0.052, 0.97)
restyleRow = function(row)
    if not (row.shownUnit or row.isGhost) then return end
    if not (surfaceBottom and pcall(row.surface.SetGradient, row.surface, "VERTICAL", surfaceBottom, surfaceTop)) then
        noir.Set(row.surface, "SetColorTexture", noir.color.surface, look.bgAlpha)
    end
    if row.isGhost then return end
    if row.packCount == 0 then
        noir.Set(row.name, "SetTextColor", noir.color.muted)
    else
        noir.Set(row.name, "SetTextColor", noir.color.ivoryBright)
    end
    local c = row.color
    if geo.grid then
        -- A raid frame's look: the health fill in the contact's color (armor
        -- for players, difficulty for NPCs); a hidden color goes in unread.
        if not (c and pcall(row.health.SetStatusBarColor, row.health, c.r, c.g, c.b, look.fillAlpha)) then
            row.health:SetStatusBarColor(0.30, 0.78, 0.38, look.fillAlpha)
        end
        -- On a fill of that color its own color would vanish: gold instead.
        noir.Set(row.key, "SetTextColor", noir.color.goldBright)
    else
        row.health:SetStatusBarColor(0.40, 0.72, 0.38, 1)
        if not (c and pcall(row.key.SetTextColor, row.key, c.r, c.g, c.b)) then
            row.key:SetTextColor(0.85, 0.85, 0.85)
        end
    end
    local cc = row.castColor
    if cc and look.paintCast then look.paintCast(row.cast, cc) end
end

local rows = {}
local visibleRows = 0
for index = 1, addon.MaxSlots do
    rows[index] = makeRow()
    rows[index].position = index
    addon.CreateLink(rows[index])
    local row = rows[index]
    -- The light along the top edge, in gold.
    noir.Paint(row.sheen, "SetColorTexture", noir.color.current, 0.16)
    row.key:SetFontObject(infoFont)
    row.key:ClearAllPoints()
    row.key:SetPoint("TOPLEFT", 8, -6)
    row.key:SetWidth(28)
    -- Under the who-it's-on edge; it shows when the enemy is on no one.
    row.armorEdge:ClearAllPoints()
    row.armorEdge:SetPoint("TOPLEFT", row.surface, "TOPLEFT", 0, 0)
    row.armorEdge:SetPoint("BOTTOMLEFT", row.surface, "BOTTOMLEFT", 0, 0)
    row.armorEdge:SetWidth(2)
    row:HookScript("OnEnter", function(self)
        restyleRow(self)
        showRowTip(self)
    end)
    row:HookScript("OnLeave", function(self)
        addon.HideCombatTimerDetails(self)
        restyleRow(self)
        if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
    end)
    -- Above the click buttons, so an invisible button underneath never takes the click.
    rows[index]:SetFrameStrata("DIALOG")
    rows[index]:SetScript("OnMouseDown", function(row)
        row.pressedContact = tracked[row.plateToken] or false
    end)
    rows[index]:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    rows[index]:SetScript("OnClick", function(row, button)
        if button == "LeftButton" then
            if row.isGhost then return end
            if settings.radarOnly then
                print("Goblin Eye: this view is display-only. Type /gewatch targets to click enemies into your target.")
            elseif InCombatLockdown() then
                print("Goblin Eye: this row is track only during combat. Click the enemy's world nameplate to target it.")
            elseif row.shownUnit ~= "target" then
                print("Goblin Eye: WoW gives no clickable unit for this contact. Click its world nameplate.")
            end
            return
        end
        local pressed = row.pressedContact
        row.pressedContact = nil
        if pressed ~= nil and pressed ~= tracked[row.plateToken] then return end
        if row.plateToken and tracked[row.plateToken] then
            togglePin(row.plateToken, row.position)
        end
    end)
    -- The visible rows and the protected click buttons share the same anchors.
    rows[index]:SetPoint("TOPLEFT", anchor, "TOPLEFT", rowPoint(index))
    -- A frozen targeting button can remain active after its row disappears.
    -- Catch clicks without painting anything or taking mouse motion.
    local guard = CreateFrame("Frame", nil, panel)
    guard:SetAllPoints(rows[index])
    guard:SetFrameStrata("DIALOG")
    guard:SetMouseMotionEnabled(false)
    guard:SetMouseClickEnabled(true)
    guard:Hide()
    rows[index].emptyGuard = guard
end

-- A card contains the actual member rows. Its heading fits inside the
-- first slot, so secure click rectangles retain their native coordinates.
local packCards = {}
local function rowAnchor(region, row, point, x, y)
    region:ClearAllPoints()
    region:SetPoint(point, row, point, x, y)
end

-- Grid: the number and name start after the raid marker while it shows.
function look.placeLead(row, marked)
    if not geo.grid then return end
    local shift = marked and 16 or 0
    if row.leadShift == shift then return end
    row.leadShift = shift
    rowAnchor(row.key, row, "TOPLEFT", 4 + shift, -5)
    rowAnchor(row.name, row, "TOPLEFT", 22 + shift, -4)
    row.name:SetWidth(rowWidth - 58 - shift)
end

-- Pack members sit in a frame drawn around them; the rows keep their own
-- places, so the click rectangles stay where they are.
local function styleMember(row, card, packCount)
    row.packCount = packCount
    if row.card == card then return end
    row.card = card
    row:SetParent(card or panel)
end

local function layoutGroups(displayed)
    local i, used = 1, 0
    while i <= maxRows do
        local first = displayed[i]
        if first and first.packSize and first.packSize > 1 then
            local last = i
            while last < maxRows and displayed[last + 1]
                and displayed[last + 1].mobName == first.mobName do last = last + 1 end
            if geo.grid then
                -- Grid cells wrap from line to line, so no card fits round a
                -- pack: its first cell carries the count, and the rest stay
                -- beside it in order.
                for j = i, last do styleMember(rows[j], nil, j == i and last - i + 1 or 0) end
            else
                used = used + 1
                local card = packCards[used]
                if not card then
                    card = CreateFrame("Frame", nil, panel, "BackdropTemplate")
                    card:EnableMouse(false)
                    card:SetBackdrop({bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1})
                    noir.Set(card, "SetBackdropColor", noir.color.surface, look.bgAlpha)
                    noir.Paint(card, "SetBackdropBorderColor", noir.color.gold, 0.5, "line")
                    packCards[used] = card
                end
                local x, y = rowPoint(i)
                if card.x ~= x or card.y ~= y then
                    card:ClearAllPoints()
                    card:SetPoint("TOPLEFT", anchor, "TOPLEFT", x - 3, y + 2)
                    card.x, card.y = x, y
                end
                card:SetSize(panelWidth - 10, (last - i) * rowPitch + rowHeight + 4)
                card:Show()
                for j = i, last do styleMember(rows[j], card, j == i and last - i + 1 or 0) end
            end
            i = last + 1
        else
            if first or rows[i].card or rows[i].packCount then styleMember(rows[i], nil, nil) end
            i = i + 1
        end
    end
    for j = used + 1, #packCards do packCards[j]:Hide() end
end

local function publicTrue(value)
    return not issecretvalue(value) and value == true
end

local function exists(value)
    return issecretvalue(value) or value ~= nil
end

local function behindCamera(unit)
    if not (C_NamePlateManager and C_NamePlateManager.IsNamePlateUnitBehindCamera) then return false end
    local ok, v = pcall(C_NamePlateManager.IsNamePlateUnitBehindCamera, unit)
    if addon.GateProbeSet then
        local loc = addon.InstanceContext and addon.InstanceContext() or (addon.InPvpInstance() and "bg" or "ow")
        local ctx = "G5_behind_" .. loc
        local st = (not ok) and "refused" or (issecretvalue(v) and "secret" or tostring(v))
        local sig = (InCombatLockdown() and "combat:" or "ooc:") .. st
        addon.GateProbeSet(ctx, sig)
    end
    return ok and not issecretvalue(v) and v == true
end

-- Who the enemy is on, in one color each. Only these use color in a row:
-- red you, caution yellow your healer (the same as its call-out on the plate),
-- blue your tank, gray anyone else, purple your pet.
-- The wash runs from the left edge's strength (4th value) to a fifth of it
-- at the right, so the whole cell carries the color on a see-through ground.
local onColors = {
    healer = { 0.91, 0.79, 0.29, 0.50 },
    tank = { 0.35, 0.56, 0.88, 0.52 },
    pet = { 0.60, 0.48, 0.85, 0.48 },
    other = { 0.55, 0.51, 0.45, 0.30 },
}
-- ResolveEnemyTarget (PveEngine.lua) colors its "→ Name" line by the ally's
-- role; the color tells the row which kind of teammate it is.
local labelKinds = {
    ["66ccff"] = "tank", ["40ffa0"] = "healer", ["ffaa44"] = "other", ["88ddff"] = "pet", ["d9c9a3"] = "other",
}

local function targetOf(row, key)
    local label = row.enemyTargetLabel
    if type(label) == "string" and not issecretvalue(label) then
        local hex, name = label:match("^|c%x%x(%x%x%x%x%x%x)→ (.-)|r$")
        if hex then
            local kind = labelKinds[hex:lower()] or "other"
            return kind, kind == "pet" and (name .. " (pet)") or name
        end
    end
    local ally = addon.AllyTargetName(key)
    if ally then return addon.OnHealer(key) and "healer" or "other", ally end
    if addon.OnHealer(key) then return "healer", "Healer" end
end

local function paintOn(row, kind, word)
    local c = kind and onColors[kind]
    if row.onKind ~= kind then
        row.onKind = kind
        if c then
            addon.Gradient(row.tint, "HORIZONTAL", c[1], c[2], c[3], c[4], c[1], c[2], c[3], c[4] * 0.22)
            row.targetEdge:SetColorTexture(c[1], c[2], c[3], 1)
            if kind == "other" then
                noir.Set(row.targetWord, "SetTextColor", noir.color.ivoryDim)
            else
                noir.Set(row.targetWord, "SetTextColor", noir.color.ivoryBright)
            end
        end
        row.tint:SetShown(c ~= nil)
        row.targetEdge:SetShown(c ~= nil)
    end
    row.targetWord:SetText(c and word or "")
end

-- Targeting you: the row goes red and YOU takes the target's place. When
-- UnitIsUnit returns a secret boolean, secret-safe alpha painting still
-- lights it, and dims whatever teammate the row would otherwise show.
local youParts = { "onYouEdge", "onYouTint", "onYou", "onYouRing" }
local otherParts = { "tint", "targetEdge", "targetWord" }
local function setOnYou(row, onYou, youRaw, youRawSet)
    local painted = false
    if not onYou and youRawSet then
        painted = true
        for _, k in ipairs(youParts) do
            painted = addon.PaintIf(row[k], youRaw, 1, 0) and painted
        end
        if painted then
            for _, k in ipairs(otherParts) do addon.PaintIf(row[k], youRaw, 0, 1) end
        end
    end
    row.onYouHidden = painted
    if not painted then
        for _, k in ipairs(youParts) do row[k]:SetAlpha(1) end
        for _, k in ipairs(otherParts) do row[k]:SetAlpha(1) end
    end
    local show = onYou or painted
    for _, k in ipairs(youParts) do row[k]:SetShown(show) end
end

-- Tags on the bottom band, right to left: gold-edged chips, a strong one
-- solid gold. Returns the width they take.
local function setTags(row, list, limit)
    local x, used = -look.tagRight, 0
    for i, tag in ipairs(row.tags) do
        local item = i <= limit and list[i]
        if item then
            tag.text:SetText(item.text)
            local w = math.ceil(tag.text:GetStringWidth()) + 10
            tag:SetWidth(w)
            if item.strong then
                noir.Set(tag.fill, "SetColorTexture", noir.color.goldBright, 1)
                noir.Set(tag.text, "SetTextColor", noir.color.chipInk)
            else
                noir.Set(tag.fill, "SetColorTexture", noir.color.ink, 0.82)
                noir.Set(tag.text, "SetTextColor", noir.color.goldPale)
            end
            used = i
        end
        tag:SetShown(item and true or false)
    end
    local width = 0
    for i = 1, used do
        local tag = row.tags[i]
        tag:ClearAllPoints()
        tag:SetPoint("TOPRIGHT", row, "TOPRIGHT", x, look.tagTop)
        x = x - tag:GetWidth() - 4
        width = width + tag:GetWidth() + 4
    end
    return width
end

-- The cast bar takes the bottom band, short of the tags.
local function fitCast(row, tagWidth)
    local width = rowWidth - look.castLeft - look.castRight - (tagWidth > 0 and tagWidth + 2 or 0)
    row.cast:SetWidth(width)
    row.castText:SetWidth(math.max(20, width - 8 - (row.castYouWidth or 0) - (row.kickWidth or 0)))
end

local tagList = {}
local function addTag(text, strong)
    tagList[#tagList + 1] = { text = text, strong = strong }
end

local function updateDirection(row)
    local key = row.plateToken and tracked[row.plateToken]
    local kind, word
    if not row.targetingYou then kind, word = targetOf(row, key) end
    row.onName = word
    paintOn(row, kind, word)
    setOnYou(row, row.targetingYou, row.youRaw, row.youRawSet)
    row.behind = row.plateToken and behindCamera(row.plateToken) or false
    for i = #tagList, 1, -1 do tagList[i] = nil end
    if row.isNemesis then addTag("NEMESIS") end
    if row.killedYou then addTag(("KILLED YOU %d"):format(row.killedYou)) end
    if row.enemyHealer then addTag("HEALER") end
    if row.healerOom then addTag("OOM") end
    if row.looseMob then addTag("LOOSE") end
    if row.priorityTotem then addTag("TOTEM") end
    if row.isQuest then addTag("QUEST") end
    if row.isTapped then addTag("TAPPED") end
    if row.teamFocus then
        addTag("TEAM TARGET", true)
    elseif row.alliesOn and row.alliesOn > 0 then
        addTag(("%d ON IT"):format(row.alliesOn))
    end
    if row.pinned then addTag("PINNED") end
    local casting = row.cast:IsShown()
    -- A grid cell has room for one tag, at the end of its debuff line, cast
    -- or not (the cast has a line of its own); its tooltip lists them all.
    local limit
    if geo.grid then
        limit = 1
        local words = {}
        for i, item in ipairs(tagList) do words[i] = item.text end
        row.tagSummary = #words > 0 and table.concat(words, " · ") or nil
    else
        limit = casting and 2 or 3
        row.tagSummary = nil
    end
    local tagWidth = setTags(row, tagList, limit)
    if casting then fitCast(row, geo.grid and 0 or tagWidth) end
    row.tagWidth = tagWidth
end

-- The row's details live in its tooltip: what it is, who it's on, which
-- teammates are on it, and how a click picks it.
showRowTip = function(row)
    if not (row.shownUnit or row.isGhost) or not row:IsVisible() then return end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    local okN, name = pcall(row.name.GetText, row.name)
    if okN and exists(name) then pcall(GameTooltip.SetText, GameTooltip, name, 1, 1, 1) else GameTooltip:SetText("Enemy") end
    local okI, ident = pcall(row.identity.GetText, row.identity)
    if okI and exists(ident) then pcall(GameTooltip.AddLine, GameTooltip, ident, 0.8, 0.84, 0.86) end
    if row.targetingYou then
        GameTooltip:AddLine("On you", 1, 0.35, 0.3)
    elseif row.onName then
        GameTooltip:AddLine("On " .. row.onName, 0.85, 0.9, 0.9)
    end
    if row.allyNames then GameTooltip:AddLine("Your team on it: " .. row.allyNames, 0.6, 1, 1) end
    if row.tagSummary then GameTooltip:AddLine(row.tagSummary, 0.92, 0.94, 0.95) end
    addon.AddSpellTimerDetails(row)
    if row.ghostNote then GameTooltip:AddLine(row.ghostNote, 1, 0.7, 0.3) end
    if row.behind then GameTooltip:AddLine("Behind the camera", 0.8, 0.84, 0.86) end
    if row.clickNote then GameTooltip:AddLine("Click: " .. row.clickNote, 0.6, 0.65, 0.67) end
    GameTooltip:Show()
    addon.ShowCombatTimerDetails(row)
end

local ranks = {
    elite = "Elite", rareelite = "Rare elite", rare = "Rare", worldboss = "Boss", trivial = "Trivial",
}

local function addText(parts, value)
    if not issecretvalue(value) and type(value) == "string" and value ~= "" then
        parts[#parts + 1] = value
    end
end

-- The row's info line: level in WoW's difficulty color, then the class in
-- its class color (or a mob's rank or type). A value the game hides is
-- handed to the font string unread; if even that fails, the level reads
-- "Lv ??" and the class is left out.
local function toHex(r, g, b)
    local function h(v) return math.floor(math.max(0, math.min(1, v)) * 255 + 0.5) end
    return ("%02x%02x%02x"):format(h(r), h(g), h(b))
end

local function classHex(classFile)
    if issecretvalue(classFile) or type(classFile) ~= "string" then return nil end
    local c = RAID_CLASS_COLORS and RAID_CLASS_COLORS[classFile]
    if type(c) == "table" and type(c.r) == "number" then return toHex(c.r, c.g, c.b) end
    return nil
end

local function updateInfo(row, unit, level, levelHex, player, className, classFile, rank)
    local plain, fmt, args = {}, {}, {}
    local function add(text)
        plain[#plain + 1] = text
        fmt[#fmt + 1] = (text:gsub("%%", "%%%%"))
    end
    if issecretvalue(level) then
        plain[#plain + 1] = "Lv ??"
        fmt[#fmt + 1] = "Lv %d"
        args[#args + 1] = level
    elseif type(level) == "number" and level > 0 then
        add(("|cff%sLv %d|r"):format(levelHex or "ffffff", level))
    else
        add("Lv ??")
    end
    if player then
        if issecretvalue(className) then
            fmt[#fmt + 1] = "%s"
            args[#args + 1] = className
        elseif type(className) == "string" and className ~= "" then
            local hex = classHex(classFile)
            add(hex and ("|cff%s%s|r"):format(hex, className) or className)
        end
    else
        local kind = not issecretvalue(rank) and ranks[rank] or nil
        if not kind then
            local creature = UnitCreatureType(unit)
            if not issecretvalue(creature) and type(creature) == "string" and creature ~= "" then kind = creature end
        end
        if kind then add("|cffc8d0d4" .. kind .. "|r") end
    end
    if #args > 0 and pcall(row.info.SetFormattedText, row.info, table.concat(fmt, "  "), unpack(args)) then
        return
    end
    row.info:SetText(table.concat(plain, "  "))
end

-- Health as a whole percent inside the bar. A hidden amount goes through
-- WoW's own percent reading, when it has one; otherwise the bar alone shows.
local function setHpText(row, unit, health, maxHealth)
    if type(health) == "number" and type(maxHealth) == "number"
        and not issecretvalue(health) and not issecretvalue(maxHealth) then
        if maxHealth > 0 then
            row.hpText:SetText(("%d%%"):format(math.floor(health / maxHealth * 100 + 0.5)))
        else
            row.hpText:SetText("")
        end
        return
    end
    local curve = CurveConstants and CurveConstants.ScaleTo100
    if curve and UnitHealthPercent then
        local ok, pct = pcall(UnitHealthPercent, unit, true, curve)
        if ok and pct ~= nil and pcall(row.hpText.SetFormattedText, row.hpText, "%.0f%%", pct) then return end
    end
    row.hpText:SetText("")
end

local function updateIdentity(row, unit, player, className, rank, classFile)
    local parts = {}
    local levelHex
    local level = UnitLevel(unit)
    if not issecretvalue(level) and type(level) == "number" then
        if level > 0 then
            parts[1] = ("Lv %d"):format(level)
            -- WoW's own level colors: gray is no threat, red is far above you.
            local ok, color = pcall(GetQuestDifficultyColor, level)
            if ok and type(color) == "table" and type(color.r) == "number" then
                levelHex = toHex(color.r, color.g, color.b)
                parts[1] = ("|cff%s%s|r"):format(levelHex, parts[1])
            end
        elseif level == -1 then
            parts[1] = "Lv ??"
        end
    end
    if player then
        addText(parts, UnitRace(unit))
        addText(parts, className)
    else
        addText(parts, UnitCreatureType(unit))
        if not issecretvalue(rank) then addText(parts, ranks[rank]) end
    end
    row.identity:SetText(table.concat(parts, " · "))
    -- WoW hides enemy players' classes, but still lets the addon display the
    -- hidden class name without reading it.
    if player and issecretvalue(className) then
        pcall(row.identity.SetText, row.identity, className)
    end
    updateInfo(row, unit, level, levelHex, player, className, classFile, rank)
    local mark = GetRaidTargetIndex(unit)
    if not issecretvalue(mark) and type(mark) == "number" and mark >= 1 and mark <= 8 then
        row.marker:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcon_" .. mark)
        row.marker:Show()
    else
        row.marker:Hide()
    end
    look.placeLead(row, row.marker:IsShown())
end

local function isEnemy(unit)
    return publicTrue(UnitExists(unit)) and publicTrue(UnitCanAttack("player", unit))
        and not publicTrue(UnitIsDeadOrGhost(unit))
end

-- Forever player names are "First Last". UnitName's second return is a surname.
local function plainName(unit)
    local first, last = UnitName(unit)
    local player = addon.IsKnownPlayer(unit)
    if player then
        if addon.GateProbeSet and addon.InPvpInstance() and isEnemy(unit) then
            local lKind
            if issecretvalue(last) then
                lKind = "secret"
            elseif last == nil or last == "" then
                lKind = "nil"
            elseif type(last) == "string" and last:find("-", 1, true) then
                lKind = "dash"
            elseif type(last) == "string" and last:find(" ", 1, true) then
                lKind = "space"
            else
                lKind = "word"
            end
            addon.GateProbeSet("G7_name_forms", "last=" .. lKind .. ":" .. (InCombatLockdown() and "combat" or "ooc"))
        end
        local ok, full = pcall(GetUnitName, unit, false)
        if ok and not issecretvalue(full) and type(full) == "string" and full ~= "" then
            full = full:gsub(" %(%*%)$", "")
            if issecretvalue(first) or full ~= first then return full end
        end
        if not issecretvalue(first) and type(first) == "string"
            and not issecretvalue(last) and type(last) == "string" and last ~= "" then
            return ((first .. " " .. last):gsub(" %(%*%)$", ""))
        end
    end
    if not issecretvalue(first) and type(first) == "string" and first ~= "" then
        return (first:gsub(" %(%*%)$", ""))
    end
end

-- Names of you and your group, refreshed at most once a second.
local teamNameCache, teamNameAt = {}, -1
local function teamNames()
    local now = GetTime()
    if now - teamNameAt < 1 then return teamNameCache end
    teamNameAt = now
    for k in pairs(teamNameCache) do teamNameCache[k] = nil end
    local me = plainName("player")
    if me then teamNameCache[me] = true end
    local okRaid, raid = pcall(IsInRaid)
    raid = okRaid and publicTrue(raid)
    local okN, n = pcall(GetNumGroupMembers)
    n = (okN and not issecretvalue(n) and type(n) == "number") and n or 0
    local prefix, size = raid and "raid" or "party", raid and math.min(n, 40) or 4
    for i = 1, size do
        local name = plainName(prefix .. i)
        if name then teamNameCache[name] = true end
    end
    return teamNameCache
end

-- What one pcall'd answer was, for a probe line.
local function answerOf(ok, value)
    if not ok then return "refused" end
    if issecretvalue(value) then return "secret" end
    return tostring(value)
end

-- Forever hides nameplate units from secure macro conditions, so no state
-- driver can show these buttons. Outside combat the addon shows, hides and
-- binds them itself. During combat WoW freezes every button as it is.
--
-- Each button represents one sorted contact, bound outside combat; WoW
-- freezes the bindings during a fight. A contact's plate record survives
-- sorting and target changes, and expires when that plate leaves.
local defaultSpares = 12
local function identity(unit)
    local ok, guid = pcall(UnitGUID, unit)
    if ok and not issecretvalue(guid) and type(guid) == "string" then return guid end
end

-- WoW forbids new click buttons during combat, so an enemy first seen
-- mid-fight has no button. Before each fight, spare rows hold the names of
-- enemies the radar saw recently: one that shows up mid-fight takes its row.
local recentSeen, recentPlayer = {}, {}
local recentWindow = 600

local function spareNames(listed, limit, now)
    local names = {}
    for name, seen in pairs(recentSeen) do
        if now - seen > recentWindow then
            recentSeen[name], recentPlayer[name] = nil, nil
        elseif not listed[name] and not heldPlayers[name] then
            names[#names+1] = name
        end
    end
    table.sort(names, function(a, b) return recentSeen[a] > recentSeen[b] end)
    while #names > limit do table.remove(names) end
    return names
end

-- Count readable names on the deduplicated roster before assigning slots.
-- Names used for targeting stay separate from the pack label shown on screen.
local function countContacts(roster)
    local counts, mobs = {}, {}
    for _, c in ipairs(roster) do
        c.name = plainName(c.unit)
        if c.name then
            counts[c.name] = (counts[c.name] or 0) + 1
            if not addon.IsKnownPlayer(c.plate or c.unit) then
                c.mobName = c.name
                mobs[c.name] = (mobs[c.name] or 0) + 1
            end
        end
    end
    for _, c in ipairs(roster) do
        c.duplicateName = c.name and counts[c.name] > 1
        c.packSize = c.mobName and mobs[c.mobName]
    end
    return counts
end

local packCursor = {}

-- Keep the first member's place in the ordering and bring its namesakes
-- beside it. Pack members keep their world numbers as distances change.
local function groupContacts(list)
    local byName, order = {}, {}
    for _, c in ipairs(list) do
        local name = c.mobName
        local group = name and byName[name]
        if not group then
            group = {}
            order[#order + 1] = group
            if name then byName[name] = group end
        end
        group[#group + 1] = c
    end
    local index = 0
    for _, group in ipairs(order) do
        if #group > 1 then
            table.sort(group, function(a, b)
                if a.id ~= b.id then return a.id < b.id end
                return a.unit < b.unit
            end)
        end
        for _, c in ipairs(group) do
            index = index + 1
            list[index] = c
        end
    end
end

local function syncIndividualButtons(roster, counts)
    local now = GetTime()
    for i = 1, maxRows do
        local c = roster[i]
        if c and not c.expiresAt and c.name then
            recentSeen[c.name] = now
            recentPlayer[c.name] = addon.IsKnownPlayer(c.plate or c.unit)
        end
    end
    local buttons = addon.GetTargets()
    if not buttons then return end
    if InCombatLockdown() then return end
    -- Focus, boss and arena units keep pointing at the same enemy. Pet and
    -- group targets follow a teammate's choice and can switch mid-fight, so
    -- they bind only an NPC whose name cannot single it out.
    local function enemies(list)
        local found = {}
        for _, unit in ipairs(list) do
            if isEnemy(unit) then found[#found+1] = unit end
        end
        return found
    end
    local stable = {}
    for unit in addon.EachReference() do stable[#stable+1] = unit end
    stable = enemies(stable)
    local volatile
    local function volatileRefs()
        if not volatile then
            local list = {"pettarget"}
            local okRaid, raidVal = pcall(IsInRaid)
            local raid = okRaid and not issecretvalue(raidVal) and raidVal == true
            local okNum, numVal = pcall(GetNumGroupMembers)
            local count = (okNum and not issecretvalue(numVal) and type(numVal) == "number") and numVal or 0
            local prefix, size = raid and "raid" or "party", raid and count or 4
            for i = 1, size do list[#list+1] = prefix .. i .. "target" end
            volatile = enemies(list)
        end
        return volatile
    end
    local function match(refs, unit)
        for _, ref in ipairs(refs) do
            if publicTrue(UnitIsUnit(ref, unit)) then return ref end
        end
    end
    local packs = {}
    if addon.Get("cyclePacks") then
        for i = 1, maxRows do
            local c = roster[i]
            if c and not c.expiresAt and c.packSize and c.packSize > 1 then
                local group = packs[c.mobName]
                if not group then
                    group = {name = c.mobName, members = {}}
                    packs[c.mobName] = group
                end
                local unit = c.plate or c.unit
                local ref = match(stable, unit) or match(volatileRefs(), unit)
                group.members[#group.members+1] = {unit = unit, ref = ref, id = c.id,
                    key = tracked[c.plate] or unit}
            end
        end
        for _, group in pairs(packs) do
            table.sort(group.members, function(a, b)
                if a.id ~= b.id then return a.id < b.id end
                return a.unit < b.unit
            end)
        end
    end
    for name in pairs(packCursor) do
        if not packs[name] then packCursor[name] = nil end
    end
    local maxSlot, filled = 0, 0
    for i = 1, maxRows do
        if roster[i] then
            maxSlot = i
            filled = filled + 1
        end
    end
    local spares = spareNames(counts, math.min(settings.spareSlots or defaultSpares, maxRows - filled), now)
    local nextSpare = 1
    for i, row in ipairs(buttons) do
        local c = i <= maxRows and roster[i] or nil
        local spare
        if not c and i > maxSlot and i <= maxRows and spares[nextSpare] then
            spare = spares[nextSpare]
            nextSpare = nextSpare + 1
        end
        local slot = (c or spare) and i or nil
        row.slot = slot
        local action, cue = "", "Track only"
        row.combatRef, row.combatName, row.combatContact, row.spareName = nil, nil, nil, nil
        row.pack = (c and not c.expiresAt and c.mobName) and packs[c.mobName] or nil
        if spare then
            row.combatName, row.spareName = spare, spare
            action = (recentPlayer[spare] and "/target " or "/targetexact ") .. spare
            cue = "Ready if it shows"
        elseif c and c.expiresAt then
            if c.name then
                row.combatName = c.name
                action = "/target " .. c.name
                cue = "Holding slot"
            end
        elseif row.pack then
            row.combatContact, row.combatName = tracked[c.plate], c.mobName
            action = "/targetenemy [mod:shift]\n/targetexact [nomod:shift] " .. c.mobName
            cue = "Click · Tab front"
            for _, member in ipairs(row.pack.members) do
                if member.ref then cue = "Cycle pack"; break end
            end
        elseif c then
            local unit = c.plate or c.unit
            local player = addon.IsKnownPlayer(unit)
            row.combatContact = tracked[c.plate]
            row.combatRef = match(stable, unit)
            if not row.combatRef and not (c.name and (player or counts[c.name] == 1)) then
                row.combatRef = match(volatileRefs(), unit)
            end
            if row.combatRef then
                action, cue = "/target [@" .. row.combatRef .. ",harm,nodead]", "Direct target"
            elseif c.name then
                row.combatName = c.name
                action = (player and "/target " or "/targetexact ") .. c.name
                cue = c.duplicateName and "Shared name · any copy" or (player and "Target player" or "Target by name")
            end
        end
        row.binding, row.bindingCue = action, cue
        -- A press released off the row never reaches PostClick, so a hold
        -- counts only while the left button is still down.
        if row.held and IsMouseButtonDown and not IsMouseButtonDown("LeftButton") then row.held = nil end
        if not row.held and row:GetAttribute("macrotext1") ~= action then row:SetAttribute("macrotext1", action) end
        addon.SetTargetClickable(row, true)
        if spare then
            addon.SetSpareSlot(row)
        else
            addon.SetTargetSlot(row, slot ~= nil)
        end
    end
end

-- Enemy Healer Hotkeys (H1 / H2): match-scoped slots assigned on first
-- sighting from BG scoreboard healers intersected with enemy recentSeen.
local healSlots = { nil, nil }
local boundHealNames = { nil, nil }
local healCastAt, hSeenAt = {}, {}
local g7ProbedNames = {}
local healClickSeq, pendingHealClick = 0, nil

function addon.NoteHealPreClick(btn, down)
    if not btn or not btn.healerName or btn.healerName == "" then return end
    local useDown = GetCVarBool and GetCVarBool("ActionButtonUseKeyDown") or false
    if (down == true) ~= useDown then return end
    if plainName("target") == btn.healerName then return end
    healClickSeq = healClickSeq + 1
    pendingHealClick = {
        seq = healClickSeq,
        at = GetTime(),
        mode = InCombatLockdown() and "combat" or "ooc",
    }
end

function addon.NoteHealPostClick(btn, down)
    if not pendingHealClick then return end
    local useDown = GetCVarBool and GetCVarBool("ActionButtonUseKeyDown") or false
    if (down == true) ~= useDown then return end
    local p = pendingHealClick
    if C_Timer and C_Timer.After then
        C_Timer.After(0.5, function()
            if pendingHealClick and pendingHealClick.seq == p.seq then
                pendingHealClick = nil
                if addon.GateProbeSet then
                    addon.GateProbeSet("G8_hslot_target", "miss:" .. p.mode)
                end
            end
        end)
    end
end

function addon.ResetHealSlots()
    healSlots[1], healSlots[2] = nil, nil
    local buttons = addon.GetHealButtons()
    if buttons and not InCombatLockdown() then
        boundHealNames[1], boundHealNames[2] = nil, nil
        healCastAt, hSeenAt = {}, {}
        for i = 1, 2 do
            local b = buttons[i]
            if b then
                b.healerName = nil
                b.label:SetText("H" .. i)
                b.label:SetTextColor(1, 1, 1)
                if b:GetAttribute("macrotext1") ~= "" then b:SetAttribute("macrotext1", "") end
                b:Hide()
            end
        end
    end
end

function addon.BoundHealerSlot(name)
    if not name then return nil end
    if boundHealNames[1] == name then return 1 end
    if boundHealNames[2] == name then return 2 end
    return nil
end

local function syncTankAction()
    local tb = addon.GetTankButton and addon.GetTankButton()
    if not tb or InCombatLockdown() then return end
    if addon.InPvpInstance() then
        if tb:GetAttribute("macrotext1") ~= "" then tb:SetAttribute("macrotext1", "") end
        tb:Hide()
        return
    end
    local inGroup = type(IsInGroup) == "function" and IsInGroup()
    if not inGroup then
        if tb:GetAttribute("macrotext1") ~= "" then tb:SetAttribute("macrotext1", "") end
        tb:Hide()
        return
    end
    local okMyRole, myRole = pcall(UnitGroupRolesAssigned, "player")
    if okMyRole and not issecretvalue(myRole) and myRole == "TANK" then
        if tb:GetAttribute("macrotext1") ~= "" then tb:SetAttribute("macrotext1", "") end
        tb:Hide()
        return
    end
    local inRaid = type(IsInRaid) == "function" and IsInRaid()
    local prefix = inRaid and "raid" or "party"
    local count = inRaid and (GetNumGroupMembers and GetNumGroupMembers() or 0) or 4
    if count > 40 then count = 40 end
    local tankUnit, fallbackUnit
    for i = 1, count do
        local u = prefix .. i
        local okEx, ex = pcall(UnitExists, u)
        if okEx and not issecretvalue(ex) and ex == true then
            local okMe, isMe = pcall(UnitIsUnit, u, "player")
            if not (okMe and not issecretvalue(isMe) and isMe == true) then
                if not fallbackUnit and not inRaid then fallbackUnit = u end
                local okR, r = pcall(UnitGroupRolesAssigned, u)
                if okR and not issecretvalue(r) and r == "TANK" then
                    tankUnit = u
                    break
                end
            end
        end
    end
    local chosen = tankUnit or fallbackUnit
    if chosen then
        local action = "/target [@" .. chosen .. "target,harm,nodead]"
        if tb:GetAttribute("macrotext1") ~= action then tb:SetAttribute("macrotext1", action) end
        tb.label:SetText(tankUnit and "Tank target" or "Assist")
        tb:Show()
    else
        if tb:GetAttribute("macrotext1") ~= "" then tb:SetAttribute("macrotext1", "") end
        tb:Hide()
    end
end

function addon.SyncActions()
    syncTankAction()
    local buttons = addon.GetHealButtons()
    if not buttons then return end
    if not addon.InPvpInstance() then
        if healSlots[1] or healSlots[2] or boundHealNames[1] or boundHealNames[2] then
            addon.ResetHealSlots()
        end
        return
    end
    -- Release a slot only when that healer has left the scoreboard.
    for i = 1, 2 do
        if healSlots[i] and not addon.OnScoreboardName(healSlots[i]) then
            healSlots[i] = nil
        end
    end
    local now = GetTime()
    local skipScan = InCombatLockdown() and healSlots[1] and healSlots[2]
    if not skipScan then
        local candidates = {}
        for name, seenAt in pairs(recentSeen) do
            if now - seenAt <= 600 and recentPlayer[name] and addon.IsHealerName(name) then
                if name ~= healSlots[1] and name ~= healSlots[2] then
                    local pk = addon.EnemyHealerPeak and addon.EnemyHealerPeak(name) or 0
                    candidates[#candidates + 1] = { name = name, at = seenAt, peak = pk }
                end
            end
        end
        table.sort(candidates, function(a, b)
            if a.at ~= b.at then return a.at < b.at end
            return a.name < b.name
        end)
        local remaining = {}
        for _, c in ipairs(candidates) do
            if not healSlots[1] then
                healSlots[1] = c.name
            elseif not healSlots[2] then
                healSlots[2] = c.name
            else
                remaining[#remaining + 1] = c
            end
        end
        if not InCombatLockdown() and #remaining > 0 and addon.EnemyHealerPeak then
            table.sort(remaining, function(a, b)
                if a.peak ~= b.peak then return a.peak > b.peak end
                return a.at < b.at
            end)
            for _, cand in ipairs(remaining) do
                if cand.peak < 8 then break end
                local candBoard = addon.IsBoardHealerName(cand.name)
                local weakIdx, incPeak
                for slotIdx = 1, 2 do
                    local inc = healSlots[slotIdx]
                    local evictable = (not addon.IsBoardHealerName(inc)) or candBoard
                    if evictable then
                        local pk = addon.EnemyHealerPeak(inc)
                        if not weakIdx or pk < incPeak then
                            weakIdx, incPeak = slotIdx, pk
                        end
                    end
                end
                if weakIdx and incPeak < 0.5 * cand.peak then
                    healSlots[weakIdx] = cand.name
                    if addon.NoteHealDisplaced then addon.NoteHealDisplaced() end
                end
            end
        end
    end
    local combat = InCombatLockdown()
    for i = 1, 2 do
        local b = buttons[i]
        if b then
            local targetName = healSlots[i]
            if not combat then
                local action = targetName and ("/target " .. targetName) or ""
                if b:GetAttribute("macrotext1") ~= action then
                    b:SetAttribute("macrotext1", action)
                end
                boundHealNames[i] = targetName
                b.healerName = targetName
                if targetName then
                    local short = targetName:match("^%S+") or targetName
                    b.label:SetText(("H%d %s"):format(i, short))
                    b:Show()
                else
                    b.label:SetText("H" .. i)
                    b:Hide()
                end
            elseif boundHealNames[i] then
                local short = boundHealNames[i]:match("^%S+") or boundHealNames[i]
                b.label:SetText(("H%d %s"):format(i, short))
            end
            local n
            if combat then n = boundHealNames[i] else n = targetName end
            if n then
                if healCastAt[n] and (now - healCastAt[n]) < 1.5 then
                    b.label:SetTextColor(0.35, 1.0, 0.45)
                elseif hSeenAt[n] and (now - hSeenAt[n]) < 2.0 then
                    b.label:SetTextColor(1.0, 1.0, 1.0)
                else
                    b.label:SetTextColor(0.55, 0.58, 0.60)
                end
            else
                b.label:SetTextColor(1.0, 1.0, 1.0)
            end
        end
    end
end

-- Is this cast aimed at you? Only a readable true counts. Each kind of answer
-- (true, false, hidden, refused, unavailable) is noted once in the probe log.
local castOutcomes = {}
local function castAtPlayer(unit)
    local outcome, result, raw, hasRaw = "unavailable", nil, nil, false
    if type(PlayerIsSpellTarget) == "function" then
        local ok, value = pcall(PlayerIsSpellTarget, unit)
        if not ok then
            outcome = "refused"
        elseif issecretvalue(value) then
            outcome = "hidden"
            raw, hasRaw = value, true
        else
            result = value == true
            outcome = tostring(result)
        end
    end
    if not castOutcomes[outcome] then
        castOutcomes[outcome] = true
        addon.Probe(("cast target check: %s (combat=%s)"):format(outcome, tostring(InCombatLockdown())))
    end
    return result, raw, hasRaw
end

-- Which cast is this? The cast ID, else its start time, else the count of
-- cast-start events for the unit, else how often a cast has appeared on the
-- row's contact. A new key means a new cast, so "on you" is spoken once each.
local notIntProbed, bgCastProbed = {}, {}
local lastCastCallAt = {}

-- "Cast on you" on a cast bar. The radar rows draw it as a red YOU block at
-- the bar's end; the strips above the title keep their red "→ YOU" text.
local function setCastYou(row, mode, raw)
    local fill = row.castYouFill
    if mode == "on" then
        row.castYou:SetText(fill and "YOU" or "→ YOU")
        row.castYou:SetWidth(fill and 36 or 48)
        row.castYou:SetAlpha(1)
        row.castYou:Show()
        if fill then fill:SetWidth(36); fill:SetAlpha(1); fill:Show() end
        return fill and 36 or 50
    elseif mode == "secret" and addon.PaintIf(row.castYou, raw, 1, 0) then
        row.castYou:SetText("!!")
        row.castYou:SetWidth(20)
        row.castYou:Show()
        if fill then
            fill:SetWidth(20)
            if addon.PaintIf(fill, raw, 1, 0) then fill:Show() else fill:Hide() end
        end
        return 22
    end
    row.castYou:SetText(fill and "YOU" or "→ YOU")
    row.castYou:SetWidth(fill and 36 or 48)
    row.castYou:SetAlpha(1)
    row.castYou:Hide()
    if fill then fill:SetAlpha(1); fill:Hide() end
    return 0
end

-- The cast bar's color by kind; kept so a repaint of the row restores it.
-- A flat color a little see-through (the shade over it gives it depth):
-- the bar's timer keeps its own hold on the fill's colors.
function look.paintCast(bar, c)
    bar:SetStatusBarColor(c[1], c[2], c[3], 0.72)
end
local function castColor(row, r, g, b)
    row.castColor = row.castColor or {}
    row.castColor[1], row.castColor[2], row.castColor[3] = r, g, b
    look.paintCast(row.cast, row.castColor)
end

local function updateCast(row, unit, callKey, allowSpeech)
    row.kickReady, row.kickNotIntSecret, row.kickNotIntRaw = false, false, nil
    row.castYouOn, row.castYouSecret, row.castYouRaw = false, false, nil
    row.castKind, row.castShielded = nil, false
    local duration = UnitCastingDuration(unit)
    local direction = Enum.StatusBarTimerDirection.ElapsedTime
    local label, startMs, notInt, spellId
    if exists(duration) then
        local c1, _, _, c4, _, _, _, c8, c9 = UnitCastingInfo(unit)
        label, startMs, notInt, spellId = c1, c4, c8, c9
    else
        duration = UnitChannelDuration(unit)
        direction = Enum.StatusBarTimerDirection.RemainingTime
        local c1, _, _, c4, _, _, c7, c8 = UnitChannelInfo(unit)
        label, startMs, notInt, spellId = c1, c4, c7, c8
    end
    if not exists(duration) then
        row.cast:Hide()
        setCastYou(row, nil)
        if row.kick then
            row.kick:SetAlpha(1)
            row.kick:Hide()
        end
        return
    end

    -- G1a/b/c/d (F9/F12): union signature set on enemy PLAYER casts (BG + OW).
    if addon.GateProbeSet and addon.IsKnownPlayer(unit) then
        local gKey = addon.InPvpInstance() and "G1ab_bg_player_cast" or "G1c_ow_player_cast"
        local nSt = issecretvalue(label) and "secret" or type(label)
        local idSt = issecretvalue(spellId) and "secret" or type(spellId)
        local sSt = issecretvalue(startMs) and "secret" or type(startMs)
        local sig = ("%s:name=%s id=%s start=%s"):format(
            InCombatLockdown() and "combat" or "ooc", nSt, idSt, sSt)
        addon.GateProbeSet(gKey, sig)
    end
    -- Probe notInterruptible once per outcome so we know what Forever 16001 exposes.
    local notIntKnown, notIntSecret = nil, false
    if issecretvalue(notInt) then
        notIntSecret = true
        if not notIntProbed["hidden"] then
            notIntProbed["hidden"] = true
            addon.Probe(("cast notInterruptible: hidden (combat=%s)"):format(tostring(InCombatLockdown())))
        end
    elseif type(notInt) == "boolean" then
        notIntKnown = notInt
        local k = tostring(notInt)
        if not notIntProbed[k] then
            notIntProbed[k] = true
            addon.Probe(("cast notInterruptible: %s (combat=%s)"):format(k, tostring(InCombatLockdown())))
        end
    end

    local castKind = addon.ClassifyCast and addon.ClassifyCast(spellId, label, row.enemyHealer) or nil
    row.castKind, row.castShielded = castKind, notIntKnown == true
    if notIntKnown == true then
        castColor(row, 0.50, 0.47, 0.43)
    elseif castKind == "cc" then
        castColor(row, 0.88, 0.32, 0.25)
    elseif castKind == "heal" then
        castColor(row, 0.42, 0.76, 0.46)
    elseif castKind == "lethal" then
        castColor(row, 0.96, 0.54, 0.22)
    else
        castColor(row, 0.91, 0.79, 0.48)
    end

    row.cast:SetTimerDuration(duration, Enum.StatusBarInterpolation.Immediate, direction)
    if exists(label) then
        row.castText:SetText(label)
    else
        row.castText:SetText("Cast in progress")
    end
    local onYou, castRaw, hasCastRaw = castAtPlayer(unit)
    local castYouWidth = 0
    if onYou == true then
        row.castYouOn = true
        castYouWidth = setCastYou(row, "on")
    elseif hasCastRaw then
        castYouWidth = setCastYou(row, "secret", castRaw)
        if castYouWidth > 0 then row.castYouSecret, row.castYouRaw = true, castRaw end
    else
        setCastYou(row, nil)
    end

    local kickChipShown = false
    if row.kick then
        row.kick:SetAlpha(1)
        if (notIntKnown == false or notIntSecret) and addon.Get("kickChip") and addon.InterruptInRange(unit) == true then
            local state, cdDur = addon.InterruptReady()
            if state == "ready" or (state == "strip" and exists(cdDur)) then
                -- Only public confirmation can drive speech or simulated effects.
                -- A native conditional badge may still paint a protected boolean.
                row.kickReady = state == "ready" and notIntKnown == false
                row.kickNotIntSecret = notIntSecret and state == "ready"
                row.kick.label:SetText(state == "ready" and "KICK" or "CD?")
                kickChipShown = notIntKnown == false
                row.kick:ClearAllPoints()
                row.kick:SetPoint("RIGHT", row.cast, "RIGHT", castYouWidth > 0 and -(castYouWidth + 2) or -3, 0)
                if notIntSecret then
                    row.kickNotIntRaw = notInt
                    kickChipShown = addon.PaintIf(row.kick, notInt, 0, 1) == true
                end
                if state == "strip" and exists(cdDur) then
                    local ok = pcall(row.kickBar.SetTimerDuration, row.kickBar, cdDur,
                        Enum.StatusBarInterpolation.Immediate, Enum.StatusBarTimerDirection.RemainingTime)
                    row.kickBar:SetShown(ok)
                    if not ok then kickChipShown = false end
                else
                    row.kickBar:Hide()
                end
            end
        end
        row.kick:SetShown(kickChipShown)
    end
    -- Priority #1 speech callout for enemy player casts (stable contact key; skips duplicate offList/focusStrip calls).
    if allowSpeech ~= false and addon.IsKnownPlayer(unit) and notIntKnown ~= true then
        local targetOnYou = (onYou == true)
        -- Selection and spell destination are independent.
        if castKind or targetOnYou then
            local uKey = callKey or (not issecretvalue(unit) and unit) or "cast"
            local now = GetTime()
            if not lastCastCallAt[uKey] or now - lastCastCallAt[uKey] >= 6 then
                local cls = addon.ClassLabel and addon.ClassLabel(unit)
                local phrase
                if castKind == "cc" then
                    phrase = targetOnYou and "CC on you" or "Enemy CC"
                elseif castKind == "heal" then
                    phrase = row.kickReady and "Kick heal" or "Enemy heal"
                elseif castKind == "lethal" then
                    phrase = targetOnYou and "Big cast on you" or "Big cast"
                elseif targetOnYou then
                    phrase = row.kickReady and ("Kick " .. (cls or "cast")) or ((cls or "Enemy") .. " casting")
                end
                if phrase then
                    lastCastCallAt[uKey] = now
                    addon.VoiceEvent(phrase, 3.35)
                end
            end
        end
    end
    if row.castYouFill then
        -- A radar row: the bar's width follows the tags beside it.
        row.castYouWidth, row.kickWidth = castYouWidth, kickChipShown and 42 or 0
        row.castText:SetWidth(math.max(20, row.cast:GetWidth() - 8 - castYouWidth - (kickChipShown and 42 or 0)))
    else
        row.castText:SetWidth(175 - castYouWidth - (kickChipShown and 36 or 0))
    end
    row.cast:Show()
end

-- Power: the unit's current type, values handed straight to the bar like
-- health, so a hidden amount still draws. A recycled row is always repainted
-- or cleared here.
local powerColors = {
    [0] = { 0.25, 0.55, 1.00 },  -- mana
    [1] = { 0.90, 0.20, 0.20 },  -- rage
    [2] = { 1.00, 0.55, 0.25 },  -- focus
    [3] = { 1.00, 0.88, 0.25 },  -- energy
}
local unknownPower = { 0.55, 0.60, 0.65 }

local function clearPower(row)
    row.power:Hide()
    row.power:SetMinMaxValues(0, 1)
    row.power:SetValue(0)
    row.powerType = nil
    row.manaLow = false
end

local function updatePower(row, unit)
    row.manaLow = false
    local okType, powerType = pcall(UnitPowerType, unit)
    if not okType then return clearPower(row) end
    local known = not issecretvalue(powerType) and type(powerType) == "number"
    local kind = known and powerType or nil
    local okMax, maxPower = pcall(UnitPowerMax, unit, kind)
    local okPower, power = pcall(UnitPower, unit, kind)
    if not (okMax and okPower and exists(maxPower) and exists(power)) then return clearPower(row) end
    if not issecretvalue(maxPower) and (type(maxPower) ~= "number" or maxPower <= 0) then return clearPower(row) end
    if known and powerType == 0 and not issecretvalue(maxPower) and not issecretvalue(power)
        and type(maxPower) == "number" and type(power) == "number" and maxPower > 0 then
        row.manaLow = (power / maxPower) < 0.15
    end
    local key = known and powerType or "hidden"
    if row.powerType ~= key then
        row.powerType = key
        local c = known and powerColors[powerType] or unknownPower
        row.power:SetStatusBarColor(c[1], c[2], c[3])
    end
    row.power:SetMinMaxValues(0, maxPower)
    row.power:SetValue(power)
    row.power:Show()
end

-- Range trend. A reading is a reliable spell-range band (at least one bound),
-- taken at most every 0.2 seconds. A new band counts once it is read twice in
-- a row, and shows an arrow only if it lies wholly nearer or wholly farther
-- than the band before it. The arrow describes the gap, which either of you
-- can change. History lives on the contact and goes when the contact does.
local trendHold, trendFade, trendSpacing = 2.5, 1, 0.2

local function sameBand(a, b) return a.lower == b.lower and a.upper == b.upper end

local function crossed(from, to)
    if to.upper and from.lower and to.upper <= from.lower then return "closing" end
    if to.lower and from.upper and to.lower >= from.upper then return "opening" end
end

local function noteRange(rec, lower, upper, now)
    local t = rec.trend
    if not t then
        t = { count = 0 }
        rec.trend = t
    end
    if t.at and now - t.at < trendSpacing then return end
    if t.at and now - t.at > 1 then t.stable, t.direction, t.candidate, t.count = nil, nil, nil, 0 end
    t.at = now
    if not lower and not upper then
        t.candidate, t.count, t.stable, t.direction = nil, 0, nil, nil
        return
    end
    local band = { lower = lower, upper = upper }
    if t.stable and sameBand(t.stable, band) then
        t.candidate, t.count = nil, 0
        return
    end
    if t.candidate and sameBand(t.candidate, band) then
        t.count = t.count + 1
    else
        t.candidate, t.count = band, 1
    end
    if t.count >= 2 then
        local direction = t.stable and crossed(t.stable, band)
        if direction then t.direction, t.since = direction, now end
        t.stable, t.candidate, t.count = band, nil, 0
    end
end

local function updateTrend(row, rec, now)
    local t = rec and rec.trend
    local age = t and t.direction and now - t.since
    if age and age >= trendHold + trendFade then
        t.direction, age = nil, nil
    end
    if not age then
        row.trend:Hide()
        row.trendDirection = nil
        return
    end
    if row.trendDirection ~= t.direction then
        row.trendDirection = t.direction
        if t.direction == "closing" then
            row.trend:SetTexCoord(0, 1, 0, 1)
            row.trend:SetVertexColor(1, 0.5, 0.2)
        else
            row.trend:SetTexCoord(0, 1, 1, 0)
            row.trend:SetVertexColor(0.45, 0.85, 1)
        end
    end
    row.trend:SetAlpha(age <= trendHold and 1 or 1 - (age - trendHold) / trendFade)
    row.trend:Show()
end

local function updateGhostRow(row, ghost, now)
    addon.ClearSpellTimers(row)
    addon.ClearLink(row)
    clearPower(row)
    updateTrend(row, nil)
    row.cast:Hide()
    setCastYou(row, nil)
    if row.kick then row.kick:Hide() end
    row.kickReady, row.looseMob, row.priorityTotem, row.youRaw, row.youRawSet, row.onYouHidden = nil, nil, nil, nil, false, nil
    row.enemyHealer, row.healerOom, row.manaLow = ghost.enemyHealer, nil, nil
    setOnYou(row, false, nil, false)
    row.current:Hide()
    row.marker:Hide()
    look.placeLead(row, false)
    row.tagSummary = nil
    row.shownUnit = nil
    row.plateToken = nil
    row.isGhost = true
    row.contactKey = ghost.key
    -- A held slot is faded and, in the grid, hollow (ghostFill below): a
    -- live enemy's cell is filled, so the two never look alike.
    row:SetAlpha(0.46)
    row.name:SetText(ghost.name)
    local left = math.max(1, math.ceil(ghost.expiresAt - now))
    row.range:SetText(("%s · %ds"):format(ghost.vanished and "Vanished" or "Out of range", left))
    noir.Set(row.range, "SetTextColor", noir.color.range)
    row.identity:SetText(ghost.identity or "Enemy player")
    row.info:SetText("")
    row.hpText:SetText("")
    row.onName, row.behind, row.allyNames, row.clickNote = nil, false, nil, nil
    row.ghostNote = ghost.vanished and "Vanished: maybe stealthed" or "Out of range: holding its slot"
    paintOn(row, nil, nil)
    tagList[1], tagList[2], tagList[3] = { text = ghost.vanished and "STEALTHED?" or "HOLDING" }, nil, nil
    row.tagWidth = setTags(row, tagList, 1)
    tagList[1] = nil
    restyleRow(row)
    row.key:SetText(ghost.label or "+")
    local c = ghost.color
    if c then
        if not pcall(row.armorEdge.SetColorTexture, row.armorEdge, c.r, c.g, c.b, 0.85) then
            row.armorEdge:SetColorTexture(0.55, 0.60, 0.62, 0.85)
        end
        row.name:SetTextColor(0.85, 0.87, 0.88)
        if not pcall(row.key.SetTextColor, row.key, c.r, c.g, c.b) then
            row.key:SetTextColor(0.85, 0.85, 0.85)
        end
    else
        row.armorEdge:SetColorTexture(0.55, 0.60, 0.62, 0.85)
        row.name:SetTextColor(0.85, 0.85, 0.85)
        row.key:SetTextColor(0.85, 0.85, 0.85)
    end
    row.health:SetStatusBarColor(0.55, 0.60, 0.62, geo.grid and look.ghostFill or 0.7)
    row.health:SetMinMaxValues(0, 1)
    row.health:SetValue(ghost.healthFrac or 1)
    row:Show()
end

local function updateRow(row, unit, label, plateToken, range, contactInfo)
    row.isGhost = nil
    row:SetAlpha(1)
    row.shownUnit = unit
    local name = contactInfo.name or UnitName(unit)
    if row.packCount and row.packCount > 1 and type(name) == "string" and not issecretvalue(name) then
        -- A grid cell cuts long names short: the count goes first there.
        if geo.grid then
            row.name:SetText(("%d× %s"):format(row.packCount, name))
        else
            row.name:SetText(("%s  ×%d"):format(name, row.packCount))
        end
    elseif exists(name) then
        row.name:SetText(name)
    else
        row.name:SetText("Enemy")
    end
    -- A grid cell has no room for "Range unknown".
    row.range:SetText((geo.grid and range == "Range unknown") and "?? yd" or range)
    local current = publicTrue(UnitIsUnit(unit, "target"))
    local contrast = (current or range ~= "Range unknown") and 0.95 or 0.65
    row.range:SetTextColor(contrast, contrast, contrast)
    -- Grid: like a raid frame, a cell fades while its enemy is past your
    -- longest spell, unless it's your target or on you.
    if geo.grid and not current and not contactInfo.targetingYou and contactInfo.upper == nil then
        local longest = addon.LongestRange and addon.LongestRange()
        if longest and (contactInfo.lower or 0) >= longest then row:SetAlpha(0.55) end
    end

    local className, classFile
    local player = addon.IsKnownPlayer(unit)
    className, classFile = UnitClass(unit)
    local rank
    if not player then rank = UnitClassification(unit) end
    updateIdentity(row, unit, player, className, rank, classFile)
    -- The info line takes what the range leaves free.
    local okW, rangeWidth = pcall(row.range.GetStringWidth, row.range)
    if not okW or type(rangeWidth) ~= "number" or issecretvalue(rangeWidth) then rangeWidth = 100 end
    row.info:SetWidth(math.max(40, rowWidth - 22 - rangeWidth - 8 - infoLeft))
    local maxHealth = UnitHealthMax(unit)
    local health = UnitHealth(unit)
    if exists(maxHealth) and exists(health) then
        if issecretvalue(maxHealth) or maxHealth > 0 then
            row.health:SetMinMaxValues(0, maxHealth)
            row.health:SetValue(health)
        else
            row.health:SetMinMaxValues(0, 1)
            row.health:SetValue(0)
        end
    else
        row.health:SetMinMaxValues(0, 1)
        row.health:SetValue(0)
    end
    setHpText(row, unit, health, maxHealth)

    row.enemyHealer = player and addon.IsEnemyHealer and addon.IsEnemyHealer(unit) or false
    updatePower(row, unit)
    updateCast(row, unit, contactInfo.key, true)
    updateTrend(row, plateToken and tracked[plateToken], GetTime())
    row.pinned = contactInfo.pinned
    row.targetingYou = contactInfo.targetingYou
    row.targetingPet = contactInfo.targetingPet
    row.enemyTargetLabel = contactInfo.enemyTargetLabel
    row.youRaw = contactInfo.youRaw
    row.youRawSet = contactInfo.youRawSet
    row.looseMob = contactInfo.looseMob
    row.priorityTotem = contactInfo.priorityTotem
    row.isQuest = contactInfo.isQuest == true
    row.isTapped = contactInfo.isTapped == true
    row.current:SetShown(current)
    local contact = tracked[plateToken]
    local selected = current or row.pinned
    -- A button's number is its fixed slot, so a row and its world badge keep
    -- their number while the mob stays. Plain rows (no button) show "+".
    local tag
    if contact then
        tag = contact.label
    elseif row.actionButton then
        tag = ("%02d"):format(row.position)
    elseif plateToken then
        tag = "+"
    else
        tag = unit == "focus" and "F" or (unit == "target" and "T" or "·")
    end
    addon.PaintLink(row, unit, plateToken, classFile, player, selected, tag, current)
    restyleRow(row)
    row.roleLabel = label
    row.clickNote = label
    row.ghostNote = nil
    local pName = player and plainName(unit)
    local mName = (not player) and (not InCombatLockdown()) and plainName(unit) or nil
    row.isNemesis = pName and addon.IsNemesis and addon.IsNemesis(pName) or false
    local killed = pName and addon.GrudgeCount(settings, pName)
    local mobKilled = mName and settings and settings.mobGrudges and settings.mobGrudges[mName] and settings.mobGrudges[mName].count or 0
    row.killedYou = not row.isNemesis and (killed or (mobKilled >= 2 and mobKilled) or nil) or nil
    row.healerOom = row.enemyHealer and row.manaLow == true
    row.allyNames = addon.TeamNames(contact)
    row.alliesOn = addon.TeamFocusCount and addon.TeamFocusCount(contact) or 0
    row.teamFocus = addon.IsTeamFocus(contact)
    -- Emanate (nameplate rain): pass this row's signals. Does nothing when it's off.
    if plateToken and addon.Emanate and addon.Emanate.NoteRow then
        local onHealer = not row.targetingYou and targetOf(row, tracked[plateToken]) == "healer"
        addon.Emanate.NoteRow(plateToken, row.cast:IsShown(), row.castKind, row.castShielded, row.castYouOn,
            row.targetingYou, row.targetingPet, row.enemyHealer, row.healerOom, row.isNemesis,
            addon.TeamFocusCount and addon.TeamFocusCount(contact) or 0, row.looseMob, row.isQuest,
            row.kickReady, contact and contact.mobInCombat, contact and contact.isBoss, row.trendDirection,
            contactInfo.lower, contactInfo.upper, row.priorityTotem, onHealer)
    end
    updateDirection(row)
    row:Show()
end

local function updateOffList(c)
    if not c then
        offList:Hide()
        return
    end
    local name = c.name or UnitName(c.unit)
    if exists(name) then offList.name:SetText(name) else offList.name:SetText("Your target") end
    offList.range:SetText(c.range or "")
    local maxHealth, health = UnitHealthMax(c.unit), UnitHealth(c.unit)
    if exists(maxHealth) and exists(health) and (issecretvalue(maxHealth) or maxHealth > 0) then
        offList.health:SetMinMaxValues(0, maxHealth)
        offList.health:SetValue(health)
    else
        offList.health:SetMinMaxValues(0, 1)
        offList.health:SetValue(0)
    end
    offList.enemyHealer = addon.IsKnownPlayer(c.unit) and addon.IsEnemyHealer and addon.IsEnemyHealer(c.unit) or false
    updateCast(offList, c.unit, c.key or "offlist:target", c.plate == nil and c.key ~= nil)
    offList:Show()
end

local function updateFocusStrip()
    if not addon.Get("focusStrip") or not isEnemy("focus") then
        focusStrip:Hide()
        return
    end
    local okSame, same = pcall(UnitIsUnit, "focus", "target")
    if okSame and not issecretvalue(same) and same == true then
        focusStrip:Hide()
        return
    end
    local name = plainName("focus") or UnitName("focus")
    if exists(name) then
        if issecretvalue(name) then
            focusStrip.name:SetText(name)
        else
            focusStrip.name:SetText("FOCUS · " .. name)
        end
    else
        focusStrip.name:SetText("FOCUS")
    end
    focusStrip.range:SetText(addon.UnitRangeLabel("focus"))
    local maxHealth, health = UnitHealthMax("focus"), UnitHealth("focus")
    if exists(maxHealth) and exists(health) and (issecretvalue(maxHealth) or maxHealth > 0) then
        focusStrip.health:SetMinMaxValues(0, maxHealth)
        focusStrip.health:SetValue(health)
    else
        focusStrip.health:SetMinMaxValues(0, 1)
        focusStrip.health:SetValue(0)
    end
    focusStrip.enemyHealer = addon.IsKnownPlayer("focus") and addon.IsEnemyHealer and addon.IsEnemyHealer("focus") or false
    updateCast(focusStrip, "focus", "focusStrip", false)
    focusStrip:Show()
end

local function assignTag(contact)
    for _ = 1, maxTags do
        local tag = nextTag
        nextTag = nextTag % maxTags + 1
        if not usedTags[tag] then
            usedTags[tag] = true
            contact.id, contact.label = tag, ("%02d"):format(tag)
            return
        end
    end
end

local function addNameplate(unit)
    if issecretvalue(unit) or type(unit) ~= "string" or not unit:match("^nameplate%d+$") or tracked[unit] then
        return
    end
    local contact = {token = unit, targetToken = unit .. "target", label = "+", plateGuid = identity(unit)}
    assignTag(contact)
    tracked[unit] = contact
    nearby[#nearby + 1] = unit
end

local function removeNameplate(unit, silent)
    if issecretvalue(unit) or not unit then return end
    -- The plate frame may be reused for another unit at once: drop its arrow.
    addon.UnmarkPlate(unit)
    if not tracked[unit] then
        return
    end
    -- A living enemy player close by whose plate dropped has likely stealthed.
    local rec = tracked[unit]
    local livingPlayer = settings and rec.player and rec.name and not rec.dead and not publicTrue(UnitIsDeadOrGhost(unit))
    local vanished = false
    if not silent and livingPlayer and rec.upper and rec.upper <= addon.Get("vanishRange") then
        vanished = true
        addon.AlarmVanished(settings, rec.name, rec.upper, rec.onYouAt ~= nil and GetTime() - rec.onYouAt <= 5)
    end
    local function isActiveTargetOrFocus(plateUnit, recGuid)
        for _, ref in ipairs({"target", "focus"}) do
            local okEx, ex = pcall(UnitExists, ref)
            if not okEx or issecretvalue(ex) then
                return true -- fail closed on secret UnitExists
            elseif ex then
                local okSame, same = pcall(UnitIsUnit, plateUnit, ref)
                if okSame and not issecretvalue(same) then
                    if same then return true end
                else
                    local refGuid = identity(ref)
                    if recGuid and refGuid then
                        if recGuid == refGuid then return true end
                    else
                        return true -- fail closed on ambiguous/secret comparison to avoid duplicates
                    end
                end
            end
        end
        return false
    end
    local livingEnemy = settings and rec.name and not rec.dead and not publicTrue(UnitIsDeadOrGhost(unit))
    local heldTag = false
    local holdSec = tonumber(addon.Get("playerHold")) or 0
    if not silent and livingEnemy and holdSec > 0 and not isActiveTargetOrFocus(unit, rec.guid) then
        local lastRow
        for _, r in ipairs(rows) do
            if r:IsShown() and r.plateToken == unit then
                lastRow = r
                break
            end
        end
        if lastRow then
            local holdKey = rec.player and rec.name or (rec.guid or (rec.name .. "#" .. tostring(rec.id or 0)))
            local prev = heldPlayers[holdKey]
            if prev and prev.id and prev.id ~= rec.id then usedTags[prev.id] = nil end
            local hFrac = 1
            local okMin, _, hMax = pcall(lastRow.health.GetMinMaxValues, lastRow.health)
            local okVal, hVal = pcall(lastRow.health.GetValue, lastRow.health)
            if okMin and okVal and not issecretvalue(hMax) and not issecretvalue(hVal)
                and type(hMax) == "number" and type(hVal) == "number" and hMax > 0 then
                hFrac = math.max(0, math.min(1, hVal / hMax))
            end
            heldPlayers[holdKey] = {
                name = rec.name,
                guid = rec.guid,
                isPlayer = rec.player == true,
                id = rec.id,
                label = rec.label,
                packSlot = rec.packSlot,
                packMobName = rec.packMobName,
                position = lastRow.position,
                color = lastRow.color,
                identity = (function()
                    local okId, txt = pcall(lastRow.identity.GetText, lastRow.identity)
                    if okId and not issecretvalue(txt) and type(txt) == "string" and txt ~= "" then return txt end
                    return rec.player and "Enemy player" or "Enemy"
                end)(),
                healthFrac = hFrac,
                vanished = vanished,
                expiresAt = GetTime() + holdSec,
                key = "ghost:" .. holdKey,
                enemyHealer = lastRow.enemyHealer,
            }
            heldTag = rec.id ~= nil
        end
    end
    if rec.id and not heldTag then usedTags[rec.id] = nil end
    lastCastCallAt[rec] = nil
    tracked[unit] = nil
    if lockedPlate == unit then
        addon.LostPin()
        lockedPlate, lockedPosition = nil, nil
    end
    for index, token in ipairs(nearby) do
        if token == unit then
            table.remove(nearby, index)
            break
        end
    end
    -- A contact kept after the two-digit pool filled gets the next free tag.
    if rec.id and #nearby >= maxTags then
        for _, token in ipairs(nearby) do
            if not tracked[token].id then
                assignTag(tracked[token])
                break
            end
        end
    end
end

-- Events remain the fast path. Reloads and zone transitions can leave existing
-- plate tokens without an add event or an accessible nameplate frame.
local plateTokens = {}
for i = 1, 40 do plateTokens[i] = "nameplate" .. i end
local function reconcileNameplates()
    for _, unit in ipairs(plateTokens) do
        local present = UnitExists(unit)
        if not issecretvalue(present) then
            if present then
                if not tracked[unit] then addNameplate(unit) end
            elseif tracked[unit] then
                removeNameplate(unit, true)
            end
        end
    end
end

local function seedNameplates()
    reconcileNameplates()
    for _, plate in ipairs(C_NamePlate.GetNamePlates()) do
        local unit = not plate:IsForbidden() and plate.GetUnit and plate:GetUnit()
        if issecretvalue(unit) or unit then
            addNameplate(unit)
        elseif not plate:IsForbidden() then
            addNameplate(plate.unitToken)
        end
    end
end

local prioritySummons = {
    ["psyfiend"] = true,
    ["war banner"] = true,
    ["demonic tyrant"] = true,
    ["summon gargoyle"] = true,
    ["darkglare"] = true,
    ["observer"] = true,
    ["fel obelisk"] = true,
    ["grounding totem"] = true,
    ["tremor totem"] = true,
    ["healing tide totem"] = true,
    ["spirit link totem"] = true,
    ["counterstrike totem"] = true,
    ["static field totem"] = true,
    ["earthen wall totem"] = true,
}

local function classifyUnit(unit)
    if addon.IsKnownPlayer(unit) then
        return true, false, false, 1
    end
    local okType, ctype = pcall(UnitCreatureType, unit)
    if okType and not issecretvalue(ctype) and ctype == "Totem" then
        return false, true, false, 2
    end
    local name = plainName(unit)
    if name and prioritySummons[name:lower()] then
        return false, true, false, 2
    end
    local okCtrl, ctrl = pcall(UnitPlayerControlled, unit)
    local isPet = okCtrl and not issecretvalue(ctrl) and ctrl == true
    if not isPet and type(UnitIsOtherPlayersPet) == "function" then
        local okOther, other = pcall(UnitIsOtherPlayersPet, unit)
        if okOther and not issecretvalue(other) and other == true then isPet = true end
    end
    if isPet then
        return false, false, true, 4
    end
    return false, false, false, 3
end

local function isPriorityTotem(unit)
    local _, totem = classifyUnit(unit)
    return totem
end

local function addContact(roster, unit, role, plateToken)
    local who = plateToken or unit
    local range, lower, upper = addon.UnitRangeLabel(who)
    local contact = tracked[plateToken]
    if contact then noteRange(contact, lower, upper, GetTime()) end
    local isPlayer, priorityTotem, isMinorPet, tier = classifyUnit(who)
    roster[#roster+1] = {
        unit = unit, role = role, plate = plateToken, range = range,
        band = upper and 1 or (lower and 2 or 3),
        distance = upper or lower or 0, lower = lower or 0, upper = upper,
        id = contact and (contact.id or maxTags + 1) or (unit == "target" and -2 or -1),
        pinned = plateToken ~= nil and lockedPlate == plateToken,
        targetToken = contact and contact.targetToken or (unit .. "target"),
        key = contact or unit,
        isPlayer = isPlayer, priorityTotem = priorityTotem, isMinorPet = isMinorPet, tier = tier,
    }
end

local function protected(c) return c.pinned or c.priority or c.role == "Target" end

local function placePinned(roster)
    if not lockedPosition then return end
    for index, contact in ipairs(roster) do
        if contact.pinned then
            local position = math.min(lockedPosition, maxRows, #roster)
            if position == index then return end
            table.remove(roster, index)
            if index > maxRows then
                local victim
                for slot = maxRows, 1, -1 do
                    local other = roster[slot]
                    if not victim and other.role ~= "Target" then victim = slot end
                    if not protected(other) then
                        victim = slot
                        break
                    end
                end
                table.insert(roster, maxRows, table.remove(roster, victim))
            end
            table.insert(roster, position, contact)
            return
        end
    end
end

-- A full list sorted by range alone lets a crowd of near mobs hide an enemy
-- player or an attacker. Each one beyond the last row takes the place of the
-- farthest contact that is neither (nor your target).
local function keepPriority(roster)
    if #roster <= maxRows then return end
    local promoted = {}
    for i = maxRows + 1, #roster do
        if (roster[i].priorityScore or 0) > 0 then
            roster[i]._kpIdx = i
            promoted[#promoted + 1] = roster[i]
        end
    end
    if #promoted == 0 then return end
    table.sort(promoted, function(a, b)
        local sa, sb = a.priorityScore or 0, b.priorityScore or 0
        if sa ~= sb then return sa > sb end
        return (a._kpIdx or 0) < (b._kpIdx or 0)
    end)
    local bumped = {}
    for _, cand in ipairs(promoted) do
        local cScore = cand.priorityScore or 0
        for i = maxRows, 1, -1 do
            local cur = roster[i]
            if not bumped[cur] and cur.role ~= "Target" and not cur.pinned and (cur.priorityScore or 0) < cScore then
                bumped[#bumped + 1], bumped[cur] = cur, true
                break
            end
        end
    end
    local kept, moved, out = {}, {}, {}
    for i = 1, maxRows do
        if not bumped[roster[i]] then kept[#kept + 1] = roster[i] end
    end
    for i, c in ipairs(promoted) do
        if i <= #bumped then moved[c] = true; kept[#kept + 1] = c end
    end
    for i = #bumped, 1, -1 do out[#out + 1] = bumped[i] end
    for i = maxRows + 1, #roster do
        if not moved[roster[i]] then out[#out + 1] = roster[i] end
    end
    for i = 1, #roster do roster[i] = kept[i] or out[i - #kept] end
    if #bumped > 0 then addon.ProbeOnce("crowded list", "kept enemy players or attackers in view") end
end

local function nearer(a, b)
    if (a.tier or 3) ~= (b.tier or 3) then return (a.tier or 3) < (b.tier or 3) end
    if a.band ~= b.band then return a.band < b.band end
    if a.distance ~= b.distance then return a.distance < b.distance end
    if a.lower ~= b.lower then return a.lower < b.lower end
    if a.id ~= b.id then return a.id < b.id end
    return a.unit < b.unit
end

-- Prefer direct references, then the original plate, then a name match.
local combatMatches = {
    function(button, contact)
        return button.combatRef and publicTrue(UnitIsUnit(button.combatRef, contact.plate or contact.unit))
    end,
    function(button, contact)
        return not button.combatRef and button.combatContact == contact.key
            and (not button.combatName or button.combatName == contact.name)
    end,
    function(button, contact)
        return button.combatName and button.combatName == contact.name
    end,
}

local function combatRows(roster, prepared, clickableSlots)
    local displayed, assigned, bindings, byKey = {}, {}, {}, {}
    local function place(position, contact)
        displayed[position], assigned[contact] = contact, true
    end
    for _, contact in ipairs(roster) do byKey[contact.key] = contact end
    -- Pass 1: match prepared clickable buttons first so returning players reclaim their click slots.
    for _, matches in ipairs(combatMatches) do
        for position = 1, maxRows do
            local button = prepared[position]
            if button and not bindings[position] and not displayed[position] then
                for _, candidate in ipairs(roster) do
                    if not assigned[candidate] and matches(button, candidate) then
                        place(position, candidate)
                        bindings[position] = button
                        break
                    end
                end
            end
        end
    end
    -- Pass 2: keep already-displayed unbound rows in their existing positions.
    for position, row in ipairs(rows) do
        if position <= maxRows and not displayed[position] then
            local contact = byKey[row.contactKey]
            if contact and not assigned[contact] then place(position, contact) end
        end
    end

    -- Keep unused prepared buttons available while open slots remain.
    local open, reserved = {}, {}
    for position = 1, maxRows do
        if not displayed[position] then
            local slots = clickableSlots[position] and reserved or open
            slots[#slots + 1] = position
        end
    end
    for _, position in ipairs(reserved) do open[#open + 1] = position end
    -- Your own target takes the first open row.
    for _, contact in ipairs(roster) do
        if contact.role == "Target" then
            if not assigned[contact] and open[1] then place(table.remove(open, 1), contact) end
            break
        end
    end
    local nextSlot = 1
    for _, contact in ipairs(roster) do
        if not assigned[contact] then
            local position = open[nextSlot]
            if not position then break end
            place(position, contact)
            nextSlot = nextSlot + 1
        end
    end
    -- Every row held: an enemy player or an attacker still gets one, taking
    -- the lowest row whose contact is neither (nor your target). That row
    -- tracks only, and it keeps blocking the frozen button underneath.
    for _, contact in ipairs(roster) do
        local cScore = contact.priorityScore or 0
        if cScore > 0 and not assigned[contact] then
            for position = maxRows, 1, -1 do
                local held = displayed[position]
                -- Only displace unbound lower-tier rows or non-player mobs (never steal active clickable player buttons).
                if held and held.role ~= "Target" and not held.pinned
                    and (held.priorityScore or 0) < cScore
                    and (bindings[position] == nil or not held.isPlayer) then
                    assigned[held] = nil
                    place(position, contact)
                    bindings[position] = nil
                    addon.ProbeOnce("crowded list", "kept enemy players or attackers in view")
                    break
                end
            end
        end
    end
    return displayed, bindings
end

local function clearRow(row)
    addon.ClearSpellTimers(row)
    addon.ClearLink(row)
    clearPower(row)
    updateTrend(row, nil)
    row.cast:Hide()
    setCastYou(row, nil)
    if row.kick then row.kick:Hide() end
    row.kickReady, row.kickNotIntSecret, row.kickNotIntRaw = false, false, nil
    row.castYouOn, row.castYouSecret, row.castYouRaw = false, false, nil
    row.looseMob, row.priorityTotem, row.targetingPet, row.youRaw, row.youRawSet, row.onYouHidden = nil, nil, nil, nil, false, nil
    row.enemyHealer, row.healerOom, row.manaLow, row.isNemesis = nil, nil, nil, nil
    setOnYou(row, false, nil, false)
    -- false, not nil: the next contact painted here always resets click handling.
    row.isGhost = nil
    row:SetAlpha(1)
    row.contactKey, row.actionButton = nil, false
    row:Hide()
end

local prevLooseCount = 0
local function isTankMode()
    local mode = addon.Get("tankLoose")
    if mode == "on" then return true end
    if mode == "off" then return false end
    local ok, role = pcall(UnitGroupRolesAssigned, "player")
    return ok and not issecretvalue(role) and role == "TANK"
end

local function refreshBody()
    refreshPending = false
    -- Do not transfer a pin or range history if the client recycles a token
    -- without delivering a removal. Hidden identifiers stay unread.
    if lockedPlate and tracked[lockedPlate] then
        local token, key = lockedPlate, tracked[lockedPlate]
        local guid = identity(token)
        if guid and key.plateGuid and guid ~= key.plateGuid then
            removeNameplate(token, true)
            addNameplate(token)
            if addon.Emanate then addon.Emanate.RebindPlate(token) end
        elseif guid then
            key.plateGuid = guid
        end
    end
    local roster = {}
    local inPvp = addon.InPvpInstance()
    local function listedUnit(unit)
        if not settings.playersOnly then return true end
        return addon.IsKnownPlayer(unit) or (inPvp and isPriorityTotem(unit))
    end
    local target = isEnemy("target") and listedUnit("target")
    local focus = isEnemy("focus") and listedUnit("focus")
    local targetGuid = target and identity("target") or nil
    local focusGuid = focus and identity("focus") or nil
    local targetPlate, focusPlate
    -- Match by readable GUID first so secret UnitIsUnit never hides Target/Focus.
    local targetUnsure, focusUnsure = false, false
    for _, unit in ipairs(nearby) do
        local uGuid = (targetGuid or focusGuid) and identity(unit) or nil
        if target and not targetPlate then
            if targetGuid and uGuid and targetGuid == uGuid then
                targetPlate = unit
            else
                local okSame, same = pcall(UnitIsUnit, unit, "target")
                if not okSame or issecretvalue(same) then targetUnsure = true elseif same then targetPlate = unit end
            end
        end
        if focus and not focusPlate then
            if focusGuid and uGuid and focusGuid == uGuid then
                focusPlate = unit
            else
                local okSame, same = pcall(UnitIsUnit, unit, "focus")
                if not okSame or issecretvalue(same) then focusUnsure = true elseif same then focusPlate = unit end
            end
        end
        if (not target or targetPlate) and (not focus or focusPlate) then break end
    end
    if target and (targetPlate or not targetUnsure) then
        addContact(roster, "target", "Target", targetPlate)
    end
    local focusRow = focus and (focusPlate or not focusUnsure)
    if focusRow and target then
        if targetGuid and focusGuid then
            if targetGuid == focusGuid then focusRow = false end
        elseif not focusPlate then
            local okSame, same = pcall(UnitIsUnit, "focus", "target")
            if not okSame or issecretvalue(same) or same then focusRow = false end
        elseif targetPlate and focusPlate == targetPlate then
            focusRow = false
        end
    end
    if focusRow then
        addContact(roster, "focus", "Focus", focusPlate)
    else
        focusPlate = nil
    end
    for _, unit in ipairs(nearby) do
        if unit ~= targetPlate and unit ~= focusPlate and isEnemy(unit) and listedUnit(unit) then
            addContact(roster, unit, nil, unit)
        end
    end
    local function addReference(unit)
        if unit == "focus" or not isEnemy(unit) or not listedUnit(unit) then return end
        local refGuid = identity(unit)
        local unsureDup = false
        for _, c in ipairs(roster) do
            if refGuid and identity(c.unit) == refGuid then return end
            local okSame, same = pcall(UnitIsUnit, c.unit, unit)
            if okSame and not issecretvalue(same) and same then return end
            if not okSame or issecretvalue(same) then unsureDup = true end
        end
        -- Avoid phantom duplicate rows for arena1..5 when both GUID and UnitIsUnit are secret.
        if unsureDup and not refGuid and #roster > 0 and type(unit) == "string" and unit:match("^arena%d+$") then
            return
        end
        addContact(roster, unit, nil, nil)
    end
    -- Group members' targets are not listed: in a battleground they can be
    -- anywhere on the map. They only help bind a contact that has a row.
    for unit in addon.EachReference() do addReference(unit) end
    table.sort(roster, nearer)
    -- Alerts: enemy players in view, and what the vanish check needs to know
    -- about each plate when it drops.
    local players, minorPets, onYou, looseCount, now = {}, {}, 0, 0, GetTime()
    pruneHeldPlayers(now)
    local claimedGhosts = {}
    local tankMode = isTankMode()
    for _, c in ipairs(roster) do
        local who = c.plate or c.unit
        local isPlayer = c.isPlayer
        if inPvp and isPlayer and addon.ObserveUnitPower then addon.ObserveUnitPower(who) end
        local okSame, same = pcall(UnitIsUnit, c.targetToken, "player")
        if inPvp and InCombatLockdown() and c.plate then
            addon.ProbeOnce("bg unitIsUnit target-you", (not okSame) and "refused" or (issecretvalue(same) and "secret" or tostring(same)))
            local okT, sameT = pcall(UnitIsUnit, c.plate, "target")
            addon.ProbeOnce("bg unitIsUnit plate-target", (not okT) and "refused" or (issecretvalue(sameT) and "secret" or tostring(sameT)))
        end
        local youKnown = okSame and not issecretvalue(same)
        local targetingYou = youKnown and same == true
        if not inPvp and not isPlayer and not youKnown and addon.PveUnitAggro then
            local pveAggro = addon.PveUnitAggro(who)
            if pveAggro ~= nil then
                youKnown = true
                targetingYou = pveAggro
            end
        end
        c.youKnown = youKnown
        if okSame and issecretvalue(same) then
            c.youRaw, c.youRawSet = same, true
        else
            c.youRaw, c.youRawSet = nil, false
        end
        c.targetingYou = targetingYou
        -- Open-world PET aggro cue (Priority #3)
        local okPet, petSame = false, false
        if not inPvp and not isPlayer and not c.isMinorPet then
            okPet, petSame = pcall(UnitIsUnit, c.targetToken, "pet")
        end
        c.targetingPet = okPet and publicTrue(petSame) or false
        c.enemyTargetLabel = addon.ResolveEnemyTarget and addon.ResolveEnemyTarget(who, c.targetToken, targetingYou, c.targetingPet, inPvp) or nil
        local loose = false
        if tankMode and not isPlayer and not c.isMinorPet and not c.priorityTotem and youKnown and not targetingYou then
            local okHas, hasTgt = pcall(UnitExists, c.targetToken)
            if okHas and not issecretvalue(hasTgt) and hasTgt == true then
                loose = true
                looseCount = looseCount + 1
            end
        end
        c.looseMob = loose
        -- Priority #4: tiered numeric priority before keepPriority.
        local castDur = UnitCastingDuration(who)
        local cLabel, cSpellId
        if exists(castDur) then
            local c1, _, _, _, _, _, _, _, c9 = UnitCastingInfo(who)
            cLabel, cSpellId = c1, c9
        else
            castDur = UnitChannelDuration(who)
            if exists(castDur) then
                local c1, _, _, _, _, _, _, c8 = UnitChannelInfo(who)
                cLabel, cSpellId = c1, c8
            end
        end
        local cKind = exists(castDur) and addon.ClassifyCast and addon.ClassifyCast(cSpellId, cLabel, false) or nil
        if inPvp and isPlayer and not cKind and exists(castDur)
            and addon.IsHealerCapableClass and addon.IsHealerCapableClass(who) then
            local t = c.targetToken
            local okEx, ex = pcall(UnitExists, t)
            local okPl, pl = pcall(UnitIsPlayer, t)
            local okAtk, atk = pcall(UnitCanAttack, "player", t)
            local okFr, fr = pcall(UnitIsFriend, who, t)
            local okDead, dead = pcall(UnitIsDeadOrGhost, t)
            local isDead = okDead and publicTrue(dead)
            local friendly = okEx and publicTrue(ex) and okPl and publicTrue(pl)
                and okAtk and publicTrue(atk) and okFr and publicTrue(fr)
            -- Cast names and the friend check can be hidden in combat. The
            -- target's name is not: a cast at a player on their side (on the
            -- scoreboard or seen as an enemy here, and not in your group) is
            -- a heal.
            local tName = plainName(t)
            local theirSide = tName ~= nil and not teamNames()[tName]
                and ((addon.ScoreboardHasName and addon.ScoreboardHasName(tName)) or hSeenAt[tName] ~= nil)
            if (friendly or theirSide) and not isDead then
                cKind = "heal"
            end
            if addon.ProbeOnce then
                addon.ProbeOnce("bg heal check", ("exists=%s player=%s attackable=%s friend=%s name=%s side=%s"):format(
                    answerOf(okEx, ex), answerOf(okPl, pl), answerOf(okAtk, atk), answerOf(okFr, fr),
                    tName and "readable" or "none", theirSide and "theirs" or "unknown"))
            end
        end
        if isPlayer and cKind == "heal" and addon.ObserveHealCast then
            addon.ObserveHealCast(who)
        end
        local isHealer = isPlayer and addon.IsEnemyHealer and addon.IsEnemyHealer(who) or false
        c.isHealer = isHealer
        local mobRank, mobInCombat, mobCasting = nil, false, false
        if not isPlayer and not c.isMinorPet then
            local okRk, rk = pcall(UnitClassification, who)
            if okRk and not issecretvalue(rk) and type(rk) == "string" then mobRank = rk end
            local okCb, cb = pcall(UnitAffectingCombat, who)
            if okCb and publicTrue(cb) then mobInCombat = true end
            mobCasting = exists(castDur)
            -- A creature that shares a name on the player grudge list was
            -- recorded there by mistake (before 0.58.0): move it.
            if settings.grudges and next(settings.grudges) and addon.MoveGrudgeToMobs then
                local okP, pl = pcall(UnitIsPlayer, who)
                if okP and not issecretvalue(pl) and pl == false then
                    local okN, mName = pcall(UnitName, who)
                    if okN and not issecretvalue(mName) and type(mName) == "string" and settings.grudges[mName] then
                        addon.MoveGrudgeToMobs(settings, mName)
                    end
                end
            end
            -- Open-world Rare / Boss arrival cue (deduped 60s per mob name).
            if not inPvp and settings.alarm ~= false and (mobRank == "rare" or mobRank == "rareelite" or mobRank == "worldboss") then
                local rName = plainName(who)
                if rName then
                    addon.NoteRareSeen = addon.NoteRareSeen or {}
                    local prevAt = addon.NoteRareSeen[rName]
                    if not prevAt or (now - prevAt) >= 60 then
                        addon.NoteRareSeen[rName] = now
                        local kindTxt = mobRank == "worldboss" and "Boss" or "Rare"
                        addon.ShowCaption(kindTxt .. " nearby (" .. rName .. ")", "caution")
                        if addon.Get("rares") then addon.VoiceEvent(kindTxt .. " nearby", 3.2, nil) end
                    end
                end
            end
            -- E2: Location-tagged one-shot PvE combat probes (ow/party/raid) for v0.54.0+.
            if not inPvp and InCombatLockdown() and addon.GateProbeSet then
                local okIn, inInst, instType = pcall(IsInInstance)
                local loc = (okIn and not issecretvalue(instType) and (instType == "party" or instType == "raid")) and instType or "ow"
                local function fmtVal(ok, v)
                    if not ok then return "err" end
                    if issecretvalue(v) then return "secret" end
                    return tostring(v)
                end
                local function probeThreat(u1, u2)
                    if not UnitExists(u1) then return "none" end
                    local ok, val = pcall(UnitThreatSituation, u1, u2)
                    return fmtVal(ok, val)
                end
                if mobCasting then
                    local okCI, ciName, _, _, _, _, _, _, ciNotInt, ciSpellId = pcall(UnitCastingInfo, who)
                    if not okCI or not exists(ciName) then
                        okCI, ciName, _, _, _, _, _, _, ciNotInt, ciSpellId = pcall(UnitChannelInfo, who)
                    end
                    local sNm = (not okCI) and "err" or (issecretvalue(ciName) and "secret" or type(ciName))
                    local sId = (not okCI) and "err" or (issecretvalue(ciSpellId) and "secret" or type(ciSpellId))
                    local sNi = fmtVal(okCI, ciNotInt)
                    addon.GateProbeSet("P1_" .. loc .. "_cast", ("name=%s,id=%s,notInt=%s"):format(sNm, sId, sNi))
                end
                -- Always probe single-token & paired threat + item range on first in-combat PvE plate (no targetingYou gate per F6).
                addon.GateProbeSet("P2_" .. loc .. "_threat_single", ("pl=%s,pet=%s,p1=%s"):format(
                    probeThreat("player"), probeThreat("pet"), probeThreat("party1")))
                local okDt, _, _, dtPct = pcall(UnitDetailedThreatSituation, "player", who)
                addon.GateProbeSet("P2_" .. loc .. "_threat_pair", ("pl=%s,pct=%s,pet=%s,p1=%s"):format(
                    probeThreat("player", who),
                    (not okDt) and "err" or (issecretvalue(dtPct) and "secret" or type(dtPct)),
                    probeThreat("pet", who),
                    probeThreat("party1", who)))
                if C_Item and C_Item.IsItemInRange then
                    local okI20, r20 = pcall(C_Item.IsItemInRange, 10645, who)
                    local okI30, r30 = pcall(C_Item.IsItemInRange, 835, who)
                    addon.GateProbeSet("P7_" .. loc .. "_item_range", ("i20=%s,i30=%s"):format(fmtVal(okI20, r20), fmtVal(okI30, r30)))
                end
                if targetingYou or c.targetingPet or mobInCombat then
                    if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
                        local okAu, au = pcall(C_UnitAuras.GetAuraDataByIndex, who, 1, "HARMFUL")
                        if okAu and au ~= nil then
                            if issecretvalue(au) or type(au) ~= "table" then
                                addon.GateProbeSet("P3_" .. loc .. "_auras", "aura=" .. (issecretvalue(au) and "secret" or type(au)))
                            else
                                local aId = issecretvalue(au.spellId) and "secret" or type(au.spellId)
                                local aSrc = issecretvalue(au.sourceUnit) and "secret" or tostring(au.sourceUnit)
                                local aExp = issecretvalue(au.expirationTime) and "secret" or type(au.expirationTime)
                                addon.GateProbeSet("P3_" .. loc .. "_auras", ("id=%s,src=%s,exp=%s"):format(aId, aSrc, aExp))
                            end
                        end
                    end
                    local okHp, hp = pcall(UnitHealth, who)
                    local okMx, mx = pcall(UnitHealthMax, who)
                    local sCb = fmtVal(okCb, cb)
                    local sHp = (not okHp) and "err" or (issecretvalue(hp) and "secret" or type(hp))
                    local sMx = (not okMx) and "err" or (issecretvalue(mx) and "secret" or type(mx))
                    addon.GateProbeSet("P4_" .. loc .. "_health", ("inCombat=%s,hp=%s,max=%s"):format(sCb, sHp, sMx))
                    local sInst = (not okIn) and "err" or (issecretvalue(instType) and "secret" or (tostring(inInst) .. ":" .. tostring(instType)))
                    local okRo, role = pcall(UnitGroupRolesAssigned, "player")
                    local sRole = fmtVal(okRo, role)
                    addon.GateProbeSet("P5_" .. loc .. "_instance_role", ("inst=%s,role=%s"):format(sInst, sRole))
                    if UnitExists("boss1") then
                        local okBC, bcNm, _, _, _, _, _, _, bcNi, bcId = pcall(UnitCastingInfo, "boss1")
                        if not okBC or not exists(bcNm) then
                            okBC, bcNm, _, _, _, _, _, _, bcNi, bcId = pcall(UnitChannelInfo, "boss1")
                        end
                        local bNm = (not okBC) and "err" or (issecretvalue(bcNm) and "secret" or type(bcNm))
                        local bId = (not okBC) and "err" or (issecretvalue(bcId) and "secret" or type(bcId))
                        local bNi = fmtVal(okBC, bcNi)
                        addon.GateProbeSet("P6_" .. loc .. "_boss_cast", ("name=%s,id=%s,notInt=%s"):format(bNm, bId, bNi))
                    end
                end
            end
        end
        local castingHigh = (cKind == "cc" or cKind == "heal" or cKind == "lethal")
        local isBoss = (not isPlayer) and ((type(c.unit) == "string" and c.unit:match("^boss%d+$") ~= nil) or mobRank == "worldboss")
        c.mobInCombat = mobInCombat == true
        c.mobCasting = mobCasting == true
        c.isBoss = isBoss == true
        local isQuest, isTapped = false, false
        if (not inPvp) and (not isPlayer) and (not c.isMinorPet) and addon.PveRowMeta then
            isQuest, isTapped = addon.PveRowMeta(who)
        end
        c.isQuest = isQuest
        c.isTapped = isTapped
        local pScore = 0
        if c.role == "Target" or c.pinned then pScore = 100
        elseif isPlayer and castingHigh then pScore = 80
        elseif (not inPvp) and (not isPlayer) and mobCasting and (not c.isMinorPet) then pScore = 85
        elseif isBoss then pScore = 75
        elseif isHealer then pScore = 70
        elseif loose then pScore = 65
        elseif isPlayer then pScore = 50
        elseif c.priorityTotem then pScore = 45
        elseif targetingYou and not c.isMinorPet then pScore = 50
        elseif (not inPvp) and (not isPlayer) and (mobInCombat or c.targetingPet) and not c.isMinorPet then pScore = 35
        elseif (not inPvp) and (mobRank == "rare" or mobRank == "rareelite") then pScore = 25
        elseif (not inPvp) and isQuest and not isTapped then pScore = 20
        end
        c.priorityScore = pScore
        c.priority = pScore > 0
        if c.isMinorPet then
            local petName = plainName(who)
            if petName then minorPets[#minorPets + 1] = petName end
        end
        if isPlayer then
            local name = plainName(who)
            if targetingYou then onYou = onYou + 1 end
            if name then
                if inPvp then
                    hSeenAt[name] = now
                    if cKind == "heal" then healCastAt[name] = now end
                    if addon.GateProbeSet and addon.HasScoreboard and addon.HasScoreboard() and not g7ProbedNames[name] then
                        g7ProbedNames[name] = true
                        addon.GateProbeSet("G7_name_forms", "hit=" .. (addon.ScoreboardHasName(name) and "y" or "n"))
                    end
                end
                players[#players+1] = { name = name, unit = who,
                    behind = c.plate and behindCamera(c.plate) or false, onYou = targetingYou }
                local rec = c.plate and tracked[c.plate]
                if rec then
                    local held = heldPlayers[name]
                    if held then
                        -- Reclaim their reserved #NN tag and preferred slot when they return.
                        if held.id and held.id ~= rec.id then
                            if rec.id then usedTags[rec.id] = nil end
                            rec.id, rec.label = held.id, held.label
                            usedTags[held.id] = true
                        end
                        c.returnPosition = held.position
                        if rows[held.position] and rows[held.position].contactKey == held.key then
                            rows[held.position].contactKey = rec
                        end
                        heldPlayers[name] = nil
                    end
                    rec.name, rec.player, rec.upper = name, true, c.upper
                    if targetingYou then rec.onYouAt = now end
                end
            end
        elseif c.plate and tracked[c.plate] then
            local rec = tracked[c.plate]
            local mName = plainName(who)
            local mGuid = identity(who)
            if mName then rec.name = mName end
            if mGuid then rec.guid = mGuid end
            rec.player = false
            rec.upper = c.upper
            local heldKey, held
            if mGuid then
                for k, g in pairs(heldPlayers) do
                    if not claimedGhosts[k] and not g.isPlayer and g.guid and g.guid == mGuid
                        and (not g.expiresAt or g.expiresAt > now) then
                        heldKey, held = k, g
                        break
                    end
                end
            end
            if not held and mName then
                local bestPos, bestId = 9999, 9999
                for k, g in pairs(heldPlayers) do
                    if not claimedGhosts[k] and not g.isPlayer and g.name == mName
                        and (not g.expiresAt or g.expiresAt > now)
                        and (not mGuid or not g.guid) then
                        local pos = g.position or 9999
                        local gid = g.id or 9999
                        if pos < bestPos or (pos == bestPos and gid < bestId) then
                            bestPos, bestId, heldKey, held = pos, gid, k, g
                        end
                    end
                end
            end
            if held and heldKey then
                claimedGhosts[heldKey] = true
                if held.id and held.id ~= rec.id then
                    if rec.id then usedTags[rec.id] = nil end
                    rec.id, rec.label = held.id, held.label
                    usedTags[held.id] = true
                end
                if held.packSlot and held.packMobName then
                    rec.packSlot, rec.packMobName = held.packSlot, held.packMobName
                end
                c.returnPosition = held.position
                if rows[held.position] and rows[held.position].contactKey == held.key then
                    rows[held.position].contactKey = rec
                end
                heldPlayers[heldKey] = nil
            end
        end
    end
    -- Suppress non-player ghosts that duplicate a live no-plate Target/Focus row:
    -- GUID-equal always clears; name-only clears strictly on 1-to-1 uniqueness.
    local noPlateUnits, noPlateByName = {}, {}
    for _, c in ipairs(roster) do
        if not c.isPlayer and not c.plate and (c.unit == "target" or c.unit == "focus") then
            local cGuid = identity(c.unit)
            local cName = plainName(c.unit)
            local cleared = false
            if cGuid then
                for k, g in pairs(heldPlayers) do
                    if not claimedGhosts[k] and not g.isPlayer and g.guid and g.guid == cGuid then
                        claimedGhosts[k] = true
                        if g.id then usedTags[g.id] = nil end
                        c.returnPosition = c.returnPosition or g.position
                        heldPlayers[k] = nil
                        cleared = true
                        break
                    end
                end
            end
            if not cleared and cName then
                noPlateUnits[#noPlateUnits + 1] = { contact = c, name = cName, guid = cGuid }
                noPlateByName[cName] = (noPlateByName[cName] or 0) + 1
            end
        end
    end
    for _, entry in ipairs(noPlateUnits) do
        if noPlateByName[entry.name] == 1 then
            local matchKey, matchCount = nil, 0
            for k, g in pairs(heldPlayers) do
                if not claimedGhosts[k] and not g.isPlayer and g.name == entry.name
                    and (not entry.guid or not g.guid) then
                    matchKey = k
                    matchCount = matchCount + 1
                end
            end
            if matchCount == 1 and matchKey then
                local g = heldPlayers[matchKey]
                claimedGhosts[matchKey] = true
                if g.id then usedTags[g.id] = nil end
                entry.contact.returnPosition = entry.contact.returnPosition or g.position
                heldPlayers[matchKey] = nil
            end
        end
    end
    for _, token in ipairs(nearby) do
        if tracked[token] and publicTrue(UnitIsDeadOrGhost(token)) then tracked[token].dead = true end
    end
    addon.AlarmArrivals(settings, players)
    if addon.UpdateBehindGlyph then addon.UpdateBehindGlyph(inPvp, players) end
    addon.TrackWaves(players)
    if not inPvp and not addon.InPveInstance() and #players == 0 and #minorPets > 0 and settings.alarm ~= false then
        addon.NotePetProxy = addon.NotePetProxy or {}
        for _, petName in ipairs(minorPets) do
            local prevAt = addon.NotePetProxy[petName]
            if not prevAt or now - prevAt >= 30 then
                addon.NotePetProxy[petName] = now
                addon.ShowCaption("Enemy pet nearby (" .. petName .. ")", "caution")
                addon.VoiceEvent("Enemy pet nearby", 2.9, nil)
                break
            end
        end
    end
    local counts = countContacts(roster)
    local combat = InCombatLockdown()
    local holdSec = tonumber(addon.Get("playerHold")) or 0
    local oocDisplayed
    if not combat then
        groupContacts(roster)
        -- Your own target never falls off a full list.
        for i = maxRows + 1, #roster do
            if roster[i].role == "Target" then
                table.insert(roster, maxRows, table.remove(roster, i))
                break
            end
        end
        keepPriority(roster)
        placePinned(roster)

        -- Build out-of-combat slotted layout honoring playerHold:
        -- 1) Hold live rows in their current positions between holdSec re-sorts.
        -- 2) Reserve departed players' exact slots for holdSec (without evicting live enemies when full).
        local slotted, assigned = {}, {}
        local liveCap = math.min(#roster, maxRows)
        local ghostBudget = math.max(0, maxRows - liveCap)
        local ghosts = {}
        if holdSec > 0 and next(heldPlayers) then
            for _, g in pairs(heldPlayers) do ghosts[#ghosts + 1] = g end
            table.sort(ghosts, function(a, b) return a.position < b.position end)
        end

        local holdingLive = holdSec > 0 and (now - lastResortAt < holdSec)
        if not holdingLive then
            lastResortAt = now
        end

        -- Reserve exact slots for departed players first (within ghostBudget).
        local placedGhosts = {}
        for _, g in ipairs(ghosts) do
            if #placedGhosts >= ghostBudget then break end
            local slot = g.position
            if slot and slot >= 1 and slot <= maxRows and not slotted[slot] then
                slotted[slot] = g
                placedGhosts[#placedGhosts + 1] = g
            end
        end

        -- Snap returning players back into their held slot first if still open.
        for i = 1, liveCap do
            local c = roster[i]
            local want = c.returnPosition
            if want and not assigned[c] and want >= 1 and want <= maxRows and not slotted[want] then
                slotted[want], assigned[c] = c, true
            end
        end

        -- Keep currently displayed live enemies (during hold window) AND any visible
        -- same-name pack members locked in their exact slots so packs never jump around.
        local byKey, byName = {}, {}
        for i = 1, liveCap do
            local c = roster[i]
            byKey[c.key] = c
            if c.isPlayer and c.name and not byName[c.name] then byName[c.name] = c end
        end
        for pos, r in ipairs(rows) do
            if pos <= maxRows and not slotted[pos] then
                local c = byKey[r.contactKey]
                if not c and holdingLive and r.isGhost and r.name then
                    local okN, rn = pcall(r.name.GetText, r.name)
                    if okN and not issecretvalue(rn) and byName[rn] then c = byName[rn] end
                end
                if c and not assigned[c] and (holdingLive or (c.packSize and c.packSize > 1)) then
                    slotted[pos], assigned[c] = c, true
                end
            end
        end

        -- Place remaining live contacts into the remaining open slots.
        local nextLive = 1
        for pos = 1, maxRows do
            if not slotted[pos] then
                while nextLive <= #roster and assigned[roster[nextLive]] do nextLive = nextLive + 1 end
                if nextLive <= #roster then
                    slotted[pos], assigned[roster[nextLive]] = roster[nextLive], true
                    nextLive = nextLive + 1
                end
            end
        end

        -- Place any remaining ghosts whose original slot was taken into open tail slots.
        local ghostSet = {}
        for _, g in ipairs(placedGhosts) do ghostSet[g] = true end
        for _, g in ipairs(ghosts) do
            if #placedGhosts >= ghostBudget then break end
            if not ghostSet[g] then
                for pos = 1, maxRows do
                    if not slotted[pos] then
                        slotted[pos] = g
                        placedGhosts[#placedGhosts + 1] = g
                        break
                    end
                end
            end
        end

        oocDisplayed = slotted
    end
    syncIndividualButtons(oocDisplayed or roster, counts)
    addon.SyncActions()
    local prepared, clickableSlots = {}, {}
    for _, button in ipairs(addon.GetTargets() or {}) do
        button.smartContact = nil
        local position = button.slot
        if position and button:IsShown() then
            if button.individual then prepared[position] = button end
            if button.acceptsClicks then clickableSlots[position] = true end
        end
    end
    local displayed, bindings = roster, prepared
    if combat then
        displayed, bindings = combatRows(roster, prepared, clickableSlots)
        -- Fill open slots with held departed enemy players (never evicting live enemies).
        if holdSec > 0 and next(heldPlayers) then
            local ghosts = {}
            for _, g in pairs(heldPlayers) do ghosts[#ghosts + 1] = g end
            table.sort(ghosts, function(a, b) return a.position < b.position end)
            for _, g in ipairs(ghosts) do
                local slot = g.position
                if not (slot and slot >= 1 and slot <= maxRows and not displayed[slot]) then
                    slot = nil
                    for pos = 1, maxRows do
                        if not displayed[pos] then slot = pos; break end
                    end
                end
                if slot then
                    displayed[slot] = g
                    if prepared[slot] and prepared[slot].combatName == g.name then
                        bindings[slot] = prepared[slot]
                    end
                end
            end
        end
    else
        displayed = oocDisplayed
    end
    -- The voice and team calls see every enemy in view, with a row or not.
    addon.SampleTeamFocus(roster, plainName)
    if addon.UpdatePveCombat then
        addon.UpdatePveCombat(roster, inPvp, tankMode, behindCamera, now)
    end
    if addon.InPveInstance and addon.InPveInstance() and addon.DrainVoice then
        addon.DrainVoice()
    end
    addon.LastRoster = roster
    layoutGroups(displayed)
    local plateRow = {}
    visibleRows = 0
    -- The last place in use: the backplate reaches down to its line.
    look.lastRow = 0
    for position, row in ipairs(rows) do
        local c, button = displayed[position], bindings[position]
        row.emptyGuard:SetShown(c == nil and clickableSlots[position] == true)
        if c and c.expiresAt then
            if row.actionButton ~= button then
                row.actionButton = button
                row:SetMouseClickEnabled(button == nil)
            end
            updateGhostRow(row, c, now)
            visibleRows = visibleRows + 1
            look.lastRow = position
        elseif c then
            if geo.grid then addon.UpdateSpellTimers(row, c.unit, c.key, now, c.plate) end
            if button then button.smartContact = c end
            local shared = button and button.combatName and c.duplicateName or false
            if row.actionButton ~= button then
                row.actionButton = button
                row:SetMouseClickEnabled(button == nil)
            end
            updateRow(row, c.unit, button and button.pack and (combat and "Pack · name only" or button.bindingCue) or shared and "Shared name · any copy" or button and button.bindingCue or c.role or "Track only", c.plate, c.range, c)
            row.contactKey = c.key
            if c.plate then plateRow[c.plate] = row end
            visibleRows = visibleRows + 1
            look.lastRow = position
        elseif row:IsShown() then
            clearRow(row)
        end
        if geo.grid and GameTooltip:IsOwned(row) then
            if c then showRowTip(row) else GameTooltip:Hide() end
        end
    end
    noir.FitBackplate(look.lastRow)
    -- Each live plate shows its row's number and compact cues above it in the world.
    for plate, row in pairs(plateRow) do
        local contact = tracked[plate]
        local team = addon.IsTeamFocus(contact) and addon.TeamFocusLabel(contact)
        local marker = contact.id and ("#" .. contact.label) or contact.label
        local cueParts = {}
        -- Suppress static YOU/KICK when secret-safe badges handle them directly.
        if row.targetingYou and not row.youRawSet then cueParts[#cueParts + 1] = "|cffff3830YOU|r" end
        if row.targetingPet then cueParts[#cueParts + 1] = "|cff88ddffPET|r" end
        local hSlot = contact and contact.name and addon.BoundHealerSlot(contact.name)
        if hSlot then
            cueParts[#cueParts + 1] = ("|cff66e0ffH%d|r"):format(hSlot)
        elseif row.enemyHealer then
            cueParts[#cueParts + 1] = "|cff7fd8ffHEAL|r"
        end
        if row.healerOom then cueParts[#cueParts + 1] = "|cff55aaffOOM|r" end
        if row.isNemesis then cueParts[#cueParts + 1] = "|cffff3060NEM|r" end
        if row.priorityTotem then cueParts[#cueParts + 1] = "|cffff60ffTOTEM|r" end
        if row.looseMob then cueParts[#cueParts + 1] = "|cffff7040LOOSE|r" end
        local cue = #cueParts > 0 and table.concat(cueParts, " ") or nil
        local badges = {
            youRawSet = row.youRawSet,
            youRaw = row.youRaw,
            kickReady = row.kickReady or row.kickNotIntSecret,
            kickNotIntSecret = row.kickNotIntSecret,
            kickNotIntRaw = row.kickNotIntRaw,
            castYouOn = row.castYouOn,
            castYouSecret = row.castYouSecret,
            castYouRaw = row.castYouRaw,
        }
        addon.MarkPlate(plate, marker, row.color, plate == targetPlate, row.hovered, team, cue, badges)
    end
    addon.UnmarkOthers(plateRow)
    local mine
    for _, c in ipairs(roster) do
        if c.role == "Target" then mine = c; break end
    end
    for position = 1, maxRows do
        if mine and displayed[position] == mine then mine = nil end
    end
    if not mine and target and not targetPlate and targetUnsure then
        mine = { unit = "target", name = plainName("target"), range = addon.UnitRangeLabel("target") }
    end
    addon.UpdateWatch(panel, roster, displayed, maxRows, now, settings.playersOnly, behindCamera)
    updateOffList(mine)
    updateFocusStrip()
    updateAlertStrip(onYou)
    stackStrips()
    local cues = {}
    -- Outnumbered by two or more: enemy players in view against you plus
    -- the teammates in range.
    local allies = addon.NearbyAllies()
    if allies and #players - (allies + 1) >= 2 then
        cues[#cues + 1] = ("|cffffa040%dv%d|r"):format(allies + 1, #players)
    end
    local wave = addon.CurrentWave()
    if wave then cues[#cues + 1] = ("|cffffa040+%d incoming|r"):format(wave.count) end
    local healer = addon.HealerPressure()
    if healer then cues[#cues + 1] = ("|cfffff04a%d on healer|r"):format(healer.count) end
    if looseCount > 0 then cues[#cues + 1] = ("|cffff7040%d loose|r"):format(looseCount) end
    if looseCount > prevLooseCount and looseCount > 0 then
        addon.VoiceEvent("Loose add", 3.4, nil)
    end
    prevLooseCount = looseCount
    local snap = addon.Coverage
    local count = ("%d %s"):format(snap.total, snap.filtered and "in filter" or "enemies")
    if snap.missing > 0 then count = count .. (" |cffffc060(%d no row)|r"):format(snap.missing) end
    table.insert(cues, 1, count)
    status:SetText(table.concat(cues, " · "))
end

refresh = function()
    if addon.BeginKeyCache then addon.BeginKeyCache() end
    refreshBody()
    if addon.EndKeyCache then addon.EndKeyCache() end
end

-- Pick once per press across every row in this pack. All unidentified
-- copies share one exact-name entry, so none can make the ring stall.
local function memberAvailable(member, name)
    local ref = member.ref
    return ref and isEnemy(ref) and plainName(ref) == name
        and publicTrue(UnitIsUnit(ref, member.unit))
        and (type(member.key) ~= "table" or tracked[member.unit] == member.key)
end

local function nextPackMember(pack)
    local choices, used = {}, {}
    local needsName, current, previous = false, nil, nil
    for _, member in ipairs(pack.members) do
        if memberAvailable(member, pack.name) then
            if not used[member.ref] then
                used[member.ref] = true
                choices[#choices+1] = member
                if publicTrue(UnitIsUnit("target", member.unit)) then current = #choices end
                if packCursor[pack.name] == member.key then previous = #choices end
            end
        else
            needsName = true
        end
    end
    if needsName then
        choices[#choices+1] = false
        if packCursor[pack.name] == false then previous = #choices end
    end
    if #choices == 0 then return end
    local member = choices[(previous or current or 0) % #choices + 1]
    packCursor[pack.name] = member and member.key or false
    return member
end

local function applyPackPress(row)
    local member = row.packPress
    if not row.pack or row.pressName ~= row.pack.name then
        row:SetAttribute("macrotext1", "")
        row.clickAction = "cancelled: pack changed"
        return
    end
    local action = row.binding
    row.requestedLabel = row.pack.name .. " (any copy)"
    if member and memberAvailable(member, row.pack.name) then
        row.requestedLabel = type(member.key) == "table" and ("#" .. member.key.label) or member.unit
        action = "/target [nocombat,@" .. member.ref .. ",harm,nodead]\n/targetenemy [combat,mod:shift]\n/targetexact [combat,nomod:shift] " .. row.pack.name
    elseif row.clickBefore == row.pack.name then
        row.requestedLabel = row.pack.name .. " (cycle next)"
        action = "/targetenemy"
    end
    if row:GetAttribute("macrotext1") ~= action then row:SetAttribute("macrotext1", action) end
    row.clickAction = action:gsub("\n", " | ")
end

local function beforeClick(row, button, down)
    if button == "RightButton" then
        if down then row.pinPress = row.smartContact and row.smartContact.key or false end
        return
    end
    if button ~= "LeftButton" or not (row.individual or row.isPrevious) then return end
    if not down then
        if row.pressName and not InCombatLockdown() then applyPackPress(row) end
        return
    end
    row.pressName, row.packPress = nil, nil
    row.clickBefore, row.clickGuid = plainName("target"), identity("target")
    row.clickAction = row:GetAttribute("macrotext1") or ""
    local c = row.smartContact
    local plate = c and c.plate
    row.clickRange = c and c.range
    row.clickBehind = plate and behindCamera(plate) or false
    local contact = tracked[plate]
    row.requestedLabel = c and (contact and ("#" .. contact.label) or c.unit) or row.combatName or row.combatRef
    if not row.individual or InCombatLockdown() then return end
    row.held = true
    if row.pack and c and row.pack.name == c.mobName then
        row.pressName = row.pack.name
        row.packPress = nextPackMember(row.pack)
        applyPackPress(row)
        return
    end
    -- Every row targets by its own binding. A "/targetlasttarget" shortcut for
    -- the previous target bounced straight back on Forever, so it is gone.
    local action = row.binding or ""
    if row:GetAttribute("macrotext1") ~= action then row:SetAttribute("macrotext1", action) end
end

local function afterClick(row, button, down)
    if down then return end
    row.held, row.pressName, row.packPress = nil, nil, nil
    if button == "RightButton" then
        local contact = row.smartContact
        local pressed = row.pinPress
        row.pinPress = nil
        if contact and contact.plate and tracked[contact.plate] == contact.key
            and (pressed == nil or pressed == contact.key) then
            togglePin(contact.plate, row.slot)
        end
    elseif button == "LeftButton" and (row.individual or row.isPrevious) then
        if row.individual and not InCombatLockdown() and row:GetAttribute("macrotext1") ~= row.binding then
            row:SetAttribute("macrotext1", row.binding)
        end
        local after, guid = plainName("target"), identity("target")
        local actual = "unconfirmed"
        for _, plate in ipairs(nearby) do
            if publicTrue(UnitIsUnit(plate, "target")) then
                actual = "#" .. tracked[plate].label
                break
            end
        end
        local result = "identity unknown"
        if guid and row.clickGuid then result = guid == row.clickGuid and "same mob" or "switched mob" end
        local log = settings.ladderLog
        log[#log + 1] = ("%s [%s] range=%s behind=%s before=[%s] atRelease=[%s %s] combat=%s %s action=[%s]"):format(
            date("%H:%M:%S"), row.requestedLabel or "Previous target", tostring(row.clickRange),
            tostring(row.clickBehind), tostring(row.clickBefore), tostring(after), actual, tostring(InCombatLockdown()), result, row.clickAction or "")
        while #log > 30 do table.remove(log, 1) end
    end
end

local function syncTargets()
    addon.InitTargets(anchor, panelWidth - 16, rowHeight, afterClick, beforeClick)
    addon.ShowTargets(not settings.hidden and not settings.radarOnly)
    addon.ShowActions(not settings.hidden)
end

-- Switching layouts (look.applyGeometry, below). In a do block: this file
-- is near Lua's limit of 200 locals.
do
    -- The grid draws over its health fill, so in the grid these parts move
    -- into the health bar (a frame above the row's own textures) and the list
    -- puts them back in the row. Textures: name, list layer and sublevel,
    -- grid layer and sublevel; the grid's fill sits in BORDER under them.
    local overTexts = { "name", "key", "targetWord", "range", "info", "identity" }
    local overTextures = {
        { "tint", "BACKGROUND", 1, "ARTWORK", 1 },
        { "onYouTint", "BACKGROUND", 2, "ARTWORK", 2 },
        { "armorEdge", "ARTWORK", 0, "ARTWORK", 3 },
        { "targetEdge", "ARTWORK", 1, "ARTWORK", 4 },
        { "onYouEdge", "ARTWORK", 2, "ARTWORK", 5 },
        { "glow", "BORDER", 0, "ARTWORK", 6 },
        { "sheen", "BORDER", 0, "ARTWORK", 7 },
        { "marker", "OVERLAY", 0, "OVERLAY", 0 },
        { "trend", "OVERLAY", 0, "OVERLAY", 0 },
    }
    local overFrames = { "power", "cast", "onYou", "onYouRing", "current" }
    local pin = rowAnchor

    -- A font change can reset a text's shadow and alignment.
    local function setFont(text, font, justify)
        text:SetFontObject(font)
        text:SetShadowColor(0, 0, 0, 1)
        text:SetShadowOffset(1, -1)
        if justify then text:SetJustifyH(justify) end
    end

    -- Every place in a row for the current layout. The list's are the ones
    -- makeRow and the row setup above first give. A grid cell is drawn like
    -- a raid frame: health fills it in the enemy's color, with the number,
    -- name and health percent on top, who it's on and the range under them
    -- (the cast in their place while there is one), your debuffs and one
    -- tag along the bottom and the power strip under everything.
    local function layoutRow(row)
        local grid = geo.grid
        local host = grid and row.health or row
        for _, key in ipairs(overTexts) do row[key]:SetParent(host) end
        for _, t in ipairs(overTextures) do
            local region = row[t[1]]
            region:SetParent(host)
            if grid then region:SetDrawLayer(t[4], t[5]) else region:SetDrawLayer(t[2], t[3]) end
        end
        for _, key in ipairs(overFrames) do row[key]:SetParent(host) end
        for _, tag in ipairs(row.tags) do
            tag:SetParent(host)
            tag:SetHeight(look.tagHeight)
        end
        local fill = row.health:GetStatusBarTexture()
        if fill then fill:SetDrawLayer(grid and "BORDER" or "ARTWORK", 0) end
        -- The shade lies on the fill, under the washes and edges.
        row.shade:SetDrawLayer(grid and "BORDER" or "ARTWORK", 1)
        -- Who it's on: a solid edge on a cell, a little wider on a row.
        row.targetEdge:SetWidth(grid and 4 or 5)
        row.onYouEdge:SetWidth(grid and 4 or 5)
        -- Colors set on a change of kind only: paint them again.
        row.onKind = false
        row.leadShift = nil
        row:SetSize(rowWidth, rowHeight)
        local w, h = rowWidth, rowHeight
        local castLeft, castRight = look.castLeft, look.castRight
        if grid then
            pin(row.health, row, "TOPLEFT", 1, -1)
            row.health:SetSize(w - 2, h - 4)
            noir.Set(row.health.bg, "SetColorTexture", noir.color.trackGrid, look.bgAlpha * 0.6)
            pin(row.power, row, "TOPLEFT", 1, -(h - 3))
            row.power:SetSize(w - 2, 2)
            setFont(row.key, look.smallFont, "CENTER")
            row.key:SetWidth(18)
            setFont(row.name, look.nameFont, "LEFT")
            row.marker:SetSize(12, 12)
            pin(row.marker, row, "TOPLEFT", 4, -4)
            look.placeLead(row, row.marker:IsShown())
            setFont(row.hpText, look.smallFont, "RIGHT")
            pin(row.hpText, row, "TOPRIGHT", -5, -5)
            row.hpText:SetWidth(30)
            setFont(row.targetWord, look.italicFont, "LEFT")
            pin(row.targetWord, row, "TOPLEFT", 8, -18)
            row.targetWord:SetWidth(w - 78)
            row.onYou:SetSize(50, 14)
            pin(row.onYou, row, "TOPLEFT", 6, -16)
            setFont(row.onYouText, look.chipFont)
            pin(row.onYouText, row.onYou, "LEFT", 5, 0)
            setFont(row.range, look.smallFont, "RIGHT")
            pin(row.range, row, "TOPRIGHT", -16, -18)
            row.range:SetWidth(66)
            row.trend:SetSize(9, 9)
            row.info:Hide()
            -- The cast covers line 2 while it lasts. The wash and edge still
            -- say who it's on, the KICK chip says in range, and a caster
            -- stands still, so its range is the one shown a moment before.
            pin(row.cast, row, "TOPLEFT", castLeft, -17)
            row.cast:SetSize(w - castLeft - castRight, 12)
            setFont(row.castText, look.italicFont, "LEFT")
            noir.Set(row.onYouRing, "SetBackdropBorderColor", noir.color.blood, 1)
            row.onYouGlow:Show()
        else
            pin(row.health, row, "TOPLEFT", rowLeft, -25)
            row.health:SetSize(healthWidth, 12)
            noir.Set(row.health.bg, "SetColorTexture", noir.color.track, 0.35 + 0.65 * look.bgAlpha)
            pin(row.power, row, "TOPLEFT", rowLeft, -37)
            row.power:SetSize(healthWidth, 2)
            setFont(row.key, infoFont, "CENTER")
            pin(row.key, row, "TOPLEFT", 8, -6)
            row.key:SetWidth(28)
            setFont(row.name, nameFont, "LEFT")
            pin(row.name, row, "TOPLEFT", rowLeft, -4)
            row.name:SetWidth(186)
            row.marker:SetSize(15, 15)
            pin(row.marker, row, "TOPRIGHT", -138, -4)
            setFont(row.hpText, hpFont, "RIGHT")
            pin(row.hpText, row.health, "RIGHT", -3, 0)
            row.hpText:SetWidth(60)
            setFont(row.targetWord, targetFont, "RIGHT")
            pin(row.targetWord, row, "TOPRIGHT", -rowRight, -4)
            row.targetWord:SetWidth(124)
            row.onYou:SetSize(124, 18)
            pin(row.onYou, row, "TOPRIGHT", -rowRight, -3)
            setFont(row.onYouText, noir.font.chipLarge)
            pin(row.onYouText, row.onYou, "RIGHT", -5, 0)
            setFont(row.range, infoFont, "RIGHT")
            pin(row.range, row, "TOPRIGHT", -22, -23)
            row.range:SetWidth(100)
            row.trend:SetSize(10, 10)
            row.info:Show()
            pin(row.cast, row, "TOPLEFT", castLeft, -39)
            row.cast:SetSize(w - castLeft - castRight, 14)
            setFont(row.castText, look.castFont, "LEFT")
            noir.Set(row.onYouRing, "SetBackdropBorderColor", noir.color.blood, 0)
            row.onYouGlow:Hide()
        end
        -- Stacking, set rather than left to chance between frames of one
        -- level. Grid: the cast above YOU on line 2; a tag above the debuff
        -- icons (WoW's display nests three deep), and the red ring and the
        -- gold border over all. The list: one above the row, as made.
        local base = host:GetFrameLevel()
        local castAt = base + (grid and 2 or 1)
        row.power:SetFrameLevel(base + 1)
        row.onYou:SetFrameLevel(base + 1)
        row.cast:SetFrameLevel(castAt)
        row.kick:SetFrameLevel(castAt + 1)
        row.kickBar:SetFrameLevel(castAt + 2)
        for _, tag in ipairs(row.tags) do tag:SetFrameLevel(base + (grid and 8 or 1)) end
        row.onYouRing:SetFrameLevel(base + (grid and 9 or 1))
        row.current:SetFrameLevel(base + (grid and 9 or 1))
    end

    -- The saved layout's measurements, and everything sized or placed by
    -- them. Outside combat only: the secure row buttons move with the rows.
    function look.applyGeometry()
        if InCombatLockdown() or not settings then return end
        local grid = addon.Get("layout") == "grid"
        if not addon.SetGeometry(grid, addon.Get("gridColumns")) then return end
        panelWidth, rowPitch, maxRows = addon.PanelWidth, addon.RowPitch, addon.MaxRows
        rowWidth, rowHeight = geo.cellWidth, geo.cellHeight
        if grid then
            -- The cast starts past the who-it's-on edge, which stays whole;
            -- a tag is centered on the debuff line.
            look.castLeft, look.castRight, look.tagTop, look.tagRight, look.tagHeight = 7, 4, -33, 4, 12
        else
            look.castLeft, look.castRight, look.tagTop, look.tagRight, look.tagHeight = rowLeft, rowRight, -39, rowRight, 14
        end
        anchor:SetSize(panelWidth, headerHeight)
        panel:SetSize(panelWidth, headerHeight)
        status:SetWidth(panelWidth - 24)
        alertStrip:SetWidth(panelWidth)
        alertStrip.caption:SetWidth(panelWidth - 98)
        for _, strip in ipairs({ offList, focusStrip }) do
            strip:SetWidth(panelWidth)
            strip.name:SetWidth(math.max(110, panelWidth - 170))
            strip.health:SetWidth(panelWidth - 20)
            strip.cast:SetWidth(panelWidth - 20)
        end
        for _, card in ipairs(packCards) do card:Hide() end
        for index, row in ipairs(rows) do
            -- Out of any pack card, then to its new place.
            styleMember(row, nil, nil)
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", anchor, "TOPLEFT", rowPoint(index))
            layoutRow(row)
            if not grid then addon.ClearSpellTimers(row) end
            -- Past what this layout holds (the list's 14): empty.
            if index > maxRows and (row:IsShown() or row.contactKey) then clearRow(row) end
        end
        addon.LayoutTargets()
    end
end

-- Place before creating secure buttons or outside combat. Saved x and y are
-- in UIParent units, while anchor offsets are in the window's scaled units.
local function placePanel()
    look.applyGeometry()
    addon.ApplyLook()
    local screenWidth, screenHeight = UIParent:GetSize()
    local scale = math.max(50, math.min(150, tonumber(addon.Get("scale")) or 100)) / 100
    local margin = 8
    if screenWidth <= 2 * margin or screenHeight <= 2 * margin then return end
    -- The window is kept small enough for its first 14 enemies to fit on
    -- screen, as before the grid; the grid's other slots extend below them,
    -- and more columns keep all 40 in view.
    local columnHeight = rowHeight - select(2, rowPoint(math.min(maxRows, 14)))
    scale = math.min(scale, (screenWidth - 2 * margin) / panelWidth, (screenHeight - 2 * margin) / columnHeight)
    local x = math.max(margin - screenWidth / 2, math.min(settings.x or 205, screenWidth / 2 - margin - panelWidth * scale))
    local top = screenHeight / 2 - margin
    local bottom = -top
    local defaultY = math.max(125, bottom + columnHeight * scale)
    local y = math.max(bottom + headerHeight * scale, math.min(settings.y or defaultY, top))
    anchor:SetScale(scale)
    anchor:ClearAllPoints()
    anchor:SetPoint("TOPLEFT", UIParent, "CENTER", x / scale, y / scale)
    syncTargets()
end

-- S2: Open-world behind-camera threat glyph (plain non-secure UIParent child).
local behindGlyph = CreateFrame("Frame", nil, UIParent)
behindGlyph:SetSize(44, 44)
behindGlyph:SetPoint("CENTER", UIParent, "CENTER", 0, -140)
behindGlyph:SetFrameStrata("HIGH")
behindGlyph:Hide()
do
    local tex = behindGlyph:CreateTexture(nil, "OVERLAY")
    tex:SetAllPoints()
    tex:SetTexture("Interface\\Buttons\\UI-SpellbookIcon-PrevPage-Up")
    tex:SetRotation(math.pi / 2)
    tex:SetVertexColor(1, 0.25, 0.25, 0.9)
    behindGlyph.tex = tex
    local txt = behindGlyph:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    txt:SetPoint("TOP", behindGlyph, "BOTTOM", 0, -2)
    txt:SetText("OFF-SCREEN")
    txt:SetTextColor(1, 0.35, 0.35)
    behindGlyph.label = txt
end

function addon.UpdateBehindGlyph(inPvp, players)
    if inPvp or not panel:IsShown() then
        behindGlyph:Hide()
        return
    end
    local anyBehind, anyOnYou = false, false
    for _, p in ipairs(players) do
        if p.behind then
            anyBehind = true
            if p.onYou then anyOnYou = true; break end
        end
    end
    if anyBehind then
        if anyOnYou then
            behindGlyph.tex:SetVertexColor(1, 0.15, 0.15, 1)
            behindGlyph.label:SetText("OFF-SCREEN · ON YOU")
        else
            behindGlyph.tex:SetVertexColor(1, 0.65, 0.15, 0.85)
            behindGlyph.label:SetText("OFF-SCREEN")
        end
        behindGlyph:Show()
    else
        behindGlyph:Hide()
    end
end

panel:SetScript("OnHide", function()
    addon.LastRoster = nil
    addon.ResetWatch()
    addon.ResetTeamFocus()
    lockedPlate, lockedPosition = nil, nil
    clearHeldPlayers()
    refreshPending = false
    behindGlyph:Hide()
    for _, row in ipairs(rows) do addon.ClearLink(row) end
    addon.UnmarkOthers(nil)
end)

local dragging = false
panel:SetScript("OnDragStart", function()
    if InCombatLockdown() or addon.Get("locked") then return end
    dragging = true
    anchor:StartMoving()
end)
panel:SetScript("OnDragStop", function()
    if not dragging or InCombatLockdown() then return end
    dragging = false
    anchor:StopMovingOrSizing()
    local x, y = UIParent:GetCenter()
    local scale = anchor:GetScale()
    settings.x, settings.y = anchor:GetLeft() * scale - x, anchor:GetTop() * scale - y
    placePanel()
end)

local elapsedSinceRefresh, elapsedSincePlateScan = 0, 0
local bgRefreshCount, bgRefreshWindow = 0, 0
local b14AllCombat, b14MinCombat, b14LastWrite = false, nil, 0
local b14Seeded, b14MaxFrame, b14Hitches = false, 0, 0
-- Finer timing: the slowest frame in a fight (ms), and the addon's own time
-- per refresh (average in the last window, worst seen), in milliseconds.
local b14WorstMs, b14RefreshMaxMs, b14RefreshSum, b14RefreshN = 0, 0, 0, 0
local profileClock = type(debugprofilestop) == "function" and debugprofilestop or nil
local function resetB14()
    bgRefreshCount, bgRefreshWindow = 0, 0
    b14AllCombat, b14MinCombat, b14LastWrite = false, nil, 0
    b14Seeded, b14MaxFrame, b14Hitches = false, 0, 0
    b14WorstMs, b14RefreshMaxMs, b14RefreshSum, b14RefreshN = 0, 0, 0, 0
end
panel:SetScript("OnUpdate", function(_, elapsed)
    if (settings and settings.hidden) or not panel:IsShown() then return end
    elapsedSincePlateScan = elapsedSincePlateScan + elapsed
    if elapsedSincePlateScan >= 1 then
        elapsedSincePlateScan = 0
        reconcileNameplates()
    end
    elapsedSinceRefresh = elapsedSinceRefresh + elapsed
    if refreshPending or elapsedSinceRefresh >= 0.25 then
        elapsedSinceRefresh = 0
        local t0 = profileClock and profileClock()
        refresh()
        if addon.InPvpInstance() then
            if t0 then
                local cost = profileClock() - t0
                b14RefreshSum, b14RefreshN = b14RefreshSum + cost, b14RefreshN + 1
                if cost > b14RefreshMaxMs then b14RefreshMaxMs = cost end
            end
            if bgRefreshWindow == 0 then b14AllCombat = InCombatLockdown() end
            bgRefreshCount = bgRefreshCount + 1
        else
            resetB14()
        end
    end
    if addon.InPvpInstance() then
        if not InCombatLockdown() then b14AllCombat = false end
        if elapsed > b14MaxFrame then b14MaxFrame = elapsed end
        bgRefreshWindow = bgRefreshWindow + elapsed
        if bgRefreshWindow >= 2 then
            if not b14Seeded then
                b14Seeded = true
                local existing = addon.gateLog and addon.gateLog.B14_bg_refresh_hz
                if type(existing) == "string" then
                    local mc = tonumber(existing:match("minCombat=([%d%.]+)/s"))
                    if mc and (b14MinCombat == nil or mc < b14MinCombat) then b14MinCombat = mc end
                    local ht = tonumber(existing:match("hitches=(%d+)"))
                    if ht and ht > b14Hitches then b14Hitches = ht end
                    local wf = tonumber(existing:match("worstFrameMs=(%d+)"))
                    if wf and wf > b14WorstMs then b14WorstMs = wf end
                    local rm = tonumber(existing:match("refreshMaxMs=([%d%.]+)"))
                    if rm and rm > b14RefreshMaxMs then b14RefreshMaxMs = rm end
                end
            end
            local hz = bgRefreshCount / bgRefreshWindow
            local changed = false
            if b14AllCombat and b14MaxFrame * 1000 > b14WorstMs then
                b14WorstMs = math.floor(b14MaxFrame * 1000 + 0.5)
                changed = true
            end
            if b14AllCombat and b14MaxFrame >= 1.0 then
                b14Hitches = b14Hitches + 1
                changed = true
            elseif b14AllCombat and (b14MinCombat == nil or hz < b14MinCombat) then
                b14MinCombat = hz
                changed = true
            end
            local now = GetTime()
            if addon.GateProbe and b14MinCombat ~= nil and (changed or (now - b14LastWrite) >= 30) then
                b14LastWrite = now
                addon.GateProbe("B14_bg_refresh_hz", ("last=%.1f/s minCombat=%s hitches=%d worstFrameMs=%d refreshAvgMs=%s refreshMaxMs=%s"):format(
                    hz, b14MinCombat and ("%.1f/s"):format(b14MinCombat) or "none", b14Hitches, b14WorstMs,
                    b14RefreshN > 0 and ("%.1f"):format(b14RefreshSum / b14RefreshN) or "n/a",
                    profileClock and ("%.1f"):format(b14RefreshMaxMs) or "n/a"))
            end
            bgRefreshCount, bgRefreshWindow, b14MaxFrame = 0, 0, 0
            b14RefreshSum, b14RefreshN = 0, 0
            b14AllCombat = InCombatLockdown()
        end
    end
end)

local events = CreateFrame("Frame")
for _, event in ipairs({
    "ADDON_LOADED", "PLAYER_ENTERING_WORLD", "SPELLS_CHANGED", "PLAYER_REGEN_ENABLED", "PLAYER_DEAD",
    "DISPLAY_SIZE_CHANGED",
    "NAME_PLATE_UNIT_ADDED", "NAME_PLATE_UNIT_REMOVED", "NAME_PLATE_UNIT_BEHIND_CAMERA_CHANGED",
    "PLAYER_TARGET_CHANGED", "PLAYER_FOCUS_CHANGED", "INSTANCE_ENCOUNTER_ENGAGE_UNIT", "UNIT_TARGET",
}) do
    events:RegisterEvent(event)
end
pcall(events.RegisterEvent, events, "UNIT_PET")
pcall(events.RegisterEvent, events, "PET_BAR_UPDATE")

-- Track player/pet casts for the Kick Chip bounded GCD hold rule.
local castWatcher = CreateFrame("Frame")
pcall(castWatcher.RegisterUnitEvent, castWatcher, "UNIT_SPELLCAST_SUCCEEDED", "player", "pet")
castWatcher:SetScript("OnEvent", function(_, _, unit, _, spellID)
    addon.NoteOwnCast(spellID)
    if not issecretvalue(unit) and unit == "player" then addon.NoteTimerCast(spellID) end
end)

-- Self-Burst Spike Alert (Priority #5): pure player-only HP-loss detector
-- over a 1.5s rolling combat window (-18% while CC'd, -25% otherwise).
local hpSamples, lastMaxHP, lastBurstAt = {}, 0, 0
local function resetBurstSamples()
    hpSamples = {}
    local okMax, m = pcall(UnitHealthMax, "player")
    lastMaxHP = (okMax and not issecretvalue(m) and type(m) == "number") and m or 0
end
local function playerIsCCd()
    if not (C_LossOfControl and C_LossOfControl.GetActiveLossOfControlData) then return false end
    local ok, data = pcall(C_LossOfControl.GetActiveLossOfControlData, 1)
    if not ok or issecretvalue(data) or type(data) ~= "table" then return false end
    if not issecretvalue(data.displayType) and type(data.displayType) == "number" then
        return data.displayType >= 1
    end
    return not issecretvalue(data.locType) and data.locType ~= nil
end
local burstWatcher = CreateFrame("Frame")
pcall(burstWatcher.RegisterUnitEvent, burstWatcher, "UNIT_HEALTH", "player")
pcall(burstWatcher.RegisterUnitEvent, burstWatcher, "UNIT_MAXHEALTH", "player")
for _, ev in ipairs({"PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "PLAYER_DEAD", "PLAYER_UNGHOST", "PLAYER_ENTERING_WORLD"}) do
    pcall(burstWatcher.RegisterEvent, burstWatcher, ev)
end
burstWatcher:SetScript("OnEvent", function(_, event)
    if event ~= "UNIT_HEALTH" and event ~= "UNIT_MAXHEALTH" then
        resetBurstSamples()
        return
    end
    if not addon.Get("burstAlert") or not InCombatLockdown() then return end
    local okHp, cur = pcall(UnitHealth, "player")
    local okMax, maxH = pcall(UnitHealthMax, "player")
    if not (okHp and okMax) or issecretvalue(cur) or issecretvalue(maxH)
        or type(cur) ~= "number" or type(maxH) ~= "number" or maxH <= 0 then return end
    if event == "UNIT_MAXHEALTH" and lastMaxHP > 0 and maxH < lastMaxHP then
        local ratio = maxH / lastMaxHP
        for _, s in ipairs(hpSamples) do s.hp = s.hp * ratio end
    end
    lastMaxHP = maxH
    if cur >= maxH then
        hpSamples = { { t = GetTime(), hp = cur } }
        return
    end
    local now = GetTime()
    hpSamples[#hpSamples + 1] = { t = now, hp = cur }
    local peak = cur
    local kept = {}
    for _, s in ipairs(hpSamples) do
        if now - s.t <= 1.5 then
            kept[#kept + 1] = s
            if s.hp > peak then peak = s.hp end
        end
    end
    hpSamples = kept
    local drop = (peak - cur) / maxH
    local ccd = playerIsCCd()
    local threshold = ccd and 0.18 or 0.25
    if drop >= threshold and now - lastBurstAt >= 8 then
        lastBurstAt = now
        local pct = math.floor(drop * 100 + 0.5)
        burstText = ("|cffff3830BURST -%d%%|r%s"):format(pct, ccd and " |cffffb050(CC)|r" or "")
        burstUntil = now + 2.6
        if addon.ShowBurstBanner then addon.ShowBurstBanner(pct, ccd) end
        if addon.SpeakUrgent then addon.SpeakUrgent(ccd and "Burst in CC" or "Heavy burst") end
        -- A health drop identifies no attacker. Keep the warning on the player.
        if settings and panel:IsShown() then refreshPending = true end
    end
end)
events:SetScript("OnEvent", function(self, event, unit)
    if event == "ADDON_LOADED" then
        if unit ~= addonName then
            return
        end
        self:UnregisterEvent(event)
        GoblinEyeTargetWatchDB = GoblinEyeTargetWatchDB or {}
        settings = GoblinEyeTargetWatchDB
        -- The old nameplate effect settings (0.59 to 0.64) stay dropped; 0.65 keeps its own in nameplateFx.
        settings.emanate = nil
        settings.ladderLog = settings.ladderLog or {}
        settings.grudges = settings.grudges or {}
        if addon.CleanGrudges then addon.CleanGrudges(settings) end
        placePanel()
        panel:SetShown(settings.hidden ~= true)
        return
    end
    if event == "PLAYER_DEAD" then
        local nowDeath = GetTime()
        if addon._lastDeathAt and nowDeath - addon._lastDeathAt < 5 then return end
        addon._lastDeathAt = nowDeath
        -- Enemy players targeting you as you die go on the grudge list.
        local killers = {}
        for _, token in ipairs(nearby) do
            if addon.IsKnownPlayer(token) and publicTrue(UnitCanAttack("player", token))
                and publicTrue(UnitIsUnit(tracked[token].targetToken, "player")) then
                local name = plainName(token)
                if name then killers[#killers+1] = name end
            end
        end
        -- Once the fight is over, WoW's damage meter can add the players
        -- whose damage you took, even if they were not targeting you.
        local function finish(tries)
            if InCombatLockdown() and tries < 10 then
                C_Timer.After(3, function() finish(tries + 1) end)
                return
            end
            local hitters, note, damage, mobs, meterSpells, meterBlow = addon.MeterKillers()
            mobs = mobs or {}
            addon.Probe("death: " .. note)
            local kb, recapNote = addon.FetchRecapKiller()
            -- WoW Forever's recap has had no events; the meter's overkill
            -- names the killing blow instead.
            if not kb and meterBlow then kb, recapNote = meterBlow, recapNote .. "; blow from the meter" end
            local listed, hit, targeting = {}, {}, {}
            for _, name in ipairs(killers) do listed[name], targeting[#targeting+1] = true, name end
            for _, name in ipairs(hitters) do
                if not mobs[name] then
                    hit[name] = true
                    if not listed[name] then killers[#killers+1], listed[name] = name, true end
                end
            end
            local nemNames = {}
            for _, name in ipairs(targeting) do nemNames[#nemNames + 1] = name end
            local kbPlayer = kb and kb.name and damage and damage[kb.name] and not mobs[kb.name]
            if kbPlayer then
                nemNames[#nemNames + 1] = kb.name
                if not listed[kb.name] then
                    hit[kb.name] = true
                    killers[#killers+1], listed[kb.name] = kb.name, true
                end
            end
            if addon.MarkNemesis then addon.MarkNemesis(nemNames) end
            addon.RecordGrudges(settings, killers, hit)
            -- Creatures go on their own list, never the player grudge list.
            if not addon.InPvpInstance() and addon.RecordMobGrudge then
                local seen = {}
                for _, name in ipairs(hitters) do
                    if mobs[name] and not seen[name] then
                        seen[name] = true
                        addon.RecordMobGrudge(settings, name)
                    end
                end
                if kb and kb.name and not kbPlayer and not kb.pet and not seen[kb.name] then
                    addon.RecordMobGrudge(settings, kb.name)
                end
            end
            addon.ShowRecap(targeting, hitters, damage, kb, recapNote, meterSpells, mobs)
        end
        C_Timer.After(2, function() finish(0) end)
        return
    end
    if event == "PLAYER_ENTERING_WORLD" then
        addon.QuietAlarms()
    end
    if event == "PLAYER_TARGET_CHANGED" or event == "PLAYER_FOCUS_CHANGED" then
        addon.SpellTimerSelectionChanged(rows, event)
    end
    if event == "UNIT_TARGET" and (issecretvalue(unit) or type(unit) ~= "string" or
        (unit ~= "pet" and not unit:match("^party[1-4]$"))) then return end
    if event == "NAME_PLATE_UNIT_BEHIND_CAMERA_CHANGED" then
        if settings and panel:IsShown() and not issecretvalue(unit) and tracked[unit] then
            refreshPending = true
            for _, row in ipairs(rows) do
                if row.plateToken == unit then updateDirection(row) end
            end
        end
        return
    elseif event == "NAME_PLATE_UNIT_ADDED" then
        if not issecretvalue(unit) and tracked[unit] then removeNameplate(unit, true) end
        addNameplate(unit)
    end
    if event == "PLAYER_TARGET_CHANGED" and pendingHealClick then
        local p = pendingHealClick
        pendingHealClick = nil
        if addon.GateProbeSet and (GetTime() - p.at) <= 0.5 then
            addon.GateProbeSet("G8_hslot_target", "hit:" .. p.mode)
        end
    end
    if event == "NAME_PLATE_UNIT_REMOVED" then
        if addon.EndKeyCache then addon.EndKeyCache() end
        removeNameplate(unit)
    elseif event == "PLAYER_ENTERING_WORLD" then
        addon.ResetTeamFocus()
        addon.ResetWatch()
        addon.LastRoster = nil
        addon.ResetHealSlots()
        if addon.ResetBGHealers then addon.ResetBGHealers() end
        if addon.ResetAlertState then addon.ResetAlertState() end
        if addon.ResetPveState then addon.ResetPveState() end
        resetB14()
        behindGlyph:Hide()
        clearHeldPlayers()
        recentSeen, recentPlayer, packCursor, lastCastCallAt = {}, {}, {}, {}
        addon.NoteRareSeen, addon.NotePetProxy = {}, {}
        healCastAt, hSeenAt, g7ProbedNames, pendingHealClick = {}, {}, {}, nil
        lastResortAt = 0
        prevLooseCount = 0
        lockedPlate, lockedPosition = nil, nil
        nearby, tracked, usedTags, nextTag = {}, {}, {}, 1
        addon.UnmarkOthers(nil)
        seedNameplates()
        addon.RefreshRangeProbes()
    elseif event == "PLAYER_REGEN_ENABLED" then
        if settings.pendingView then
            settings.playersOnly = settings.pendingView == "players"
            settings.radarOnly = settings.pendingView == "radar"
            settings.pendingView = nil
        end
        placePanel()
        panel:SetShown(settings.hidden ~= true)
        addon.SyncActions()
    elseif event == "DISPLAY_SIZE_CHANGED" and settings and not InCombatLockdown() then
        placePanel()
    elseif event == "SPELLS_CHANGED" then
        addon.RefreshRangeProbes()
    elseif event == "UNIT_PET" then
        if not issecretvalue(unit) and unit == "player" then
            addon.RefreshRangeProbes()
        end
    elseif event == "PET_BAR_UPDATE" then
        addon.RefreshRangeProbes()
    end
    if settings and panel:IsShown() then
        refreshPending = true
    end
end)

-- Shared by /gewatch and the options page. They apply quietly (WoW defers
-- some changes until combat ends); the slash commands print.
function addon.SetShown(shown)
    settings.hidden = not shown
    if InCombatLockdown() then return "after combat" end
    syncTargets()
    panel:SetShown(shown)
    if shown then
        seedNameplates()
        refresh()
    end
end

function addon.CurrentView()
    local pending = settings and settings.pendingView
    if pending then return pending == "all" and "targets" or pending end
    if settings and settings.radarOnly then return "radar" end
    if settings and settings.playersOnly then return "players" end
    return "targets"
end

function addon.SetView(view)
    if view == "all" then view = "targets" end
    if InCombatLockdown() then
        settings.pendingView = view
        return "after combat"
    end
    settings.pendingView = nil
    lockedPlate, lockedPosition = nil, nil
    settings.playersOnly = view == "players"
    settings.radarOnly = view == "radar"
    placePanel()
    if panel:IsShown() then refresh() end
end

function addon.SetSpares(count)
    settings.spareSlots = math.max(0, math.min(12, math.floor(count + 0.5)))
    if panel:IsShown() then refresh() end
end

-- Apply scale and position outside combat.
-- The look (Options: Look; Noir.lua) and the background opacity option
-- (0-100, see-through by default). The look sets every color and font; the
-- opacity sets the backplate's tint, the cells' ground and health fill, the
-- bar tracks, the pack cards and the strips above the title. Only textures
-- and font objects change, so both apply at once, in combat too. Text,
-- rules and bars stay solid.
function addon.ApplyLook()
    if noir.SetLook(addon.Get("look")) and addon.GateProbe then
        -- For the gate log: whether the look's fonts loaded (a new file
        -- needs a restart).
        addon.GateProbe("look_fonts", noir.lookKey .. (noir.fontsMissing and ": missing, WoW's own fonts in use" or ": loaded"))
    end
    local a = math.max(0, math.min(100, tonumber(addon.Get("bgOpacity")) or 20)) / 100
    look.bgAlpha = 0.97 * a
    -- The fill says the enemy is here and alive: it stays well over half
    -- solid (a held slot is hollow, updateGhostRow), whatever the ground.
    look.fillAlpha = 0.45 + 0.35 * a
    noir.SetPlateOpacity(a)
    -- A cell's ground, darker at the foot: from the look's ink.
    local ink, top = noir.color.ink, noir.color.inkTop
    for i, color in ipairs({ surfaceBottom, surfaceTop }) do
        local c, k = i == 1 and ink or top, i == 1 and 0.92 or 0.88
        if color.SetRGBA then
            color:SetRGBA(c[1] * k, c[2] * k, c[3] * k, look.bgAlpha)
        else
            color.r, color.g, color.b, color.a = c[1] * k, c[2] * k, c[3] * k, look.bgAlpha
        end
    end
    local track = geo.grid and look.bgAlpha * 0.6 or 0.35 + 0.65 * look.bgAlpha
    for _, row in ipairs(rows) do
        noir.Set(row.health.bg, "SetColorTexture", geo.grid and noir.color.trackGrid or noir.color.track, track)
        noir.Paint(row.cast.bg, "SetColorTexture", noir.color.castGround, 0.45 + 0.55 * a)
        restyleRow(row)
    end
    for _, card in ipairs(packCards) do noir.Set(card, "SetBackdropColor", noir.color.surface, look.bgAlpha) end
    noir.Paint(alertStrip, "SetBackdropColor", noir.color.ink, 0.4 + 0.55 * a)
    noir.Paint(offList, "SetBackdropColor", noir.color.surface, 0.4 + 0.55 * a)
    focusStrip:SetBackdropColor(0.045, 0.05, 0.06, 0.4 + 0.55 * a)
end
addon.ApplyOpacity = addon.ApplyLook

function addon.ApplyLayout()
    if not settings then return end
    if InCombatLockdown() then return "after combat" end
    placePanel()
    if panel:IsShown() then refresh() end
end

function addon.ResetPosition()
    settings.x, settings.y = nil, nil
    return addon.ApplyLayout()
end

function addon.RefreshNow()
    if settings and panel:IsShown() then refresh() end
end

function addon.GrudgeSummary()
    local names = {}
    for name, g in pairs(settings.grudges or {}) do names[#names+1] = ("%s %d×"):format(name, g.count) end
    table.sort(names)
    return "Goblin Eye grudges: " .. (#names > 0 and table.concat(names, ", ") or "none")
end

function addon.ClearGrudges()
    settings.grudges = {}
end

_G.BINDING_NAME_GOBLINEYE_PRACTICE = "Practice interrupt (dummy only)"
function GoblinEyePractice()
    if addon.Emanate then addon.Emanate.PracticeTap() end
end

SLASH_GOBLINEYETARGETWATCH1 = "/gewatch"
SlashCmdList.GOBLINEYETARGETWATCH = function(message)
    local command = message:match("^%s*(.-)%s*$"):lower()
    if command == "" then
        if addon.SetShown(settings.hidden == true) then print("Goblin Eye will change visibility after combat.") end
    elseif command == "options" or command == "config" or command == "settings" then
        addon.OpenOptions()
    elseif command == "players" or command == "all" or command == "radar" or command == "targets" then
        if addon.SetView(command) then
            print("Goblin Eye will switch views after combat.")
        elseif settings.radarOnly then
            print("Goblin Eye: this view is display-only. Type /gewatch targets to click enemies into your target.")
        end
    elseif command == "watch on" or command == "watch off" then
        settings.watchStrip = command == "watch on"
        addon.RefreshNow()
        print("Goblin Eye watch strip " .. (settings.watchStrip and "on" or "off"))
    elseif command == "coverage" then
        addon.RefreshNow()
        addon.PrintCoverage()
    elseif command == "team" then
        addon.PrintTeam()
    elseif command == "timers" then
        addon.PrintTimerStatus(rows, geo.grid)
    elseif command == "focuslog" then
        local log = settings.teamFocusLog or {}
        print("Goblin Eye focus log: " .. (log[#log] or "waiting for a battleground sample with the radar open"))
    elseif command == "status" then
        local plateCount, hostiles = 0, 0
        for _, unit in ipairs(plateTokens) do
            if publicTrue(UnitExists(unit)) then
                plateCount = plateCount + 1
                if isEnemy(unit) then hostiles = hostiles + 1 end
            end
        end
        local version = C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(addonName, "Version")
        print(("Goblin Eye %s: enemy nameplates %s, active plate tokens %d, attackable living plates %d, visible rows %d, window %s."):format(
            version or "", C_CVar.GetCVar("nameplateShowEnemies") or "unknown", plateCount, hostiles, visibleRows,
            panel:IsShown() and "shown" or "hidden"))
        -- Nameplates above or below you drop past these heights (0 = no limit).
        print(("Goblin Eye: nameplate height limits %s near, %s at max range."):format(
            C_CVar.GetCVar("nameplateMaxVerticalDistance") or "unavailable",
            C_CVar.GetCVar("nameplateMaxVerticalDistanceAtMaxRange") or "unavailable"))
        print(("Goblin Eye %s gates: kick=%s, healHotkeys=[%s, %s], tankLoose=%s, hold=%ds, secretPaint=%s."):format(
            version or "0.46.0", addon.InterruptStatus(),
            boundHealNames[1] or "none", boundHealNames[2] or "none",
            tostring(addon.Get("tankLoose")), tonumber(addon.Get("playerHold")) or 0, addon.SecretAlphaState()))
        if type(addon.gateLog) == "table" then
            local gKeys = {}
            for k in pairs(addon.gateLog) do gKeys[#gKeys + 1] = k end
            table.sort(gKeys)
            if #gKeys == 0 then
                print("Goblin Eye gateLog: none")
            else
                for _, k in ipairs(gKeys) do
                    print(("Goblin Eye gateLog[%s]: %s"):format(k, tostring(addon.gateLog[k])))
                end
            end
        end
    elseif command == "distance" or command:match("^distance %d+$") then
        -- /gewatch distance <yards> asks WoW for a longer nameplate reach:
        -- teammates' targets can only be matched to enemies you have plates
        -- for. WoW may cap the value; the line after shows what it kept.
        local yards = tonumber(command:match("%d+"))
        if yards then
            if InCombatLockdown() then
                print("Goblin Eye: change the nameplate distance after this fight.")
            else
                yards = math.max(10, math.min(100, yards))
                for _, cvar in ipairs({"nameplateMaxDistance", "nameplatePlayerMaxDistance"}) do
                    if C_CVar.GetCVar(cvar) ~= nil then pcall(C_CVar.SetCVar, cvar, tostring(yards)) end
                end
                addon.Probe(("nameplate distance asked %d, kept general %s, players %s"):format(yards,
                    tostring(C_CVar.GetCVar("nameplateMaxDistance")), tostring(C_CVar.GetCVar("nameplatePlayerMaxDistance"))))
            end
        end
        print(("Goblin Eye: WoW nameplate distance settings are general %s, players %s. Actual visibility can be shorter. Type /gewatch distance <yards> to change them."):format(
            C_CVar.GetCVar("nameplateMaxDistance") or "unavailable", C_CVar.GetCVar("nameplatePlayerMaxDistance") or "unavailable"))
    elseif command:match("^spares %d+$") then
        addon.SetSpares(tonumber(command:match("%d+")))
        print(("Goblin Eye: up to %d hidden ready rows for enemies that join a fight%s."):format(
            settings.spareSlots, InCombatLockdown() and ", after this fight" or ""))
    elseif command == "rares on" or command == "rares off" then
        settings.rares = command == "rares on"
        print(("Goblin Eye: rare and treasure alerts %s."):format(settings.rares and "on" or "off"))
    elseif command == "alarm on" or command == "alarm off" then
        settings.alarm = command == "alarm on"
        print(("Goblin Eye: all alerts %s."):format(settings.alarm and "on" or "off"))
    elseif command == "speech on" or command == "speech off" then
        settings.speech = command == "speech on"
        print(("Goblin Eye: spoken callouts %s."):format(settings.speech and "on" or "off"))
    elseif command == "voice" then
        addon.TestVoice()
    elseif command == "calls" then
        local log = type(settings.callLog) == "table" and settings.callLog or {}
        if #log == 0 then print("Goblin Eye: no callouts yet.") end
        for i = math.max(1, #log - 7), #log do print("Goblin Eye call: " .. log[i]) end
    elseif command == "grudges" then
        print(addon.GrudgeSummary())
    elseif command == "grudges clear" then
        addon.ClearGrudges()
        print("Goblin Eye: grudge list cleared.")
    elseif command == "kick" or command:match("^kick%s+") then
        local spell = message:match("^%s*[Kk][Ii][Cc][Kk]%s+(.+)$")
        if not spell then
            print("Goblin Eye kick spell: " .. addon.InterruptStatus() .. " (use /gewatch kick <spell> or /gewatch kick auto).")
        else
            spell = spell:match("^%s*(.-)%s*$")
            settings.kickSpell = spell:lower() == "auto" and "" or spell
            addon.RefreshRangeProbes()
            print("Goblin Eye kick spell: " .. addon.InterruptStatus())
            if panel:IsShown() then refresh() end
        end
    elseif command == "tank on" or command == "tank off" or command == "tank auto" then
        settings.tankLoose = command:match("^tank (%S+)$")
        print(("Goblin Eye: Tank LOOSE cues set to %s."):format(settings.tankLoose))
        if panel:IsShown() then refresh() end
    elseif command:match("^hold %d+$") then
        local secs = math.max(0, math.min(10, tonumber(command:match("%d+"))))
        settings.playerHold = secs
        if secs == 0 then clearHeldPlayers() end
        print(("Goblin Eye: departed enemy player hold set to %s."):format(secs == 0 and "off" or (secs .. " s")))
        if panel:IsShown() then refresh() end
    elseif command == "layout" or command == "layout grid" or command == "layout list"
        or command == "grid" or command == "list" then
        local layout = command:match("(%a+)$")
        if layout == "layout" then
            layout = addon.Get("layout") == "grid" and "list" or "grid"
        end
        settings.layout = layout
        local later = addon.ApplyLayout()
        print(("Goblin Eye: %s layout%s."):format(layout == "grid" and "raid frames" or "list",
            later and ", after this fight" or ""))
    elseif command:match("^look %a+$") then
        local key = command:match("^look (%a+)$")
        if not noir.looks[key] then
            print("Goblin Eye: looks are noir, glass, tech and ghost.")
        else
            settings.look = key
            addon.ApplyLook()
            addon.RefreshNow()
            print(("Goblin Eye: %s look."):format(noir.looks[key].label))
        end
    elseif command:match("^opacity %d+$") then
        local opacity = math.max(0, math.min(100, tonumber(command:match("%d+"))))
        settings.bgOpacity = opacity
        addon.ApplyOpacity()
        print(("Goblin Eye: background opacity %d%%."):format(opacity))
    elseif command:match("^columns %d+$") then
        local columns = math.max(2, math.min(5, tonumber(command:match("%d+"))))
        settings.gridColumns = columns
        local later = addon.ApplyLayout()
        print(("Goblin Eye: %d raid frame columns%s."):format(columns, later and ", after this fight" or ""))
    elseif command == "reset" then
        if addon.ResetPosition() then print("Goblin Eye will move the window after combat.") end
    elseif command == "fx" or command:match("^fx%s") then
        if addon.Emanate and addon.Emanate.Command then addon.Emanate.Command((command:gsub("^fx%s*", ""))) end
    else
        print("Goblin Eye Enemy Radar: /gewatch options opens the settings. Commands: /gewatch, /gewatch targets, /gewatch players, /gewatch all, /gewatch radar, /gewatch status, /gewatch distance [yards], /gewatch spares <0-12>, /gewatch kick <spell|auto>, /gewatch tank on|off|auto, /gewatch hold <0-10>, /gewatch alarm on|off, /gewatch speech on|off, /gewatch voice (test the voice), /gewatch calls (the last callouts), /gewatch rares on|off, /gewatch grudges, /gewatch grudges clear, /gewatch layout grid|list, /gewatch columns <2-5>, /gewatch look noir|glass|tech|ghost, /gewatch opacity <0-100>, /gewatch reset, /gewatch fx (nameplate effects), /gewatch watch on|off, /gewatch coverage, /gewatch team, /gewatch timers, /gewatch focuslog.")
    end
end

-- G1/Q2: Danger-first spoken radar summary (no unit names, secret-safe, caption fallback).
function GoblinEyeSayRadar()
    if not panel:IsShown() or not settings or settings.hidden then
        print("Goblin Eye: open the radar for a current summary.")
        return
    end
    addon.RefreshNow()
    local snapshot = addon.Coverage
    if not snapshot or not addon.LastRoster then return end
    local list = addon.LastRoster
    local total, elites, casting, onYou, behind = 0, 0, 0, 0, 0
    local closest, rearOnYou = nil, 0
    for _, c in ipairs(list) do
        if not c.expiresAt then
            total = total + 1
            local who = c.plate or c.unit
            if who then
                local okRk, rk = pcall(UnitClassification, who)
                if okRk and not issecretvalue(rk) and (rk == "elite" or rk == "rareelite" or rk == "worldboss") then
                    elites = elites + 1
                end
                if exists(UnitCastingDuration(who)) or exists(UnitChannelDuration(who)) then
                    casting = casting + 1
                end
            end
            if c.targetingYou then onYou = onYou + 1 end
            if c.plate and behindCamera(c.plate) then
                behind = behind + 1
                if c.targetingYou then rearOnYou = rearOnYou + 1 end
            end
            if c.upper and (not closest or c.upper < closest) then closest = c.upper end
        end
    end
    local phrase
    if total == 0 then
        phrase = snapshot.filtered and "No contacts in player filter." or "No radar contacts."
    else
        local parts = { total == 1 and "One enemy" or (total .. " enemies") }
        if snapshot.filtered then parts[1] = "Player filter, " .. parts[1] end
        if snapshot.missing > 0 then parts[#parts + 1] = snapshot.missing .. " without rows" end
        if elites > 0 then parts[#parts + 1] = elites == 1 and "one elite" or (elites .. " elites") end
        if onYou > 0 then parts[#parts + 1] = onYou .. " on you" end
        if casting > 0 then parts[#parts + 1] = casting .. " casting" end
        if behind > 0 then parts[#parts + 1] = behind .. " off-screen" end
        if rearOnYou > 0 then parts[#parts + 1] = rearOnYou .. " off-screen on you" end
        if closest then parts[#parts + 1] = ("at least one within %g yards"):format(closest) end
        phrase = table.concat(parts, ", ") .. "."
    end
    if addon.SpeakSummary then addon.SpeakSummary(phrase) end
end
