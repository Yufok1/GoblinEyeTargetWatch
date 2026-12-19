local _, addon = ...

-- One private caller, three tiers. Warning: enemies newly on you. Caution:
-- healer pressure, a returning killer, a close vanish, a wave of new enemies,
-- the team's target. Everything else stays on screen only. Calls speak only
-- when things get worse; silence means nothing new. With speech off the same
-- calls, under the same gaps and limits, show on the alert strip with a
-- short sound instead, and so do they when WoW will not speak them. Each
-- call and how it went out is kept in the saved callLog.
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

-- Every call that goes out and how it went: spoken, chimed, or shown on the
-- alert strip only, and why. The saved callLog keeps the last 100, so a
-- fight that seemed quiet can be read afterwards.
local function where()
    if addon.InPvpInstance and addon.InPvpInstance() then return "battleground" end
    if addon.InPveInstance and addon.InPveInstance() then return "instance" end
    return "world"
end

local function logCall(phrase, how)
    local db = GoblinEyeTargetWatchDB
    if type(db) ~= "table" then return end
    if type(db.callLog) ~= "table" then db.callLog = {} end
    local log = db.callLog
    log[#log + 1] = ("%s%s · %s (%s)"):format(date("%m-%d %H:%M:%S "), phrase, how, where())
    while #log > 100 do table.remove(log, 1) end
end

-- WoW's own report on a spoken line, added to that line in the log.
local function noteSpoken(note)
    local log = GoblinEyeTargetWatchDB and GoblinEyeTargetWatchDB.callLog
    if type(log) ~= "table" then return end
    for i = #log, math.max(1, #log - 5), -1 do
        local line = log[i]
        if type(line) == "string" and line:find(" · spoken (", 1, true) and not line:find(" → ", 1, true) then
            log[i] = line .. " → " .. note
            return
        end
    end
end

-- The sound for a call that is not spoken. One sound per moment: none within
-- two seconds of the last one, or three of a banner's own sound. In
-- battlegrounds and arenas only calls about you sound, unless player alerts
-- are turned on there. Returns how the call went out.
local warningChime = SOUNDKIT and SOUNDKIT.RAID_WARNING or 8959
local cautionChime = SOUNDKIT and SOUNDKIT.MAP_PING or 3175
local lastChime = -10

local function chime(tier)
    if not PlaySound then return "shown only (WoW gave no sound call)" end
    if not addon.Get("alertSound") then return "shown only (alert sounds off)" end
    local now = GetTime()
    if now - lastChime < 2 or now - (addon.lastAlertSoundAt or -10) < 3 then return "shown only (a sound just played)" end
    if tier ~= "warning" and addon.InPvpInstance() and not addon.Get("pvpAlerts") then
        return "shown only (battleground player alerts off)"
    end
    lastChime = now
    pcall(PlaySound, tier == "warning" and warningChime or cautionChime, "Master")
    return "chimed"
end

-- Says the call, or with speech off sounds it. When WoW will not speak it
-- (no voice), it sounds instead of going missing. Returns whether the call
-- went out, and whether it was spoken.
local function deliver(phrase, tier)
    if addon.Get("speech") then
        if say(phrase) then
            logCall(phrase, "spoken")
            return true, true
        end
        logCall(phrase, "voice refused, " .. chime(tier))
        return true, false
    end
    logCall(phrase, chime(tier))
    return true, false
end

-- WoW reports each line it plays or fails to play; the report goes on the
-- call's log line, in the gate log as a count, and in chat after a voice test.
local tts, testAt = { started = 0, finished = 0, failed = 0 }, nil
local function readable(...)
    local parts = {}
    for i = 1, select("#", ...) do
        local v = select(i, ...)
        parts[#parts + 1] = (v == nil and "nil") or (issecretvalue(v) and "secret") or tostring(v)
    end
    return table.concat(parts, ",")
end
local ttsEvents = {
    VOICE_CHAT_TTS_PLAYBACK_STARTED = "started",
    VOICE_CHAT_TTS_PLAYBACK_FINISHED = "finished",
    VOICE_CHAT_TTS_PLAYBACK_FAILED = "failed",
}
local ttsFrame = CreateFrame("Frame")
local registered = 0
for event in pairs(ttsEvents) do
    if pcall(ttsFrame.RegisterEvent, ttsFrame, event) then registered = registered + 1 end
end
ttsFrame:SetScript("OnEvent", function(_, event, ...)
    local kind = ttsEvents[event]
    if not kind then return end
    tts[kind] = tts[kind] + 1
    local args = readable(...)
    if addon.GateProbe then
        addon.GateProbe("tts_playback", ("started %d, finished %d, failed %d; last %s (%s)"):format(
            tts.started, tts.finished, tts.failed, kind, args))
    end
    if kind == "finished" then return end
    if testAt and GetTime() - testAt < 8 then
        print(kind == "started" and "Goblin Eye: WoW says it is playing the voice check."
            or ("Goblin Eye: WoW could not play the voice check (%s)."):format(args))
        testAt = nil
    elseif kind == "started" then
        noteSpoken("WoW played it (" .. args .. ")")
    else
        noteSpoken("WoW failed to play it (" .. args .. ")")
    end
end)

-- /gewatch voice: says a test line and prints what WoW reports.
function addon.TestVoice()
    local settings = C_TTSSettings
    local id = voice()
    local volume = settings and call(settings.GetSpeechVolume)
    local rate = settings and call(settings.GetSpeechRate)
    print(("Goblin Eye voice: speech %s, voice %s, WoW text-to-speech volume %s, rate %s, playback reports %s."):format(
        addon.Get("speech") and "on" or "off", id and tostring(id) or "none found",
        volume and tostring(volume) or "unknown", rate and tostring(rate) or "unknown",
        registered > 0 and "on" or "unavailable"))
    if not id then
        print("Goblin Eye: WoW gives no text-to-speech voice, so callouts chime instead of speaking.")
        return
    end
    testAt = GetTime()
    if say("Goblin Eye voice check") then
        print("Goblin Eye: WoW took the line. Heard nothing? Check WoW's Text to Speech volume and your sound output.")
    else
        testAt = nil
        print("Goblin Eye: WoW refused the line, so callouts chime instead of speaking.")
    end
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
    if addon.Get("speech") and C_VoiceChat and C_VoiceChat.StopSpeakingText then
        pcall(C_VoiceChat.StopSpeakingText)
    end
    local sent, spoke = deliver(phrase, "warning")
    if sent then
        lastUrgentAt = now
        lastSpoken = now
        nextWarning = math.max(nextWarning, now + 2)
        nextCall = math.max(nextCall, now + 5)
        if addon.ShowCaption then addon.ShowCaption(phrase, "warning", nil, not spoke) end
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
    extra = extra or {}
    local warning, warned = warningCall(now, enemies, check, now >= nextWarning), nil
    if warning then
        stopSpeech()
        local sent, spoke = deliver(warning.phrase, "warning")
        if sent then
            lastSpoken = now
            nextWarning = now + 2
            nextCall = math.max(nextCall, now + math.max(5, 2 + #warning.phrase * 0.09))
            saidAt[warning.phrase] = now
            if addon.ShowCaption then addon.ShowCaption(warning.phrase, "warning", warning.label, not spoke) end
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
        local sent, spoke = deliver(best.phrase, "caution")
        if sent then
            lastSpoken = now
            best.announced = best.level or true
            for i = #events, 1, -1 do
                if events[i] == best then table.remove(events, i) end
            end
            nextCall = now + math.max(highUrgency and 4 or 7, 2 + #best.phrase * 0.09)
            if not highUrgency then recentCalls[#recentCalls + 1] = now end
            saidAt[best.phrase] = now
            if addon.ShowCaption then addon.ShowCaption(best.phrase, "caution", best.label, not spoke) end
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
        local sent, spoke = deliver(best.phrase, "caution")
        if sent then
            lastSpoken = now
            for i = #events, 1, -1 do
                if events[i] == best then table.remove(events, i) end
            end
            nextCall = now + math.max(highUrgency and 4 or 7, 2 + #best.phrase * 0.09)
            if not highUrgency then recentCalls[#recentCalls + 1] = now end
            saidAt[best.phrase] = now
            if addon.ShowCaption then addon.ShowCaption(best.phrase, "caution", best.label, not spoke) end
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
