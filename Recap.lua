local _, addon = ...

-- Death recap, in Noir & Gold (Noir.lua). On a death with a known killer,
-- damage from players, or players who had you targeted, a small card names
-- who did it: the killing blow when WoW's death recap says, otherwise
-- whoever dealt the most of the damage you took (WoW's damage meter), with
-- every source's share in one gold bar. Hover and the card opens in place
-- to the whole fight: each source with its share and spells, the last hits
-- with your health after each (when WoW's recap has them), who had you in
-- their sights, and who goes on your grudge list. Nothing is cut off: long
-- lines wrap. It closes on a click, when you are alive again, or when the
-- next fight starts.

local Noir = addon.Noir
local C, F = Noir.color, Noir.font
local fightStart, diedAt, lastRecap = nil, nil, 0
-- What WoW's recap gave at the last death, newest hit first, and what the
-- card was shown with.
local hits, maxHealth = {}, nil
local shownWith = nil

local function readable(value, kind)
    return not issecretvalue(value) and value ~= nil and (not kind or type(value) == kind)
end

local function kind(value)
    if issecretvalue(value) then return "hidden" end
    if value == nil then return "none" end
    return type(value)
end

local function number(value)
    return readable(value, "number") and value or nil
end

local function short(n)
    if n >= 1e6 then return ("%.1fm"):format(n / 1e6) end
    if n >= 1e3 then return ("%.1fk"):format(n / 1e3) end
    return ("%d"):format(n)
end

-- Colors inside strings follow the look: Noir.Hex reads its current colors.
local hex = Noir.Hex

local WIDTH, PAD = 320, 16
local INNER = WIDTH - 2 * PAD
local TOP, BOTTOM = 14, 14

local card = CreateFrame("Button", "GoblinEyeDeathRecap", UIParent)
card:SetSize(WIDTH, 100)
card:SetFrameStrata("HIGH")
card:SetClampedToScreen(true)
card:RegisterForClicks("AnyUp")
card:SetScript("OnClick", function(self) self:Hide() end)
card:Hide()
card.parts = Noir.Panel(card, { cornerSize = 12 })
card.entrance = Noir.Entrance(card, 0.45, 10)

local function measure(text, fallback)
    local ok, h = pcall(text.GetStringHeight, text)
    return (ok and number(h) and h > 0) and math.ceil(h) or fallback
end

-- The card as it opens: YOU DIED and the fight's length, who did it in
-- large type, one line on how, and the shares of the damage.
local died = Noir.Text(card, F.label, C.blood)
died:SetPoint("TOPLEFT", PAD, -TOP)
died:SetText("YOU DIED")
local fightWord = Noir.Text(card, F.bodyItalic, C.muted)
fightWord:SetPoint("TOPRIGHT", -PAD, -TOP + 3)
fightWord:SetText("fight")
local length = Noir.Text(card, F.body, C.ivory)
length:SetPoint("RIGHT", fightWord, "LEFT", -4, 0)
local headline = Noir.Text(card, F.headline, C.ivoryBright)
headline:SetPoint("TOPLEFT", PAD, -(TOP + 16))
headline:SetWidth(INNER)
headline:SetJustifyH("LEFT")
headline:SetWordWrap(true)
headline:SetMaxLines(2)
local sub = Noir.Text(card, F.bodyItalic, C.soft)
sub:SetPoint("TOPLEFT", headline, "BOTTOMLEFT", 0, -3)
sub:SetWidth(INNER)
sub:SetJustifyH("LEFT")
sub:SetWordWrap(true)
sub:SetMaxLines(3)

local bar = CreateFrame("Frame", nil, card)
bar:SetSize(INNER, 4)
bar:SetPoint("TOPLEFT", sub, "BOTTOMLEFT", 0, -10)
bar:EnableMouse(false)
-- Most damage first, in the look's gold, then darker shades of it (painted
-- on each show, so they follow the look); the fifth holds the rest.
local shareShades = { 0.83, 0.65, 0.5, 0.38 }
bar.segments = {}
for i = 1, 5 do
    local seg = bar:CreateTexture(nil, "ARTWORK")
    seg:SetHeight(4)
    if i == 1 then Noir.PaintGradient(seg, "HORIZONTAL", C.current, 1, C.gold, 1) end
    seg.grow = Noir.Grow(seg, 1.0, 0.25 + i * 0.06)
    seg:Hide()
    bar.segments[i] = seg
end

-- The whole fight, under the shares while the pointer is on the card.
local details = CreateFrame("Frame", nil, card)
details:SetWidth(WIDTH)
details:SetHeight(1)
details:EnableMouse(false)
details:Hide()
local pool = { text = {}, line = {}, ornament = {} }
local used = { text = 0, line = 0, ornament = 0 }
local cursor = 0

local function poolText(font, c, width, justify, wrap)
    used.text = used.text + 1
    local t = pool.text[used.text]
    if not t then
        t = Noir.Text(details, font, c)
        pool.text[used.text] = t
    end
    t:SetFontObject(font)
    t:SetTextColor(c[1], c[2], c[3], 1)
    t:SetShadowColor(0, 0, 0, 0.95)
    t:SetShadowOffset(1, -1)
    t:ClearAllPoints()
    t:SetWidth(width or INNER)
    t:SetJustifyH(justify or "LEFT")
    t:SetWordWrap(wrap and true or false)
    t:SetMaxLines(wrap and 6 or 1)
    t:Show()
    return t
end

-- A line of text across the card at the cursor, moving it down.
local function write(text, font, c, opts)
    opts = opts or {}
    local t = poolText(font, c, opts.width or (INNER - (opts.indent or 0)), opts.justify, opts.wrap)
    t:SetText(text)
    t:SetPoint("TOPLEFT", details, "TOPLEFT", PAD + (opts.indent or 0), -cursor)
    local h = measure(t, opts.fallback or 14)
    if not opts.keep then cursor = cursor + h end
    return t, h
end

-- The same line's right end: right-aligned, same top, cursor unmoved.
local function writeRight(text, font, c, width)
    local t = poolText(font, c, width or 96, "RIGHT", false)
    t:SetText(text)
    t:SetPoint("TOPRIGHT", details, "TOPRIGHT", -PAD, -cursor)
    return t, measure(t, 14)
end

local function poolLine(width, c, alpha)
    used.line = used.line + 1
    local t = pool.line[used.line]
    if not t then
        t = details:CreateTexture(nil, "ARTWORK")
        t:SetHeight(1)
        pool.line[used.line] = t
    end
    t:ClearAllPoints()
    t:SetWidth(math.max(1, width))
    t:SetColorTexture(c[1], c[2], c[3], alpha)
    t:Show()
    return t
end

local function section(title)
    cursor = cursor + 12
    used.ornament = used.ornament + 1
    local o = pool.ornament[used.ornament]
    if not o then
        o = Noir.Ornament(details, INNER)
        pool.ornament[used.ornament] = o
    end
    o:ClearAllPoints()
    o:SetPoint("TOPLEFT", details, "TOPLEFT", PAD, -cursor)
    o:Show()
    cursor = cursor + 9 + 9
    write(title, F.label, C.gold, { fallback = 13 })
    cursor = cursor + 7
end

local function hideUnused()
    for i = used.text + 1, #pool.text do pool.text[i]:Hide() end
    for i = used.line + 1, #pool.line do pool.line[i]:Hide() end
    for i = used.ornament + 1, #pool.ornament do pool.ornament[i]:Hide() end
end

-- What hit you, by the recap's event kind: melee and the environment have
-- no spell of their own.
local function hitSpell(event, what)
    if what == "SWING_DAMAGE" then
        return readable(ACTION_SWING, "string") and ACTION_SWING or "Melee"
    end
    if what == "ENVIRONMENTAL_DAMAGE" then
        local env = event.environmentalType
        if readable(env, "string") and env ~= "" then return env:sub(1, 1):upper() .. env:sub(2):lower() end
        return "Environment"
    end
    if readable(event.spellName, "string") and event.spellName ~= "" then return event.spellName end
end

-- The recap's last hits, newest first, each with only what WoW let us read.
local function readHits(api, id, events)
    wipe(hits)
    maxHealth = nil
    if api.GetRecapMaxHealth then
        local ok, value = pcall(api.GetRecapMaxHealth, id)
        if ok and number(value) and value > 0 then maxHealth = value end
    end
    local first = events[1]
    local deathAt = readable(first, "table") and number(first.timestamp)
    for i = 1, math.min(#events, 10) do
        local event = events[i]
        if readable(event, "table") then
            local what = readable(event.event, "string") and event.event or nil
            local source = readable(event.sourceName, "string") and event.sourceName ~= ""
                and (event.sourceName:match("^[^-]+") or event.sourceName) or nil
            if not source and what == "ENVIRONMENTAL_DAMAGE" then source = "Environment" end
            local at = number(event.timestamp)
            hits[#hits + 1] = {
                source = source,
                spell = hitSpell(event, what),
                amount = number(event.amount),
                overkill = number(event.overkill),
                absorbed = number(event.absorbed),
                resisted = number(event.resisted),
                blocked = number(event.blocked),
                critical = readable(event.critical, "boolean") and event.critical or nil,
                health = number(event.currentHP),
                before = deathAt and at and math.max(0, deathAt - at) or nil,
            }
        end
    end
end

-- WoW's own death recap, newest recap first: its newest event is the
-- killing blow. Returns the killer (or nil) and a note for the probe log.
local function recapKiller()
    wipe(hits)
    maxHealth = nil
    local api = C_DeathRecap
    if not (api and api.HasRecapEvents and api.GetRecapEvents) then return nil, "no death recap API" end
    -- Which functions WoW Forever's recap offers, once, for the log.
    if not addon.recapApiLogged and addon.GateProbe then
        addon.recapApiLogged = true
        local names = {}
        pcall(function()
            for key, value in pairs(api) do
                if type(value) == "function" then names[#names + 1] = tostring(key) end
            end
        end)
        table.sort(names)
        addon.GateProbe("recap_api", #names > 0 and table.concat(names, ", ") or "no functions")
    end
    -- Without the combat log WoW gives no recap ID, so the IDs are tried in
    -- order. The tally says what they answered when none had events.
    local id, misses = nil, 0
    local no, hidden, failed, firstError = 0, 0, 0, nil
    for i = lastRecap + 1, lastRecap + 200 do
        local ok, has = pcall(api.HasRecapEvents, i)
        if ok and readable(has) and has then
            id, misses = i, 0
        else
            if not ok then
                failed = failed + 1
                if not firstError and not issecretvalue(has) then firstError = tostring(has) end
            elseif issecretvalue(has) then
                hidden = hidden + 1
            else
                no = no + 1
            end
            misses = misses + 1
            if id and misses >= 5 then break end
        end
    end
    if not id then
        return nil, ("no recap events (ids %d-%d: %d no, %d hidden, %d errors%s)"):format(
            lastRecap + 1, lastRecap + 200, no, hidden, failed, firstError and (", first: " .. firstError) or "")
    end
    lastRecap = id
    local ok, events = pcall(api.GetRecapEvents, id)
    if not ok then return nil, ("recap %d refused"):format(id) end
    if not readable(events, "table") then return nil, ("recap %d %s"):format(id, kind(events)) end
    local event = events[1]
    if not readable(event, "table") then return nil, ("recap %d: newest event %s"):format(id, kind(event)) end
    readHits(api, id, events)
    local note = ("recap %d: %d events, source %s, spell %s, amount %s"):format(
        id, #events, kind(event.sourceName), kind(event.spellName), kind(event.amount))
    if readable(event.sourceName, "string") and event.sourceName ~= "" then
        local bare = event.sourceName:match("^[^-]+") or event.sourceName
        return {
            name = bare,
            spell = readable(event.spellName, "string") and event.spellName or nil,
            amount = readable(event.amount, "number") and event.amount or nil,
        }, note
    end
    return nil, note
end

local function place()
    card:ClearAllPoints()
    local radar = GoblinEyeTargetWatchFrame
    if radar and radar:IsShown() then
        card:SetPoint("TOPLEFT", radar, "TOPRIGHT", 10, 0)
    else
        card:SetPoint("CENTER", UIParent, "CENTER", 0, 160)
    end
end

-- "overkill 412 · critical · 120 absorbed": whatever the recap could say.
local function hitExtras(hit)
    local parts = {}
    if hit.overkill and hit.overkill > 0 then parts[#parts + 1] = "overkill " .. short(hit.overkill) end
    if hit.critical then parts[#parts + 1] = "critical" end
    if hit.absorbed and hit.absorbed > 0 then parts[#parts + 1] = short(hit.absorbed) .. " absorbed" end
    if hit.resisted and hit.resisted > 0 then parts[#parts + 1] = short(hit.resisted) .. " resisted" end
    if hit.blocked and hit.blocked > 0 then parts[#parts + 1] = short(hit.blocked) .. " blocked" end
    return #parts > 0 and table.concat(parts, " · ") or nil
end

local function healthAfter(hit)
    if not (hit.health and maxHealth) then return nil end
    return ("%d%%"):format(math.max(0, math.ceil(hit.health / maxHealth * 100)))
end

local function share(amount, total)
    return math.floor(amount * 100 / total + 0.5)
end

local function joinNames(list)
    if #list <= 1 then return list[1] or "" end
    return table.concat(list, ", ", 1, #list - 1) .. " and " .. list[#list]
end

-- Everything behind the card, laid out once per death; the hover only
-- shows it. Returns its height.
local function buildDetails(data)
    used.text, used.line, used.ornament = 0, 0, 0
    cursor = 0
    local damage, order, total = data.damage, data.order, data.total

    if #order > 0 then
        section(total > 0 and ("WHO STRUCK YOU · %s"):format(short(total)) or "WHO STRUCK YOU")
        local shown = math.min(#order, 8)
        for i = 1, shown do
            local name = order[i]
            local amount = number(damage[name])
            local nameText = poolText(F.bodyBold, C.ivoryBright, nil, "LEFT", false)
            nameText:SetWidth(0)
            nameText:SetText(name)
            nameText:SetPoint("TOPLEFT", details, "TOPLEFT", PAD, -cursor)
            local cap = INNER - 104 - (data.mobs[name] and 64 or 0)
            local okWidth, width = pcall(nameText.GetStringWidth, nameText)
            if not (okWidth and number(width)) or width > cap then nameText:SetWidth(cap) end
            if data.mobs[name] then
                local tag = poolText(F.chip, C.muted, 60, "LEFT", false)
                tag:SetText("CREATURE")
                tag:SetPoint("LEFT", nameText, "RIGHT", 6, 0)
            end
            local right = amount and amount > 0 and total > 0
                and ("%s  |cff%s%d%%|r"):format(short(amount), hex(C.gold), share(amount, total)) or "?"
            writeRight(right, F.body, C.ivory, 100)
            cursor = cursor + measure(nameText, 18) + 3
            poolLine(INNER, C.gold, 0.16):SetPoint("TOPLEFT", details, "TOPLEFT", PAD, -cursor)
            if amount and amount > 0 and total > 0 then
                poolLine(INNER * amount / total, C.goldBright, 0.9):SetPoint("TOPLEFT", details, "TOPLEFT", PAD, -cursor)
            end
            cursor = cursor + 4
            local list = data.spells[name]
            if type(list) == "table" and #list > 0 then
                table.sort(list, function(a, b) return a.amount > b.amount end)
                local parts = {}
                for _, spell in ipairs(list) do parts[#parts + 1] = spell.name .. " " .. short(spell.amount) end
                write(table.concat(parts, " · "), F.bodyItalic, C.muted, { wrap = true })
            end
            cursor = cursor + 8
        end
        if #order > shown then
            local rest = 0
            for i = shown + 1, #order do rest = rest + (number(damage[order[i]]) or 0) end
            write(("and %d more, %s between them"):format(#order - shown, short(rest)), F.bodyItalic, C.muted, { wrap = true })
        end
    end

    if #hits > 0 then
        section(maxHealth and "THE LAST BLOWS · YOUR HEALTH AFTER" or "THE LAST BLOWS")
        for _, hit in ipairs(hits) do
            local when = hit.before and ("-%.1fs  "):format(hit.before) or ""
            local what = (hit.source or "Unknown") .. (hit.spell and (" · " .. hit.spell) or "")
            local after = healthAfter(hit)
            local amount = hit.amount and short(hit.amount) or "?"
            writeRight(("|cff%s%s|r%s"):format(hex(C.blood), amount, after and ("  " .. after) or ""), F.body, C.ivory, 90)
            write(when .. what, F.body, C.ivory, { width = INNER - 94, wrap = true, fallback = 18 })
            local extras = hitExtras(hit)
            if extras then write(extras, F.bodyItalic, C.muted, { indent = 12, wrap = true }) end
            cursor = cursor + 4
        end
    end

    if #data.targeting > 0 then
        section(("HAD YOU IN THEIR SIGHTS · %d"):format(#data.targeting))
        local parts = {}
        for _, name in ipairs(data.targeting) do
            parts[#parts + 1] = name == data.headline and ("|cff%s%s|r"):format(hex(C.named), name) or name
        end
        write(table.concat(parts, ("  |cff%s%s|r  "):format(hex(C.goldDark), Noir.look.sep)), F.body, C.ivory, { wrap = true, fallback = 18 })
    end

    cursor = cursor + 14
    local hint = writeRight("Click to dismiss", F.bodyItalic, C.muted, 100)
    if #data.grudges > 0 then
        local line = (#data.grudges == 1 and "%s goes on your grudge list" or "On your grudge list: %s")
            :format(joinNames(data.grudges))
        write(line, F.bodyItalic, C.muted, { width = INNER - 108, wrap = true })
    else
        cursor = cursor + measure(hint, 16)
    end
    hideUnused()
    return cursor
end

local function setOpen(open)
    if not shownWith then return end
    -- The look changed since this card was built: its colors live inside
    -- the lines, and its fonts may wrap them differently, so build again.
    if open and shownWith.look ~= Noir.lookKey then
        local inside = buildDetails(shownWith)
        details:SetHeight(math.max(1, inside))
        shownWith.openHeight = shownWith.closedHeight + inside
        shownWith.look = Noir.lookKey
    end
    details:SetShown(open)
    card:SetHeight(open and shownWith.openHeight or shownWith.closedHeight)
end

card:SetScript("OnEnter", function() setOpen(true) end)
card:SetScript("OnLeave", function(self)
    if not self:IsMouseOver() then setOpen(false) end
end)
card:SetScript("OnHide", function() details:Hide() end)

function addon.FetchRecapKiller()
    return recapKiller()
end

-- targeting: enemy players that had you targeted as you died. hitters and
-- damage: the meter's players, most damage first, and every source's
-- damage. spells and mobs (optional): MeterKillers' spells per source and
-- creature names.
function addon.ShowRecap(targeting, hitters, damage, preKiller, preNote, spells, mobs)
    local killer, note
    if preNote ~= nil then
        killer, note = preKiller, preNote
    else
        killer, note = recapKiller()
    end
    addon.Probe("death recap: " .. note)
    targeting, hitters = targeting or {}, hitters or {}
    if not addon.Get("recap") or (not killer and #targeting == 0 and #hitters == 0) then return end
    damage, spells, mobs = damage or {}, spells or {}, mobs or {}

    -- Every source, most damage first; players the meter named without an
    -- amount go last.
    local order, listed, total = {}, {}, 0
    for name, amount in pairs(damage) do
        if readable(name, "string") and number(amount) and amount > 0 then
            order[#order + 1] = name
            listed[name] = true
            total = total + amount
        end
    end
    table.sort(order, function(a, b)
        if damage[a] ~= damage[b] then return damage[a] > damage[b] end
        return a < b
    end)
    for _, name in ipairs(hitters) do
        if readable(name, "string") and not listed[name] then
            order[#order + 1] = name
            listed[name] = true
        end
    end

    -- Who did it, and how, in a line.
    local name, how
    if killer then
        name = killer.name
        local parts = { "killing blow" }
        if killer.spell then parts[#parts + 1] = killer.spell end
        if killer.amount then parts[#parts + 1] = short(killer.amount) end
        how = table.concat(parts, " · ")
        local extras = hits[1] and hitExtras(hits[1])
        -- From the meter: no hit amount, but the overkill.
        if not extras and killer.overkill and killer.overkill > 0 then extras = "overkill " .. short(killer.overkill) end
        if extras then how = how .. " · " .. extras end
        if total > 0 then how = how .. (" · %s taken in all"):format(short(total)) end
    elseif total > 0 then
        name = order[1]
        if #order == 1 or damage[name] >= total then
            how = ("dealt all %s of the damage you took"):format(short(total))
        else
            how = ("dealt %d%% of the %s damage you took"):format(share(damage[name], total), short(total))
        end
    elseif #order > 0 then
        name, how = order[1], "the meter names them among those who hit you"
    else
        name = targeting[1]
        local others = #targeting - 1
        how = others > 0 and ("had you in their sights as you died, with %d other%s"):format(others, others == 1 and "" or "s")
            or "had you in their sights as you died"
    end
    headline:SetFontObject(Noir.NameFont(name, "headline"))
    headline:SetText(name)
    sub:SetText(how)

    -- The shares: the four biggest sources and the rest, end to end.
    local segments = {}
    if total > 0 then
        local rest = 0
        for i, source in ipairs(order) do
            local amount = number(damage[source]) or 0
            if i <= 4 then segments[#segments + 1] = amount else rest = rest + amount end
        end
        if rest > 0 then segments[#segments + 1] = rest end
    end
    local gaps = math.max(0, #segments - 1) * 2
    local room, cumulative = INNER - gaps, 0
    for i, seg in ipairs(bar.segments) do
        local amount = segments[i]
        if amount and amount > 0 then
            local from = math.floor(room * cumulative / total + 0.5)
            cumulative = cumulative + amount
            local to = math.floor(room * cumulative / total + 0.5)
            seg:ClearAllPoints()
            seg:SetPoint("TOPLEFT", bar, "TOPLEFT", from + (i - 1) * 2, 0)
            seg:SetWidth(math.max(1, to - from))
            local k = shareShades[i - 1]
            if k then seg:SetColorTexture(C.gold[1] * k, C.gold[2] * k, C.gold[3] * k, 1) end
            seg:Show()
        else
            seg:Hide()
        end
    end
    bar:SetShown(#segments > 0)

    local seconds = fightStart and diedAt and diedAt >= fightStart and diedAt - fightStart
    length:SetText(seconds and ("%d:%02d"):format(math.floor(seconds / 60), math.floor(seconds % 60)) or "")
    length:SetShown(seconds and true or false)
    fightWord:SetShown(seconds and true or false)

    -- The enemy players who go on the grudge list (TargetWatch.lua records
    -- them): those targeting you, the meter's players, and a player killer.
    local grudges, kept = {}, {}
    local function keep(who)
        if readable(who, "string") and who ~= "" and not mobs[who] and not kept[who] then
            kept[who] = true
            grudges[#grudges + 1] = who
        end
    end
    for _, who in ipairs(targeting) do keep(who) end
    for _, who in ipairs(hitters) do keep(who) end
    if killer and damage[killer.name] then keep(killer.name) end

    local closed = TOP + 16 + measure(headline, 34) + 3 + measure(sub, 16) + (bar:IsShown() and (10 + 4) or 0)
    details:ClearAllPoints()
    details:SetPoint("TOPLEFT", card, "TOPLEFT", 0, -closed)
    shownWith = {
        killer = killer, targeting = targeting, damage = damage, order = order, total = total,
        spells = spells, mobs = mobs, grudges = grudges, headline = name, how = how,
        length = seconds and length:GetText() or nil, look = Noir.lookKey,
    }
    local inside = buildDetails(shownWith)
    details:SetHeight(math.max(1, inside))
    shownWith.closedHeight = closed + BOTTOM
    shownWith.openHeight = closed + inside + BOTTOM
    place()
    local wasShown = card:IsShown()
    setOpen(false)
    card:Show()
    if not wasShown and card.entrance then card.entrance:Play() end
    for _, seg in ipairs(bar.segments) do
        if seg.grow and seg:IsShown() then seg.grow:Play() end
    end
    if card:IsMouseOver() then setOpen(true) end
end

-- For the tests and /dump: what the card shows.
function addon.RecapShown()
    return shownWith, card, details, bar
end

local events = CreateFrame("Frame")
for _, event in ipairs({"PLAYER_REGEN_DISABLED", "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST", "PLAYER_ENTERING_WORLD"}) do
    pcall(events.RegisterEvent, events, event)
end
events:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_REGEN_DISABLED" then
        fightStart = GetTime()
        card:Hide()
    elseif event == "PLAYER_DEAD" then
        diedAt = GetTime()
    elseif event == "PLAYER_ALIVE" then
        -- Releasing to a graveyard also fires this; the card stays for ghosts.
        local ok, ghost = pcall(UnitIsGhost, "player")
        if not (ok and readable(ghost) and ghost) then card:Hide() end
    else
        card:Hide()
    end
end)
