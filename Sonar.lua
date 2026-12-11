local _, addon = ...

-- Minimap Sonar (v0.56.0, Hypothesis B — Rings-Only Invariant).
-- INVARIANT: Every overlay vertex lies strictly at (r * cos(a), r * sin(a)) from
-- Minimap CENTER, where r comes ONLY from a range-band, pulse, or vignette distance
-- and a is uniform over 360° (or one rear-camera half-annulus cone when mouselook +
-- camera-distance + orientation gates pass). Zero per-enemy angles, zero fake dots.

local PI, TWO_PI = math.pi, math.pi * 2
local SEGMENTS = 36
local PULSE_PERIOD = 3.2
local LEGIBLE_MIN_PX = 16 -- 30 yd ring must be >= 16 px so zoomed-out minimap stays clean.
local P18_MIN_CAM_ZOOM = 6 -- Minimum GetCameraZoom() for rear-camera half-annulus.

local function pNum(v)
    return not issecretvalue(v) and type(v) == "number" and v or nil
end

local function pBool(v)
    return not issecretvalue(v) and v == true
end

local function pStr(v)
    return not issecretvalue(v) and type(v) == "string" and v or nil
end

local function pTab(v)
    return not issecretvalue(v) and type(v) == "table" and v or nil
end

local function tagVal(ok, v)
    if not ok then return "err" end
    if issecretvalue(v) then return "secret" end
    if v == nil then return "nil" end
    return type(v) == "number" and ("%.1f"):format(v) or tostring(v)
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

local function probeKey(prefix)
    local ctx = addon.InstanceContext()
    local phase = InCombatLockdown() and "combat" or "ooc"
    return ("%s_%s_%s"):format(prefix, ctx, phase), ctx
end

local function logGate(key, sig)
    if addon.GateProbeSet then
        -- Diagnostics.lua splits entries on " | ", so keep sig delimiter-free.
        addon.GateProbeSet(key, tostring(sig):gsub("%s*|%s*", ";"))
    end
end

-- Minimap overlay frame (non-interactive child of Minimap).
local overlay, linesOk, onOverlayUpdate
local pulseRing, bandRings, softRings, vigRings, rearArc = nil, {}, {}, {}, nil
local MAX_BANDS, MAX_VIGS = 4, 3

local function makePolygon(parent, segs, layer, sublevel)
    local segList = {}
    for i = 1, segs do
        local ok, ln = pcall(parent.CreateLine, parent, nil, layer or "OVERLAY", nil, sublevel or 0)
        if not ok or not ln then return nil end
        ln:SetThickness(1.2)
        ln:Hide()
        segList[i] = ln
    end
    return segList
end

local function hidePoly(poly)
    if not poly then return end
    for i = 1, #poly do poly[i]:Hide() end
end

local function drawRing(poly, radius, r, g, b, a, thickness, startAngle, arcSpan)
    if not poly or not radius or radius < 2 or a <= 0.005 then
        hidePoly(poly)
        return
    end
    local n = #poly
    local span = arcSpan or TWO_PI
    local a0 = startAngle or 0
    local step = span / n
    local th = thickness or 1.2
    for i = 1, n do
        local ln = poly[i]
        local ang1 = a0 + (i - 1) * step
        local ang2 = a0 + i * step
        ln:SetThickness(th)
        ln:SetColorTexture(r, g, b, a)
        ln:SetStartPoint("CENTER", overlay, radius * math.cos(ang1), radius * math.sin(ang1))
        ln:SetEndPoint("CENTER", overlay, radius * math.cos(ang2), radius * math.sin(ang2))
        ln:Show()
    end
end

local function ensureOverlay()
    if overlay then return linesOk == true end
    if not Minimap then return false end
    local okF, f = pcall(CreateFrame, "Frame", "GoblinEyeSonarOverlay", Minimap)
    if not okF or not f then
        linesOk = false
        logGate(probeKey("P20"), "frame_err")
        return false
    end
    f:SetAllPoints(Minimap)
    f:SetFrameStrata(Minimap:GetFrameStrata() or "LOW")
    f:SetFrameLevel((Minimap:GetFrameLevel() or 1) + 5)
    f:EnableMouse(false)
    f:Hide()
    overlay = f

    pulseRing = makePolygon(overlay, SEGMENTS, "OVERLAY", 2)
    if not pulseRing then
        linesOk = false
        logGate(probeKey("P20"), "createline_err")
        return false
    end
    for i = 1, MAX_BANDS do
        bandRings[i] = makePolygon(overlay, SEGMENTS, "OVERLAY", 1)
        softRings[i] = makePolygon(overlay, SEGMENTS, "OVERLAY", 0)
    end
    for i = 1, MAX_VIGS do
        vigRings[i] = makePolygon(overlay, SEGMENTS, "OVERLAY", 2)
    end
    rearArc = makePolygon(overlay, 18, "OVERLAY", 1)
    linesOk = true
    overlay:SetScript("OnUpdate", onOverlayUpdate)
    logGate(probeKey("P20"), "ok")
    return true
