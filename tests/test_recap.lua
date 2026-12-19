-- Run from the addon directory with Lua 5.1.
-- The death recap card (Noir & Gold): it names who did it and how, shows
-- the shares of the damage, opens in place on hover to the whole fight,
-- and never cuts a line off.
local addon, secret, now = {}, {}, 500
local function noop() end
function issecretvalue(value) return value == secret end
function GetTime() return now end
function wipe(t) for k in pairs(t) do t[k] = nil end return t end
function UnitIsGhost() return false end

local function frame()
    local f = { scripts = {}, shown = true, strings = {} }
    function f:SetScript(name, fn) self.scripts[name] = fn end
    function f:Show() self.shown = true end
    function f:Hide()
        self.shown = false
        if self.scripts.OnHide then self.scripts.OnHide(self) end
    end
    function f:SetShown(s) self.shown = s and true or false end
    function f:IsShown() return self.shown end
    function f:SetHeight(h) self.height = h end
    function f:SetSize(w, h) self.width, self.height = w, h end
    function f:SetWidth(w) self.width = w end
    function f:IsMouseOver() return false end
    function f:SetFontObject(font) self.font = font end
    function f:CreateTexture() return frame() end
    function f:CreateFontString(_, _, font)
        local s = frame()
        s.font = font
        function s:SetMaxLines(n) self.maxLines = n end
        function s:SetWordWrap(w) self.wrap = w end
        function s:SetText(t) self.text = t end
        function s:GetText() return self.text end
        function s:GetStringWidth() return #(self.text or "") * 6 end
        -- 6px a character, 12px a line, wrapped to the width when it wraps.
        function s:GetStringHeight()
            local n = #(self.text or "")
            if n == 0 then return 0 end
            local perLine = math.max(1, math.floor(((self.width or 0) > 0 and self.width or 288) / 6))
            local lines = self.wrap and math.ceil(n / perLine) or 1
            return 12 * math.min(lines, self.maxLines or 1)
        end
        self.strings[#self.strings + 1] = s
        return s
    end
    return setmetatable(f, { __index = function(_, k)
        if type(k) == "string" and k:match("^[A-Z]") then return noop end
    end })
end
function CreateFrame(_, name)
    local f = frame()
    if name then _G[name] = f end
    return f
end
function CreateFont(name)
    local font = frame()
    function font:SetFont() return true end
    _G[name] = font
    return font
end
UIParent = frame()

addon.Probe = noop
addon.Get = function(key) return key == "recap" end

-- WoW's recap, newest event first: a crit with overkill, a hidden amount, a
-- fall, a melee hit partly absorbed and a hit from a hidden caster.
C_DeathRecap = {
    HasRecapEvents = function(id) return id == 1 end,
    GetRecapMaxHealth = function() return 1000 end,
    GetRecapEvents = function()
        return {
            { timestamp = 60.0, sourceName = "Grimtusk-Realm", spellName = "Eviscerate", event = "SPELL_DAMAGE",
              amount = 512, overkill = 412, critical = true, currentHP = 0 },
            { timestamp = 59.2, sourceName = "Grimtusk-Realm", spellName = "Sinister Strike", event = "SPELL_DAMAGE",
              amount = secret, currentHP = 100 },
            { timestamp = 58.5, event = "ENVIRONMENTAL_DAMAGE", environmentalType = "FALLING", amount = 150, currentHP = 340 },
            { timestamp = 57.0, sourceName = "Lurker", event = "SWING_DAMAGE", amount = 90, absorbed = 30, currentHP = 490 },
            { timestamp = 56.0, sourceName = secret, spellName = "Shadow Bolt", event = "SPELL_DAMAGE", amount = 300, currentHP = 580 },
        }
    end,
}

assert(loadfile("Noir.lua"))("GoblinEyeTargetWatch", addon)
assert(loadfile("Recap.lua"))("GoblinEyeTargetWatch", addon)
local card = assert(GoblinEyeDeathRecap)
local noir = addon.Noir

-- Names in Cinzel, unless a letter past Latin-1 (or a hidden name) needs Spectral.
assert(noir.NameFont("Grimtusk") == "GoblinEyeNoirHeadline")
assert(noir.NameFont("Zo\195\171") == "GoblinEyeNoirHeadline")
assert(noir.NameFont("\197\129ukasz") == "GoblinEyeNoirHeadlineAlt")
assert(noir.NameFont(secret) == "GoblinEyeNoirHeadlineAlt")
assert(noir.NameFont("Grimtusk", "banner") == "GoblinEyeNoirBanner")

-- The card's own lines: YOU DIED, the length, "fight", the name, how.
local headline, sub = card.strings[4], card.strings[5]
assert(card.strings[1].text == "YOU DIED")
assert(headline.wrap == true and headline.maxLines == 2, "a long name wraps to two lines")
assert(sub.wrap == true and sub.maxLines == 3, "the how line wraps")

local kb, note = addon.FetchRecapKiller()
assert(kb and kb.name == "Grimtusk" and kb.spell == "Eviscerate" and kb.amount == 512, note)

local damage = { Grimtusk = 2300, Lurker = 900, Vexa = 400, Morg = 250, ["Stone Ward"] = 150 }
local spells = { Grimtusk = { { name = "Sinister Strike", amount = 1000 }, { name = "Eviscerate", amount = 1300 } } }
local targeting = { "Grimtusk", "Vexa", "Morg", "Thistlewhisper" }
addon.ShowRecap(targeting, { "Grimtusk", "Lurker", "Vexa" }, damage, kb, note, spells, { ["Stone Ward"] = true })
local shown, _, details, bar = addon.RecapShown()
assert(card.shown)
assert(headline.text == "Grimtusk" and headline.font == "GoblinEyeNoirHeadline")
assert(sub.text == "killing blow · Eviscerate · 512 · overkill 412 · critical · 4.0k taken in all", sub.text)

-- The shares, end to end across the card (288px, 2px gaps): the four
-- biggest sources and the rest, each as wide as its share.
assert(bar.shown, "the share bar shows")
local widths, total = {}, 0
for i, seg in ipairs(bar.segments) do
    assert(seg.shown, "segment " .. i)
    widths[i] = seg.width
    total = total + seg.width
end
assert(table.concat(widths, ",") == "161,63,28,18,10", table.concat(widths, ","))
assert(total + 4 * 2 == 288, "the shares fill the card's width")

-- Closed: just the card; open: the card and everything behind it.
assert(not details.shown, "the card opens closed")
assert(card.height == shown.closedHeight, "closed height")
local closed = 14 + 16 + headline:GetStringHeight() + 3 + sub:GetStringHeight() + 14 + 14
assert(shown.closedHeight == closed, ("closed %s, lines need %s"):format(shown.closedHeight, closed))
card.scripts.OnEnter(card)
assert(details.shown and card.height == shown.openHeight and shown.openHeight > closed)

local function visible()
    local list = {}
    for _, s in ipairs(details.strings) do
        if s.shown and s.text then list[#list + 1] = s end
    end
    return list
end
local function has(text)
    for _, s in ipairs(visible()) do
        if s.text == text then return s end
    end
    return nil
end

-- Every source, its share and its spells; creatures marked.
assert(has("WHO STRUCK YOU · 4.0k"))
assert(has("Grimtusk") and has("2.3k  |cffc9a45c58%|r"))
assert(has("Eviscerate 1.3k · Sinister Strike 1.0k"))
assert(has("Morg") and has("250  |cffc9a45c6%|r"))
assert(has("Stone Ward") and has("CREATURE") and has("150  |cffc9a45c4%|r"))
-- The last hits, with your health after each; a hidden amount is unknown, not guessed.
assert(has("THE LAST BLOWS · YOUR HEALTH AFTER"))
assert(has("-0.0s  Grimtusk · Eviscerate") and has("|cffd8644f512|r  0%"))
assert(has("overkill 412 · critical"))
assert(has("-0.8s  Grimtusk · Sinister Strike") and has("|cffd8644f?|r  10%"))
assert(has("-1.5s  Environment · Falling") and has("|cffd8644f150|r  34%"))
assert(has("-3.0s  Lurker · Melee") and has("30 absorbed"))
assert(has("-4.0s  Unknown · Shadow Bolt") and has("|cffd8644f300|r  58%"))
-- Who had you in their sights, the killer picked out; and the grudge list.
assert(has("HAD YOU IN THEIR SIGHTS · 4"))
local sights = has("|cffe8826fGrimtusk|r  |cff8a6f45◆|r  Vexa  |cff8a6f45◆|r  Morg  |cff8a6f45◆|r  Thistlewhisper")
assert(sights and sights.wrap == true, "the names wrap rather than cut off")
-- In another look the colors inside the lines and the separator follow it,
-- and Noir & Gold comes back exactly.
assert(addon.Noir.SetLook("ghost"))
card.scripts.OnLeave(card)
card.scripts.OnEnter(card)
assert(has("|cffff8a78Grimtusk|r  |cff998f7a·|r  Vexa  |cff998f7a·|r  Morg  |cff998f7a·|r  Thistlewhisper"), "ghost names")
assert(has("2.3k  |cffffe29658%|r"), "ghost share")
assert(addon.Noir.SetLook("noir") and not addon.Noir.SetLook("noir"))
card.scripts.OnLeave(card)
card.scripts.OnEnter(card)
assert(has("|cffe8826fGrimtusk|r  |cff8a6f45◆|r  Vexa  |cff8a6f45◆|r  Morg  |cff8a6f45◆|r  Thistlewhisper"), "noir again")
assert(has("On your grudge list: Grimtusk, Vexa, Morg, Thistlewhisper and Lurker"))
assert(has("Click to dismiss"))
-- Nothing cut: every line that can run long wraps, to as many lines as it needs.
for _, s in ipairs(visible()) do
    if #s.text > 48 then assert(s.wrap == true and (s.maxLines or 1) >= 3, "wraps: " .. s.text) end
end

card.scripts.OnLeave(card)
assert(not details.shown and card.height == shown.closedHeight, "it closes when the pointer leaves")

-- A click closes the card.
card.scripts.OnEnter(card)
card.scripts.OnClick(card)
assert(not card.shown and not details.shown)

-- Without WoW's recap or the meter's spells: the top source, and no stale lines.
C_DeathRecap = nil
addon.ShowRecap({ "Vexa" }, { "Vexa" }, { Vexa = 400 })
assert(headline.text == "Vexa" and sub.text == "dealt all 400 of the damage you took", sub.text)
card.scripts.OnEnter(card)
assert(not has("THE LAST BLOWS · YOUR HEALTH AFTER") and not has("Grimtusk"))
assert(has("400  |cffc9a45c100%|r") and has("HAD YOU IN THEIR SIGHTS · 1"))
assert(has("Vexa goes on your grudge list"))

-- Only players who had you targeted: no shares to show.
addon.ShowRecap({ "Thistlewhisper", "Vexa" }, {}, {})
assert(headline.text == "Thistlewhisper")
assert(sub.text == "had you in their sights as you died, with 1 other", sub.text)
assert(addon.RecapShown().closedHeight == 14 + 16 + headline:GetStringHeight() + 3 + sub:GetStringHeight() + 14,
    "no bar, no room for one")
assert(not bar.shown)

-- The killing blow from the damage meter: no hit amount, but its overkill.
addon.ShowRecap({}, { "Grimtusk" }, { Grimtusk = 900 },
    { name = "Grimtusk", spell = "Eviscerate", overkill = 412, fromMeter = true }, "no recap events; blow from the meter")
assert(headline.text == "Grimtusk")
assert(sub.text == "killing blow · Eviscerate · overkill 412 · 900 taken in all", sub.text)

-- When no ID has events, the note says what the IDs answered, and the log
-- gets the recap's functions once.
local gate = {}
addon.GateProbe = function(key, value) gate[key] = value end
C_DeathRecap = { HasRecapEvents = function() return false end, GetRecapEvents = noop }
local none, why = addon.FetchRecapKiller()
assert(none == nil and why == "no recap events (ids 2-201: 200 no, 0 hidden, 0 errors)", why)
assert(gate.recap_api == "GetRecapEvents, HasRecapEvents", gate.recap_api)
C_DeathRecap.HasRecapEvents = function(i)
    if i % 2 == 0 then return secret end
    error("refused", 0)
end
none, why = addon.FetchRecapKiller()
assert(why == "no recap events (ids 2-201: 0 no, 100 hidden, 100 errors, first: refused)", why)
print("death recap tests passed")
