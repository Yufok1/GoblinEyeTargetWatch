local _, addon = ...

-- One private caller, three tiers. Warning: enemies newly on you. Caution:
-- healer pressure, a returning killer, a close vanish, a wave of new enemies,
-- the team's target. Everything else stays on screen only. Calls speak only
-- when things get worse; silence means nothing new. With speech off the same
-- calls, under the same gaps and limits, show on the alert strip with a
-- short sound instead.
local previous, nextCall = {}, 0
local onYouPrev, lastOnYou, rearmed = {}, {}, {}
local level, clearSamples, nextWarning = 0, 0, 0
local recentCalls, saidAt, events = {}, {}, {}

local function number(value)
    return not issecretvalue(value) and type(value) == "number" and value or nil
end

local function call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, value = pcall(fn, ...)
    if ok then return number(value) end
end

-- The voice chosen in WoW's text-to-speech settings, else the first voice.
local function voice()
    local settings = C_TTSSettings
    local kind = Enum and Enum.TtsVoiceType and Enum.TtsVoiceType.Standard
    local id = settings and kind and call(settings.GetVoiceOptionID, kind)
    if id then return id end
    local ok, voices = pcall(C_VoiceChat.GetTtsVoices)
    if ok and not issecretvalue(voices) and type(voices) == "table" and type(voices[1]) == "table" then
        return number(voices[1].voiceID)
    end
end

local function say(phrase)
    if not (C_VoiceChat and C_VoiceChat.SpeakText) then return false end
    local id = voice()
    if not id then return false end
    local settings = C_TTSSettings
    local rate = settings and call(settings.GetSpeechRate) or 0
    local volume = settings and call(settings.GetSpeechVolume) or 100
    local ok, accepted = pcall(C_VoiceChat.SpeakText, id, phrase, rate, volume, false)
    return ok and accepted ~= false
end

-- The sound for a call when speech is off. One sound per moment: none within
-- two seconds of the last one, or three of a banner's own sound. In
-- battlegrounds and arenas only calls about you sound, unless player alerts
-- are turned on there.
local warningChime = SOUNDKIT and SOUNDKIT.RAID_WARNING or 8959
local cautionChime = SOUNDKIT and SOUNDKIT.MAP_PING or 3175
local lastChime = -10

local function chime(tier)
    if not (PlaySound and addon.Get("alertSound")) then return end
    local now = GetTime()
    if now - lastChime < 2 or now - (addon.lastAlertSoundAt or -10) < 3 then return end
    if tier ~= "warning" and addon.InPvpInstance() and not addon.Get("pvpAlerts") then return end
    lastChime = now
    pcall(PlaySound, tier == "warning" and warningChime or cautionChime, "Master")
end

-- Says the call, or with speech off sounds it. True when the call went out.
local function deliver(phrase, tier)
    if addon.Get("speech") then return say(phrase) end
    chime(tier)
    return true
end

function addon.ResetTargetVoice()
    previous = {}
    onYouPrev, lastOnYou, rearmed = {}, {}, {}
    level, clearSamples = 0, 0
    recentCalls, saidAt, events = {}, {}, {}
end