end

-- P8 runtime gate & probe: true-scale minimap view radius + pixel radius.
local function readMinimapScale()
    local kP8 = probeKey("P8")
    if not Minimap then
        logGate(kP8, "no_minimap")
        return nil
    end
    local okVR, vr = false, nil
    if C_Minimap and C_Minimap.GetViewRadius then
        okVR, vr = pcall(C_Minimap.GetViewRadius)
    end
    local okZ, zoom = pcall(Minimap.GetZoom, Minimap)
    local okW, width = pcall(Minimap.GetWidth, Minimap)
    local vrNum = okVR and pNum(vr) or nil
    local wNum = okW and pNum(width) or nil
    local zNum = okZ and pNum(zoom) or nil
    local sig = ("vr=%s,z=%s,w=%s"):format(tagVal(okVR, vr), tagVal(okZ, zoom), tagVal(okW, width))
    logGate(kP8, sig)
    if not vrNum or vrNum <= 0 or not wNum or wNum <= 0 then return nil end
    local pxR = wNum * 0.5
    local pxPerYd = pxR / vrNum
    return vrNum, pxR, pxPerYd
end

-- P9 runtime gate & probe: facing, mouselook, rotateMinimap, camera zoom.
local function readOrientation()
    local kP9 = probeKey("P9")
    local okF, facing = pcall(GetPlayerFacing)
    local okML, ml = pcall(IsMouselooking)
    local okCZ, cz = pcall(GetCameraZoom)
    local rot = GetCVar and GetCVar("rotateMinimap") or "0"
    local fNum = okF and pNum(facing) or nil
    local czNum = okCZ and pNum(cz) or nil
    local mlOn = okML and pBool(ml) or false
    logGate(kP9, ("f=%s,ml=%s,rot=%s,cz=%s"):format(
        tagVal(okF, facing), tostring(mlOn), tostring(rot), tagVal(okCZ, cz)))
    return fNum, mlOn, rot == "1", czNum
end

