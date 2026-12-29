--=====================================================================
--  WIP2  |  Grow Tails! automation  |  v0.2.0
--=====================================================================
local WIP2_VERSION = "0.21.0"

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local VIM = game:GetService("VirtualInputManager")
local VU = game:GetService("VirtualUser")
local lp = Players.LocalPlayer
local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local Shared = ReplicatedStorage:WaitForChild("Shared")

-- instance registry (shared across executions via _G): a new instance stops old ones
local REG = _G.WIP2_INSTANCES
if type(REG) ~= "table" then
    REG = {}
    _G.WIP2_INSTANCES = REG
end
for _, inst in ipairs(REG) do
    pcall(function() inst.stop() end)
end
table.clear(REG)
if _G.WIP2 and type(_G.WIP2) == "table" and type(_G.WIP2.stop) == "function" then
    pcall(function() _G.WIP2.stop() end)
end
local TOKEN = { dead = false }
local conns = {}
local cleanups = {}
local function stopMe()
    TOKEN.dead = true
    for _, fn in ipairs(cleanups) do pcall(fn) end
    table.clear(cleanups)
    for _, c in ipairs(conns) do
        pcall(function() c:Disconnect() end)
    end
    table.clear(conns)
end
REG[#REG + 1] = { stop = stopMe }
local function alive()
    return not TOKEN.dead
end
local function onClient(name, fn)
    local r = Remotes:WaitForChild(name)
    local c = r.OnClientEvent:Connect(fn)
    conns[#conns + 1] = c
    return c
end
local Map = require(Shared.Config.Map)
local HubShape = require(Shared.Config.HubShape)
local World = require(Shared.Config.World)
local CaptureFor = require(Shared.Config.CaptureFor)
local Beasts = require(Shared.Config.Beasts)
local GrowCfg = require(Shared.Config.Grow)
local SnapCodec = require(Shared.Logic.SnapCodec)

--=====================================================================
-- CONFIG
--=====================================================================
local CFG = {
    logFile = "wip2.log",
    masterOn = true,           -- MASTER SWITCH: off = the bot idles (not saved; it always starts ON)
    autoHunt = true,
    autoTrain = true,
    trainTillNext = false,      -- ON = stop hunting and train on the track until the next zone unlocks
    trainNearFrac = 0.65,       -- only push-train when the next zone is at least this close
    antiKickIdle = true,
    antiKickInput = true,
    chaseSpecials = true,      -- divert to a zone when a Secret/Eternal/Divine beast spawns
    autoSell = false,          -- sell the weakest stash pets (income below sellFrac x the average of your top sellTopN pets)
    sellDryRun = true,         -- log what would be sold without selling
    sellNewCatches = true,     -- with Auto sell: sell new catches whose income is below sellNewFrac x your pen average
    sellNewFrac = 1.0,         -- 1.0 = below the pen average
    sellKeepFirst = true,      -- never sell the first pet you hold of a species (safe for the Index)
    sellNewMaxRank = 10,       -- rarity cap for new catches (10 = no cap)
    sellNewMin = 4,            -- walk to the shop once this many sellable new catches are waiting
    sellFrac = 0.25,
    sellTopN = 8,
    sellMaxRank = 4,           -- never sell above this rarity rank (1 Common 2 Uncommon 3 Rare 4 Epic 5 Legendary 6 Mythic 7 Cosmic 8 Secret ...)
    sellStartAt = 175,         -- start a sell pass when the stash holds this many
    sellTargetAt = 150,        -- ...and sell down to this many
    autoFuse = true,           -- fuse trios at the Fuse Machine when the stash is nearly full
    autoEggs = true,           -- hold / place / hatch eggs after a deposit
    autoGrowTail = true,       -- grow the tail at the bed
    autoEssence = true,        -- collect essence crystals after a deposit
    labels = true,             -- overlay on every beast: real species, rarity, $/s, odds, NEW marker
    preferNew = true,          -- hunt species you do not own yet first (fills the Index)
    indexHunt = true,          -- periodic trips through lower zones that still hide unowned species
    indexEveryMin = 30,        -- minutes of normal hunting between index trips
    indexZoneMin = 3,          -- minutes spent in each zone on a trip
    newBonus = 60000,          -- target score bonus for a confirmed unowned species (one rarity step = 10000)
    autoQuests = true,         -- walk to the Quest Board to claim finished daily quests
    autoClaims = true,         -- daily / gift / index claims
    autoUpgrades = true,       -- buy upgrades in order
    autoTailEquip = true,      -- equip the best tail
    zoneCap = 0,               -- 0 = hunt the best zone you qualify for; N = never hunt above zone N
    useHubHop = true,          -- HubHop("pen") after a catch, HubHop("pad") back out (hub only)
    autoRace = true,           -- RaceJoin(true) for the short race event (captures score)
    fuseStartAt = 190,         -- walk to the Fuse Machine once the stash holds this many (cap is 200)
    fuseStopAt = 150,          -- ...and fuse until it is down to this many
    useAbility = true,         -- fire the equipped beast ability (kind decides when)
    pounceRange = 58,
    pounceCooldown = 3.3,
    aimHold = 1.5,             -- fallback: pounce after this long if the pct cannot be computed
    pouncePct = 88,            -- pounce only once the shown catch pct is at least this
    specialRange = 600,        -- special (Secret/Eternal/Divine) beasts are followed this far
    specialFresh = 3.0,        -- tracked-age limit while a special is being pursued
    minHold = 0.5,             -- never pounce sooner than this after focusing a target
    maxHold = 25,              -- pounce anyway after focusing one target this long
    focusRange = 180,          -- keep chasing the same target within this distance
    runAnimId = "rbxassetid://101389893949611", -- Furry Animation Pack - Run Animation
    runAnimOn = false,          -- override the game's run animation with runAnimId
    escapeTimeout = 45,
    visibleRange = 135,        -- ignore targets beyond this (not rendered)
    snapFresh = 2.5,           -- snapshot freshness window
    probeLen = 10,             -- raycast probe length for steering
    deepCutFrac = 0.30,        -- ignore targets in the deepest 30% of a zone (boss post)
}

-- saved UI settings (wip2-settings.json) override the defaults above
local SETTINGS_FILE = "wip2-settings.json"
local function loadSettings()
    if type(isfile) ~= "function" or type(readfile) ~= "function" then return end
    local ok, raw = pcall(function() if isfile(SETTINGS_FILE) then return readfile(SETTINGS_FILE) end end)
    if not ok or type(raw) ~= "string" or raw == "" then return end
    local ok2, t = pcall(function() return game:GetService("HttpService"):JSONDecode(raw) end)
    if not ok2 or type(t) ~= "table" then return end
    for k, v in pairs(t) do
        if CFG[k] ~= nil and type(CFG[k]) == type(v) then CFG[k] = v end
    end
end
loadSettings()

--=====================================================================
-- LOGGING
--=====================================================================
local logLines = 0
local trackEvent = nil
local function log(...)
    local n = select("#", ...)
    local parts = {}
    for i = 1, n do parts[i] = tostring(select(i, ...)) end
    local s = table.concat(parts, " ")
    print("[WIP2] " .. s)
    if trackEvent then pcall(trackEvent, s) end
    if CFG.logFile and type(appendfile) == "function" then
        logLines += 1
        if logLines >= 6000 then
            logLines = 0
            if type(writefile) == "function" then pcall(writefile, CFG.logFile, "") end
        end
        pcall(appendfile, CFG.logFile, string.format("%.1f ", os.clock()) .. s .. "\n")
    end
end
if CFG.logFile and type(writefile) == "function" then
    pcall(writefile, CFG.logFile, "")
end

--=====================================================================
-- CHARACTER HELPERS
--=====================================================================
local function getChar()
    local c = lp.Character
    if not c then return nil, nil end
    return c:FindFirstChild("HumanoidRootPart"), c:FindFirstChildOfClass("Humanoid")
end

local function attr(name, default)
    local v = lp:GetAttribute(name)
    if v == nil then return default end
    return v
end

local function phase()
    return workspace:GetAttribute("NightPhase") or "day"
end

local function isDay()
    return phase() == "day"
end

--=====================================================================
-- BEAST TRACKER
--=====================================================================
local tracked = {}
local ownedSp, newSp = {}, {}      -- species ids: confirmed owned / confirmed NOT owned (read from the game's own beast tags)
local ownedDirty = false
local function markOwned(sp)
    if sp and not ownedSp[sp] then ownedSp[sp] = true; newSp[sp] = nil; ownedDirty = true end
end
local function newBonus(b)
    if CFG.preferNew == false or not b or not b.sp then return 0 end
    if ownedSp[b.sp] then return 0 end
    if newSp[b.sp] then return CFG.newBonus or 60000 end
    return 1500   -- not seen up close yet: slight lean
end

local function ensureBeast(id)
    local b = tracked[id]
    if not b then
        b = {}
        tracked[id] = b
    end
    return b
end

-- rarity helpers (Secret / Eternal / Divine are the "special" beasts)
local specialSpawns = {}
local function speciesRankOf(sp)
    if not sp or not Beasts.list then return 0 end
    local e = Beasts.list[sp]
    if not e then return 0 end
    return (Beasts.rarityRank and Beasts.rarityRank[e.rarity]) or 0
end
local function isSpecialSpecies(sp)
    return speciesRankOf(sp) >= 8
end
-- recent special spawn inside a zone we can hunt (biome <= maxZone)
local function recentSpecialZone(maxZone)
    local now = os.clock()
    for i = #specialSpawns, 1, -1 do
        local sp = specialSpawns[i]
        if now - sp.t > 45 then break end
        if sp.biome and sp.biome >= 1 and sp.biome <= maxZone and tracked[sp.id] then
            return sp.biome
        end
    end
    return nil
end

onClient("BeastSnap", function(payload)
    local ok, ids, xs, zs, hs, ss, stams = pcall(SnapCodec.decode, payload)
    if not ok or type(ids) ~= "table" then return end
    local now = os.clock()
    for i, id in ipairs(ids) do
        local b = ensureBeast(id)
        local nx, nz = xs[i], zs[i]
        if b.x and b.t then
            local dt = now - b.t
            if dt > 0.01 then
                local vx = (nx - b.x) / dt
                local vz = (nz - b.z) / dt
                local sp = math.sqrt(vx * vx + vz * vz)
                if sp > 140 then
                    vx, vz = vx / sp * 140, vz / sp * 140
                end
                if b.vx then
                    b.vx = b.vx * 0.45 + vx * 0.55
                    b.vz = b.vz * 0.45 + vz * 0.55
                else
                    b.vx, b.vz = vx, vz
                end
            end
        end
        b.x = nx
        b.z = nz
        b.h = hs[i]
        b.cs = ss[i]
        if stams and type(stams) == "table" and type(stams[i]) == "number" then
            b.stam = stams[i]
        end
        b.t = now
    end
end)

-- predicted beast position (small lead from velocity) for a smooth chase
local function beastPos(b, now)
    if not b or not b.x then return nil end
    local lead = math.clamp(now - (b.t or now), 0, 0.16)
    return b.x + (b.vx or 0) * lead, b.z + (b.vz or 0) * lead
end

onClient("BeastEvent", function(kind, p)
    if type(p) ~= "table" or type(p.id) ~= "number" then return end
    local id = p.id
    if kind == "spawn" then
        local b = ensureBeast(id)
        b.sp = p.s
        b.b = p.b
        b.w = p.w
        b.m = p.m
        b.a = p.a
        b.mu = p.mu
        if type(p.x) == "number" then b.x = p.x; b.z = p.z end
        if isSpecialSpecies(p.s) then
            specialSpawns[#specialSpawns + 1] = { id = id, sp = p.s, biome = p.b or 0, t = os.clock() }
            if #specialSpawns > 40 then table.remove(specialSpawns, 1) end
            local e = Beasts.list and Beasts.list[p.s]
            log(string.format("SPECIAL spawn %s (%s) biome=%s id=%s", tostring(e and e.name), tostring(e and e.rarity), tostring(p.b), tostring(id)))
        end
    elseif kind == "despawn" or kind == "caught" then
        tracked[id] = nil
    elseif kind == "capture" then
        local b = tracked[id]
        if b then b.capBy = tonumber(p.by); b.capAt = os.clock() end
        if tonumber(p.by) == lp.UserId then
            log("capture me", id, "ok=" .. tostring(p.ok), "pct=" .. tostring(p.pct))
            if p.ok == true and b then markOwned(b.sp) end
        end
    elseif kind == "escape" then
        local b = tracked[id]
        if b and tonumber(p.by) == lp.UserId then b.escAt = os.clock() end
    end
end)

--=====================================================================
-- GUARDIANS (zone bosses) + EVENT LOGGING
--=====================================================================
local function guardianThreats()
    local out = {}
    local gf = workspace:FindFirstChild("Guardians")
    if gf then
        for _, ch in ipairs(gf:GetChildren()) do
            for _, d in ipairs(ch:GetDescendants()) do
                if d:IsA("BasePart") and d:GetAttribute("Mode") ~= nil then
                    local mode = d:GetAttribute("Mode")
                    if mode and mode ~= "sleep" then
                        local pp = d.Position
                        out[#out + 1] = {
                            x = pp.X, z = pp.Z, mode = mode,
                            target = d:GetAttribute("Target"),
                            zone = d:GetAttribute("Zone"),
                            name = ch.Name,
                        }
                    end
                    break
                end
            end
        end
    end
    return out
end

--=====================================================================
-- TAILS (auto equip best tail)
--=====================================================================
local ownTails = {}
do
    local tk = lp:GetAttribute("TailKey")
    if type(tk) == "string" and tk ~= "" then ownTails[tk] = 1 end
end

local function tailNoteKey(key)
    if type(key) ~= "string" or key == "" then return end
    if ownTails[key] then return end
    ownTails[key] = 1
    local okb, best = pcall(Beasts.bestTailKey, ownTails)
    if okb and type(best) == "string" and best ~= lp:GetAttribute("TailKey") then
        local eq = Remotes:FindFirstChild("EquipTails")
        if eq then
            pcall(function() eq:FireServer(best) end)
            log("tail equip " .. tostring(best) .. " (new " .. key .. ")")
        end
    end
end

local function checkBestTail()
    if CFG.autoTailEquip == false then return end
    local okb, best = pcall(Beasts.bestTailKey, ownTails)
    if okb and type(best) == "string" and best ~= lp:GetAttribute("TailKey") then
        local eq = Remotes:FindFirstChild("EquipTails")
        if eq then
            pcall(function() eq:FireServer(best) end)
            log("tail equip " .. tostring(best))
        end
    end
end

onClient("FxEvent", function(kind, p)
    if kind == "Reveal" then
        if type(p) == "table" and type(p.key) == "string" then
            tailNoteKey(p.key)
        end
        return
    end
    if kind == "EssenceCollect" or kind == "EventBoardEnd" or kind == "PadLaunch" then return end
    if kind == "GuardianCaught" then
        log("FX GuardianCaught!")
    elseif kind == "HomeWindup" or kind == "Caught" then
        log("FX " .. tostring(kind))
    end
end)

conns[#conns + 1] = lp:GetAttributeChangedSignal("Carrying"):Connect(function()
    local r = getChar()
    log("Carrying=" .. tostring(lp:GetAttribute("Carrying")) .. (r and string.format(" at %.0f,%.0f", r.Position.X, r.Position.Z) or ""))
end)

--=====================================================================
-- ZONES
--=====================================================================
local biomeStart = World.biomeStart
local ZONE_MAX = 13

local function zoneRange(i)
    local startD = biomeStart[i] or 0
    local endD = biomeStart[i + 1] or ((biomeStart[ZONE_MAX] or 10100) + 900)
    return -(endD), -(startD)
end

local function zoneSpeed(i)
    local ok, v = pcall(CaptureFor.zoneSpeed, i)
    if ok and type(v) == "number" then return v end
    return nil
end

local function zoneStamina(i)
    local ok, v = pcall(CaptureFor.zoneStamina, i)
    if ok and type(v) == "number" then return v end
    return nil
end

local function bestZone()
    local ss = attr("SpeedStat", 15)
    local stam = attr("StaminaMax", 200)
    local best = 1
    for i = 1, ZONE_MAX do
        local spd = zoneSpeed(i)
        local sta = zoneStamina(i)
        if spd and sta and ss >= spd and stam >= sta then
            best = i
        end
    end
    return best
end

--=====================================================================
-- RAYCAST NAVIGATION (wall-follow steering)
--=====================================================================
local threatZone = nil   -- zone whose boss is awake because of our catch
local rayParams
local EXCLUDE_NAMES = {
    "ClientBeasts", "ClientFx", "ClientTails", "ClientPaws", "ClientShrines",
    "ClientGuardians", "ClientForms", "GT_ZoneLife", "GT_AuraGlow", "OfflinePiles",
    "GT_TrackCue", "TradePrompt", "AmbienceBox", "WeatherBox", "ClientGuardians",
}
local function refreshRayParams()
    if not rayParams then
        rayParams = RaycastParams.new()
        rayParams.FilterType = Enum.RaycastFilterType.Exclude
        rayParams.IgnoreWater = true
    end
    local excl = {}
    local c = lp.Character
    if c then table.insert(excl, c) end
    for _, name in ipairs(EXCLUDE_NAMES) do
        local f = workspace:FindFirstChild(name)
        if f then table.insert(excl, f) end
    end
    rayParams.FilterDescendantsInstances = excl
    return rayParams
end

local function rayFree(origin, dx, dz, length)
    local hit = workspace:Raycast(origin, Vector3.new(dx, 0, dz) * length, refreshRayParams())
    if hit then return hit.Distance end
    return length
end

local function findFreeAngle(origin, dirX, dirZ, probe, preferSign)
    local angles = { 20, 40, 60, 80, 100, 120, 140, 160 }
    for _, a in ipairs(angles) do
        local signs
        if preferSign then signs = { preferSign, -preferSign } else signs = { 1, -1 } end
        for _, sign in ipairs(signs) do
            local ang = math.rad(a * sign)
            local cs, sn = math.cos(ang), math.sin(ang)
            local vx = dirX * cs - dirZ * sn
            local vz = dirX * sn + dirZ * cs
            if rayFree(origin, vx, vz, probe) >= probe - 0.1 then
                return vx, vz, sign
            end
        end
    end
    return nil
end

local function navDir(rx, rz, tx, tz)
    local dx, dz = tx - rx, tz - rz
    local dist = math.sqrt(dx * dx + dz * dz)
    if dist < 1e-3 then return 0, 0, 0 end
    local dirX, dirZ = dx / dist, dz / dist
    -- steer away from our zone's awakened boss (only the zone we got the animal from)
    local tz = threatZone
    for _, g in ipairs(guardianThreats()) do
        local relevant = (g.target == lp.UserId) or (tz ~= nil and g.zone == tz)
        if relevant then
            local gx, gz = g.x - rx, g.z - rz
            local gd = math.sqrt(gx * gx + gz * gz)
            local rad = (g.target == lp.UserId) and 100 or 75
            if gd < rad and gd > 0.1 then
                local w = (rad - gd) / rad
                dirX -= (gx / gd) * w * 3.2
                dirZ -= (gz / gd) * w * 3.2
            end
        end
    end
    local l = math.sqrt(dirX * dirX + dirZ * dirZ)
    if l > 1e-3 then dirX, dirZ = dirX / l, dirZ / l end
    return dirX, dirZ, dist
end

local function navTo(tx, tz, timeout, tol, stopFn)
    tol = tol or 4
    local t0 = os.clock()
    local holdSign = nil
    local lastLog = 0
    while os.clock() - t0 < (timeout or 20) do
        if not alive() then return false end
        if CFG.masterOn == false then return false end
        if stopFn and stopFn() then return false end
        local root, hum = getChar()
        if root and hum and hum.Health > 0 then
            local rx, rz = root.Position.X, root.Position.Z
            local dirX, dirZ, dist = navDir(rx, rz, tx, tz)
            if dist <= tol then return true end
            local origin = Vector3.new(rx, root.Position.Y + 1.5, rz)
            local probe = math.min(dist + 1, CFG.probeLen)
            local chosenX, chosenZ = dirX, dirZ
            if rayFree(origin, dirX, dirZ, probe) < probe - 0.1 then
                local vx, vz, sign = findFreeAngle(origin, dirX, dirZ, probe, holdSign)
                if vx then
                    chosenX, chosenZ, holdSign = vx, vz, sign
                else
                    holdSign = nil
                end
            else
                holdSign = nil
            end
            hum:MoveTo(Vector3.new(rx + chosenX * 24, root.Position.Y, rz + chosenZ * 24))
            if os.clock() - lastLog > 3 then
                lastLog = os.clock()
                log(string.format("nav tgt=%.0f,%.0f pos=%.0f,%.0f d=%.0f", tx, tz, rx, rz, dist))
            end
        end
        task.wait(0.08)
    end
    return false
end

local function tapF()
    VIM:SendKeyEvent(true, Enum.KeyCode.F, false, game)
    task.wait(0.05)
    VIM:SendKeyEvent(false, Enum.KeyCode.F, false, game)
end

--=====================================================================
-- TRAIN (track ring)
--=====================================================================
-- game setting "SlowMode" (Settings -> Slow): keeps the character from overshooting the training track
local function setSlow(on)
    if (lp:GetAttribute("SlowMode") == true) == on then return end
    local ss = Remotes:FindFirstChild("SetSetting")
    if ss then
        pcall(function() ss:FireServer("SlowMode", on) end)
        log("slow mode " .. (on and "ON" or "OFF"))
        task.wait(0.15)
    end
end

local function startTrain()
    if lp:GetAttribute("Training") == true then return true end
    local root = getChar()
    if not root then return false end
    setSlow(true)
    local tx, tz = HubShape.trackNearest(root.Position.X, root.Position.Z)
    if tx then
        navTo(tx, tz, 15, 4)
    end
    Remotes:FindFirstChild("TrackRide"):FireServer(true)
    local t0 = os.clock()
    while os.clock() - t0 < 5 do
        task.wait(0.25)
        if lp:GetAttribute("Training") == true then return true end
    end
    return lp:GetAttribute("Training") == true
end

local function stopTrain()
    if lp:GetAttribute("Training") ~= true then
        setSlow(false)
        return
    end
    local rem = Remotes:FindFirstChild("TrackRide")
    if rem then rem:FireServer(false) end
    local t0 = os.clock()
    while os.clock() - t0 < 3 and lp:GetAttribute("Training") == true do
        task.wait(0.1)
    end
    task.wait(0.3)
    setSlow(false)
end

--=====================================================================
-- HUNT
--=====================================================================
--=====================================================================
-- CHAT: special spawn announcements ("A Secret/Eternal beast spawned in <Zone>")
--=====================================================================
local zoneNameToIdx = {}
if World and World.biomes then
    for i, b in ipairs(World.biomes) do
        if b.name then zoneNameToIdx[string.lower(b.name)] = i end
    end
end
local specialAlert = { zone = nil, t = 0 }

local function onChatText(raw)
    local text = tostring(raw or ""):gsub("<[^>]->", "")
    local lower = text:lower()
    if lower:find("spawned in", 1, true) then
        local isSpecial = lower:find("secret", 1, true) or lower:find("eternal", 1, true) or lower:find("divine", 1, true)
        if isSpecial then
            for name, idx in pairs(zoneNameToIdx) do
                if lower:find(name, 1, true) then
                    specialAlert.zone = idx
                    specialAlert.t = os.clock()
                    log(string.format("chat: special spawn in zone %d (%s)", idx, name))
                    break
                end
            end
        end
    end
end

task.spawn(function()
    local ok, tcs = pcall(function() return game:GetService("TextChatService") end)
    if not ok or not tcs then return end
    local okc, c = pcall(function() return tcs.MessageReceived:Connect(function(m) onChatText(m.Text) end) end)
    if okc then conns[#conns + 1] = c end
    local okc2, c2 = pcall(function()
        local tc = tcs:FindFirstChildOfClass("TextChatService")
        local chans = tcs:FindFirstChild("TextChannels")
        if chans then
            for _, ch in ipairs(chans:GetChildren()) do
                if ch:IsA("TextChannel") then
                    ch.MessageAdded:Connect(function(m) onChatText(m.Text) end)
                    break
                end
            end
        end
    end)
end)

--=====================================================================
-- PET DATA (uid -> species) from DataDelta + pen attributes, for auto fuse
--=====================================================================
local petInfo = {}
local stashList = {}
local lockedUid, badUid = {}, {}
local stashSet, stashAt = nil, nil   -- authoritative stash membership, from the server's Stash updates
if type(_G.WIP2_STASH) == "table" then stashSet, stashAt = _G.WIP2_STASH.set, os.clock(); stashList = _G.WIP2_STASH.list end
local goneUid = {}                   -- uids the server deleted (sold / fused)
local FuseRulesM, BeastsCfg
local function eggPet(rec)
    if not FuseRulesM then
        pcall(function()
            FuseRulesM = require(Shared.Logic.FuseRules)
            BeastsCfg = require(Shared.Config.Beasts)
        end)
    end
    if FuseRulesM and BeastsCfg and type(rec) == "table" then
        local ok, r = pcall(FuseRulesM.isEggPet, BeastsCfg, rec)
        if ok then return r == true end
    end
    return type(rec) == "table" and (rec.src == "egg" or rec.v ~= nil)
end

local function notePet(uid, rec)
    uid = tonumber(uid)
    if not uid then return end
    if type(rec) == "table" and type(rec.s) == "number" then
        petInfo[uid] = { s = rec.s, egg = eggPet(rec), rec = rec }
    elseif type(rec) == "number" then
        local old = petInfo[uid]
        petInfo[uid] = { s = rec, egg = old and old.egg or false }
    end
end

onClient("DataDelta", function(payload)
    if type(payload) ~= "table" then return end
    for _, item in ipairs(payload) do
        if type(item) == "table" and type(item[1]) == "table" then
            local path, val = item[1], item[2]
            if path[1] == "Beasts" and path[2] ~= nil then
                local uid = tonumber(path[2])
                if uid then
                    if type(val) == "table" then
                        notePet(uid, val)
                    else
                        petInfo[uid] = nil
                        goneUid[uid] = true
                    end
                end
            elseif path[1] == "LifetimeCash" and type(val) == "number" then
                _G.WIP2_LIFE = val
            elseif path[1] == "Locks" then
                if path[2] ~= nil then
                    lockedUid[tonumber(path[2]) or -1] = (val == true) or nil
                elseif type(val) == "table" then
                    lockedUid = {}
                    for k, v in pairs(val) do if v == true then lockedUid[tonumber(k) or -1] = true end end
                end
            elseif path[1] == "Stash" and type(val) == "table" then
                stashList = {}
                stashSet = {}
                stashAt = os.clock()
                for _, v in pairs(val) do
                    local uid = tonumber(v)
                    if uid then stashList[#stashList + 1] = uid; stashSet[uid] = true end
                end
                _G.WIP2_STASH = { set = stashSet, list = stashList }
            end
        end
    end
end)

local function plotModel()
    local map = workspace:FindFirstChild("Map")
    local plots = map and map:FindFirstChild("Plots")
    return plots and plots:FindFirstChild("Plot" .. tostring(lp:GetAttribute("Plot")))
end

-- pen pets: P<i> = "species|size|mult|mutation", PId<i> = uid
local function syncPenPets()
    local pm = plotModel()
    if not pm then return end
    for i = 1, 10 do
        local pid = pm:GetAttribute("PId" .. i)
        local desc = pm:GetAttribute("P" .. i)
        if pid and type(desc) == "string" then
            local sp = tonumber(desc:match("^(%d+)|")) or tonumber(desc:match("^(%d+)"))
            if sp then notePet(pid, sp) end
        end
    end
end

-- the Backpack panel lists every stash pet as a card named "Pet<uid>" (species name, income, IN PEN, Fav)
local RATE_SUF = { K = 1e3, M = 1e6, B = 1e9, T = 1e12, Qa = 1e15, Qi = 1e18, Sx = 1e21, Sp = 1e24, Oc = 1e27, No = 1e30, Dc = 1e33 }
local function parseRate(t)
    local n, suf = string.match(t or "", "%$([%d%.]+)(%a*)/s")
    n = tonumber(n)
    if not n then return nil end
    return n * (RATE_SUF[suf] or 1)
end

local function scanStashUI()
    local pg = lp:FindFirstChild("PlayerGui")
    local bp = pg and pg:FindFirstChild("GT_Menu_Backpack")
    local cards = bp and bp:FindFirstChild("Cards", true)
    if not cards then return nil end
    local list = {}
    for _, c in ipairs(cards:GetChildren()) do
        local uid = tonumber(string.match(c.Name, "^Pet(%d+)$"))
        local pen0 = c:FindFirstChild("InPen", true)
        local inPen0 = pen0 and pen0.Visible == true
        if uid and (inPen0 or not stashSet or stashSet[uid]) then
            local nm = c:FindFirstChild("Name", true)
            local pen = c:FindFirstChild("InPen", true)
            local fav = c:FindFirstChild("Fav", true)
            local rate = c:FindFirstChild("Rate", true)
            list[#list + 1] = {
                uid = uid,
                name = nm and nm.Text or "?",
                rate = rate and rate.Text or "",
                rateN = rate and parseRate(rate.Text) or nil,
                inPen = pen and pen.Visible == true,
                fav = fav and fav.Visible == true,
            }
        end
    end
    return list
end

local lastFuseTry = 0
local lastFuseUids = nil
local lastFuseDiag = nil
_G.WIP2_USED = _G.WIP2_USED or {}
_G.WIP2_EXTRA = _G.WIP2_EXTRA or 0   -- pets gained since the Backpack cards were built (fuse results + deposits)
local usedUid = _G.WIP2_USED   -- uids the server already fused away (the Backpack cards are stale while the panel is closed)
onClient("FuseResult", function(p)
    _G.WIP2_EXTRA = (_G.WIP2_EXTRA or 0) + 1
    if lastFuseUids then
        for _, uid in ipairs(lastFuseUids) do usedUid[uid] = true end
        lastFuseUids = nil
    end
    local t = type(p)
    local d = tostring(p)
    if t == "table" then
        local ks = {}
        for k, v in pairs(p) do ks[#ks + 1] = tostring(k) .. "=" .. (type(v) == "table" and "tbl" or tostring(v)) end
        d = table.concat(ks, ",")
    end
    log("fuse result: " .. d)
end)

local function autoFuse()
    if CFG.autoFuse == false then return end
    if os.clock() - lastFuseTry < 6 then return end
    local ui = scanStashUI()
    if not ui then return end
    -- no FuseResult came back for the last attempt: skip that trio from now on
    if lastFuseUids then
        for _, uid in ipairs(lastFuseUids) do badUid[uid] = true end
        log("auto fuse: no result for the last attempt, skipping those pets")
        lastFuseUids = nil
    end
    local held = tonumber(lp:GetAttribute("HeldUid"))
    local groups, stashN = {}, 0
    for _, e in ipairs(ui) do
        if not e.inPen and not usedUid[e.uid] then
            stashN += 1
            local info = petInfo[e.uid]
            if not e.fav and not lockedUid[e.uid] and not badUid[e.uid] and e.uid ~= held and not (info and info.egg) then
                local g = groups[e.name]
                if not g then g = {}; groups[e.name] = g end
                g[#g + 1] = e.uid
            end
        end
    end
    local bestName, bestN
    for nm, uids in pairs(groups) do
        if #uids >= 3 and (not bestN or #uids > bestN) then bestName, bestN = nm, #uids end
    end
    if bestName then
        local uids = groups[bestName]
        local fg = Remotes:FindFirstChild("FuseGo")
        if fg then
            lastFuseTry = os.clock()
            lastFuseUids = { uids[1], uids[2], uids[3] }
            fg:FireServer("same", uids[1], uids[2], uids[3])
            log(string.format("auto fuse: %s x%d (stash %d) uids %d,%d,%d", bestName, bestN, stashN, uids[1], uids[2], uids[3]))
        end
        return
    end
    if os.clock() - (lastFuseDiag or 0) > 60 then
        lastFuseDiag = os.clock()
        local nb = 0
        for _ in pairs(badUid) do nb += 1 end
        log(string.format("fuse: no fusable trio. stash=%d skipped-bad=%d", stashN, nb))
    end
end

local huntRing = 0
local function pickTarget(zone, preferId)
    local zLo, zHi = zoneRange(zone)
    -- do not chase into the deepest part of the zone (the boss sits at the far end)
    local deepCut = zLo + (zHi - zLo) * CFG.deepCutFrac
    local root = getChar()
    if not root then return nil end
    local myX, myZ = root.Position.X, root.Position.Z
    local now = os.clock()
    local vis = math.max(CFG.visibleRange, huntRing * 2.2)   -- beasts hold near the ring edge; the ring grows with upgrades
    -- stick with the current focus target while it is still valid (its stamina keeps draining)
    if preferId then
        local b = tracked[preferId]
        if b and b.x and (now - (b.t or 0) < CFG.specialFresh) then
            local dx, dz = b.x - myX, b.z - myZ
            local d2 = dx * dx + dz * dz
            local fr = math.max(CFG.focusRange or vis, vis)
            local spec = isSpecialSpecies(b.sp)
            if spec and not (b.capBy and b.capBy ~= lp.UserId and (now - (b.capAt or 0)) < 1.6) then
                -- special beasts (Secret/Eternal/Divine) are chased until caught: no range / depth limit
                return b, preferId, math.sqrt(d2)
            end
            if not spec and d2 <= fr * fr
                and b.z <= zHi and b.z >= deepCut
                and not (b.capBy and b.capBy ~= lp.UserId and (now - (b.capAt or 0)) < 1.6)
                and not (b.escAt and (now - b.escAt) < 2.0)
            then
                local d = math.sqrt(d2)
                local focusScore = speciesRankOf(b.sp) * 10000 + newBonus(b) + (b.a and 2500 or 0) + (b.mu and 1200 or 0) - d
                -- stay on the focus unless a better (higher rarity) beast is in range
                local better = nil
                for oid, ob in pairs(tracked) do
                    if oid ~= preferId and ob.x and (now - (ob.t or 0) < CFG.snapFresh) then
                        local ox, oz = ob.x - myX, ob.z - myZ
                        local od2 = ox * ox + oz * oz
                        if od2 <= vis * vis and ob.z <= zHi and ob.z >= deepCut
                            and not (ob.capBy and ob.capBy ~= lp.UserId and (now - (ob.capAt or 0)) < 1.6)
                            and not (ob.escAt and (now - ob.escAt) < 2.0)
                        then
                            local oscore = speciesRankOf(ob.sp) * 10000 + newBonus(ob) + (ob.a and 2500 or 0) + (ob.mu and 1200 or 0) - math.sqrt(od2)
                            if oscore > focusScore + 200 and (not better or oscore > better) then
                                better = oscore
                            end
                        end
                    end
                end
                if not better then
                    return b, preferId, d
                end
            end
        end
    end
    local best, bestId, bestD, bestScore
    for id, b in pairs(tracked) do
        if b.x and (now - (b.t or 0) < CFG.specialFresh) then
            local dx, dz = b.x - myX, b.z - myZ
            local d2 = dx * dx + dz * dz
            local spec = isSpecialSpecies(b.sp)
            local range = spec and (CFG.specialRange or 600) or vis
            local okz = spec and (b.z <= zHi and b.z >= zLo) or (b.z <= zHi and b.z >= deepCut)
            if d2 <= range * range
                and okz
                and not (b.capBy and b.capBy ~= lp.UserId and (now - (b.capAt or 0)) < 1.6)
                and (spec or not (b.escAt and (now - b.escAt) < 2.0))
            then
                local d = math.sqrt(d2)
                -- target the best beast in range: rarity first, then alpha / mutation, then distance
                local score = speciesRankOf(b.sp) * 10000 + newBonus(b) + (b.a and 2500 or 0) + (b.mu and 1200 or 0) - d
                if not bestScore or score > bestScore then
                    bestScore, bestD, best, bestId = score, d2, b, id
                end
            end
        end
    end
    if best then return best, bestId, math.sqrt(bestD) end
    return nil
end

-- catch pct for a tracked beast, from the game's own chance formula
local captureForMod, captureOddsMod
local function beastPct(b)
    if not b or not b.sp then return nil end
    if not captureForMod or not captureOddsMod then
        local Shared = game:GetService("ReplicatedStorage"):FindFirstChild("Shared")
        if Shared then
            if not captureForMod then
                local ok, m = pcall(require, Shared:FindFirstChild("Config"):FindFirstChild("CaptureFor"))
                if ok then captureForMod = m end
            end
            if not captureOddsMod then
                local ok, m = pcall(require, Shared:FindFirstChild("Logic"):FindFirstChild("CaptureOdds"))
                if ok then captureOddsMod = m end
            end
        end
    end
    if not captureForMod then return nil end
    local ss = lp:GetAttribute("SpeedStat") or 15
    local sm = lp:GetAttribute("StaminaMax") or 200
    local luck = lp:GetAttribute("UpCatchLuck") or 0
    local v = 1 - math.clamp((b.stam or 100) / 100, 0, 1)
    local ok, ch = pcall(captureForMod.chance, b.sp, b.m or 1, b.a, ss, sm, v, luck)
    if not ok or type(ch) ~= "number" then return nil end
    if captureOddsMod then
        local ok2, shown = pcall(captureOddsMod.shown, ch)
        if ok2 and type(shown) == "number" then return shown end
    end
    return math.floor(ch * 100 + 0.5)
end

-- real hunt ring radius from the game's own PounceLock.range (beasts hover at the ring edge)
local pounceLockMod, speedCurveMod, movementCfg, beastAiCfg
local function ringRange()
    if not (pounceLockMod and speedCurveMod and movementCfg and beastAiCfg) then
        local Shared = game:GetService("ReplicatedStorage"):FindFirstChild("Shared")
        if Shared then
            if not pounceLockMod then
                local ok, m = pcall(require, Shared:FindFirstChild("Logic"):FindFirstChild("PounceLock"))
                if ok then pounceLockMod = m end
            end
            if not speedCurveMod then
                local ok, m = pcall(require, Shared:FindFirstChild("Logic"):FindFirstChild("SpeedCurve"))
                if ok then speedCurveMod = m end
            end
            if not movementCfg then
                local ok, m = pcall(require, Shared:FindFirstChild("Config"):FindFirstChild("Movement"))
                if ok then movementCfg = m end
            end
            if not beastAiCfg then
                local ok, m = pcall(require, Shared:FindFirstChild("Config"):FindFirstChild("BeastAI"))
                if ok then beastAiCfg = m end
            end
        end
    end
    if not (pounceLockMod and speedCurveMod and movementCfg and beastAiCfg) then return CFG.pounceRange end
    local ss = lp:GetAttribute("SpeedStat") or 15
    local ok, v = pcall(speedCurveMod.run, ss)
    if not ok then return CFG.pounceRange end
    local scale = 1
    local ch = lp.Character
    if ch then
        local ok2, sc = pcall(function() return ch:GetScale() end)
        if ok2 and type(sc) == "number" then scale = sc end
    end
    local reach = lp:GetAttribute("UpPounceReach") or 1
    local ok3, r = pcall(pounceLockMod.range, v, movementCfg.pounce.speedMult, movementCfg.pounce.lockTime, reach, beastAiCfg.catchRadius * scale + 1.2, 0)
    if ok3 and type(r) == "number" and r > 10 then return r end
    return CFG.pounceRange
end

-- real hunt state read from the HUD: "POUNCE" while hunt (aim) is held, "HUNT" otherwise
local heldLabel
local function huntHeld()
    if heldLabel and heldLabel.Parent then
        local t = heldLabel.Text
        if t == "POUNCE" then return true end
        if t == "HUNT" then return false end
    end
    heldLabel = nil
    local pg = lp:FindFirstChild("PlayerGui")
    if not pg then return false end
    for _, d in ipairs(pg:GetDescendants()) do
        if d:IsA("TextLabel") then
            local t = d.Text
            if t == "HUNT" or t == "POUNCE" then
                heldLabel = d
                return t == "POUNCE"
            end
        end
    end
    return false
end

--=====================================================================
-- HUB HOP / RACE / ABILITY
--=====================================================================
local function rootXZ()
    local r = getChar()
    if not r then return nil end
    return r.Position.X, r.Position.Z
end

local function hubOkForHop()
    local x, z = rootXZ()
    if not x then return false end
    if lp:GetAttribute("TutStep") ~= 0 then return false end
    if lp:GetAttribute("Training") == true or lp:GetAttribute("HeldUid") ~= nil then return false end
    local ok, inside = pcall(HubShape.inHub, x, z, 2)
    return ok and inside == true
end

local lastHop = 0
-- kind: "pen" (carrying safely, not at pen) or "pad" (at pen, empty-handed). Returns true if we moved.
local function hubHop(kind)
    if not CFG.useHubHop or os.clock() - lastHop < 4 then return false end
    if not hubOkForHop() then return false end
    local x, z = rootXZ()
    local plot = lp:GetAttribute("Plot")
    local carrying = lp:GetAttribute("Carrying") == true
    if kind == "pen" then
        if not carrying or lp:GetAttribute("CarrySafe") ~= true then return false end
        if typeof(plot) == "number" then
            local ok, at = pcall(HubShape.atPen, plot, x, z, 0)
            if ok and at then return false end
        end
    else
        if carrying or typeof(plot) ~= "number" then return false end
        local ok, near = pcall(HubShape.atPen, plot, x, z, 16)
        if not (ok and near) then return false end
    end
    local hop = Remotes:FindFirstChild("HubHop")
    if not hop then return false end
    lastHop = os.clock()
    hop:FireServer(kind)
    local t0 = os.clock()
    while os.clock() - t0 < 3 do
        task.wait(0.15)
        local nx, nz = rootXZ()
        if nx and (nx - x) ^ 2 + (nz - z) ^ 2 > 25 * 25 then
            log(string.format("hubhop %s ok %.0f,%.0f -> %.0f,%.0f", kind, x, z, nx, nz))
            return true
        end
    end
    log("hubhop " .. kind .. " no move (server ignored)")
    return false
end

-- short race: join once per race; captures made while joined score points
local lastRaceId = nil
local function raceTick()
    if not CFG.autoRace or CFG.masterOn == false then return end
    local ph = workspace:GetAttribute("ShortRacePhase")
    if ph ~= "intro" and ph ~= "run" then return end
    if lp:GetAttribute("RaceIn") == true then return end
    local id = workspace:GetAttribute("ShortRaceId")
    if id == nil or id == lastRaceId then return end
    local endAt = workspace:GetAttribute("ShortRaceEndAt")
    local minLeft = 10
    pcall(function() minLeft = require(Shared.Config.Event).SHORT_RACE.joinMinLeft or 10 end)
    if ph == "run" and type(endAt) == "number" and endAt - workspace:GetServerTimeNow() < minLeft then return end
    local rj = Remotes:FindFirstChild("RaceJoin")
    if not rj then return end
    lastRaceId = id
    rj:FireServer(true)
    task.wait(0.8)
    log("race join id=" .. tostring(id) .. " phase=" .. tostring(ph) .. " RaceIn=" .. tostring(lp:GetAttribute("RaceIn")))
end
task.spawn(function()
    while alive() do
        pcall(raceTick)
        task.wait(1)
    end
end)

-- ability: Attribute "Ability" = "Kind|Name|Level", cooldown gate = AbilityReady (server time)
local lastAbility = 0
local function abilityState()
    local a = lp:GetAttribute("Ability")
    if type(a) ~= "string" then return nil end
    local kind, name, lvl = string.match(a, "^(%a+)|(.-)|(%d+)$")
    if not kind then return nil end
    local rdy = lp:GetAttribute("AbilityReady")
    local ready = not (type(rdy) == "number" and workspace:GetServerTimeNow() < rdy)
    return kind, name, tonumber(lvl), ready
end

-- ctx: "chase" (dx,dz = unit dir to target, far = target is outside the ring), "escape"
local function useAbility(ctx, dx, dz, far)
    if not CFG.useAbility then return false end
    if os.clock() - lastAbility < 1 then return false end
    if lp:GetAttribute("TutStep") ~= 0 then return false end
    local kind, name, lvl, ready = abilityState()
    if not kind or not ready then return false end
    local fire = Remotes:FindFirstChild("UseAbility")
    if not fire then return false end
    local arg
    if ctx == "chase" then
        if kind == "Dash" then
            if not (far and dx) then return false end
            arg = Vector3.new(dx, 0, dz)
        elseif kind == "Magnet" or kind == "Lure" or kind == "Sight" then
            -- no-arg buffs: use them while closing on a target
        else
            return false
        end
    elseif ctx == "escape" then
        if kind == "Dash" and dx then
            arg = Vector3.new(dx, 0, dz)
        elseif kind ~= "Homeward" and kind ~= "Endless" then
            return false
        end
    else
        return false
    end
    lastAbility = os.clock()
    if arg then fire:FireServer(arg) else fire:FireServer() end
    log(string.format("ability %s (%s L%s) used ctx=%s", kind, tostring(name), tostring(lvl), ctx))
    return true
end

local function hunt(zone, timeout)
    setSlow(false)
    local t0 = os.clock()
    local nextTry = 0          -- pounce cooldown ends
    local nextLog = 0
    local heldSince = 0
    local wasHeld = false
    local focusId, focusSince = nil, 0
    local ringR = ringRange()
    huntRing = ringR
    local ringAt = os.clock() + 3
    local zLo, zHi = zoneRange(zone)
    local midZ = (zLo + zHi) * 0.5
    while os.clock() - t0 < (timeout or 60) do
        if not alive() then return false end
        if CFG.masterOn == false then return false end
        if lp:GetAttribute("Carrying") == true then return true end
        if not isDay() then log("hunt: night fell"); return false end
        local root, hum = getChar()
        if root and hum and hum.Health > 0 then
            local now = os.clock()
            if now >= ringAt then
                ringAt = now + 3
                ringR = ringRange()
                huntRing = ringR
            end
            local held = huntHeld()
            if held and not wasHeld then heldSince = now end
            wasHeld = held
            local best, bestId, bestD = pickTarget(zone, focusId)
            if best then
                if bestId ~= focusId then
                    focusId = bestId
                    focusSince = now
                end
                local px, pz = beastPos(best, now)
                local tx, tz = px or best.x, pz or best.z
                if not held then
                    -- hunt has no cooldown: turn it right back on
                    if now >= nextTry then
                        hum:MoveTo(Vector3.new(tx, root.Position.Y, tz))
                        tapF()
                        task.wait(0.12)
                        local h2 = huntHeld()
                        if h2 then heldSince = os.clock() end
                        wasHeld = h2
                        log(string.format("hunt on id=%s d=%.0f pct=%s held=%s", tostring(bestId), bestD, tostring(beastPct(best)), tostring(h2)))
                    else
                        hum:MoveTo(Vector3.new(tx, root.Position.Y, tz))
                    end
                    task.wait(0.08)
                elseif bestD > ringR then
                    local cdx, cdz, cdist = navDir(root.Position.X, root.Position.Z, tx, tz)
                    local look = math.min(cdist or 30, 30)
                    if look < 14 then look = 14 end
                    if cdist and bestD > ringR + 20 and bestD < 260 then
                        pcall(useAbility, "chase", cdx, cdz, true)
                    end
                    hum:MoveTo(Vector3.new(root.Position.X + cdx * look, root.Position.Y, root.Position.Z + cdz * look))
                    if now >= nextLog then
                        nextLog = now + 2.5
                        log(string.format("hunt chase id=%s d=%.0f ring=%.1f pct=%s stam=%s pos=%.0f,%.0f", tostring(bestId), bestD, ringR, tostring(beastPct(best)), tostring(best.stam), root.Position.X, root.Position.Z))
                    end
                    task.wait(0.1)
                else
                    -- inside the ring: keep the target in the circle until the catch rate is high enough
                    hum:MoveTo(Vector3.new(tx, root.Position.Y, tz))
                    local pct = beastPct(best)
                    local holdT = now - focusSince
                    local good = (pct and pct >= CFG.pouncePct) or (pct == nil and holdT >= CFG.aimHold)
                    if now >= nextTry and holdT >= CFG.minHold and (good or holdT >= CFG.maxHold) then
                        tapF()   -- pounce (turns hunt off)
                        local timeoutPounce = not good
                        log(string.format("hunt pounce id=%s d=%.1f ring=%.1f sp=%s pct=%s stam=%s focus=%.1f held=%.1f%s pos=%.0f,%.0f", tostring(bestId), bestD, ringR, tostring(best.sp), tostring(pct), tostring(best.stam), holdT, now - heldSince, timeoutPounce and " MAX" or "", root.Position.X, root.Position.Z))
                        nextTry = os.clock() + CFG.pounceCooldown
                        wasHeld = false
                        task.wait(0.9)
                        -- re-enable hunt immediately after the pounce (only the pounce is on cooldown)
                        if alive() and lp:GetAttribute("Carrying") ~= true and isDay() and not huntHeld() then
                            tapF()
                            task.wait(0.12)
                            if huntHeld() then heldSince = os.clock(); wasHeld = true end
                        end
                    end
                    task.wait(0.06)
                end
            else
                focusId = nil
                if not held then
                    if now >= nextTry then
                        tapF()
                        task.wait(0.12)
                        if huntHeld() then heldSince = os.clock(); wasHeld = true end
                    end
                end
                -- nothing in range: head for the nearest fresh beast in this zone, else the zone middle
                local nb, nbd
                for _, ob in pairs(tracked) do
                    if ob.x and (now - (ob.t or 0) < CFG.specialFresh) and ob.z <= zHi and ob.z >= zLo then
                        local ddx, ddz = ob.x - root.Position.X, ob.z - root.Position.Z
                        local dd = ddx * ddx + ddz * ddz
                        if not nbd or dd < nbd then nb, nbd = ob, dd end
                    end
                end
                if nb then
                    local cdx, cdz = navDir(root.Position.X, root.Position.Z, nb.x, nb.z)
                    hum:MoveTo(Vector3.new(root.Position.X + cdx * 30, root.Position.Y, root.Position.Z + cdz * 30))
                else
                    hum:MoveTo(Vector3.new(0, root.Position.Y, midZ))
                end
                if now >= nextLog then
                    nextLog = now + 2.5
                    local n = 0
                    for _ in pairs(tracked) do n += 1 end
                    log(string.format("hunt roam zone=%d pos=%.0f,%.0f held=%s tracked=%d nearest=%s ring=%.0f", zone, root.Position.X, root.Position.Z, tostring(held), n, nbd and string.format("%.0f", math.sqrt(nbd)) or "none", ringR))
                end
                task.wait(0.15)
            end
        end
        task.wait(0.05)
    end
    return lp:GetAttribute("Carrying") == true
end

--=====================================================================
-- ESCAPE + DEPOSIT
--=====================================================================
local function escapeHome()
    local root = getChar()
    if not root then return false end
    if lp:GetAttribute("Carrying") ~= true then return false end
    local stopFn = function() return lp:GetAttribute("Carrying") ~= true end
    pcall(function()
        local kind = abilityState()
        if kind == "Homeward" or kind == "Endless" then
            local x0, z0 = rootXZ()
            if useAbility("escape") and kind == "Homeward" then
                local t0 = os.clock()
                while os.clock() - t0 < 5 do
                    task.wait(0.2)
                    local x1, z1 = rootXZ()
                    if z1 and z1 > -152 then break end
                end
            end
        end
    end)
    navTo(0, -100, CFG.escapeTimeout, 10, stopFn)
    root = getChar()
    if root and root.Position.Z > -152 then return true end
    log("escape failed pos=" .. (root and string.format("%.0f,%.0f", root.Position.X, root.Position.Z) or "?"))
    return false
end

local function penPoint()
    local plot = lp:GetAttribute("Plot")
    if typeof(plot) ~= "number" then return nil end
    local cx, cz = HubShape.plotCentre(plot)
    local slots
    local map = workspace:FindFirstChild("Map")
    local plots = map and map:FindFirstChild("Plots")
    local pm = plots and plots:FindFirstChild("Plot" .. tostring(plot))
    if pm then slots = pm:GetAttribute("PenSlots") end
    local root = getChar()
    local rx, rz = 0, 0
    if root then rx, rz = root.Position.X, root.Position.Z end
    local bestX, bestZ, bestD = nil, nil, 1e18
    for ix = -80, 80, 2 do
        for iz = -80, 80, 2 do
            local x, z = cx + ix, cz + iz
            local ok, inside = pcall(HubShape.atPen, plot, x, z, 0, slots)
            if ok and inside then
                local dx, dz = x - rx, z - rz
                local d = dx * dx + dz * dz
                if d < bestD then bestD, bestX, bestZ = d, x, z end
            end
        end
    end
    return bestX, bestZ
end

-- click the game's own "EQUIP BEST" button in the Tails menu (it uses the full owned-tails data)
local lastTailUi = 0
local function equipBestTailUI()
    if os.clock() - lastTailUi < 30 then return end
    lastTailUi = os.clock()
    local pg = lp:FindFirstChild("PlayerGui")
    local menu = pg and pg:FindFirstChild("TailsMenu", true)
    local eq = pg and pg:FindFirstChild("EquipBest", true)
    if not (menu and eq) then return end
    local before = lp:GetAttribute("TailKey")
    local function tap6()
        VIM:SendKeyEvent(true, Enum.KeyCode.Six, false, game)
        task.wait(0.05)
        VIM:SendKeyEvent(false, Enum.KeyCode.Six, false, game)
    end
    tap6()
    task.wait(0.75)
    if menu.Visible then
        local pos, sz = eq.AbsolutePosition, eq.AbsoluteSize
        local x, y = pos.X + sz.X / 2, pos.Y + sz.Y / 2
        VIM:SendMouseButtonEvent(x, y, 0, true, game, 1)
        task.wait(0.08)
        VIM:SendMouseButtonEvent(x, y, 0, false, game, 1)
        task.wait(0.6)
        if menu.Visible then tap6(); task.wait(0.4) end
        local after = lp:GetAttribute("TailKey")
        if after ~= before then
            log("best tail equipped via UI: " .. tostring(before) .. " -> " .. tostring(after))
        end
    else
        log("equipBestTailUI: tails menu did not open")
    end
end

local lastPenBest = 0
local lastBoost = 0
local function deposit()
    if lp:GetAttribute("Carrying") ~= true then return true end
    pcall(hubHop, "pen")
    for attempt = 1, 3 do
        local px, pz = penPoint()
        if not px then log("deposit: no pen point"); return false end
        navTo(px, pz, 15, 3)
        task.wait(0.25)
        Remotes:FindFirstChild("Deposit"):FireServer()
        local t0 = os.clock()
        while os.clock() - t0 < 1.5 do
            task.wait(0.1)
            if lp:GetAttribute("Carrying") ~= true then
                if os.clock() - lastPenBest > 5 then
                    lastPenBest = os.clock()
                    local pb = Remotes:FindFirstChild("PenEquipBest")
                    if pb then pb:FireServer() end
                end
                _G.WIP2_EXTRA = (_G.WIP2_EXTRA or 0) + 1
                log("deposit ok income=" .. string.format("%.1f", attr("Income", 0)))
                lastPenBest = os.clock()
                local pb2 = Remotes:FindFirstChild("PenEquipBest")
                if pb2 then pcall(function() pb2:FireServer() end) end
                equipBestTailUI()
                return true
            end
        end
        log("deposit: still carrying (attempt " .. attempt .. ")")
        task.wait(0.3)
    end
    return false
end

--=====================================================================
-- ESSENCE (walk over the crystals on our plot to collect them)
--=====================================================================
local function collectEssence()
    if CFG.autoEssence == false then return end
    if lp:GetAttribute("Carrying") == true then return end
    local pieces = lp:GetAttribute("EssencePieces")
    if type(pieces) ~= "number" or pieces <= 0 then return end
    local cs = workspace:FindFirstChild("ClientShrines")
    if not cs then return end
    local spots, seen = {}, {}
    for _, ch in ipairs(cs:GetChildren()) do
        if ch.Name == "EssenceCrystal" then
            local pp = ch.Position
            local key = math.floor(pp.X + 0.5) .. "," .. math.floor(pp.Z + 0.5)
            if not seen[key] then
                seen[key] = true
                spots[#spots + 1] = { x = pp.X, z = pp.Z }
            end
        end
    end
    if #spots == 0 then return end
    local r0 = getChar()
    if r0 then
        local rx, rz = r0.Position.X, r0.Position.Z
        table.sort(spots, function(a, b)
            return (a.x - rx) ^ 2 + (a.z - rz) ^ 2 < (b.x - rx) ^ 2 + (b.z - rz) ^ 2
        end)
    end
    local before = pieces
    for _, sp in ipairs(spots) do
        if not alive() then return end
        if (lp:GetAttribute("EssencePieces") or 0) <= 0 then break end
        local t0 = os.clock()
        while os.clock() - t0 < 2.5 do
            local r, hum = getChar()
            if not r or not hum then break end
            local dx, dz = sp.x - r.Position.X, sp.z - r.Position.Z
            if dx * dx + dz * dz <= 5 then break end
            hum:MoveTo(Vector3.new(sp.x, r.Position.Y, sp.z))
            task.wait(0.07)
        end
        task.wait(0.12)
    end
    local after = lp:GetAttribute("EssencePieces")
    if after ~= before then
        log("essence collected " .. tostring(before) .. "->" .. tostring(after) .. " pending=" .. string.format("%.0f", lp:GetAttribute("EssencePending") or -1))
    end
end

--=====================================================================
-- TAIL GROWTH (bed GrowPrompt -> Remotes.Grow, spends essence)
--=====================================================================
local shortMult = { [""] = 1, K = 1e3, M = 1e6, B = 1e9, T = 1e12, Qa = 1e15, Qi = 1e18 }
local function parseShort(str)
    if type(str) ~= "string" then return nil end
    local n, suf = str:match("^([%d%.]+)(%a*)$")
    if not n then return nil end
    local mult = shortMult[suf] or 1
    return (tonumber(n) or 0) * mult
end
-- the bed billboard ("GT_GrowLabel") shows "<essence>/<needed>" for the next tail grow
local function growBillboard()
    local pg = lp:FindFirstChild("PlayerGui")
    local bl = pg and pg:FindFirstChild("GT_GrowLabel", true)
    if not bl then return nil end
    for _, d in ipairs(bl:GetDescendants()) do
        if d:IsA("TextLabel") then
            local a, b = (d.Text or ""):match("^([%d%.]+%a*)/([%d%.]+%a*)$")
            if a then
                return { haveStr = a, needStr = b, have = parseShort(a) or 0, need = parseShort(b) or 0 }
            end
        end
    end
    return nil
end

local lastGrowNote = 0
local function autoGrow()
    if CFG.autoGrowTail == false then return end
    if lp:GetAttribute("Carrying") == true then return end
    local maxStage = GrowCfg.maxStage or 15
    local stage = lp:GetAttribute("TailStage") or 1
    if stage >= maxStage then return end
    local plots = workspace:FindFirstChild("Map") and workspace.Map:FindFirstChild("Plots")
    local pm = plots and plots:FindFirstChild("Plot" .. tostring(lp:GetAttribute("Plot")))
    local bed = pm and pm:FindFirstChild("Bed")
    if not bed then return end
    navTo(bed.Position.X, bed.Position.Z, 15, 5)
    task.wait(0.2)
    local gb = growBillboard()
    if gb and gb.need > 0 and gb.have < gb.need then
        if os.clock() - lastGrowNote > 60 then
            lastGrowNote = os.clock()
            log(string.format("tail grow stage %d: %s/%s essence (%.0f short)", stage, gb.haveStr, gb.needStr, gb.need - gb.have))
        end
        return
    end
    local g = Remotes:FindFirstChild("Grow")
    if not g then return end
    local misses = 0
    for _ = 1, 8 do
        local s = lp:GetAttribute("TailStage") or 1
        if s >= maxStage then break end
        g:FireServer()
        task.wait(0.8)
        local ns = lp:GetAttribute("TailStage") or 1
        if ns > s then
            misses = 0
            log(string.format("tail grew stage %d -> %d (size %s)", s, ns, tostring(lp:GetAttribute("TailSize"))))
        else
            misses += 1
            if misses >= 2 then break end
        end
    end
end

--=====================================================================
-- CLAIMS (daily / offline / free beast / index)
--=====================================================================
local lastClaims = 0
local function doClaims(force)
    if CFG.autoClaims == false then return end
    if not force and os.clock() - lastClaims < 300 then return end
    lastClaims = os.clock()
    local function fire(name, ...)
        local r = Remotes:FindFirstChild(name)
        if r then
            local args = table.pack(...)
            pcall(function() r:FireServer(table.unpack(args, 1, args.n)) end)
        end
    end
    fire("ClaimDaily")
    task.wait(0.25)
    fire("ClaimOffline")
    task.wait(0.25)
    fire("ClaimFreeBeast")
    task.wait(0.25)
    fire("IndexClaim", 0, "All")
    task.wait(0.25)
    for i = 1, 3 do
        fire("DailyClaim", i)
        task.wait(0.25)
    end
    for i = 1, 8 do
        fire("ClaimGift", i)
        task.wait(0.35)
    end
    log("claims fired")
end

--=====================================================================
-- UPGRADES (spend cash on the upgrade tree, priority order)
--=====================================================================
local UPGRADE_ORDER = {
    "PenSlots", "NestEgg", "GoldenShrine", "Dreamer",
    "RunTraining", "LaunchPad", "EssenceFluff", "EssenceSpring",
    "PounceReach", "PounceCooldown", "BeastForm",
}
local lastUpgrades = 0
local function doUpgrades(force)
    if CFG.autoUpgrades == false then return end
    if not force and os.clock() - lastUpgrades < 25 then return end
    lastUpgrades = os.clock()
    local r = Remotes:FindFirstChild("BuyUpgrade")
    if not r then return end
    local before = lp:GetAttribute("UpBiome")
    for _, id in ipairs(UPGRADE_ORDER) do
        pcall(function() r:FireServer(id) end)
        task.wait(0.08)
    end
end

--=====================================================================
-- EGGS
--=====================================================================
local function eggBag()
    local out = {}
    local s = lp:GetAttribute("EggBag")
    if type(s) ~= "string" then return out end
    for k, a, h, sl in string.gmatch(s, "(%d+):(%a):(%d+):?(%d*)") do
        out[#out + 1] = { k = tonumber(k), alpha = a == "A", h = tonumber(h) or 0, s = tonumber(sl) or 1 }
    end
    return out
end

local function nestParts()
    local plot = lp:GetAttribute("Plot")
    local map = workspace:FindFirstChild("Map")
    local plots = map and map:FindFirstChild("Plots")
    if not plots or typeof(plot) ~= "number" then return nil, nil end
    local pm = plots:FindFirstChild("Plot" .. tostring(plot))
    local nest = pm and pm:FindFirstChild("EggNest")
    local base = nest and nest:FindFirstChild("Base")
    return nest, base
end

local function handleEggs()
    if CFG.autoEggs == false then return end
    if lp:GetAttribute("Carrying") == true then return end
    local eggs = eggBag()
    if #eggs == 0 then return end
    local nest, base = nestParts()
    if not base then return end
    local now = workspace:GetServerTimeNow()
    local remote = Remotes:FindFirstChild("EggNest")
    if not remote then return end
    -- hatch a ready egg
    for _, e in ipairs(eggs) do
        if e.h > 0 and e.h <= now then
            navTo(base.Position.X, base.Position.Z, 20, 6)
            task.wait(0.2)
            remote:FireServer("hatch", nest:GetAttribute("Slot") or 1)
            log("egg hatch k=" .. tostring(e.k))
            task.wait(1.2)
            return
        end
    end
    -- the nest holds one egg: wait while another is still incubating
    for _, e in ipairs(eggs) do
        if e.h > now then return end
    end
    -- put a bagged egg on the nest
    for _, e in ipairs(eggs) do
        if e.h == 0 then
            remote:FireServer("hold", e.k)
            task.wait(0.5)
            if lp:GetAttribute("HoldEgg") == e.k then
                navTo(base.Position.X, base.Position.Z, 20, 6)
                task.wait(0.2)
                remote:FireServer("place", nest:GetAttribute("Slot") or 1)
                log("egg place k=" .. tostring(e.k))
                task.wait(0.7)
            end
            return
        end
    end
end

--=====================================================================
-- MAIN LOOP
--=====================================================================
local state = "boot"
local HUB_GATE_X, HUB_GATE_Z = 0, -135

-- walk to the Fuse Machine (hub) and fuse until the stash has room again; the server wants us next to it
local FUSE_X, FUSE_Z = -150, -118
local function stashCountUI()
    if stashAt and #stashList > 0 then return #stashList end
    local ui = scanStashUI()
    if not ui then return nil end
    local n = 0
    for _, e in ipairs(ui) do if not e.inPen and not usedUid[e.uid] then n += 1 end end
    return n + (_G.WIP2_EXTRA or 0)
end

local lastFuseSession = 0
local function fuseSession()
    local n = stashCountUI()
    if not n then return false end
    log(string.format("fuse session: stash %d -> target %d, walking to the machine", n, CFG.fuseStopAt or 150))
    local stopFn = function() return not isDay() or not alive() end
    local root = getChar()
    if root and root.Position.Z < -140 then
        navTo(HUB_GATE_X, HUB_GATE_Z, 40, 8, stopFn)
    end
    if not navTo(FUSE_X, FUSE_Z, 40, 5, stopFn) then
        log("fuse session: could not reach the machine")
        return false
    end
    local t0, idle = os.clock(), 0
    while alive() and isDay() and os.clock() - t0 < 240 do
        local cnt = stashCountUI()
        if not cnt or cnt <= (CFG.fuseStopAt or 150) then break end
        lastFuseTry = 0
        local before = lastFuseUids
        autoFuse()
        if lastFuseUids == before then
            idle += 1
            if idle >= 3 then log("fuse session: nothing fusable left"); break end
        else
            idle = 0
        end
        task.wait(3.2)
    end
    log("fuse session done: stash=" .. tostring(stashCountUI()))
    return true
end


-- AUTO SELL: sell the lowest earners the Backpack shows ($/s on each card) once the stash is nearly full
local sellBad = {}

-- pen pets' income in base units (species income x mult, from the plot attributes) and the factor the game then applies
local OddsM
local function incomeOfRec(rec)
    local base = BeastsCfg and BeastsCfg.list[rec.s] and BeastsCfg.list[rec.s].income
    if not (FuseRulesM and BeastsCfg) then eggPet({}) end
    if not OddsM then pcall(function() OddsM = require(Shared.Config.Odds) end) end
    if FuseRulesM and BeastsCfg and OddsM then
        local ok, v = pcall(FuseRulesM.baseIncome, BeastsCfg, OddsM, rec)
        if ok and type(v) == "number" then return v end
    end
    return base
end

local function penStats()
    local pm = plotModel()
    if not pm then return nil end
    if not BeastsCfg then eggPet({}) end
    if not BeastsCfg then return nil end
    local list, sum = {}, 0
    for i = 1, 10 do
        local desc = pm:GetAttribute("P" .. i)
        if type(desc) == "string" then
            local sp = tonumber(string.match(desc, "^(%d+)"))
            local mult = tonumber(string.match(desc, "^%d+|[^|]*|([^|]*)"))
            local b = sp and BeastsCfg.list[sp]
            if b and mult then
                list[#list + 1] = b.income * mult
                sum += b.income * mult
            end
        end
    end
    if #list == 0 then return nil end
    local total = attr("Income", 0)
    return { avg = sum / #list, n = #list, k = (sum > 0 and total > 0) and total / sum or 1 }
end

local function planSell()
    local ui = scanStashUI()
    if not ui then return nil end
    local okB, BeastsCfg2 = pcall(require, Shared.Config.Beasts)
    local okS, SellRulesM = pcall(require, Shared.Logic.SellRules)
    if not (okB and okS) then return nil end
    local byName = {}
    for _, v in pairs(BeastsCfg2.list) do if v.name then byName[v.name] = v end end
    local all, stashN = {}, 0
    for _, e in ipairs(ui) do
        if e.rateN and not usedUid[e.uid] then
            all[#all + 1] = e
            if not e.inPen then stashN += 1 end
        end
    end
    table.sort(all, function(a, b) return a.rateN > b.rateN end)
    local n = math.min(CFG.sellTopN or 8, #all)
    if n == 0 then return nil end
    local sum = 0
    for i = 1, n do sum += all[i].rateN end
    local avg = sum / n
    local ps = penStats()
    if ps and ps.avg * ps.k > avg then avg = ps.avg * ps.k end   -- the cards can be older than your pen
    local bestOf = {}
    for _, e in ipairs(all) do if not bestOf[e.name] then bestOf[e.name] = e.uid end end
    local cands = {}
    for _, e in ipairs(all) do
        if not e.inPen and not e.fav and not lockedUid[e.uid] and not sellBad[e.uid] and bestOf[e.name] ~= e.uid then
            local b = byName[e.name]
            local rank = b and table.find(SellRulesM.order, b.rarity) or 99
            if rank <= (CFG.sellMaxRank or 4) and e.rateN < (CFG.sellFrac or 0.25) * avg then
                e.rarity = b and b.rarity or "?"
                cands[#cands + 1] = e
            end
        end
    end
    table.sort(cands, function(a, b) return a.rateN < b.rateN end)
    local need = math.max(0, stashN - (CFG.sellTargetAt or 150))
    local pick = {}
    for i = 1, math.min(need, #cands, SellRulesM.maxMany or 200) do pick[i] = cands[i] end
    return { pick = pick, avg = avg, stashN = stashN, cands = #cands, need = need }
end

local function sellSession()
    local plan = planSell()
    if not plan then return false end
    if #plan.pick == 0 then
        log(string.format("auto sell: nothing to sell (stash %d, %d candidates, top%d avg $%.0f/s)", plan.stashN, plan.cands, CFG.sellTopN or 8, plan.avg))
        return false
    end
    local rar = {}
    for _, e in ipairs(plan.pick) do rar[e.rarity] = (rar[e.rarity] or 0) + 1 end
    local rs = {}
    for k, v in pairs(rar) do rs[#rs + 1] = k .. "x" .. v end
    log(string.format("auto sell plan%s: stash %d -> %d, selling %d (rate $%.0f..$%.0f/s, cutoff $%.0f/s = %.0f%% of top%d avg $%.0f/s) rarities: %s",
        CFG.sellDryRun and " [DRY RUN]" or "", plan.stashN, plan.stashN - #plan.pick, #plan.pick,
        plan.pick[1].rateN, plan.pick[#plan.pick].rateN, (CFG.sellFrac or 0.25) * plan.avg, (CFG.sellFrac or 0.25) * 100, CFG.sellTopN or 8, plan.avg, table.concat(rs, " ")))
    if CFG.sellDryRun then
        for i = 1, math.min(8, #plan.pick) do
            local e = plan.pick[i]
            log(string.format("  would sell #%d %s (%s) %s", e.uid, e.name, e.rarity, e.rate))
        end
        return false
    end
    local ss = HubShape.sellShop
    if not ss then log("auto sell: no sell shop position"); return false end
    local stopFn = function() return not isDay() or not alive() end
    local root = getChar()
    if root and root.Position.Z < -140 then navTo(HUB_GATE_X, HUB_GATE_Z, 40, 8, stopFn) end
    if not navTo(ss.x, ss.z, 40, math.max(4, (ss.reach or 12) * 0.5), stopFn) then
        log("auto sell: could not reach the sell shop")
        return false
    end
    local sm = Remotes:FindFirstChild("SellMany")
    if not sm then return false end
    local totalSold, totalRejected = 0, 0
    for round = 1, 4 do
        local pick = plan.pick
        local i = 1
        while i <= #pick do
            local chunk = {}
            for j = i, math.min(i + 49, #pick) do chunk[#chunk + 1] = pick[j].uid end
            sm:FireServer(chunk)
            task.wait(1.6)
            for _, uid in ipairs(chunk) do
                if goneUid[uid] then
                    usedUid[uid] = true
                    totalSold += 1
                else
                    sellBad[uid] = true   -- the server refused it (egg / mutated / protected): never retry
                    totalRejected += 1
                end
            end
            i += 50
        end
        plan = planSell()
        if not plan or #plan.pick == 0 then break end
        log(string.format("auto sell: round %d, %d sold so far, %d refused, still need %d", round, totalSold, totalRejected, plan.need))
    end
    log(string.format("auto sell: done, %d sold, %d refused by the server", totalSold, totalRejected))
    return totalSold > 0
end


-- remember every pet while it sits in the pen (uid -> species / income): pets that get bumped out of the pen land in the stash with no other record
_G.WIP2_PENSNAP = _G.WIP2_PENSNAP or {}
local penSnap = _G.WIP2_PENSNAP
task.spawn(function()
    while alive() do
        pcall(function()
            local pm = plotModel()
            if pm and BeastsCfg then
                for i = 1, 10 do
                    local pid = tonumber(pm:GetAttribute("PId" .. i))
                    local desc = pm:GetAttribute("P" .. i)
                    if pid and type(desc) == "string" then
                        local sp = tonumber(string.match(desc, "^(%d+)"))
                        local mult = tonumber(string.match(desc, "^%d+|[^|]*|([^|]*)"))
                        local b = sp and BeastsCfg.list[sp]
                        if b and mult then penSnap[pid] = { sp = sp, inc = b.income * mult } end
                    end
                end
            end
        end)
        task.wait(2)
    end
end)

local sellSeen = {}
local function sellNewCatches(force)
    if CFG.autoSell ~= true or CFG.sellNewCatches == false then return false end
    local ps = penStats()
    if not ps or not stashSet then return false end
    if not BeastsCfg then eggPet({}) end
    local okS, SellRulesM = pcall(require, Shared.Logic.SellRules)
    if not (okS and BeastsCfg) then return false end
    local cutoff = (CFG.sellNewFrac or 1) * ps.avg
    -- species we already hold (cards + known records): never sell the first one of a species
    local held = {}
    local ui = scanStashUI()
    local byName = {}
    for _, v in pairs(BeastsCfg.list) do if v.name then byName[v.name] = v end end
    if ui then
        for _, e in ipairs(ui) do
            local b = byName[e.name]
            if b then held[b.name] = (held[b.name] or 0) + 1 end
        end
    end
    local picks = {}
    local entries = {}
    for uid in pairs(stashSet) do
        local info = petInfo[uid]
        local snap = penSnap[uid]
        if info and info.rec then
            entries[uid] = { sp = info.rec.s, inc = incomeOfRec(info.rec), egg = info.egg }
        elseif snap then
            entries[uid] = { sp = snap.sp, inc = snap.inc, egg = false }
        end
    end
    for uid, e in pairs(entries) do
        local b = BeastsCfg.list[e.sp]
        if b then held[b.name] = (held[b.name] or 0) + 1 end
    end
    local pmH = plotModel()
    if pmH then
        for i = 1, 10 do
            local d0 = pmH:GetAttribute("P" .. i)
            local sp0 = type(d0) == "string" and tonumber(string.match(d0, "^(%d+)"))
            local b0 = sp0 and BeastsCfg.list[sp0]
            if b0 then held[b0.name] = (held[b0.name] or 0) + 1 end
        end
    end
    for uid, e in pairs(entries) do
        if not e.egg and not lockedUid[uid] and not sellBad[uid] and not usedUid[uid] and not sellSeen[uid] then
            local b = BeastsCfg.list[e.sp]
            local inc = e.inc
            local rank = b and table.find(SellRulesM.order, b.rarity) or 99
            if force then log(string.format("  eval #%d %s (%s rank %d) income=%s cutoff=%.0f held=%d", uid, b and b.name or "?", b and b.rarity or "?", rank, tostring(inc and math.floor(inc)), cutoff, b and held[b.name] or 0)) end
            if b and inc then
                if rank <= (CFG.sellNewMaxRank or 10) and inc < cutoff and (CFG.sellKeepFirst == false or (held[b.name] or 0) >= 2) then
                    picks[#picks + 1] = { uid = uid, name = b.name, rarity = b.rarity, inc = inc }
                end
            end
        end
    end
    if #picks < (force and 1 or (CFG.sellNewMin or 4)) then return false end
    table.sort(picks, function(a, b) return a.inc < b.inc end)
    log(string.format("auto sell new catches%s: %d pets below %.0f%% of the pen average (%s/s of %d pen pets)",
        CFG.sellDryRun and " [DRY RUN]" or "", #picks, (CFG.sellNewFrac or 1) * 100, string.format("%.0f", ps.avg), ps.n))
    for i = 1, math.min(6, #picks) do
        log(string.format("  %s %s #%d income %.0f vs cutoff %.0f", CFG.sellDryRun and "would sell" or "selling", picks[i].name, picks[i].uid, picks[i].inc, cutoff))
    end
    if CFG.sellDryRun then
        for _, pk in ipairs(picks) do sellSeen[pk.uid] = true end
        return false
    end
    local ss = HubShape.sellShop
    local stopFn = function() return not isDay() or not alive() end
    local root = getChar()
    if root and root.Position.Z < -140 then navTo(HUB_GATE_X, HUB_GATE_Z, 40, 8, stopFn) end
    if not (ss and navTo(ss.x, ss.z, 40, math.max(4, (ss.reach or 12) * 0.5), stopFn)) then
        log("auto sell: could not reach the sell shop")
        return false
    end
    local sm = Remotes:FindFirstChild("SellMany")
    if not sm then return false end
    local sold, refused = 0, 0
    local i = 1
    while i <= #picks do
        local chunk = {}
        for j = i, math.min(i + 49, #picks) do chunk[#chunk + 1] = picks[j].uid end
        sm:FireServer(chunk)
        task.wait(1.6)
        for _, uid in ipairs(chunk) do
            sellSeen[uid] = true
            if goneUid[uid] then usedUid[uid] = true; sold += 1 else sellBad[uid] = true; refused += 1 end
        end
        i += 50
    end
    log(string.format("auto sell new catches: %d sold, %d refused", sold, refused))
    return sold > 0
end


--=====================================================================
-- INDEX: label every beast, prefer species you do not own, visit zones that still hide unowned ones
--=====================================================================
local OWNED_FILE = "wip2-owned-" .. tostring(lp.UserId) .. ".json"
local HttpS = game:GetService("HttpService")
pcall(function()
    if type(isfile) == "function" and isfile(OWNED_FILE) then
        for _, id in ipairs(HttpS:JSONDecode(readfile(OWNED_FILE))) do ownedSp[tonumber(id)] = true end
    end
end)
local zoneSpecies = {}      -- zone -> list of huntable species ids (spawnPct > 0)
local function buildZoneSpecies()
    if next(zoneSpecies) or not (Beasts and Beasts.list) then return end
    for id, e in pairs(Beasts.list) do
        local z = e.biome
        if type(z) == "number" and z >= 1 and (e.spawnPct or 0) > 0 then
            zoneSpecies[z] = zoneSpecies[z] or {}
            table.insert(zoneSpecies[z], id)
        end
    end
end
local function unknownIn(z)
    buildZoneSpecies()
    local n = 0
    for _, id in ipairs(zoneSpecies[z] or {}) do if not ownedSp[id] then n += 1 end end
    return n
end

-- seed the owned set from everything we hold, and save it
task.spawn(function()
    local lastSave = os.clock()
    while alive() do
        pcall(function()
            local pm = plotModel()
            if pm then
                for i = 1, 10 do
                    local d = pm:GetAttribute("P" .. i)
                    local sp = type(d) == "string" and tonumber(string.match(d, "^(%d+)"))
                    if sp then markOwned(sp) end
                end
            end
            for _, info in pairs(petInfo) do if info.rec then markOwned(info.rec.s) end end
            for _, sn in pairs(penSnap) do markOwned(sn.sp) end
            local ui = scanStashUI()
            if Beasts and Beasts.list then
                local byName = {}
                for id, e in pairs(Beasts.list) do byName[e.name] = id end
                for _, e in ipairs(ui or {}) do if byName[e.name] then markOwned(byName[e.name]) end end
            end
        end)
        if ownedDirty and os.clock() - lastSave > 20 and type(writefile) == "function" then
            ownedDirty = false
            lastSave = os.clock()
            local list = {}
            for id in pairs(ownedSp) do list[#list + 1] = id end
            pcall(function() writefile(OWNED_FILE, HttpS:JSONEncode(list)) end)
        end
        task.wait(10)
    end
end)

-- read the game's own tags (NEW! / ??? = species not in your Index) and add our own label on every beast
local function rarityHex(r)
    local c = Beasts.rarityColor and Beasts.rarityColor[r]
    if not c then return "#FFFFFF" end
    return string.format("#%02X%02X%02X", c[1], c[2], c[3])
end
local function sweepBeasts()
    local folder = workspace:FindFirstChild("ClientBeasts")
    if not folder then return end
    local wsOk = true
    pcall(function()
        local ws = require(lp.PlayerScripts.Client.Fx.WildSilhouette)
        if ws and ws.enabled and ws.enabled() ~= true then wsOk = false end
    end)
    for _, model in ipairs(folder:GetChildren()) do
        if model:IsA("Model") then
            local tag = model:FindFirstChild("BeastTag", true)
            local part = tag and tag.Parent
            if part and part:IsA("BasePart") then
                local pos = part.Position
                local bestB, bestD = nil, 30 * 30
                for _, b in pairs(tracked) do
                    if b.x and b.sp then
                        local dx, dz = b.x - pos.X, b.z - pos.Z
                        local d = dx * dx + dz * dz
                        if d < bestD then bestD, bestB = d, b end
                    end
                end
                local nameL, newL = tag:FindFirstChild("Name"), tag:FindFirstChild("New")
                local isNew = (newL and newL.Visible == true) or (nameL and string.find(nameL.Text, "NEW", 1, true) ~= nil)
                if bestB and wsOk then
                    if isNew then
                        if not ownedSp[bestB.sp] then newSp[bestB.sp] = true end
                    elseif nameL and nameL.Text ~= "???" then
                        markOwned(bestB.sp)
                    end
                end
                local gui = part:FindFirstChild("WIP2Tag")
                if CFG.labels == false then
                    if gui then gui:Destroy() end
                else
                    if not gui then
                        gui = Instance.new("BillboardGui")
                        gui.Name = "WIP2Tag"
                        gui.Size = UDim2.fromOffset(300, 46)
                        gui.StudsOffsetWorldSpace = Vector3.new(0, 8, 0)
                        gui.AlwaysOnTop = true
                        gui.MaxDistance = 2500
                        gui.LightInfluence = 0
                        local tl = Instance.new("TextLabel")
                        tl.Name = "T"
                        tl.BackgroundTransparency = 1
                        tl.Size = UDim2.fromScale(1, 1)
                        tl.RichText = true
                        tl.Font = Enum.Font.GothamBold
                        tl.TextSize = 14
                        tl.TextColor3 = Color3.new(1, 1, 1)
                        tl.TextStrokeTransparency = 0.2
                        tl.Parent = gui
                        gui.Parent = part
                    end
                    local e = bestB and Beasts.list[bestB.sp]
                    local nm = e and e.name or (nameL and nameL.Text) or "?"
                    local rar = e and e.rarity or (string.match(model.Name, "^Mystery_(%a+)") or "")
                    local sp2 = tag:FindFirstChild("Speed")
                    local od = tag:FindFirstChild("Income")
                    local line1 = (isNew and '<font color="#FFD63C">NEW  </font>' or "") .. nm
                        .. (rar ~= "" and ('  <font color="' .. rarityHex(rar) .. '">' .. rar .. "</font>") or "")
                    local extra = {}
                    if bestB and bestB.a then extra[#extra + 1] = "ALPHA" end
                    if bestB and type(bestB.mu) == "string" then extra[#extra + 1] = bestB.mu end
                    if bestB and type(bestB.m) == "number" then extra[#extra + 1] = string.format("x%.2f", bestB.m) end
                    local line2 = table.concat({ sp2 and sp2.Text or "", od and od.Text ~= "" and od.Text or "", table.concat(extra, " ") }, "   ")
                    local tl = gui:FindFirstChild("T")
                    if tl then tl.Text = line1 .. "\n" .. line2 end
                end
            end
        end
    end
end
-- clear labels left behind by an older copy of the script
pcall(function()
    local f = workspace:FindFirstChild("ClientBeasts")
    if f then for _, d in ipairs(f:GetDescendants()) do if d.Name == "WIP2Tag" then d:Destroy() end end end
end)
task.spawn(function()
    while alive() do
        pcall(sweepBeasts)
        task.wait(0.5)
    end
    pcall(function()
        local f = workspace:FindFirstChild("ClientBeasts")
        if f then for _, d in ipairs(f:GetDescendants()) do if d.Name == "WIP2Tag" then d:Destroy() end end end
    end)
end)

-- index trips: every indexEveryMin minutes visit each zone (below the best one) that still hides unowned species
local idxTrip, idxNextAt = nil, os.clock() + 120
local function indexTripZone(maxZone)
    if CFG.indexHunt == false or CFG.preferNew == false then idxTrip = nil; return nil end
    local now = os.clock()
    if not idxTrip then
        if now < idxNextAt then return nil end
        local zs = {}
        for z = 1, maxZone - 1 do if unknownIn(z) > 0 then zs[#zs + 1] = z end end
        idxNextAt = now + (CFG.indexEveryMin or 30) * 60
        if #zs == 0 then return nil end
        idxTrip = { zones = zs, i = 1, untilT = now + (CFG.indexZoneMin or 3) * 60 }
        log("index trip: zones " .. table.concat(zs, ",") .. " still hide unowned species")
    end
    while idxTrip and (now >= idxTrip.untilT or unknownIn(idxTrip.zones[idxTrip.i]) == 0) do
        idxTrip.i += 1
        idxTrip.untilT = now + (CFG.indexZoneMin or 3) * 60
        if idxTrip.i > #idxTrip.zones then
            idxTrip = nil
            idxNextAt = now + (CFG.indexEveryMin or 30) * 60
            log("index trip done, back to zone " .. tostring(maxZone))
            return nil
        end
    end
    return idxTrip and idxTrip.zones[idxTrip.i]
end
task.spawn(function()
    while alive() do
        task.wait(300)
        local parts, own = {}, 0
        for _ in pairs(ownedSp) do own += 1 end
        for z = 1, 13 do local u = unknownIn(z) if u > 0 then parts[#parts + 1] = z .. ":" .. u end end
        log(string.format("index: %d species confirmed owned; unknown huntable per zone %s", own, table.concat(parts, " ")))
    end
end)


-- DAILY QUESTS: the server only takes DailyClaim near the Quest Board in the hub, so walk there when a quest is done
local QUEST_X, QUEST_Z = -116, -118
local lastQuestTry = 0
local function questsReady()
    local n = 0
    for i = 1, 3 do
        local goal = tonumber(lp:GetAttribute("DQ" .. i .. "Goal"))
        local cur = tonumber(lp:GetAttribute("DQ" .. i .. "Cur")) or 0
        if goal and cur >= goal and lp:GetAttribute("DQ" .. i .. "Claimed") ~= true then n += 1 end
    end
    return n
end
local function questSession()
    if CFG.autoClaims == false or CFG.autoQuests == false then return false end
    if os.clock() - lastQuestTry < 180 then return false end
    local n = questsReady()
    if n == 0 then return false end
    lastQuestTry = os.clock() + 0
    log("quest session: " .. n .. " daily quest(s) ready, walking to the Quest Board")
    local stopFn = function() return not isDay() or not alive() end
    local root = getChar()
    if root and root.Position.Z < -140 then navTo(HUB_GATE_X, HUB_GATE_Z, 40, 8, stopFn) end
    if not navTo(QUEST_X, QUEST_Z, 40, 6, stopFn) then
        log("quest session: could not reach the board")
        return true
    end
    local r = Remotes:FindFirstChild("DailyClaim")
    if r then
        for i = 1, 3 do
            local goal = tonumber(lp:GetAttribute("DQ" .. i .. "Goal"))
            local cur = tonumber(lp:GetAttribute("DQ" .. i .. "Cur")) or 0
            if goal and cur >= goal and lp:GetAttribute("DQ" .. i .. "Claimed") ~= true then
                pcall(function() r:FireServer(i) end)
                task.wait(1.2)
                log(string.format("quest %d claim -> claimed=%s", i, tostring(lp:GetAttribute("DQ" .. i .. "Claimed"))))
            end
        end
    end
    return true
end

local lastStashSession = 0
local function stashSession()
    if os.clock() - lastStashSession < 90 then return false end
    local n = stashCountUI()
    if not n then return false end
    local fuseOn = CFG.autoFuse ~= false and n >= (CFG.fuseStartAt or 190)
    local sellOn = CFG.autoSell == true and n >= (CFG.sellStartAt or 175)
    if not (fuseOn or sellOn) then return false end
    lastStashSession = os.clock()
    state = "stash"
    if lp:GetAttribute("Training") == true then stopTrain() end
    if fuseOn then fuseSession() end
    if CFG.autoSell == true then
        local n2 = stashCountUI() or n
        if n2 >= (CFG.sellStartAt or 175) then sellSession() end
    end
    return true
end

local function gotoZone(zone)
    local zLo, zHi = zoneRange(zone)
    local targetZ = zHi + (zLo - zHi) * 0.3
    local stopFn = function() return lp:GetAttribute("Carrying") == true or not isDay() end
    local root = getChar()
    if not root then return false end
    if root.Position.Z > -140 then
        pcall(hubHop, "pad")
        root = getChar() or root
        local ok = navTo(HUB_GATE_X, HUB_GATE_Z, 25, 6, stopFn)
        if not ok then
            log("gotoZone gate failed")
            return false
        end
    end
    local ok = navTo(0, targetZ, 50, 22, stopFn)
    if not ok then return false end
    local r2 = getChar()
    if r2 and r2.Position.Z < -(biomeStart[zone] or 100) + 20 then
        log(string.format("gotoZone%d arrived %.0f,%.0f", zone, r2.Position.X, r2.Position.Z))
        return true
    end
    return false
end

task.spawn(function()
    log("wip2 v" .. WIP2_VERSION .. " started. uid=" .. tostring(lp.UserId) .. " place=" .. tostring(game.PlaceId))
    task.spawn(function()
        doClaims(true)
        doUpgrades(true)
    end)
    while alive() do
        local ok, err = pcall(function()
            if CFG.masterOn == false then
                if state ~= "paused" then
                    state = "paused"
                    log("MASTER OFF: paused")
                    if huntHeld() then tapF() end
                    if lp:GetAttribute("Training") == true then stopTrain() end
                    setSlow(false)
                end
                task.wait(0.4)
                return
            end
            if state == "paused" then state = "boot"; log("MASTER ON: resumed") end
            local ph = phase()
            if ph ~= "day" then
                state = "night-train"
                if CFG.autoTrain and lp:GetAttribute("Training") ~= true then
                    if startTrain() then log("night: training started") end
                end
                if lp:GetAttribute("Training") == true then
                    -- catch the track boost window
                    local tb = Remotes:FindFirstChild("TrackBoost")
                    if tb and os.clock() - lastBoost > 4 then
                        lastBoost = os.clock()
                        pcall(function() tb:FireServer() end)
                    end
                end
                task.wait(0.5)
                return
            end
            if lp:GetAttribute("Carrying") ~= true and stashSession() then
                return
            end
            if lp:GetAttribute("Carrying") == true then
                state = "escape"
                if lp:GetAttribute("Training") == true then stopTrain() end
                if escapeHome() then
                    if deposit() then
                        handleEggs()
                        collectEssence()
                        autoGrow()
                        autoFuse()
                        doClaims()
                        doUpgrades()
                        pcall(sellNewCatches)
                        pcall(questSession)
                    end
                end
                task.wait(0.2)
                return
            end
            if not CFG.autoHunt then task.wait(0.5); return end
            setSlow(false)
            local maxZone = bestZone()
            if (CFG.zoneCap or 0) > 0 then maxZone = math.min(maxZone, CFG.zoneCap) end
            local specialZone = recentSpecialZone(maxZone)
            if specialAlert.zone and os.clock() - specialAlert.t < 75 then
                if specialAlert.zone <= maxZone then
                    specialZone = specialAlert.zone
                else
                    specialAlert.zone = nil
                end
            end
            if CFG.chaseSpecials == false then specialZone = nil end
            local zone = specialZone or maxZone
            if not specialZone then
                local iz = indexTripZone(maxZone)
                if iz then zone = iz end
            end
            if specialZone and zone ~= state:match("hunt%-zone(%d+)") then
                log("diverting to zone " .. tostring(specialZone) .. " for a special spawn")
            end
            -- push-train on the track only while the next zone is close (>= trainNearFrac of its needs)
            if CFG.trainTillNext and zone < ZONE_MAX then
                local nz = zone + 1
                local spd = zoneSpeed(nz) or 0
                local sta = zoneStamina(nz) or 0
                local ss = attr("SpeedStat", 0)
                local st = attr("StaminaMax", 0)
                local needS = math.max(1, spd)
                local needT = math.max(1, sta)
                local near = st >= needT * CFG.trainNearFrac and ss >= needS * CFG.trainNearFrac
                if ss < spd or st < sta then
                    if near then
                        if state ~= ("train-next" .. nz) then
                            state = "train-next" .. nz
                            log(string.format("training for zone %d: ss %.0f/%.0f stam %.0f/%.0f", nz, ss, spd, st, sta))
                        end
                        if lp:GetAttribute("Training") ~= true then
                            startTrain()
                        end
                        if lp:GetAttribute("Training") == true then
                            local tb = Remotes:FindFirstChild("TrackBoost")
                            if tb and os.clock() - lastBoost > 4 then
                                lastBoost = os.clock()
                                pcall(function() tb:FireServer() end)
                            end
                        end
                        task.wait(0.5)
                        return
                    end
                else
                    log(string.format("zone %d requirements met (ss %.0f stam %.0f)", nz, ss, st))
                end
            end
            if lp:GetAttribute("Training") == true then
                stopTrain()
            end
            if state == "boot" then
                local r0 = getChar()
                if r0 and r0.Position.Z < -200 then
                    -- started inside a zone: walk out to the hub and back in so spawn events (species data) are re-sent
                    log("re-entering from hub to refresh beast species data")
                    navTo(HUB_GATE_X, HUB_GATE_Z, 30, 8)
                    task.wait(0.2)
                    return
                end
                if (lp:GetAttribute("EssencePieces") or 0) > 0 then
                    log("boot: collecting essence pieces=" .. tostring(lp:GetAttribute("EssencePieces")))
                    collectEssence()
                    task.wait(0.2)
                    return
                end
            end
            if state ~= ("goto-zone" .. zone) then
                state = "goto-zone" .. zone
                log(string.format("best zone=%d ss=%.1f stamMax=%.0f", zone, attr("SpeedStat", 0), attr("StaminaMax", 0)))
            end
            if gotoZone(zone) then
                state = "hunt-zone" .. zone
                local caught = hunt(zone, 60)
                if caught then
                    state = "escape"
                    threatZone = zone
                    log("caught! escaping (threat zone " .. tostring(zone) .. ")")
                    if escapeHome() then
                        threatZone = nil
                        deposit()
                        handleEggs()
                        collectEssence()
                        autoGrow()
                        autoFuse()
                        doClaims()
                        doUpgrades()
                        pcall(sellNewCatches)
                        pcall(questSession)
                    end
                end
            end
            task.wait(0.2)
        end)
        if not ok then
            log("loop error: " .. tostring(err))
            task.wait(1)
        end
    end
end)

--=====================================================================
-- RUN ANIMATION OVERRIDE (Furry Animation Pack run, replicated to others)
--=====================================================================
local runTrack, runChar, lastRunWarn = nil, nil, 0

local function ensureRunTrack()
    if not CFG.runAnimOn then return nil end
    local c = lp.Character
    local hum = c and c:FindFirstChildOfClass("Humanoid")
    if not hum then return nil end
    if runTrack and runChar == c then return runTrack end
    local animator = hum:FindFirstChildOfClass("Animator")
    if not animator then
        animator = Instance.new("Animator")
        animator.Parent = hum
    end
    local a = Instance.new("Animation")
    a.AnimationId = CFG.runAnimId
    local ok, track = pcall(function() return animator:LoadAnimation(a) end)
    if ok and track then
        if (track.Length or 0) <= 0 then
            -- asset is not usable by this account (e.g. animation bundle not owned)
            if os.clock() - lastRunWarn > 30 then
                lastRunWarn = os.clock()
                log("run animation not loadable (" .. CFG.runAnimId .. ") - own the bundle / use another id")
            end
            return nil
        end
        track.Looped = true
        track.Priority = Enum.AnimationPriority.Action
        track.Name = "WIP2Run"
        runTrack = track
        runChar = c
        log("run animation loaded " .. CFG.runAnimId .. " len=" .. string.format("%.2f", track.Length))
        return track
    end
    if os.clock() - lastRunWarn > 30 then
        lastRunWarn = os.clock()
        log("run animation load failed: " .. tostring(track))
    end
    return nil
end

task.spawn(function()
    while alive() do
        pcall(function()
            local c = lp.Character
            local hum = c and c:FindFirstChildOfClass("Humanoid")
            local root = c and c:FindFirstChild("HumanoidRootPart")
            if hum and root and hum.Health > 0 then
                local track = ensureRunTrack()
                if track then
                    local vel = Vector3.new(root.AssemblyLinearVelocity.X, 0, root.AssemblyLinearVelocity.Z).Magnitude
                    local running = vel > 14 and hum.FloorMaterial ~= Enum.Material.Air and hum.MoveDirection.Magnitude > 0.05
                    if running then
                        if not track.IsPlaying then track:Play(0.08) end
                        track:AdjustSpeed(math.clamp(vel / 10, 0.6, 4))
                    elseif track.IsPlaying then
                        track:Stop(0.1)
                    end
                end
            end
        end)
        task.wait(0.06)
    end
end)

--=====================================================================
-- ANTI-KICK
--=====================================================================
if true then
    pcall(function()
        lp.Idled:Connect(function()
            if not CFG.antiKickIdle then return end
            local cam = workspace.CurrentCamera
            if cam then
                VU:Button2Down(Vector2.new(0, 0), cam.CFrame)
                task.wait(0.6)
                VU:Button2Up(Vector2.new(0, 0), cam.CFrame)
            end
        end)
    end)
end

if true then
    task.spawn(function()
        while alive() do
            task.wait(45)
            if CFG.antiKickInput then
                pcall(function()
                    local cam = workspace.CurrentCamera
                    if cam then
                        VU:Button1Down(Vector2.new(1, 1), cam.CFrame)
                        task.wait(0.05)
                        VU:Button1Up(Vector2.new(1, 1), cam.CFrame)
                    end
                end)
            end
        end
    end)
end



--=====================================================================
-- INCOME TRACKER: what actually moves the Income number
--=====================================================================
local function human(n)
    n = tonumber(n) or 0
    local a = math.abs(n)
    if a >= 1e12 then return string.format("%.2fT", n / 1e12) end
    if a >= 1e9 then return string.format("%.2fB", n / 1e9) end
    if a >= 1e6 then return string.format("%.2fM", n / 1e6) end
    if a >= 1e3 then return string.format("%.1fK", n / 1e3) end
    return string.format("%.0f", n)
end
local EVT_KEYS = { "deposit ok", "fuse result", "auto sell: done", "gotoZone", "hubhop", "claims fired", "upgrade", "tail grow", "equip", "capture me", "SPECIAL", "best zone", "essence collected", "egg", "hatch" }
local lastEvt, lastEvtAt = "start", os.clock()
trackEvent = function(msg)
    for _, k in ipairs(EVT_KEYS) do
        if string.find(msg, k, 1, true) then
            lastEvt = string.sub(msg, 1, 64)
            lastEvtAt = os.clock()
            return
        end
    end
end
local incomeHist = {}
local INCOME_CSV = "wip2-income.csv"
if type(isfile) == "function" and type(writefile) == "function" then
    pcall(function() if not isfile(INCOME_CSV) then writefile(INCOME_CSV, "time,income,delta_pct,zone,state,cause\n") end end)
end
task.spawn(function()
    local last = attr("Income", 0)
    local lastReport, lifeAt, lifeBase = os.clock(), os.clock(), _G.WIP2_LIFE
    while alive() do
        task.wait(3)
        local inc = attr("Income", 0)
        if last > 0 and inc > 0 and math.abs(inc - last) >= last * 0.005 then
            local cause = (os.clock() - lastEvtAt < 20) and lastEvt or "other"
            local pct = (inc / last - 1) * 100
            local z = 0
            pcall(function() z = bestZone() end)
            log(string.format("income %s/s -> %s/s (%+.1f%%) | %s", human(last), human(inc), pct, cause))
            incomeHist[#incomeHist + 1] = { t = os.clock(), from = last, to = inc, pct = pct, cause = cause }
            if #incomeHist > 300 then table.remove(incomeHist, 1) end
            if type(appendfile) == "function" then
                pcall(appendfile, INCOME_CSV, string.format("%.0f,%.0f,%.2f,%d,%s,%s\n", os.clock(), inc, pct, z, tostring(state), (string.gsub(cause, ",", ";"))))
            end
        end
        last = inc
        if os.clock() - lastReport >= 300 then
            local life = _G.WIP2_LIFE
            if life and lifeBase and os.clock() > lifeAt then
                local perMin = (life - lifeBase) / ((os.clock() - lifeAt) / 60)
                log(string.format("income report: Income %s/s | cash earned %s/min over the last %.0f min (lifetime %s)", human(inc), human(perMin), (os.clock() - lifeAt) / 60, human(life)))
            else
                log(string.format("income report: Income %s/s", human(inc)))
            end
            lifeAt, lifeBase, lastReport = os.clock(), life, os.clock()
        end
    end
end)

--=====================================================================
-- SETTINGS PANEL (RightShift hides / shows)
--=====================================================================
local UIS = game:GetService("UserInputService")
local HttpService = game:GetService("HttpService")
local SAVE_KEYS = {
    "autoHunt", "autoTrain", "trainTillNext", "chaseSpecials", "useHubHop", "autoRace", "useAbility",
    "autoFuse", "autoEggs", "autoGrowTail", "autoEssence", "autoClaims", "autoQuests", "autoUpgrades", "autoTailEquip",
    "labels", "preferNew", "indexHunt", "indexEveryMin", "indexZoneMin",
    "antiKickIdle", "antiKickInput", "autoSell", "sellDryRun", "sellNewCatches", "sellKeepFirst", "sellNewMaxRank", "sellNewFrac", "sellNewMin", "sellFrac", "sellTopN", "sellMaxRank", "sellStartAt", "sellTargetAt", "pouncePct", "trainNearFrac", "zoneCap", "fuseStartAt", "fuseStopAt",
}
local function saveSettings()
    if type(writefile) ~= "function" then return end
    local t = {}
    for _, k in ipairs(SAVE_KEYS) do t[k] = CFG[k] end
    pcall(function() writefile(SETTINGS_FILE, HttpService:JSONEncode(t)) end)
end

local SECTIONS = {
    { "Index", {
        { "t", "labels", "Label beasts (ESP)" },
        { "t", "preferNew", "Prefer unowned species" },
        { "t", "indexHunt", "Index trips (visit zones)" },
        { "n", "indexEveryMin", "Trip every (min)", 5, 120, 5, "%d" },
        { "n", "indexZoneMin", "Minutes per zone", 1, 20, 1, "%d" },
    } },
    { "Hunting", {
        { "t", "autoHunt", "Auto hunt" },
        { "t", "chaseSpecials", "Chase special spawns" },
        { "t", "useAbility", "Use beast ability" },
        { "n", "pouncePct", "Pounce at catch %", 60, 100, 1, "%d" },
        { "n", "zoneCap", "Zone cap (0 = best)", 0, 13, 1, "%d" },
    } },
    { "Training", {
        { "t", "autoTrain", "Train at night" },
        { "t", "trainTillNext", "Train till next zone" },
        { "n", "trainNearFrac", "Train when this close", 0.3, 1, 0.05, "%.2f" },
    } },
    { "Home chores (after a deposit)", {
        { "t", "autoEssence", "Collect essence" },
        { "t", "autoGrowTail", "Grow tail" },
        { "t", "autoEggs", "Eggs" },
        { "t", "autoClaims", "Claims" },
        { "t", "autoQuests", "Daily quests (walk to board)" },
        { "t", "autoUpgrades", "Upgrades" },
        { "t", "autoTailEquip", "Equip best tail" },
    } },
    { "Stash / fuse", {
        { "t", "autoFuse", "Auto fuse" },
        { "n", "fuseStartAt", "Start fusing at", 100, 198, 5, "%d" },
        { "n", "fuseStopAt", "Fuse down to", 40, 180, 5, "%d" },
    } },
    { "Auto sell (weakest stash pets)", {
        { "t", "autoSell", "Auto sell" },
        { "t", "sellDryRun", "Dry run (log only)" },
        { "t", "sellNewCatches", "Sell new catches" },
        { "t", "sellKeepFirst", "...keep 1st of a species" },
        { "n", "sellNewFrac", "...below x pen avg", 0.1, 1.5, 0.1, "%.1f" },
        { "n", "sellNewMaxRank", "...max rarity (10=all)", 1, 10, 1, "%d" },
        { "n", "sellNewMin", "...once this many wait", 1, 20, 1, "%d" },
        { "n", "sellFrac", "Sell below x top avg", 0.05, 1, 0.05, "%.2f" },
        { "n", "sellTopN", "Top N pets for avg", 3, 20, 1, "%d" },
        { "n", "sellMaxRank", "Max rarity (4=Epic)", 1, 10, 1, "%d" },
        { "n", "sellStartAt", "Start selling at", 100, 198, 5, "%d" },
        { "n", "sellTargetAt", "Sell down to", 40, 180, 5, "%d" },
    } },
    { "Extras", {
        { "t", "useHubHop", "Hub hop shortcuts" },
        { "t", "autoRace", "Join short races" },
        { "t", "antiKickIdle", "Anti-idle (Idled)" },
        { "t", "antiKickInput", "Anti-idle (click timer)" },
    } },
}

local okUI, errUI = pcall(function()
    local parent
    pcall(function() if type(gethui) == "function" then parent = gethui() end end)
    if not parent then pcall(function() parent = game:GetService("CoreGui") end) end
    if not parent then parent = lp:WaitForChild("PlayerGui") end
    pcall(function()
        local old = parent:FindFirstChild("WIP2_UI")
        if old then old:Destroy() end
    end)
    local gui = Instance.new("ScreenGui")
    gui.Name = "WIP2_UI"
    gui.ResetOnSpawn = false
    gui.DisplayOrder = 999
    gui.IgnoreGuiInset = true
    gui.Parent = parent
    cleanups[#cleanups + 1] = function() gui:Destroy() end

    local BG, PANEL, ACC, OFF, TXT, DIM = Color3.fromRGB(24, 26, 34), Color3.fromRGB(34, 37, 48), Color3.fromRGB(80, 200, 120), Color3.fromRGB(70, 74, 90), Color3.fromRGB(235, 238, 245), Color3.fromRGB(150, 156, 175)

    local function corner(o, r) local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0, r or 8); c.Parent = o end

    local main = Instance.new("Frame")
    main.Name = "Main"
    main.Size = UDim2.fromOffset(290, 460)
    main.Position = UDim2.new(1, -310, 0, 80)
    main.BackgroundColor3 = BG
    main.BorderSizePixel = 0
    main.Parent = gui
    corner(main, 12)
    local stroke = Instance.new("UIStroke"); stroke.Color = Color3.fromRGB(60, 64, 82); stroke.Thickness = 1; stroke.Parent = main

    local title = Instance.new("TextLabel")
    title.Size = UDim2.new(1, -70, 0, 30)
    title.Position = UDim2.fromOffset(12, 4)
    title.BackgroundTransparency = 1
    title.Font = Enum.Font.GothamBold
    title.TextSize = 15
    title.TextXAlignment = Enum.TextXAlignment.Left
    title.TextColor3 = TXT
    title.Text = "WIP2  v" .. WIP2_VERSION
    title.Parent = main

    local function headBtn(txt, x, color)
        local b = Instance.new("TextButton")
        b.Size = UDim2.fromOffset(26, 22)
        b.Position = UDim2.new(1, x, 0, 8)
        b.BackgroundColor3 = color
        b.Text = txt
        b.Font = Enum.Font.GothamBold
        b.TextSize = 14
        b.TextColor3 = TXT
        b.AutoButtonColor = true
        b.Parent = main
        corner(b, 6)
        return b
    end
    local minBtn = headBtn("-", -64, PANEL)
    local stopBtn = headBtn("X", -34, Color3.fromRGB(190, 70, 70))

    local status = Instance.new("TextLabel")
    status.Size = UDim2.new(1, -24, 0, 34)
    status.Position = UDim2.fromOffset(12, 34)
    status.BackgroundColor3 = PANEL
    status.Font = Enum.Font.Gotham
    status.TextSize = 12
    status.TextColor3 = DIM
    status.TextWrapped = true
    status.TextXAlignment = Enum.TextXAlignment.Left
    status.TextYAlignment = Enum.TextYAlignment.Center
    status.Text = "starting..."
    status.Parent = main
    corner(status, 8)
    local sp = Instance.new("UIPadding"); sp.PaddingLeft = UDim.new(0, 8); sp.Parent = status

    local scroll = Instance.new("ScrollingFrame")
    scroll.Size = UDim2.new(1, -16, 1, -80)
    scroll.Position = UDim2.fromOffset(8, 74)
    scroll.BackgroundTransparency = 1
    scroll.BorderSizePixel = 0
    scroll.ScrollBarThickness = 4
    scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
    scroll.CanvasSize = UDim2.new()
    scroll.Parent = main
    local lay = Instance.new("UIListLayout"); lay.Padding = UDim.new(0, 4); lay.SortOrder = Enum.SortOrder.LayoutOrder; lay.Parent = scroll

    local order = 0
    local function nextOrder() order += 1; return order end

    local function header(text)
        local l = Instance.new("TextLabel")
        l.Size = UDim2.new(1, -8, 0, 22)
        l.BackgroundTransparency = 1
        l.Font = Enum.Font.GothamBold
        l.TextSize = 12
        l.TextColor3 = ACC
        l.TextXAlignment = Enum.TextXAlignment.Left
        l.Text = string.upper(text)
        l.LayoutOrder = nextOrder()
        l.Parent = scroll
    end

    local refreshers = {}
    local function toggleRow(key, label)
        local row = Instance.new("TextButton")
        row.Size = UDim2.new(1, -8, 0, 30)
        row.BackgroundColor3 = PANEL
        row.AutoButtonColor = false
        row.Text = ""
        row.LayoutOrder = nextOrder()
        row.Parent = scroll
        corner(row, 8)
        local l = Instance.new("TextLabel")
        l.Size = UDim2.new(1, -70, 1, 0)
        l.Position = UDim2.fromOffset(10, 0)
        l.BackgroundTransparency = 1
        l.Font = Enum.Font.Gotham
        l.TextSize = 13
        l.TextColor3 = TXT
        l.TextXAlignment = Enum.TextXAlignment.Left
        l.Text = label
        l.Parent = row
        local pill = Instance.new("TextLabel")
        pill.Size = UDim2.fromOffset(46, 20)
        pill.Position = UDim2.new(1, -54, 0.5, -10)
        pill.Font = Enum.Font.GothamBold
        pill.TextSize = 11
        pill.TextColor3 = Color3.new(1, 1, 1)
        pill.Parent = row
        corner(pill, 10)
        local function refresh()
            local on = CFG[key] == true
            pill.Text = on and "ON" or "OFF"
            pill.BackgroundColor3 = on and ACC or OFF
        end
        refreshers[#refreshers + 1] = refresh
        refresh()
        row.MouseButton1Click:Connect(function()
            CFG[key] = not (CFG[key] == true)
            refresh()
            saveSettings()
            log("setting " .. key .. " = " .. tostring(CFG[key]))
        end)
    end

    local function stepRow(key, label, lo, hi, step, fmt)
        local row = Instance.new("Frame")
        row.Size = UDim2.new(1, -8, 0, 30)
        row.BackgroundColor3 = PANEL
        row.LayoutOrder = nextOrder()
        row.Parent = scroll
        corner(row, 8)
        local l = Instance.new("TextLabel")
        l.Size = UDim2.new(1, -120, 1, 0)
        l.Position = UDim2.fromOffset(10, 0)
        l.BackgroundTransparency = 1
        l.Font = Enum.Font.Gotham
        l.TextSize = 13
        l.TextColor3 = TXT
        l.TextXAlignment = Enum.TextXAlignment.Left
        l.Text = label
        l.Parent = row
        local val = Instance.new("TextLabel")
        val.Size = UDim2.fromOffset(40, 20)
        val.Position = UDim2.new(1, -78, 0.5, -10)
        val.BackgroundTransparency = 1
        val.Font = Enum.Font.GothamBold
        val.TextSize = 13
        val.TextColor3 = TXT
        val.Parent = row
        local function mk(txt, x)
            local b = Instance.new("TextButton")
            b.Size = UDim2.fromOffset(22, 20)
            b.Position = UDim2.new(1, x, 0.5, -10)
            b.BackgroundColor3 = OFF
            b.Text = txt
            b.Font = Enum.Font.GothamBold
            b.TextSize = 14
            b.TextColor3 = TXT
            b.Parent = row
            corner(b, 6)
            return b
        end
        local minus, plus = mk("-", -108), mk("+", -32)
        local function refresh() val.Text = string.format(fmt, CFG[key] or 0) end
        refreshers[#refreshers + 1] = refresh
        refresh()
        local function bump(d)
            local v = (CFG[key] or lo) + d * step
            v = math.floor(v / step + 0.5) * step
            CFG[key] = math.clamp(v, lo, hi)
            refresh()
            saveSettings()
        end
        minus.MouseButton1Click:Connect(function() bump(-1) end)
        plus.MouseButton1Click:Connect(function() bump(1) end)
    end

    header("Master (RightCtrl)")
    toggleRow("masterOn", "AUTOPLAY - master switch")
    for _, sec in ipairs(SECTIONS) do
        header(sec[1])
        for _, it in ipairs(sec[2]) do
            if it[1] == "t" then toggleRow(it[2], it[3]) else stepRow(it[2], it[3], it[4], it[5], it[6], it[7]) end
        end
    end

    -- minimise / close
    local mini = false
    minBtn.MouseButton1Click:Connect(function()
        mini = not mini
        scroll.Visible = not mini
        status.Visible = not mini
        main.Size = mini and UDim2.fromOffset(290, 38) or UDim2.fromOffset(290, 460)
        minBtn.Text = mini and "+" or "-"
    end)
    stopBtn.MouseButton1Click:Connect(function()
        log("stopped from the panel")
        stopMe()
    end)

    -- drag by the title bar
    local dragging, dragStart, startPos
    title.InputBegan:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
            dragging, dragStart, startPos = true, i.Position, main.Position
        end
    end)
    conns[#conns + 1] = UIS.InputChanged:Connect(function(i)
        if dragging and (i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch) then
            local d = i.Position - dragStart
            main.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X, startPos.Y.Scale, startPos.Y.Offset + d.Y)
        end
    end)
    conns[#conns + 1] = UIS.InputEnded:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then dragging = false end
    end)
    conns[#conns + 1] = UIS.InputBegan:Connect(function(i, gp)
        if not gp and i.KeyCode == Enum.KeyCode.RightShift then main.Visible = not main.Visible end
        if not gp and i.KeyCode == Enum.KeyCode.RightControl then
            CFG.masterOn = not (CFG.masterOn == true)
            for _, fn in ipairs(refreshers) do fn() end
            log("master " .. (CFG.masterOn and "ON" or "OFF") .. " (hotkey)")
        end
    end)

    -- live status line
    task.spawn(function()
        local stashTxt, lastStash = "?", 0
        while alive() do
            if os.clock() - lastStash > 4 then
                lastStash = os.clock()
                local ok, n = pcall(stashCountUI)
                stashTxt = (ok and n) and tostring(n) or "?"
            end
            local ok, txt = pcall(function()
                local z = bestZone()
                if (CFG.zoneCap or 0) > 0 then z = math.min(z, CFG.zoneCap) end
                return string.format("%s%s  |  zone %d  |  %s\nincome %s/s  |  stash ~%s/200", (CFG.masterOn == false) and "PAUSED - " or "", tostring(state), z, phase(), human(attr("Income", 0)), stashTxt)
            end)
            status.Text = ok and txt or "..."
            task.wait(0.5)
        end
    end)
end)
if not okUI then log("ui error: " .. tostring(errUI)) end

--=====================================================================
-- PUBLIC API
--=====================================================================
_G.WIP2 = {
    version = WIP2_VERSION,
    cfg = CFG,
    log = log,
    state = function() return state end,
    bestZone = bestZone,
    zoneSpeed = zoneSpeed,
    zoneStamina = zoneStamina,
    navTo = navTo,
    autoFuse = autoFuse,
    sellPlan = planSell,
    indexInfo = function() local o=0 for _ in pairs(ownedSp) do o+=1 end local z={} for i=1,13 do z[i]=unknownIn(i) end return o, z, newSp end,
    sellNew = sellNewCatches,
    dbg = function() return petInfo, stashSet, BeastsCfg end,
    penStats = penStats,
    incomeHistory = function() return incomeHist end,
    sellNow = sellSession,
    stop = stopMe,
    deposit = deposit,
    escapeHome = escapeHome,
    hunt = hunt,
    eggs = handleEggs,
    essence = collectEssence,
    bestTail = checkBestTail,
    ownTails = ownTails,
    grow = autoGrow,
    runTrack = function() return runTrack end,
}
log("API ready (_G.WIP2)")
