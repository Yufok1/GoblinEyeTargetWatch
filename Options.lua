local _, addon = ...

-- Every option's default. A saved value of nil means the default, so older
-- saves and fresh installs behave the same.
addon.defaults = {
    spareSlots = 12, alarm = true, rares = true,
    alertSound = true, alarmGap = 120, vanish = true, vanishRange = 30, pvpAlerts = false, speech = false, recap = true,
    -- Goblin Tech by default (asked in game, 2026-12-18).
    scale = 100, bgOpacity = 20, look = "tech", locked = false, plateNumbers = true, hoverFx = "full", redPlateNames = true,
    -- "grid": compact cells like raid frames (asked in game, 2026-12-15);
    -- "list": the full-width rows. Three columns: with the timer rows, two
    -- ran too far down the screen and four was too wide (asked in game, 2026-12-16).
    layout = "grid", gridColumns = 3,
    cyclePacks = true, kickChip = true, kickSpell = "", tankLoose = "auto",
    watchStrip = false, focusStrip = true, threatSounds = true, playerHold = 5, burstAlert = true,
    -- Options-page values kept elsewhere (settings.hidden, settings.playersOnly
    -- and settings.radarOnly); listed so the page's Defaults button restores them.
    shown = true, view = "targets",
}

function addon.Get(key)
    local db = GoblinEyeTargetWatchDB
    local value = db and db[key]
    if value == nil then return addon.defaults[key] end
    return value
end

local function store(key, value)
    GoblinEyeTargetWatchDB = GoblinEyeTargetWatchDB or {}
    GoblinEyeTargetWatchDB[key] = value
end

-- Battlegrounds and arenas.
function addon.InPvpInstance()
    if not IsInInstance then return false end
    local _, kind = IsInInstance()
    return not issecretvalue(kind) and (kind == "pvp" or kind == "arena")
end

-- Dungeons and raids (no enemy players).
function addon.InPveInstance()
    if not IsInInstance then return false end
    local _, kind = IsInInstance()
    return not issecretvalue(kind) and (kind == "party" or kind == "raid")
end

-- Context key: bg / party / raid / ow / secret (never merges dungeons into ow).
function addon.InstanceContext()
    if type(IsInInstance) ~= "function" then return "ow" end
    local ok, inInst, kind = pcall(IsInInstance)
    if not ok then return "err" end
    if issecretvalue(inInst) or issecretvalue(kind) then return "secret" end
    if kind == "pvp" or kind == "arena" then return "bg" end
    if kind == "party" or kind == "raid" then return kind end
    return "ow"
end

-- Options → AddOns → Goblin Eye. Each control reads the live setting when
-- shown and applies a change at once (or after combat, where WoW requires
-- it), quietly: the slash commands are the ones that print.
local category