-- P13 + P19 runtime gate & probe (open world only): exact vignette yard distances.
local function readVignetteDistances(ctx, viewRadius)
    if ctx ~= "ow" then return {} end
    if not (C_VignetteInfo and C_VignetteInfo.GetVignettes and C_VignetteInfo.GetVignettePosition
        and C_Map and C_Map.GetBestMapForUnit and C_Map.GetPlayerMapPosition and C_Map.GetMapWorldSize) then
        return {}
    end
    local kP13 = probeKey("P13")
    local kP19 = probeKey("P19")
    local okMap, mapID = pcall(C_Map.GetBestMapForUnit, "player")
    local mNum = okMap and pNum(mapID) or nil
    if not mNum then
        logGate(kP19, "map=" .. tagVal(okMap, mapID))
        return {}
    end
    local okSz, mw, mh = pcall(C_Map.GetMapWorldSize, mNum)
    local wNum = okSz and pNum(mw) or nil
    local hNum = okSz and pNum(mh) or nil
    local okPos, pPos = pcall(C_Map.GetPlayerMapPosition, mNum, "player")
    local pTabPos = okPos and pTab(pPos) or nil
    local px = pTabPos and pNum(pTabPos.x) or nil
    local py = pTabPos and pNum(pTabPos.y) or nil
    logGate(kP19, ("w=%s,h=%s,px=%s,py=%s"):format(
        tagVal(okSz, mw), tagVal(okSz, mh),
        px and "num" or (pTabPos and tagVal(true, pTabPos.x) or tagVal(okPos, pPos)),
        py and "num" or (pTabPos and tagVal(true, pTabPos.y) or "nil")))
    if not (wNum and hNum and px and py) then return {} end

    local okV, guids = pcall(C_VignetteInfo.GetVignettes)
    local gList = okV and pTab(guids) or nil
    if not gList or #gList == 0 then return {} end

    local dists = {}
    local loggedP13 = false
    for _, g in ipairs(gList) do
        if not issecretvalue(g) then
            local okI, info = pcall(C_VignetteInfo.GetVignetteInfo, g)
            local iTab = okI and pTab(info) or nil
            local onMini = iTab and pBool(iTab.onMinimap) or false
            local isDead = iTab and (issecretvalue(iTab.isDead) or iTab.isDead == true) or false
            local okVP, vPos = pcall(C_VignetteInfo.GetVignettePosition, g, mNum)
            local vTab = okVP and pTab(vPos) or nil
            local vx = vTab and pNum(vTab.x) or nil
            local vy = vTab and pNum(vTab.y) or nil
            if not loggedP13 then
                loggedP13 = true
                logGate(kP13, ("n=%d,onM=%s,vx=%s,vy=%s"):format(
                    #gList, tostring(onMini),
                    vx and "num" or (vTab and tagVal(true, vTab.x) or tagVal(okVP, vPos)),
                    vy and "num" or (vTab and tagVal(true, vTab.y) or "nil")))
            end
            if onMini and not isDead and vx and vy then
                local dx = (vx - px) * wNum
                local dy = (vy - py) * hNum
                local yd = math.sqrt(dx * dx + dy * dy)
                if yd >= 1 and yd <= viewRadius then
                    dists[#dists + 1] = yd
                    if #dists >= MAX_VIGS then break end
                end
            end
        end
    end
    return dists
end

-- Parse upper yard bound from contact range info.
local function contactUpper(c)
    if type(c.upper) == "number" then return c.upper end
    if type(c.range) ~= "string" then return nil end
    local hi = c.range:match("(%d+)%s*yd")
    if hi then return tonumber(hi) end
    return nil
end

-- Snapshot state (one pulse = one refresh snapshot).
local snapBands = {} -- { { yd=num, threat=1..3, count=n, behind=bool }, ... }
local snapVigs = {} -- { yd, ... }
local snapVr, snapPxR, snapPxPerYd = nil, nil, nil
local snapAt = 0
local pulseStart = 0
local probedCtx = {}

function addon.HideSonar()
    if not overlay then return end
    hidePoly(pulseRing)
    for i = 1, MAX_BANDS do
        hidePoly(bandRings[i])
        hidePoly(softRings[i])
    end
    for i = 1, MAX_VIGS do hidePoly(vigRings[i]) end
    hidePoly(rearArc)
    overlay:Hide()
end

function addon.ResetSonarState()
    snapBands = {}
    snapVigs = {}
    snapAt = 0
    addon.HideSonar()
end

-- Called from TargetWatch.lua refreshBody() with the latest roster snapshot.
function addon.UpdateSonarSnapshot(roster, behindFn, panelShown, now)
    if not panelShown or not addon.Get("sonar") then
        addon.HideSonar()
        return
    end
    if not ensureOverlay() then return end

    now = now or GetTime()
    local vr, pxR, pxPerYd = readMinimapScale()
    if not vr or not pxR or not pxPerYd then
        addon.HideSonar()
        return
    end

    -- Legibility gate: 30 yd ring must be >= LEGIBLE_MIN_PX pixels (zoom in to see sonar).
    if (30 * pxPerYd) < LEGIBLE_MIN_PX then
        addon.HideSonar()
        return
    end

    -- Aggregate contacts into range-band shells (rings-only, zero per-enemy angles).
    local byYd = {}
    local order = {}
    for _, c in ipairs(roster or {}) do
        if not c.expiresAt and not c.isMinorPet then
            local yd = contactUpper(c)
            if yd and yd > 0 and yd <= vr then
                local bucket = byYd[yd]
                if not bucket then
                    bucket = { yd = yd, threat = 1, count = 0, behind = false }
                    byYd[yd] = bucket
                    order[#order + 1] = bucket
                end
                bucket.count = bucket.count + 1
                local t = 1
                if c.targetingYou then
                    t = 3
                elseif c.mobInCombat or c.isPlayer or c.targetingPet then
                    t = 2
                end
                if t > bucket.threat then bucket.threat = t end
                if c.plate and behindFn and behindFn(c.plate) then
                    bucket.behind = true
                end
            end
        end
    end
    table.sort(order, function(a, b)
        if a.threat ~= b.threat then return a.threat > b.threat end
        return a.yd < b.yd
    end)
    snapBands = {}
    for i = 1, math.min(MAX_BANDS, #order) do
        snapBands[i] = order[i]
    end

    local ctx = addon.InstanceContext()
    snapVigs = readVignetteDistances(ctx, vr)
    snapVr, snapPxR, snapPxPerYd = vr, pxR, pxPerYd
    snapAt = now
    if pulseStart == 0 then pulseStart = now end

    -- Log P9 once per context+combat transition even when rear cone is off.
    local p9Key = probeKey("P9")
    if not probedCtx[p9Key] then
        probedCtx[p9Key] = true
        readOrientation()
    end

    if not overlay:IsShown() then overlay:Show() end
end

local animElapsed = 0
onOverlayUpdate = function(_, elapsed)
    animElapsed = animElapsed + (elapsed or 0)
    if animElapsed < 0.033 then return end
    animElapsed = 0
    local now = GetTime()
    -- If panel stopped refreshing (> 1.5s stale), hide immediately.
    if snapAt == 0 or (now - snapAt) > 1.5 or not addon.Get("sonar") then
        addon.HideSonar()
        return
    end
    local vr, pxR, pxPerYd = snapVr, snapPxR, snapPxPerYd
    if not vr or not pxR or not pxPerYd or (30 * pxPerYd) < LEGIBLE_MIN_PX then
        addon.HideSonar()
        return
    end

    local frac = ((now - pulseStart) % PULSE_PERIOD) / PULSE_PERIOD
    local pulsePx = frac * pxR
    local pulseAlpha = 0.14 * (1 - frac * 0.75)
    drawRing(pulseRing, pulsePx, 0.42, 0.88, 1.0, pulseAlpha, 1.1)

    -- 360° range-band rings with soft outer edge (hitbox offset).
    local rearYd = nil
    for i = 1, MAX_BANDS do
        local b = snapBands[i]
        if b then
            local rPx = math.min(pxR - 1, b.yd * pxPerYd)
            local distFromPulse = math.abs(pulsePx - rPx)
            local pingBoost = distFromPulse < 14 and (1 - distFromPulse / 14) * 0.20 or 0
            local baseAlpha = math.min(0.18, 0.09 + 0.03 * math.min(3, b.count))
            local alpha = math.min(0.38, baseAlpha + pingBoost)
            local cr, cg, cb
            if b.threat == 3 then
                cr, cg, cb = 1.0, 0.25, 0.22
            elseif b.threat == 2 then
                cr, cg, cb = 1.0, 0.72, 0.22
            else
                cr, cg, cb = 0.38, 0.85, 1.0
            end
            drawRing(bandRings[i], rPx, cr, cg, cb, alpha, b.threat == 3 and 1.5 or 1.2)
            -- Soft outer halo for hitbox offset.
            local softPx = math.min(pxR - 1, (b.yd + 3) * pxPerYd)
            if softPx > rPx + 1.5 then
                drawRing(softRings[i], softPx, cr, cg, cb, alpha * 0.38, 1.0)
            else
                hidePoly(softRings[i])
            end
            if b.behind and (not rearYd or b.yd < rearYd) then
                rearYd = b.yd
            end
        else
            hidePoly(bandRings[i])
            hidePoly(softRings[i])
        end
    end

    -- Vignette distance rings passing through Blizzard's own minimap icon.
    for i = 1, MAX_VIGS do
        local vyd = snapVigs[i]
        if vyd then
            local rPx = math.min(pxR - 1, vyd * pxPerYd)
            local distFromPulse = math.abs(pulsePx - rPx)
            local pingBoost = distFromPulse < 16 and (1 - distFromPulse / 16) * 0.22 or 0
            local alpha = math.min(0.34, 0.11 + pingBoost)
            drawRing(vigRings[i], rPx, 1.0, 0.84, 0.28, alpha, 1.3)
        else
            hidePoly(vigRings[i])
        end
    end

    -- Optional rear-camera half-annulus (default off; strictly mouselook + P18 + orientation gated).
    if addon.Get("sonarRear") and rearYd then
        local fNum, mlOn, rotOn, czNum = readOrientation()
        local orientOk = rotOn or (fNum ~= nil)
        if mlOn and orientOk and czNum and czNum >= P18_MIN_CAM_ZOOM then
            -- Rear hemisphere: when rotateMinimap=1, forward is +PI/2 (up), so rear is centered at -PI/2.
            -- When rotateMinimap=0, WoW facing 0 = North (+PI/2), increasing CCW; rear is facing - PI/2.
            local rearCenter = rotOn and (-PI * 0.5) or (fNum - PI * 0.5)
            local rPx = math.min(pxR - 1, rearYd * pxPerYd)
            drawRing(rearArc, rPx, 1.0, 0.38, 0.20, 0.30, 2.0, rearCenter - PI * 0.5, PI)
        else
            hidePoly(rearArc)
        end
    else
        hidePoly(rearArc)
    end
end