-- One-off calls from other parts of the radar ("Ash back", "Ash vanished").
-- They wait at most three seconds for a free moment, then drop.
function addon.VoiceEvent(phrase, weight, label)
    if not addon.Get("alarm") then return end
    events[#events + 1] = {phrase = phrase, weight = weight, label = label, at = GetTime()}
end

local lastUrgentAt, lastSpoken = 0, 0
function addon.SpeakUrgent(phrase)
    if not addon.Get("alarm") then return end
    local now = GetTime()
    if now - lastUrgentAt < 8 then return end
    local speech = addon.Get("speech")
    if speech then
        if not (C_VoiceChat and C_VoiceChat.SpeakText and voice()) then return end
        if C_VoiceChat.StopSpeakingText then pcall(C_VoiceChat.StopSpeakingText) end
    end
    if deliver(phrase, "warning") then
        lastUrgentAt = now
        lastSpoken = now
        nextWarning = math.max(nextWarning, now + 2)
        nextCall = math.max(nextCall, now + 5)
        if addon.ShowCaption then addon.ShowCaption(phrase, "warning", nil, not speech) end
    end
end

-- The class word where WoW or the scoreboard gives it, else the first name.
local function spoken(enemy)
    local word = addon.ClassWord and addon.ClassWord(enemy.plate)
    if word then return word end
    if enemy.name then return enemy.name:match("^%S+") or enemy.name end
    return "enemy " .. enemy.key.label
end

local function stopSpeech()
    if not addon.Get("speech") then return end
    if C_VoiceChat and C_VoiceChat.StopSpeakingText then pcall(C_VoiceChat.StopSpeakingText) end
end

-- Warning tier. An enemy counts once it is on you two samples in a row. One
-- enemy is named; two or more are counted. A count speaks only when it rises
-- past the last one called, and resets after three samples with nobody on
-- you, or once it falls two below. An enemy is named again only after ten
-- seconds off you.
local function warningCall(now, enemies, check, ready)
    local current, currentList, confirmed = {}, {}, {}
    for _, enemy in ipairs(enemies) do
        local targetingYou = enemy.targetingYou
        if targetingYou == nil then
            targetingYou = check(UnitIsUnit, enemy.targetToken or (enemy.plate .. "target"), "player")
        end
        if targetingYou then
            local key = enemy.key
            current[key] = true
            currentList[#currentList + 1] = enemy
            local before = lastOnYou[key]
            if not before or now - before >= 10 then rearmed[key] = true end
            lastOnYou[key] = now
            if onYouPrev[key] then confirmed[#confirmed + 1] = enemy end
        end
    end
    onYouPrev = current
    for key, seen in pairs(lastOnYou) do
        if now - seen > 60 then lastOnYou[key], rearmed[key] = nil, nil end
    end
    -- If someone is already confirmed on you and a 2nd+ piles on, escalate at once.
    if #confirmed >= 1 and #currentList > #confirmed then
        confirmed = currentList
    end
    local n = #confirmed
    if n == 0 then
        clearSamples = clearSamples + 1
        if clearSamples >= 3 then level = 0 end
        return
    end
    clearSamples = 0
    if n <= level - 2 then level = n end
    -- Inside the two-second gap nothing is used up; the call waits.
    if not ready then return end
    if n >= 2 and n > level then
        level = n
        for _, enemy in ipairs(confirmed) do rearmed[enemy.key] = nil end
        return {phrase = n .. " on you", tier = "warning"}
    elseif n == 1 and level <= 1 and rearmed[confirmed[1].key] then
        local enemy = confirmed[1]
        level, rearmed[enemy.key] = 1, nil
        return {phrase = spoken(enemy) .. " on you", tier = "warning", label = enemy.key.label}
    end
end

-- Cautions share a seven-second gap and at most three per thirty seconds.
local function cautionAllowed(now)
    if now < nextCall then return false end
    local count = 0
    for i = #recentCalls, 1, -1 do
        if now - recentCalls[i] <= 30 then count = count + 1 else table.remove(recentCalls, i) end
    end
    return count < 3
end

-- The same words wait twenty seconds before they can be said again.
local function fresh(now, phrase)
    return not (saidAt[phrase] and now - saidAt[phrase] < 20)
end

-- extra: { healer = confirmed healer pressure, wave = new enemies arriving }.
function addon.UpdateTargetVoice(now, enemies, alliesByEnemy, focus, check, extra)
    if not addon.Get("alarm") then
        addon.ResetTargetVoice()
        return
    end
    local keep = not addon.Get("speech")
    extra = extra or {}
    local warning, warned = warningCall(now, enemies, check, now >= nextWarning), nil
    if warning then
        stopSpeech()
        if deliver(warning.phrase, "warning") then
            lastSpoken = now
            nextWarning = now + 2
            nextCall = math.max(nextCall, now + math.max(5, 2 + #warning.phrase * 0.09))
            saidAt[warning.phrase] = now
            if addon.ShowCaption then addon.ShowCaption(warning.phrase, "warning", warning.label, keep) end
            warned = warning.phrase
        end
    end
    local current = {}
    local healer, wave = extra.healer, extra.wave
    for _, enemy in ipairs(enemies) do
        local allies = alliesByEnemy[enemy.key]
        if allies and #allies >= 2 and enemy.key == focus then
            current.focus = {key = enemy.key, who = "team", weight = 3, label = enemy.key.label,
                phrase = #allies .. " on " .. spoken(enemy)}
        end
    end
    if healer then
        current.healer = {key = healer.unit, who = "healer", weight = 3.5, level = healer.count,
            instant = true, phrase = healer.count .. " on healer"}
    end
    if wave then
        local wavePhrase = (wave.count == 1 and wave.label) and (wave.label .. " incoming") or (wave.count .. " incoming")
        current.wave = {key = wave.id, who = "wave", weight = 3.2, instant = true,
            phrase = wavePhrase}
    end
    local best
    for kind, item in pairs(current) do
        local old = previous[kind]
        local same = old and old.key == item.key and old.who == item.who and now - old.seen <= 2
        if same then item.announced = old.announced end
        local due
        if item.level then due = (item.announced or 0) < item.level else due = not item.announced end
        -- Words said moments ago count as said; they never block a new call.
        if due and not fresh(now, item.phrase) then item.announced, due = item.level or true, false end
        if (same or item.instant) and due and (not best or item.weight > best.weight) then best = item end
        item.seen = now
    end
    previous = current
    if warned then return warned end
    local clock = GetTime()
    for i = #events, 1, -1 do
        local e = events[i]
        if clock - e.at > 3 or not fresh(now, e.phrase) then
            table.remove(events, i)
        elseif not best or e.weight > best.weight then
            best = e
        end
    end
    local highUrgency = best and (best.weight or 0) >= 3.3 and (now - lastSpoken >= 2.5)
    if best and (highUrgency or cautionAllowed(now)) then
        if best.who == "healer" then stopSpeech() end
        if deliver(best.phrase, "caution") then
        lastSpoken = now
        best.announced = best.level or true
        for i = #events, 1, -1 do
            if events[i] == best then table.remove(events, i) end
        end
        nextCall = now + math.max(highUrgency and 4 or 7, 2 + #best.phrase * 0.09)
        if not highUrgency then recentCalls[#recentCalls + 1] = now end
        saidAt[best.phrase] = now
            if addon.ShowCaption then addon.ShowCaption(best.phrase, "caution", best.label, keep) end
            return best.phrase
        end
    end
end

-- F1/F26: Drain queued VoiceEvents inside PvE instances where SampleTeamFocus
-- returns early. Keeps open-world/PvP UpdateTargetVoice priority untouched.
function addon.DrainVoice()
    if not addon.Get("alarm") then
        addon.ResetTargetVoice()
        return
    end
    if #events == 0 then return end
    local now = GetTime()
    local best
    for i = #events, 1, -1 do
        local e = events[i]
        if now - e.at > 3 or not fresh(now, e.phrase) then
            table.remove(events, i)
        elseif not best or e.weight > best.weight then
            best = e
        end
    end
    local highUrgency = best and (best.weight or 0) >= 3.3 and (now - lastSpoken >= 2.5)
    if best and (highUrgency or cautionAllowed(now)) then
        if deliver(best.phrase, "caution") then
            lastSpoken = now
            for i = #events, 1, -1 do
                if events[i] == best then table.remove(events, i) end
            end
            nextCall = now + math.max(highUrgency and 4 or 7, 2 + #best.phrase * 0.09)
            if not highUrgency then recentCalls[#recentCalls + 1] = now end
            saidAt[best.phrase] = now
            if addon.ShowCaption then addon.ShowCaption(best.phrase, "caution", best.label, not addon.Get("speech")) end
            return best.phrase
        end
    end
end

-- G1/Q2: On-demand spoken radar summary (interrupts current speech, always shows caption).
function addon.SpeakSummary(phrase)
    if type(phrase) ~= "string" or phrase == "" then return false end
    local spoke = false
    if addon.Get("speech") then
        stopSpeech()
        spoke = say(phrase)
        if spoke then lastSpoken = GetTime() end
    end
    if addon.ShowCaption then addon.ShowCaption(phrase, "caution") end
    return spoke
end