local function build()
    if category or not (Settings and Settings.RegisterVerticalLayoutCategory and Settings.RegisterProxySetting) then
        return
    end
    local cat, layout = Settings.RegisterVerticalLayoutCategory("Goblin Eye")
    category = cat
    local VarType = Settings.VarType or {}

    local function header(text)
        if layout and CreateSettingsListSectionHeaderInitializer then
            pcall(function() layout:AddInitializer(CreateSettingsListSectionHeaderInitializer(text)) end)
        end
    end

    local function register(key, varType, label, get, apply)
        local variable = "GOBLIN_EYE_" .. key:upper()
        local last
        local function set(value)
            -- The same change can arrive twice (setter and callback).
            if value == nil or (value == last and value == get()) then return end
            last = value
            apply(value)
        end
        local setting = Settings.RegisterProxySetting(cat, variable, varType, label, addon.defaults[key], get, set)
        -- Some clients only report changes through this callback.
        if Settings.SetOnValueChangedCallback then
            Settings.SetOnValueChangedCallback(variable, function(_, _, value) set(value) end)
        end
        return setting
    end

    local function plain(key) return function() return addon.Get(key) end end
    local function save(key) return function(value) store(key, value) end end

    local function checkbox(key, label, tooltip, get, apply)
        local setting = register(key, VarType.Boolean, label, get or plain(key), apply or save(key))
        local create = Settings.CreateCheckbox or Settings.CreateCheckBox
        create(cat, setting, tooltip)
        return setting
    end

    local function dropdown(key, varType, label, tooltip, choices, get, apply)
        local setting = register(key, varType, label, get or plain(key), apply or save(key))
        local create = Settings.CreateDropdown or Settings.CreateDropDown
        create(cat, setting, function()
            local container = Settings.CreateControlTextContainer()
            for _, choice in ipairs(choices) do container:Add(choice[1], choice[2]) end
            return container:GetData()
        end, tooltip)
        return setting
    end

    -- A slider where the client has one; otherwise a list of the same steps.
    local function slider(key, label, tooltip, low, high, step, text, get, apply)
        local setting = register(key, VarType.Number, label, get or plain(key), apply or save(key))
        local made = Settings.CreateSlider and Settings.CreateSliderOptions and pcall(function()
            local options = Settings.CreateSliderOptions(low, high, step)
            if options.SetLabelFormatter and MinimalSliderWithSteppersMixin and MinimalSliderWithSteppersMixin.Label then
                options:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right, text)
            end
            Settings.CreateSlider(cat, setting, options, tooltip)
        end)
        if not made then
            local create = Settings.CreateDropdown or Settings.CreateDropDown
            create(cat, setting, function()
                local container = Settings.CreateControlTextContainer()
                for value = low, high, step do container:Add(value, text(value)) end
                return container:GetData()
            end, tooltip)
        end
        return setting
    end

    local function button(label, caption, tooltip, onClick)
        if layout and CreateSettingsButtonInitializer then
            layout:AddInitializer(CreateSettingsButtonInitializer(label, caption, onClick, tooltip, true))
        end
    end

    local function yards(v) return ("%d yd"):format(v) end
    local function seconds(v)
        if v < 60 then return ("%d s"):format(v) end
        if v % 60 == 0 then return ("%d min"):format(v / 60) end
        return ("%d min %d s"):format(math.floor(v / 60), v % 60)
    end

    header("Window")
    checkbox("shown", "Show radar", "Show the enemy list.",
        function() return not (GoblinEyeTargetWatchDB and GoblinEyeTargetWatchDB.hidden) end,
        function(value) addon.SetShown(value) end)
    dropdown("view", VarType.String, "What to list", "Which enemies get rows, and whether a click targets them.", {
        { "targets", "Enemies: players and NPCs, click to target" },
        { "players", "Enemy players only, click to target" },
        { "radar", "Display only, no click targeting" },
    }, function() return addon.CurrentView() end, function(value) addon.SetView(value) end)
    dropdown("layout", VarType.String, "Layout",
        "Raid frames: small cells in a grid, filled with health in the enemy's color. List: one wide row per enemy with every detail. Applied outside combat.", {
        { "grid", "Raid frames (compact grid)" },
        { "list", "List (full rows)" },
    }, nil, function(value) store("layout", value); addon.ApplyLayout() end)
    dropdown("look", VarType.String, "Look",
        "How the radar, its banners and the death recap are drawn. Noir & Gold: warm black, gold rules, engraved capitals. Night Glass: cool smoked glass, steel hairlines, clean condensed letters. Goblin Tech: phosphor green on black, numbers like a terminal's. Ghost: little but light text over the world. Applies at once.", {
        { "noir", "Noir & Gold" },
        { "glass", "Night Glass" },
        { "tech", "Goblin Tech" },
        { "ghost", "Ghost" },
    }, nil, function(value)
        store("look", value)
        if addon.ApplyLook then
            addon.ApplyLook()
            addon.RefreshNow()
        end
    end)
    slider("gridColumns", "Raid frame columns", "How many cells side by side in the Raid frames layout, which holds up to 40 enemies: 4 or 5 columns keep all 40 on screen. Applied outside combat.", 2, 5, 1,
        function(v) return tostring(v) end,
        nil, function(value) store("gridColumns", value); addon.ApplyLayout() end)
    slider("scale", "Window scale", "Size of the enemy list, capped to fit the screen. Applied outside combat.", 50, 150, 5,
        function(v) return ("%d%%"):format(v) end,
        nil, function(value) store("scale", value); addon.ApplyLayout() end)
    slider("bgOpacity", "Background opacity",
        "How solid the window's background is. At 0% only the gold lines, the health fills and the text show over the world; at 100% it is solid. Applies at once.",
        0, 100, 5, function(v) return ("%d%%"):format(v) end,
        nil, function(value) store("bgOpacity", value); if addon.ApplyOpacity then addon.ApplyOpacity() end end)
    checkbox("locked", "Lock window position", "Stop the window from moving when dragged.")
    checkbox("watchStrip", "Watch pin, focus and target",
        "Show row coverage, observed allies, range changes and readable speed. A lost pin fades after four seconds.",
        nil, function(value) store("watchStrip", value); addon.RefreshNow() end)
    checkbox("focusStrip", "Dedicated focus strip",
        "Show a compact strip above the radar for your enemy focus (health, range, cast bar, and KICK chip) whenever it isn't your current target.",
        nil, function(value) store("focusStrip", value); addon.RefreshNow() end)
    slider("playerHold", "Hold departed enemy players",
        "Keep living enemy players dimmed in their row for a few seconds after they leave range so chaotic fights don't shuffle their rows. 0 turns it off.",
        0, 10, 1, function(v) return v == 0 and "Off" or ("%d s"):format(v) end,
        nil, function(value) store("playerHold", value); if value == 0 and addon.ClearHeldPlayers then addon.ClearHeldPlayers() end; addon.RefreshNow() end)
    button("Window position", "Reset", "Move the window back to its starting place.", function() addon.ResetPosition() end)

    header("Targeting")
    slider("spareSlots", "Ready rows for enemies joining a fight", "Hidden rows kept ready so enemies that show up mid-fight stay clickable.", 0, 12, 1,
        function(v) return tostring(v) end, nil, function(value) addon.SetSpares(value) end)
    checkbox("cyclePacks", "Cycle same-named packs",
        "Click any member row to advance through matching targets with a unit reference outside combat. In combat a prepared pack button targets by exact name.",
        nil, function(value) store("cyclePacks", value); addon.RefreshNow() end)
    checkbox("kickChip", "Show KICK chip on casts",
        "Highlight casting enemies that are within your interrupt's range while your interrupt is ready. Use /gewatch kick <spell> to override.",
        nil, function(value) store("kickChip", value); addon.RefreshNow() end)
    dropdown("tankLoose", VarType.String, "Loose mob cues (Tank)",
        "Mark engaged non-player mobs whose target is not you with LOOSE on their row and nameplate.", {
        { "auto", "Auto (Tank role only)" },
        { "on", "Always on" },
        { "off", "Off" },
    }, nil, function(value) store("tankLoose", value); addon.RefreshNow() end)

    header("World markers")
    checkbox("plateNumbers", "Numbers above nameplates", "Show each row's number above its enemy in the world.",
        nil, function(value) store("plateNumbers", value); addon.RefreshNow() end)
    dropdown("hoverFx", VarType.String, "Hovering a row", "What appears on the enemy's nameplate while the mouse is over its row.", {
        { "full", "Brackets, ripple and arrow" },
        { "simple", "Brackets only" },
        { "off", "Nothing" },
    })
    checkbox("redPlateNames", "Red enemy player names on nameplates",
        "WoW's nameplates show enemy player names in white, except in the Legacy style. This makes them red, like the names over their heads. No WoW setting changes.",
        nil, function(value) store("redPlateNames", value); addon.RecolorPlateNames() end)

    header("Alerts")
    checkbox("alarm", "Alerts", "Banners and sounds for enemy players, bounties, rares and treasures.")
    checkbox("alertSound", "Alert sound", "Play a sound with each banner, and with each call shown as text while spoken callouts are off.")
    checkbox("threatSounds", "Distinct sounds for stealth and healers",
        "Play a sharper sound when a Rogue, Druid, or enemy healer enters radar range.")
    checkbox("burstAlert", "Self-burst spike alert",
        "Flash the alert strip red and warn when you lose 25%+ HP in 1.5 seconds (18%+ while CC'd).")
    checkbox("speech", "Spoken callouts",
        "Speak short calls only when things get worse: Ash on you, 3 on you, 2 on healer, 1 incoming, Ash back, Ash vanished, 3 on Ash. Calls about you cut in; the rest wait their turn. Uses your WoW voice settings. Off: the same calls show as text above the radar with a short sound.")
    checkbox("rares", "Rare and treasure alerts", "Banners for rares and treasures on the minimap.")
    checkbox("vanish", "Stealth warning", "Warn when a living enemy player close by suddenly drops off the radar.")
    slider("vanishRange", "Stealth warning range", "How close a vanished player must have been.", 10, 40, 5, yards)
    slider("alarmGap", "Alert again for the same player after", "Time a player must be out of view before alerting again.", 30, 600, 30, seconds)
    checkbox("recap", "Death recap card", "Show a card when WoW identifies the killer or reports enemy player involvement. Click it to close.")
    checkbox("pvpAlerts", "Player alerts in battlegrounds and arenas", "Off by default: big fights would alert constantly. Bounty, rare and treasure alerts are unaffected.")

    -- Nameplate effects. Five controls (asked in game, 2026-12-12: the old
    -- sixteen sliders were "out of control"; the style added the same day). Each reads and writes through
    -- the effects' own settings, the same ones /gewatch fx uses, so the two
    -- always agree. Saved in GoblinEyeTargetWatchDB.nameplateFx.
    local fx = addon.Emanate
    if fx and fx.Set and fx.Get and fx.SETTINGS then
        header("Nameplate effects")
        -- the page's Defaults button sets each control to these
        addon.defaults.fx_enabled, addon.defaults.fx_who, addon.defaults.fx_style = false, "enemies", "mixed"
        local function fxGet(key)
            return function()
                local v = fx.Get(key)
                if v == nil then return addon.defaults["fx_" .. key] end
                return v
            end
        end
        local function fxSet(key) return function(value) fx.Set(key, value) end end
        local shownControls = {}
        local function keep(setting, get) shownControls[#shownControls + 1] = { setting, get } end
        keep(checkbox("fx_enabled", "Nameplate effects", "Elemental fire, claws, teeth and blades coming out of enemy health bars. Off means nothing runs.",
            fxGet("enabled"), fxSet("enabled")), fxGet("enabled"))
        addon.defaults.fx_quiet = false
        keep(checkbox("fx_quiet", "Quiet effects", "Skip ambient decorations and keep combat signals and reactions.",
            fxGet("quiet"), fxSet("quiet")), fxGet("quiet"))
        -- size and brightness, shown in percent (100% = as designed)
        for _, st in ipairs(fx.SETTINGS) do
            local key, k = "fx_" .. st.key, st.scale
            addon.defaults[key] = math.floor(st.default * k + 0.5)
            local function get() return math.floor((fx.Get(st.key) or st.default) * k + 0.5) end
            keep(slider(key, st.label, st.tip, math.floor(st.low * k + 0.5), math.floor(st.high * k + 0.5),
                math.max(1, math.floor(st.step * k + 0.5)),
                function(v) return fx.SettingText(st, v / k) end,
                get, function(value) fx.Set(st.key, value / k) end), get)
        end
        keep(dropdown("fx_who", VarType.String, "On which plates", "Every enemy, or only your target.", {
            { "enemies", "Every enemy" },
            { "target", "Only your target" },
        }, fxGet("who"), fxSet("who")), fxGet("who"))
        keep(dropdown("fx_style", VarType.String, "Style", "How the effects are drawn: all in characters, shapes in strokes of light with characters round them, or all light.", {
            { "characters", "Characters" },
            { "mixed", "Mixed" },
            { "glow", "Glow" },
        }, fxGet("style"), fxSet("style")), fxGet("style"))
        button("Nameplate effects", "Reset", "Put the nameplate effect settings back to how they were designed.", function()
            fx.Reset()
            -- show the new values on the open page
            for _, c in ipairs(shownControls) do
                if c[1] and c[1].SetValue then pcall(c[1].SetValue, c[1], c[2]()) end
            end
            print("Goblin Eye: nameplate effect settings reset.")
        end)
    end

    header("Grudges")
    button("Players who killed you", "Show in chat", "List the grudge list in the chat window.", function() print(addon.GrudgeSummary()) end)
    button("Grudge list", "Clear", "Forget every recorded grudge.", function()
        addon.ClearGrudges()
        print("Goblin Eye: grudge list cleared.")
    end)

    Settings.RegisterAddOnCategory(cat)
end

function addon.OpenOptions()
    build()
    if category and Settings.OpenToCategory and category.GetID and pcall(Settings.OpenToCategory, category:GetID()) then
        return
    end
    print("Goblin Eye: open Options, then AddOns, then Goblin Eye.")
end

local loader = CreateFrame("Frame")
loader:RegisterEvent("PLAYER_LOGIN")
loader:SetScript("OnEvent", function(self, event)
    self:UnregisterEvent(event)
    build()
end)
