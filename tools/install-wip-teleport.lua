-- Generated from wip.lua. Run this installer again after editing wip.lua.
local source = [====[--[[
    wip.lua â€” Toy Dinos helper (WORK IN PROGRESS)

    Visual-first: draws in-world indicators instead of console logs.
    Autonomous: walks the humanoid toward the current goal (pickup/heal/chase).

    FEATURE LOG:
      [x] Enemy ESP          â€” green highlight + HP label above alive dinos
      [x] Pickup labels      â€” name labels above workspace.DungeonPickups children
      [x] Attack-zone danger â€” arrow turns red when inside a BossFX zone
      [x] Escape arrow       â€” 3D arrow at torso height pointing at the goal
      [x] Autowalk           â€” Humanoid:MoveTo the goal
        - pickup_weapon              â€” always seek (touch = auto powerup)
        - pickup_potion               â€” seek only when HP < potionHpPct
        - enemy                       â€” walk in arrow dir (toward + dodge)
      [x] Map detection      â€” current map via DungeonCentre vs map centers
      [x] Proximity activate â€” walk to + activate ProximityPrompt objectives
      [x] Team sharding      â€” split targets between teammates (2+ bots)
      [x] Sticky targets     â€” keep the current enemy/objective until it is gone
      [x] Team config UI     â€” click players to assign bot indices
      [x] Weapon buff skip   â€” don't re-grab weapons during the 22s buff
      [x] Master toggle      â€” [K] pause/resume the whole bot
      [x] Follow idle        â€” [L] follow nearest human when nothing to do
      [x] Anti-stuck         â€” jump + sidestep/backstep when stuck
      [x] Auto-attack        â€” spam Q when my enemy is in melee range
      [x] Aim camera         â€” smooth-face prox prompts / enemies
      [x] Skill cast         - [J] cast the toolbar skill at the enemy (toggle)
      [x] Prox prerequisite  â€” skip a prompt that won't clear, try another
      [ ] Auto dungeon       â€” TODO: auto start/enter dungeons
      [ ] Pickup labeling    â€” map pickup names -> meaning (you label them)
      [x] Anti-idle          â€” keeps Roblox from kicking after 20m without input
]]

-- Shown in the status bar and Team panel so you can see which build is running.
-- Bump this on every published change to wip.lua.
local WIP_VERSION = "0.7.125"

-- ===== CONFIG =====
local CFG = {
    walkSpeed = 30,          -- measured normal speed; restore on change and respawn
    npcFolder        = "NPC",
    pickupFolder     = "DungeonPickups",
    bossFxFolder     = "BossFXLocal",

    aliveColor       = Color3.fromRGB(0, 255, 64),     -- green (enemy ESP)
    pickupColor      = Color3.fromRGB(255, 220, 0),    -- yellow (pickup labels)
    proximityColor   = Color3.fromRGB(200, 80, 255),   -- magenta (proximity prompts)

    arrowSafeColor   = Color3.fromRGB(0, 255, 255),    -- cyan   (chasing, safe)
    arrowDangerColor = Color3.fromRGB(255, 45, 45),    -- red    (chasing, in danger)
    arrowWeaponColor = Color3.fromRGB(255, 190, 0),    -- orange (heading to weapon)
    arrowPotionColor = Color3.fromRGB(120, 255, 120),  -- green  (heading to potion)

    potionHpPct      = 0.6,   -- seek Pick_Potion below this HP fraction
    arrowLength      = 6,
    walkStep         = 15,    -- studs ahead the arrow points while chasing
    towardWeight     = 1.0,
    avoidWeight      = 2.0,
    dangerMargin     = 3,     -- studs beyond a zone's radius counted as danger
    controlInterval  = 0.2,   -- seconds between MoveTo updates
    espInterval      = 0.25,  -- seconds between enemy/pickup rescans
    proximityActivateCooldown = 1.0,  -- seconds between proximity activations
    weaponBuffDuration = 22,          -- seconds a weapon pickup buff lasts
    keyToggleMaster = Enum.KeyCode.K, -- toggle the whole bot on/off
    keyToggleFollow = Enum.KeyCode.L, -- toggle follow-human idle behavior
    stuckCheckInterval = 0.5,  -- seconds between anti-stuck position checks
    stuckMoveThreshold = 2,    -- studs moved per check to count as progress
    stuckTimeThreshold = 2.5,  -- seconds stuck before recovery kicks in
    stuckSideStep = 12,        -- studs to sidestep/backstep during recovery
    stuckRecoverTime = 0.6,    -- seconds to hold the recovery move
    meleeRange = 5,           -- studs; attack when the enemy is this close
    attackInterval = 0.03,    -- minimum pause between Q presses
    attackHold = 0.05,        -- timing verified with the Q test
    attackKey = 0x51, -- Windows virtual-key code for Q
    partyWorld = 1,   -- fast dungeon start: world index the first-on-pad party leader picks
                      -- (1 Toy, 2 City, 3 Neon Grid, 4 Rainbow Neon, 5 Ice, 6 Volcano, 7 Electro, 8 Mecha;
                      -- clamped to the account's "reached"; 0 = leave the default world)
    proximityFailTimeout = 2.5, -- seconds after an activation finishes to call it "blocked"
    proximityMaxAttempts = 2,   -- activations that do not clear a prompt before trying another one
    proximityRetryDelay = 12,   -- seconds before a fully blocked prompt set is retried
    keyToggleAim = Enum.KeyCode.J, -- toggle auto skill cast (was mouse-click-on-enemy)
    cameraSmooth = 0.15,      -- camera turn speed (lerp alpha per frame)
    cameraFov = 70,           -- base field of view while the scripted camera is active
    cameraFovSmooth = 0.15,   -- field of view lerp alpha per frame
    cameraNearFovDistance = 14, -- targets closer than this widen the FOV (zoom out)
    cameraNearFovMax = 105,   -- FOV at point-blank
    cameraFarFovDistance = 70, -- targets farther than this narrow the FOV (zoom in)
    cameraFarFov = 55,
    cameraCloseDistance = 5,  -- targets closer than this pull the camera back out of the body
    cameraCloseBack = 3,      -- studs the camera backs off at point-blank
    cameraBack = 14,          -- third-person chase camera: studs behind the character (was a head-anchored first-person view)
    cameraUp = 7,             -- third-person chase camera: studs above the character
    cursorEdgeMargin = 80,    -- px: keep the real cursor this far inside the viewport (KVM edge switch / Input Director would take over the other PC)
    skillTopDownHeight = 26,  -- camera height above the target for AoE skill aiming
    hatchInterval = 2.5,      -- seconds between pet-shop hatches (server rate limits bursts)
    hatchReserve = 0,         -- shards kept back from auto hatch
    leaderOutGrace = 15,      -- seconds the leader must be outside the dungeon before non-leaders leave/rejoin
    autoStopTheme = "Volcano", -- leader auto-restarts the dungeon when this theme's wave 1 starts ("" = off)
    pvpEnabled = false,       -- PvP mode (main place): chase/attack the target player
    pvpTargetName = "Unkn0wnAlt01", -- duel target player name ("" = any non-clanmate war enemy)
    pvpClanId = "",           -- war mode: only players with this ClanId ("" = any non-clanmate)
    pvpUseKey = true,         -- PvP: press Q (game's own attack path + animation) instead of calling FireAttack directly
    pvpAnimal = "giraffe",     -- PvP morph animal: giraffe | eagle | penguin (variant preferred gamepass > event > normal)
    clickRange = 5,           -- studs; click enemies within this range
    clickInterval = 0.15,     -- seconds between clicks
    dodgeMargin = 3,          -- extra studs beyond a hazard radius/edge to keep
    dodgeCooldownSeconds = 0.7, -- BossClient destroys the telegraph at the exact hit time (task.delay(dur)); keep only a short latency ghost
    dodgeStuckStep = 12,      -- studs for the alternate escape when a dodge stalls
    dodgeStuckAltSeconds = 0.6, -- how long the alternate escape direction is kept
    dodgeStuckAngle = 50,     -- degrees rotated off the blocked dodge direction
    dodgeStuckWindow = 0.4,   -- seconds of a dodge goal before checking progress toward it
    homingRadius = 2,         -- a circle whose centre stays this close to my root while moving is homing on me
    homingMove = 0.6,         -- studs the centre must move while on my root to count as homing
}

-- ===== SERVICES =====
local Players    = game:GetService("Players")
local Workspace  = game:GetService("Workspace")
local RunService = game:GetService("RunService")

local LocalPlayer = Players.LocalPlayer
local lifecycleEnv = type(getgenv) == "function" and getgenv() or _G
local priorStop = lifecycleEnv.WipStop
if type(priorStop) == "function" then pcall(priorStop) end
local lifecycleConnections = {}
local function track(connection)
    lifecycleConnections[#lifecycleConnections + 1] = connection
    return connection
end
local stopWip

-- ===== STATE =====
local botEnabled = true     -- master toggle
local followEnabled = true  -- follow human players when idle
local aimClickEnabled = true -- toggle mouse-click-on-enemy
local autoDungeonEnabled = true   -- defaults: auto dungeon, public servers, skill cast and auto update all ON
local usePublicEnabled = true
local publicFallbackJob = nil
local publicDeniedServer = nil
local privateTestEnabled = false
local autoUpdateEnabled = true
local nextUpdateCheck = 0
local updaterActive = true
local settingsFile = "robloxlua-settings-" .. tostring(LocalPlayer.UserId) .. ".json"
local settingsHttp = game:GetService("HttpService")
if type(readfile) == "function" then
    local ok, saved = pcall(function() return settingsHttp:JSONDecode(readfile(settingsFile)) end)
    if ok and type(saved) == "table" then
        if type(saved.botEnabled) == "boolean" then botEnabled = saved.botEnabled end
        if type(saved.followEnabled) == "boolean" then followEnabled = saved.followEnabled end
        if type(saved.aimClickEnabled) == "boolean" then aimClickEnabled = saved.aimClickEnabled end
        if type(saved.autoDungeonEnabled) == "boolean" then autoDungeonEnabled = saved.autoDungeonEnabled end
        if type(saved.usePublicEnabled) == "boolean" then usePublicEnabled = saved.usePublicEnabled end
        if type(saved.publicFallbackJob) == "string" and #saved.publicFallbackJob <= 100 then publicFallbackJob = saved.publicFallbackJob end
        if type(saved.publicDeniedServer) == "string" and saved.publicDeniedServer:match("^%d+$") then publicDeniedServer = saved.publicDeniedServer end
        if type(saved.privateTestEnabled) == "boolean" then privateTestEnabled = saved.privateTestEnabled end
        if type(saved.autoUpdateEnabled) == "boolean" then autoUpdateEnabled = saved.autoUpdateEnabled end
        if type(saved.autoStopTheme) == "string" and #saved.autoStopTheme <= 30 then CFG.autoStopTheme = saved.autoStopTheme end
        if type(saved.pvpEnabled) == "boolean" then CFG.pvpEnabled = saved.pvpEnabled end
        if type(saved.pvpTargetName) == "string" and #saved.pvpTargetName <= 60 then CFG.pvpTargetName = saved.pvpTargetName end
    end
end
local function saveSettings()
    if type(writefile) ~= "function" then warn("[WIP] Settings cannot persist: writefile unavailable."); return end
    local ok, err = pcall(function()
        writefile(settingsFile, settingsHttp:JSONEncode({
            botEnabled = botEnabled, followEnabled = followEnabled,
            aimClickEnabled = aimClickEnabled, autoDungeonEnabled = autoDungeonEnabled,
            autoUpdateEnabled = autoUpdateEnabled, usePublicEnabled = usePublicEnabled, privateTestEnabled = privateTestEnabled,
            publicFallbackJob = publicFallbackJob, publicDeniedServer = publicDeniedServer,
            autoStopTheme = CFG.autoStopTheme,
            pvpEnabled = CFG.pvpEnabled,
            pvpTargetName = CFG.pvpTargetName,
        }))
    end)
    if not ok then warn("[WIP] Could not save settings: " .. tostring(err)) end
end

-- Phones have ~540px of height: shrink the fixed-pixel panels so they do not cover the skill buttons.
local function applyScreenScale(guiObject)
    local cam = game:GetService("Workspace").CurrentCamera
    local height = cam and cam.ViewportSize.Y or 1080
    local scale = Instance.new("UIScale")
    scale.Scale = math.clamp(height / 900, 0.45, 1)
    scale.Parent = guiObject
end

-- Numbers the dashboard graphs: sent with every heartbeat (cheap) and never allowed to break it.
function CFG.collectStats()
    local ok, result = pcall(function()
        local out = {}
        local other = LocalPlayer:FindFirstChild("otherstats")
        local function num(name)
            local v = other and other:FindFirstChild(name)
            return v and tonumber(v.Value) or nil
        end
        out.exp, out.coin, out.kill, out.attack = num("ExpBar"), num("Coin"), num("Kill"), num("Attack")
        local gui = LocalPlayer:FindFirstChild("PlayerGui")
        local bar = gui and gui:FindFirstChild("LevelBar")
        local label = bar and bar:FindFirstChild("Experience")
        local maxText = label and label.Text and label.Text:match("/%s*([%d,]+)")
        out.expMax = maxText and tonumber((maxText:gsub(",", ""))) or nil
        return out
    end)
    return ok and result or nil
end

-- Slow-changing account details, sent about once a minute.
function CFG.collectProfile()
    local ok, result = pcall(function()
        local out = { name = LocalPlayer.Name, display = LocalPlayer.DisplayName, accountAge = LocalPlayer.AccountAge }
        local function attr(key) return LocalPlayer:GetAttribute(key) end
        out.pet, out.petShards, out.skill = attr("Pet"), attr("PetShards"), attr("EquippedSkill")
        out.clanRole, out.clanPvp = attr("ClanRole"), attr("ClanPvP")
        local wings = attr("OwnedWings")
        if type(wings) == "string" then
            out.wingsList = wings
            local count = 0
            for _ in wings:gmatch("[^,]+") do count = count + 1 end
            out.wings = count
        end
        local clan = LocalPlayer:FindFirstChild("Clan")
        out.clan = clan and clan.Value or nil
        local other = LocalPlayer:FindFirstChild("otherstats")
        local skins = other and other:FindFirstChild("SkinList")
        if skins and type(skins.Value) == "string" then
            local count = 0
            for _ in skins.Value:gmatch("[^,]+") do count = count + 1 end
            out.skins = count
        end
        for _, folderName in ipairs({ "skinStats", "skinStats2" }) do
            local folder = LocalPlayer:FindFirstChild(folderName)
            if folder then
                local owned = 0
                for _, v in ipairs(folder:GetChildren()) do if v:IsA("BoolValue") and v.Value then owned = owned + 1 end end
                out[folderName] = owned
            end
        end
        local roleplay = LocalPlayer:FindFirstChild("leaderstats") and LocalPlayer.leaderstats:FindFirstChild("Roleplay")
        out.roleplay = roleplay and tostring(roleplay.Value):gsub("%s+", " ") or nil
        return out
    end)
    return ok and result or nil
end

-- ===== HELPERS =====

local function getPos(inst)
    if inst:IsA("BasePart") then return inst.Position end
    local ok, pv = pcall(function() return inst:GetPivot() end)
    if ok and pv then return pv.Position end
    return nil
end

local function makeBillboard(text, parent, color, offsetY)
    local bg = Instance.new("BillboardGui")
    bg.Size = UDim2.new(0, 200, 0, 40)
    bg.AlwaysOnTop = true
    bg.MaxDistance = 400
    bg.StudsOffsetWorldSpace = Vector3.new(0, offsetY or 3, 0)
    bg.Parent = parent

    local label = Instance.new("TextLabel")
    label.Size = UDim2.new(1, 0, 1, 0)
    label.BackgroundTransparency = 1
    label.Text = text
    label.TextColor3 = color or Color3.fromRGB(255, 255, 255)
    label.TextStrokeTransparency = 0.1
    label.TextScaled = true
    label.Font = Enum.Font.SourceSansBold
    label.Parent = bg

    return bg
end

local function highlightModel(model, color)
    local hs = {}
    for _, desc in ipairs(model:GetDescendants()) do
        if desc:IsA("BasePart") then
            local h = Instance.new("Highlight")
            h.FillColor = color
            h.FillTransparency = 0.5
            h.OutlineColor = color
            h.OutlineTransparency = 0
            h.Parent = desc
            hs[#hs + 1] = h
        end
    end
    return hs
end

local function clearHighlight(hs)
    for _, h in ipairs(hs) do
        h:Destroy()
    end
end

local function highlightHost(inst, color)
    if inst:IsA("BasePart") then
        local h = Instance.new("Highlight")
        h.FillColor = color
        h.FillTransparency = 0.5
        h.OutlineColor = color
        h.OutlineTransparency = 0
        h.Parent = inst
        return { h }
    end
    return highlightModel(inst, color)
end

-- ===== DETECTION =====

-- Hot-path caches: World:GetDescendants() over the dungeon map is far too heavy
-- to run every frame (10 fps devices -> stalls -> prox prompts fail). The
-- proximity prompts are kept in an event-driven set, enemy scans are cached for
-- a short window, and frame time is sampled for the perf log.
local Fast = {
    promptSet = {},        -- enabled ProximityPrompt -> true
    promptConns = {},      -- ProximityPrompt -> Enabled-changed connection
    promptHooked = false,
    promptHookConns = {},
    enemyCache = nil,
    enemyCacheAt = 0,
    frames = 0,
    accum = 0,
}

function Fast.hookPrompt(prompt)
    if Fast.promptConns[prompt] then return end
    Fast.promptConns[prompt] = prompt:GetPropertyChangedSignal("Enabled"):Connect(function()
        if prompt.Parent == nil then return end
        if prompt.Enabled then
            Fast.promptSet[prompt] = true
        else
            Fast.promptSet[prompt] = nil
        end
    end)
    if prompt.Enabled then Fast.promptSet[prompt] = true end
end

function Fast.unhookPrompt(prompt)
    local c = Fast.promptConns[prompt]
    if c then
        c:Disconnect()
        Fast.promptConns[prompt] = nil
    end
    Fast.promptSet[prompt] = nil
end

function Fast.initPrompts()
    if Fast.promptHooked then return end
    Fast.promptHooked = true
    local ok, list = pcall(function() return Workspace:GetDescendants() end)
    if ok and type(list) == "table" then
        for _, d in ipairs(list) do
            if d:IsA("ProximityPrompt") then Fast.hookPrompt(d) end
        end
    end
    Fast.promptHookConns[#Fast.promptHookConns + 1] = Workspace.DescendantAdded:Connect(function(inst)
        if inst:IsA("ProximityPrompt") then Fast.hookPrompt(inst) end
    end)
    Fast.promptHookConns[#Fast.promptHookConns + 1] = Workspace.DescendantRemoving:Connect(function(inst)
        if inst:IsA("ProximityPrompt") then Fast.unhookPrompt(inst) end
    end)
end

local function getHumanoid(enemy)
    return enemy:FindFirstChildOfClass("Humanoid")
        or enemy:FindFirstChildWhichIsA("Humanoid", true)
end

local function scanEnemies()
    local now = os.clock()
    if Fast.enemyCache and now - Fast.enemyCacheAt < 0.08 then return Fast.enemyCache end
    local folder = Workspace:FindFirstChild(CFG.npcFolder)
    local list = {}
    -- PvP mode in the main place targets players only: skip the NPC folder there
    if folder and not (CFG.pvpEnabled and game.PlaceId == 5712833750) then
        for _, child in ipairs(folder:GetChildren()) do
            local hum = getHumanoid(child)
            if hum then
                list[#list + 1] = { model = child, humanoid = hum }
            end
        end
    end
    -- PvP: player target in the main place (Fast.pvpPick applies the gates)
    if Fast.pvpPick then
        local okP, tgt = pcall(Fast.pvpPick)
        if okP and tgt then list[#list + 1] = tgt end
    end
    Fast.enemyCache, Fast.enemyCacheAt = list, now
    return list
end

local function isAlive(e)
    return e.humanoid and e.humanoid.Health > 0
end

local function getEnemyPos(e)
    local rp = e.humanoid and e.humanoid.RootPart
    if rp then return rp.Position end
    return getPos(e.model)
end

-- Focus-fire order shared by every client (same enemy list + HP values):
-- lowest HP% first, then lowest HP, then model name, then nearest to pos.
function Fast.focusEnemy(list, pos)
    local best, bestPct, bestHp, bestName, bestDist = nil, math.huge, math.huge, nil, math.huge
    for _, e in ipairs(list) do
        local hum = e.humanoid
        if hum then
            local hp = hum.Health or 0
            local maxHp = hum.MaxHealth or 0
            local pct = (maxHp > 0) and (hp / maxHp) or 0
            local nm = e.model.Name
            local d = 0
            if pos then
                local ep = getEnemyPos(e)
                if ep then d = (ep - pos).Magnitude end
            end
            local better = best == nil
            if not better then
                if pct < bestPct - 1e-6 then
                    better = true
                elseif math.abs(pct - bestPct) <= 1e-6 then
                    if hp < bestHp then
                        better = true
                    elseif hp == bestHp then
                        if nm < bestName then
                            better = true
                        elseif nm == bestName and d < bestDist then
                            better = true
                        end
                    end
                end
            end
            if better then
                best, bestPct, bestHp, bestName, bestDist = e, pct, hp, nm, d
            end
        end
    end
    return best
end

-- Auto title: the titles UI (PlayerGui.ControlsGUI.killsframe.LocalScript) fires
-- ReplicatedStorage.Events.TitleEvent with a title id; titles are kill-count
-- milestones granting bonus HP (Executioner 1k +25k, Destroyer 5k +50k,
-- SupremeReaper 10k +100k, NotoriousGladiator 20k +250k, Legend 30k +500k,
-- God 100k +1M). Firing low -> high leaves the highest eligible title equipped.
Fast.titleIds = { "NoviceHunter", "AdeptHunter", "ExpertHunter", "MasterHunter",
    "Executioner", "Destroyer", "SupremeReaper", "NotoriousGladiator", "Legend", "God" }
Fast.titleFor = { { 10, "NoviceHunter" }, { 50, "AdeptHunter" }, { 100, "ExpertHunter" }, { 500, "MasterHunter" },
    { 1000, "Executioner" }, { 5000, "Destroyer" }, { 10000, "SupremeReaper" },
    { 20000, "NotoriousGladiator" }, { 30000, "Legend" }, { 100000, "God" } }

-- Kill count: the titles UI shows a "Kill count: X" text label; find it once
-- (cached) and parse the first number out of its text.
function Fast.kills()
    local label = Fast.killLabel
    if not (label and label.Parent) then
        local pg = LocalPlayer:FindFirstChild("PlayerGui")
        if not pg then return nil end
        local ok, desc = pcall(function() return pg:GetDescendants() end)
        if not ok or type(desc) ~= "table" then return nil end
        for _, d in ipairs(desc) do
            if d:IsA("TextLabel") or d:IsA("TextButton") then
                local t = d.Text
                if type(t) == "string" and string.find(string.lower(t), "kill count", 1, true) then
                    Fast.killLabel = d
                    label = d
                    break
                end
            end
        end
    end
    if not label then return nil end
    local raw = string.match(tostring(label.Text), "(%d[%d,]*)")
    if not raw then return nil end
    raw = string.gsub(raw, ",", "")
    return tonumber(raw)
end

-- Title detection by math (no title removal needed). Measured on all three
-- accounts: base MaxHealth = 100 + Level * 20 (51,500 -> 1,030,100; 48,912 ->
-- 978,340; 89,396 -> 1,788,020). Anything above that is the equipped title's
-- bonus HP: 25k Executioner, 50k Destroyer, 100k SupremeReaper,
-- 250k NotoriousGladiator, 500k Legend, 1M God.
function Fast.titleFromHp()
    local char = LocalPlayer.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    if not hum then return nil end
    local ls = LocalPlayer:FindFirstChild("leaderstats")
    local lv = ls and ls:FindFirstChild("Level")
    local level = lv and tonumber(lv.Value) or nil
    if not level then return nil end
    local maxHp = hum.MaxHealth
    local bonus = math.floor(maxHp - (100 + level * 20) + 0.5)
    local detected = "None"
    local bonusMap = { { 25000, "Executioner" }, { 50000, "Destroyer" }, { 100000, "SupremeReaper" },
        { 250000, "NotoriousGladiator" }, { 500000, "Legend" }, { 1000000, "God" } }
    for _, pair in ipairs(bonusMap) do
        if bonus >= pair[1] - 1000 then detected = pair[2] end
    end
    return detected, bonus, maxHp
end

function Fast.titleTick()
    -- teamLog is declared later than Fast; Fast.log is assigned after it exists
    local log = Fast.log
    if not log then return end
    if not Fast.titleEvent then
        local ok, ev = pcall(function()
            local rs = game:GetService("ReplicatedStorage")
            local e = rs:FindFirstChild("Events")
            return e and e:FindFirstChild("TitleEvent")
        end)
        if not (ok and ev) then
            if not Fast.titleDiagAt or os.clock() - Fast.titleDiagAt > 15 then
                Fast.titleDiagAt = os.clock()
                log("title-diag", "TitleEvent not found yet (ok=" .. tostring(ok) .. " ev=" .. tostring(ev) .. ")", 15)
            end
            return
        end
        Fast.titleEvent = ev
    end
    if not Fast.titleEventHooked then
        Fast.titleEventHooked = true
        local ev = Fast.titleEvent
        pcall(function()
            ev.OnClientEvent:Connect(function(...)
                local now = os.clock()
                if now - (Fast.titleEventAt or 0) < 1 then return end
                Fast.titleEventAt = now
                local parts = {}
                for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end
                log("titleevent", table.concat(parts, " | "), 1)
            end)
        end)
    end
    if Fast.titleDone then return end
    local ev = Fast.titleEvent
    if not ev then return end
    local kills = Fast.kills()
    if kills == nil then
        -- give the kills label a few retries to appear before falling back
        Fast.titleNoKills = (Fast.titleNoKills or 0) + 1
        if Fast.titleNoKills < 5 then return end
    end
    -- HP check first: setting a title resets Health to 100, so never fire
    -- TitleEvent when the equipped title already gives the target bonus HP.
    -- base MaxHealth = 100 + Level * 20; the excess is the title bonus.
    local pickId = nil
    if kills ~= nil then
        for _, pair in ipairs(Fast.titleFor) do
            if kills >= pair[1] then pickId = pair[2] end
        end
    end
    local detected, bonus = Fast.titleFromHp()
    local bonusFor = { Executioner = 25000, Destroyer = 50000, SupremeReaper = 100000,
        NotoriousGladiator = 250000, Legend = 500000, God = 1000000 }
    local targetBonus = pickId and (bonusFor[pickId] or 0) or 1000000
    if detected and bonus and targetBonus > 0 and bonus >= targetBonus - 1000 then
        Fast.titleDone = true
        Fast.currentTitle = detected
        log("title", string.format("already %s (target %s kills=%s bonus=%d) - not re-firing",
            detected, tostring(pickId or "God"), tostring(kills), bonus), 5)
        return
    end
    Fast.titleDone = true
    task.spawn(function()
        local function maxHp()
            local char = LocalPlayer.Character
            local hum = char and char:FindFirstChildOfClass("Humanoid")
            return hum and hum.MaxHealth or nil
        end
        local pickId = nil
        if kills ~= nil then
            for _, pair in ipairs(Fast.titleFor) do
                if kills >= pair[1] then pickId = pair[2] end
            end
        else
            -- kills unknown: fire low -> high so the highest eligible sticks
            for _, id in ipairs(Fast.titleIds) do
                if not updaterActive then break end
                pcall(function() ev:FireServer(id) end)
                task.wait(0.8)
            end
            pickId = "God"
        end
        if pickId then pcall(function() ev:FireServer(pickId) end) end
        task.wait(1.2)
        -- title detection by math: base MaxHealth = 100 + Level * 20 (measured), the
        -- excess is the title's bonus HP -> maps back to the title tier
        local detected, bonus, maxHpNow = Fast.titleFromHp()
        if detected then
            Fast.currentTitle = detected
            local ls = LocalPlayer:FindFirstChild("leaderstats")
            local lv = ls and ls:FindFirstChild("Level")
            if log then
                log("title", string.format("kills=%s -> %s lvl=%s maxHp=%s bonus=%d detected=%s", tostring(kills),
                    tostring(pickId), tostring(lv and lv.Value), tostring(maxHpNow), bonus, detected), 5)
            end
        end
    end)
end

-- EXP / level watch: HPBarGui.expFrame labels + leaderstats Level were shown to
-- change while hitting a dummy (numbers have no comma), so log the frame's text
-- signature whenever it changes. Used to map the exp/level gain values.
function Fast.expWatch()
    local log = Fast.log
    if not log then return end
    local pg = LocalPlayer:FindFirstChild("PlayerGui")
    local hp = pg and pg:FindFirstChild("HPBarGui")
    local parts = {}
    if hp then
        local ok, desc = pcall(function() return hp:GetDescendants() end)
        if ok and type(desc) == "table" then
            for _, d in ipairs(desc) do
                if (d:IsA("TextLabel") or d:IsA("TextButton")) and d.Name ~= "healthText" then
                    parts[#parts + 1] = tostring(d.Name) .. "=" .. tostring(d.Text)
                end
            end
        end
    end
    local lb = pg and pg:FindFirstChild("LevelBar")
    if lb then
        local ok2, desc2 = pcall(function() return lb:GetDescendants() end)
        if ok2 and type(desc2) == "table" then
            for _, d in ipairs(desc2) do
                if d:IsA("TextLabel") or d:IsA("TextButton") then
                    parts[#parts + 1] = "LB." .. tostring(d.Name) .. "=" .. tostring(d.Text)
                end
            end
        end
    end
    local ls = LocalPlayer:FindFirstChild("leaderstats")
    if ls then
        for _, v in ipairs(ls:GetChildren()) do
            parts[#parts + 1] = "ls." .. tostring(v.Name) .. "=" .. tostring(v.Value)
        end
    end
    parts[#parts + 1] = "ExpAttr=" .. tostring(LocalPlayer:GetAttribute("Exp")) .. "/" .. tostring(LocalPlayer:GetAttribute("Experience"))
    local sig = table.concat(parts, " | ")
    if sig == Fast.expSig then return end
    local now = os.clock()
    if now - (Fast.expAt or 0) < 1 then return end
    Fast.expSig = sig
    Fast.expAt = now
    -- concise view: position (x identifies the map), level, Experience
    -- "cur/required", attack, coins
    local expPair = string.match(sig, "LB%.Experience=([%d/]+)") or "?"
    local lvl = string.match(sig, "ls%.Level=(%d+)") or "?"
    local atk = string.match(sig, "attackText=(%d+)") or "?"
    local coin = string.match(sig, "coinText=([^|]-)%s*|") or "?"
    local posX, posZ = 0, 0
    local char = LocalPlayer.Character
    local root = char and char:FindFirstChild("HumanoidRootPart")
    if root then posX, posZ = root.Position.X, root.Position.Z end
    local lighting = tostring(Workspace and Workspace:GetAttribute("DungeonLighting") or "-")
    local mname = "?"
    if Fast.getMap then
        local okM, m = pcall(Fast.getMap)
        if okM and m then mname = tostring(m) end
    end
    local curN = tonumber(string.match(expPair, "^(%d+)"))
    local reqN = tonumber(string.match(expPair, "/(%d+)"))
    if tonumber(lvl) and curN then
        Fast.expNow = { lvl = tonumber(lvl), cur = curN, req = reqN or 0, at = now }
    end
    log("exp", string.format("%s x=%.0f z=%.0f L=%s lvl=%s exp=%s atk=%s %s", mname, posX, posZ, lighting, lvl, expPair, atk, coin), 1)
end

-- EXP metric for the level/time calculator: every 20 s log the smoothed exp
-- rate (M/s), levels per minute, cumulative exp and ETA to level 30k.
-- Required exp per level is Level * 1000, so cumulative exp at level L with
-- `cur` progress = 1000*(L-1)*L/2 + cur.
Fast.expMetricRate = nil
function Fast.expMetric()
    local log = Fast.log
    local e = Fast.expNow
    local now = os.clock()
    if not log or not e or e.lvl <= 0 then return end
    if now - (Fast.metricAt or 0) < 20 then return end
    local total = 1000 * (e.lvl - 1) * e.lvl / 2 + e.cur
    local prev = Fast.metricPrev
    if prev then
        local dt = now - prev.at
        local gain = total - prev.total
        if dt > 0 and gain >= 0 then
            local rate = gain / dt
            Fast.expMetricRate = Fast.expMetricRate and (Fast.expMetricRate * 0.7 + rate * 0.3) or rate
            local lvlsPerMin = (gain / (e.lvl * 1000)) / dt * 60
            local eta = ""
            if Fast.expMetricRate > 1000 then
                local goalTotal = 1000 * (30000 - 1) * 30000 / 2
                local remain = goalTotal - total
                eta = remain > 0 and string.format(" eta30k=%.1fh", remain / Fast.expMetricRate / 3600) or " eta30k=done"
            end
            local mapName = "?"
            if Fast.getMap then
                local okM, m = pcall(Fast.getMap)
                if okM and m then mapName = tostring(m) end
            end
            log("metric", string.format("%s lvl=%d rate=%.2fM/s lvls/m=%.2f total=%.2fB%s exp=%d/%d", mapName, e.lvl,
                (Fast.expMetricRate or 0) / 1e6, lvlsPerMin, total / 1e9, eta, e.cur, e.req or 0), 0)
        end
    end
    Fast.metricPrev = { lvl = e.lvl, cur = e.cur, total = total, at = now }
    Fast.metricAt = now
end

-- Kill-XP metric: sums DungeonRemote killxp payloads (every kill's xp) and logs
-- kills / exp / rate every 20 s. Gives an exp rate that does not depend on the
-- Experience label updating (that label stops changing in the late maps).
function Fast.killXpMetric()
    local log = Fast.log
    local now = os.clock()
    if not log or now - (Fast.kxpAt or 0) < 20 then return end
    local sum, count = Fast.killXpSum or 0, Fast.killXpCount or 0
    local dk, dc = sum - (Fast.kxpSum or 0), count - (Fast.kxpCount or 0)
    if Fast.kxpAt and (dk > 0 or dc > 0) then
        local dt = now - Fast.kxpAt
        log("killxp", string.format("kills=%d xp=%d rate=%.2fM/s last=%d", dc, dk, dk / dt / 1e6, Fast.killXpLast or 0), 0)
    end
    Fast.kxpSum, Fast.kxpCount, Fast.kxpAt = sum, count, now
end

-- Dungeon wave / goal events: ReplicatedStorage.DungeonRemote.OnClientEvent
-- payload (see game-scripts/DungeonClient.lua):
--   {t="wave", theme, wave, total, left, boss}   wave start
--   {t="left", left}                             dinos left update
--   {t="goal", text}                             objective text (gate etc.)
--   {t="break"} {t="countdown", n} {t="toast", text}
--   {t="end", won, waves, xp, shards, back}      run summary
-- Stored in Fast.dungeon and logged as wave / goal / end (dedup by text).
Fast.dungeon = { theme = nil, wave = 0, total = 0, left = 0, boss = false, goal = nil }
Fast.dungeonHooked = false
function Fast.hookDungeon()
    if Fast.dungeonHooked then return end
    Fast.dungeonHooked = true
    local ok, remote = pcall(function()
        return game:GetService("ReplicatedStorage"):WaitForChild("DungeonRemote", 5)
    end)
    if not ok or not remote then return end
    local ok2 = pcall(function()
        remote.OnClientEvent:Connect(function(p)
            if type(p) ~= "table" then return end
            local t = p.t
            local d = Fast.dungeon
            if t == "wave" then
                d.theme, d.wave, d.total, d.left, d.boss = p.theme, p.wave, p.total, p.left, p.boss
                d.goal = nil
                -- party roster: dungeon difficulty scales with player count, so
                -- log who is in the instance whenever it changes
                local plist = {}
                for _, pl in ipairs(Players:GetPlayers()) do plist[#plist + 1] = pl.Name end
                local pnames = table.concat(plist, ",")
                if pnames ~= Fast.dungeonParty then
                    Fast.dungeonParty = pnames
                    if Fast.log then Fast.log("party", string.format("n=%d %s", #plist, pnames), 0.5) end
                end
                if Fast.log then
                    Fast.log("wave", string.format("%s %s/%s left=%s boss=%s n=%d", tostring(p.theme), tostring(p.wave),
                        tostring(p.total or "?"), tostring(p.left or "?"), p.boss and "1" or "0", #Players:GetPlayers()), 0.5)
                end
                if p.wave == 1 and Fast.onWaveStart then pcall(Fast.onWaveStart, p.theme) end
            elseif t == "left" then
                d.left = p.left
            elseif t == "goal" then
                d.goal = p.text
                if Fast.log then Fast.log("goal", tostring(p.text), 0.5) end
            elseif t == "break" then
                d.goal = nil
            elseif t == "killxp" then
                -- per-kill exp popup (DungeonClient killPopup(p26.xp, p26.p))
                local kx = tonumber(p.xp) or 0
                Fast.killXpSum = (Fast.killXpSum or 0) + kx
                Fast.killXpCount = (Fast.killXpCount or 0) + 1
                Fast.killXpLast = kx
            elseif t == "reward" then
                Fast.rewardXp = (Fast.rewardXp or 0) + (tonumber(p.xp) or 0)
            elseif t == "end" then
                d.goal = nil
                if Fast.log then
                    Fast.log("end", string.format("won=%s waves=%s xp=%s shards=%s back=%s", tostring(p.won),
                        tostring(p.waves), tostring(p.xp), tostring(p.shards), tostring(p.back)), 0.5)
                end
            end
        end)
    end)
    if not ok2 then Fast.dungeonHooked = false end
end

-- Dungeon party fast start: standing within 8 studs of DungeonEntrance.PadStone
-- makes DungeonPartyClient fire DungeonPartyRemote "join". The server answers
-- {t="party", leader=<uid>, world, reached, max, left, launching, members,
-- worlds} -- only the first player (the party leader) sees the START button
-- (FireServer("start")) and can change the world (FireServer("world", n)).
Fast.party = nil
Fast.partyHooked = false
function Fast.hookParty()
    if Fast.partyHooked then return end
    local ok, remote = pcall(function()
        return game:GetService("ReplicatedStorage"):FindFirstChild("DungeonPartyRemote")
    end)
    if not ok or not remote then return end
    Fast.partyHooked = true
    Fast.partyRemote = remote
    local ok2 = pcall(function()
        remote.OnClientEvent:Connect(function(p)
            if type(p) ~= "table" then return end
            if p.t == "party" then
                Fast.party = p
                Fast.partyAt = os.clock()
            elseif p.t == "error" then
                Fast.partyError = tostring(p.text)
                Fast.partyErrorAt = os.clock()
                if Fast.log then Fast.log("party", "error: " .. tostring(p.text), 2) end
            end
        end)
    end)
    if not ok2 then Fast.partyHooked = false end
end

-- Boss FX payload probe: logs a compact summary of each BossFX / BossFXFast
-- event (type key + fields + referenced model names) so the remaining shapes
-- (swing arc, spin ring) can be given exact dodge rules.
function Fast.probeBossFx()
    if Fast.bossHooked then return end
    Fast.bossHooked = true
    local okRs, rs = pcall(function() return game:GetService("ReplicatedStorage") end)
    if not okRs or not rs then return end
    local shared = rs:FindFirstChild("BossShared")
    if not shared then return end
    local function summarize(v, depth)
        local t = type(v)
        if t == "table" then
            if depth <= 0 then return "{...}" end
            local parts = {}
            local n = 0
            for k, val in pairs(v) do
                n = n + 1
                if n > 14 then parts[#parts + 1] = "..."; break end
                parts[#parts + 1] = tostring(k) .. "=" .. summarize(val, depth - 1)
            end
            return "{" .. table.concat(parts, ",") .. "}"
        elseif t == "string" or t == "number" or t == "boolean" then
            if t == "number" then return string.format("%.2f", v) end
            return tostring(v)
        elseif t == "userdata" then
            local okS, s = pcall(function() return tostring(v) end)
            return okS and s or "?"
        end
        return t
    end
    for _, nm in ipairs({ "BossFX", "BossFXFast" }) do
        local ev = shared:FindFirstChild(nm)
        if ev then
            pcall(function()
                ev.OnClientEvent:Connect(function(payload)
                    local now = os.clock()
                    if now - (Fast.bossFxAt or 0) < 0.3 then return end
                    Fast.bossFxAt = now
                    local okS, text = pcall(function() return summarize(payload, 3) end)
                    local extra = ""
                    local char = LocalPlayer.Character
                    local root = char and char:FindFirstChild("HumanoidRootPart")
                    if root then extra = string.format(" me=(%.0f,%.0f)", root.Position.X, root.Position.Z) end
                    if Fast.log then Fast.log("bossfx", nm .. " " .. tostring(okS and text or "?") .. extra, 0.7) end
                end)
            end)
        end
    end
end

local function scanPickups()
    local folder = Workspace:FindFirstChild(CFG.pickupFolder)
    if not folder then return nil end

    local list = {}
    for _, child in ipairs(folder:GetChildren()) do
        list[#list + 1] = child
    end
    return list
end

-- Enabled ProximityPrompt objects in workspace (wave objectives to activate).
-- Event-driven set (see Fast): no Workspace:GetDescendants() per call.
local function scanProximities()
    Fast.initPrompts()
    Fast.hookDungeon()
    local list = {}
    for p in pairs(Fast.promptSet) do
        if p.Parent and p.Enabled then
            list[#list + 1] = p
        else
            Fast.promptSet[p] = nil
        end
    end
    return list
end

local function nearestProximity(pos)
    local best, bestDist = nil, math.huge
    for _, p in ipairs(scanProximities()) do
        local pp = getPos(p.Parent)
        if pp then
            local d = (pp - pos).Magnitude
            if d < bestDist then
                bestDist = d
                best = p
            end
        end
    end
    return best
end

local function activateProximityAsync(prompt)
    if not prompt or not prompt.Enabled then return end
    spawn(function()
        pcall(function() prompt:InputHoldBegin() end)
        if prompt.HoldDuration and prompt.HoldDuration > 0 then
            wait(prompt.HoldDuration)
        end
        pcall(function() prompt:InputHoldEnd() end)
    end)
end

local function findPickup(needleLower, pos)
    local pickups = scanPickups()
    if not pickups then return nil end

    local best, bestDist = nil, math.huge
    for _, p in ipairs(pickups) do
        if p.Name:lower():find(needleLower, 1, true) then
            local pp = getPos(p)
            if pp then
                local d = (pp - pos).Magnitude
                if d < bestDist then
                    bestDist = d
                    best = p
                end
            end
        end
    end
    return best
end

-- ===== TEAM SHARDING =====
-- Splits targets among teammates (all players sorted by UserId) so two bots
-- don't both chase the same enemy / proximity / pickup. If there's only one
-- candidate, every bot targets it.

local team = {}  -- userId -> index (only bots get an index; others ignored)
local HttpService = game:GetService("HttpService")
local TeleportService = game:GetService("TeleportService")
local teamLeader = nil
local coordination = { url = "", token = "", status = "Not connected", ready = false,
    publicJob = publicFallbackJob, deniedServer = publicDeniedServer }
local coordinationFile = "robloxlua-team-config.json"
local teamEnv = type(getgenv) == "function" and getgenv() or _G
coordination.waitForTeam = teamEnv.WipPreviousJob ~= nil
coordination.waitForTeamAt = os.clock()
local lastJoinAttempt = 0
local dungeonEntrancePart, isOutsideDungeon
local coordinationGeneration = (teamEnv.WipCoordinationGeneration or 0) + 1
teamEnv.WipCoordinationGeneration = coordinationGeneration

if type(readfile) == "function" then
    local ok, saved = pcall(function() return HttpService:JSONDecode(readfile(coordinationFile)) end)
    if ok and type(saved) == "table" and type(saved.url) == "string" and type(saved.token) == "string" then
        coordination.url, coordination.token = saved.url, saved.token
    end
end

local function teamRequest(method, path, body)
    local requestFn = request or http_request or (syn and syn.request)
    if type(requestFn) ~= "function" then return nil, "Executor HTTP request unavailable" end
    if coordination.url == "" or coordination.token == "" then return nil, "Set coordinator address and key" end
    local ok, response = pcall(requestFn, {
        Url = coordination.url:gsub("/+$", "") .. path,
        Method = method,
        Headers = { ["Authorization"] = "Bearer " .. coordination.token, ["Content-Type"] = "application/json" },
        Body = body and HttpService:JSONEncode(body) or nil,
    })
    if not ok or type(response) ~= "table" then return nil, "Coordinator request failed" end
    local code = response.StatusCode or response.Status or 0
    if code ~= 200 then
        local decoded, result = pcall(function() return HttpService:JSONDecode(response.Body) end)
        return nil, decoded and type(result) == "table" and result.error or ("Coordinator returned " .. tostring(code))
    end
    local decoded, result = pcall(function() return HttpService:JSONDecode(response.Body) end)
    if not decoded then return nil, "Invalid coordinator response" end
    return result
end

-- Fire-and-forget diagnostic log to the coordinator (GET /logs?since=N reads it
-- back). Probes call this so results show up on the coordinator PC every run.
local lastTeamLog = {}
local function teamLog(tag, text, minInterval)
    if coordination.url == "" or coordination.token == "" then return end
    local now = os.clock()
    if minInterval and lastTeamLog[tag] and now - lastTeamLog[tag] < minInterval then return end
    lastTeamLog[tag] = now
    task.spawn(function()
        pcall(teamRequest, "POST", "/log", { user_id = tostring(LocalPlayer.UserId), tag = tostring(tag), text = tostring(text) })
    end)
end
Fast.log = teamLog

-- Auto-reset: when the first wave of CFG.autoStopTheme starts, the leader asks
-- the coordinator to restart the dungeon (POST /restart -> every bot leaves
-- and the leader re-queues from the lobby). "" = off. Default "Volcano":
-- run the loop Toy..Ice then reset (Volcano/Electro/Mecha average below it).
Fast.onWaveStart = function(theme)
    local stop = CFG.autoStopTheme
    if not stop or stop == "" or theme ~= stop then return end
    if LocalPlayer.UserId ~= teamLeader then return end
    local now = os.clock()
    if Fast.autoRestartAt and now - Fast.autoRestartAt < 180 then return end
    Fast.autoRestartAt = now
    task.spawn(function()
        local response, err = teamRequest("POST", "/restart", { user_id = tostring(LocalPlayer.UserId) })
        if response and type(response.seq) == "number" then
            coordination.restartSeqSeen = response.seq
            coordination.restartUntil = os.clock() + 180
            teamLog("restart", "auto restart at " .. tostring(theme) .. " seq=" .. tostring(response.seq), 0)
        else
            teamLog("restart", "auto restart failed: " .. tostring(err), 0)
        end
    end)
end

-- ===== PVP TARGET (main place 5712833750 only) =====
-- Duel target = CFG.pvpTargetName (default "Unkn0wnAlt01"); when empty any
-- attackable non-clanmate (optionally limited to CFG.pvpClanId). Gates mirror
-- LocalAttackHandler: ClanRules.CanDamage, SafeZoneCheck.IsProtected and the
-- level protection (other.Level < myLevel/3 without LostProtection).
Fast.pvpMods = nil
function Fast.pvpLoadMods()
    if Fast.pvpMods then return Fast.pvpMods end
    local ok, rs = pcall(function() return game:GetService("ReplicatedStorage") end)
    if not ok or not rs then return nil end
    local mods = {}
    local cs = rs:FindFirstChild("ClanShared")
    local cr = cs and cs:FindFirstChild("ClanRules")
    if cr then
        local o, m = pcall(require, cr)
        if o and type(m) == "table" then mods.clan = m end
    end
    local sz = rs:FindFirstChild("SafeZoneCheck")
    if sz then
        local o, m = pcall(require, sz)
        if o and type(m) == "table" then mods.zone = m end
    end
    Fast.pvpMods = mods
    return mods
end
function Fast.pvpCanDamage(pl)
    local mods = Fast.pvpLoadMods()
    if mods and mods.clan and type(mods.clan.CanDamage) == "function" then
        local ok, v = pcall(mods.clan.CanDamage, LocalPlayer, pl)
        if ok then return v == true end
    end
    local mine, theirs = LocalPlayer:GetAttribute("ClanId"), pl:GetAttribute("ClanId")
    if mine and mine ~= "" and mine == theirs then
        return LocalPlayer:GetAttribute("ClanPvP") == true and pl:GetAttribute("ClanPvP") == true
    end
    return true
end
function Fast.pvpProtected(char)
    local mods = Fast.pvpLoadMods()
    if mods and mods.zone and type(mods.zone.IsProtected) == "function" then
        local ok, v = pcall(mods.zone.IsProtected, char)
        if ok then return v == true end
    end
    return false
end
function Fast.pvpLevelProtected(pl, char)
    if char and char:GetAttribute("LostProtection") == true then return false end
    local ls, myLs = pl:FindFirstChild("leaderstats"), LocalPlayer:FindFirstChild("leaderstats")
    local lv, myLv = ls and ls:FindFirstChild("Level"), myLs and myLs:FindFirstChild("Level")
    local theirLevel = lv and tonumber(lv.Value) or 1
    local myLevel = myLv and tonumber(myLv.Value) or 1
    return theirLevel < myLevel / 3
end
-- turn our own ClanPvP on/off (ClanRequest:InvokeServer("SetPvP", {on=...}),
-- 10 s cooldown); runs in its own thread so a slow invoke cannot block the tick
function Fast.pvpSetClanPvp(on)
    local now = os.clock()
    if Fast.pvpClanAt and now - Fast.pvpClanAt < 12 then return end
    Fast.pvpClanAt = now
    task.spawn(function()
        local ok, res = pcall(function()
            local rs = game:GetService("ReplicatedStorage")
            local cs = rs:FindFirstChild("ClanShared")
            local rem = cs and cs:FindFirstChild("Remotes")
            local req = rem and rem:FindFirstChild("ClanRequest")
            if not req then return nil end
            return req:InvokeServer("SetPvP", { on = on == true })
        end)
        local msg
        if ok and type(res) == "table" then msg = tostring(res.msg or ("pvp=" .. tostring(res.pvp))) else msg = tostring(res) end
        if Fast.log then Fast.log("pvp", "SetPvP on=" .. tostring(on == true) .. " -> " .. msg, 0) end
    end)
end
-- Sprint via LeftShift (VK 0x10): measured WalkSpeed sprint states:
-- human 16->30, giraffe 25->50, eagle 16->42, penguin 16->32 (all sprint values
-- are > 25, non-sprint <= 25). Toggle once when not sprinting.
function Fast.pvpSprint(humanoid)
    local ws = humanoid and humanoid.WalkSpeed or 0
    if ws <= 0 or ws > 25 then return end
    local now = os.clock()
    if Fast.sprintAt and now - Fast.sprintAt < 2 then return end
    Fast.sprintAt = now
    if type(keypress) == "function" then
        pcall(keypress, 0x10)
        task.spawn(function()
            task.wait(0.08)
            if type(keyrelease) == "function" then pcall(keyrelease, 0x10) end
        end)
    end
end

-- PvP morph: pick the preferred variant of CFG.pvpAnimal (giraffe/eagle/penguin):
-- gamepass variant first (MarketplaceService:UserOwnsGamePassAsync), then an
-- owned event variant (otherstats.SkinList code), else the normal variant.
-- Variant data from the AnimalsGUI scripts (.deepseek-watch/variants.txt).
Fast.pvpAnimalTables = {
    giraffe = {
        pass = 651271938,
        gamepass = { { "gamepass1", "giraffe2Anim" }, { "gamepass2", "giraffe2Anim" }, { "gamepass3", "giraffe2Anim" },
            { "gamepass4", "giraffe2Anim" }, { "gamepass5", "giraffe2Anim" } },
        event = { { "giraffe3", "giraffeAnim", "Gir3" }, { "giraffe4", "giraffeAnim", "Gir4" },
            { "giraffe5", "giraffeAnim", "Gir5" }, { "giraffe6", "giraffeAnim", "Gir6" }, { "giraffe7", "giraffeAnim", "Gir7" } },
        normal = { { "giraffe1", "giraffeAnim" }, { "giraffe2", "giraffeAnim" } },
    },
    eagle = {
        pass = 703231077,
        gamepass = { { "gamepass1", "eagle2Anim" }, { "gamepass2", "eagle2Anim" }, { "gamepass3", "eagle2Anim" },
            { "gamepass4", "eagle2Anim" }, { "gamepass5", "eagle2Anim" } },
        event = { { "eagle3", "eagleAnim", "Eag3" }, { "eagle4", "eagleAnim", "Eag4" },
            { "eagle5", "eagleAnim", "Eag5" }, { "eagle6", "eagleAnim", "Eag6" }, { "eagle7", "eagleAnim", "Eag7" },
            { "eagle8", "eagleAnim", "Eag8" }, { "eagle9", "eagleAnim", "Eag9" }, { "eagle10", "eagleAnim", "Eag10" } },
        normal = { { "eagle1", "eagleAnim" }, { "eagle2", "eagleAnim" } },
    },
    penguin = {
        pass = 17658115,
        gamepass = { { "gamepass1", "premPenguinAnim" }, { "gamepass2", "premPenguinAnim" }, { "gamepass3", "premPenguinAnim" } },
        event = {},
        normal = { { "normal_penguin", "penguinAnim" }, { "cowboy_penguin", "penguinAnim" },
            { "pink_penguin", "penguinAnim" }, { "police1_penguin", "penguinAnim" }, { "police2_penguin", "penguinAnim" },
            { "red_penguin", "penguinAnim" } },
    },
}
function Fast.pvpChooseAnimal()
    local key = CFG.pvpAnimal or "giraffe"
    local t = Fast.pvpAnimalTables[key]
    if not t then return nil end
    local owned = false
    if t.pass then
        pcall(function()
            local ms = game:GetService("MarketplaceService")
            owned = ms:UserOwnsGamePassAsync(LocalPlayer.UserId, t.pass) == true
        end)
    end
    if owned and t.gamepass[1] then
        return { folder = key, model = t.gamepass[1][1], anim = t.gamepass[1][2], kind = "gamepass" }
    end
    local list = ""
    pcall(function()
        local os_ = LocalPlayer:FindFirstChild("otherstats")
        local sl = os_ and os_:FindFirstChild("SkinList")
        list = sl and tostring(sl.Value) or ""
    end)
    for i = #t.event, 1, -1 do
        local e = t.event[i]
        if list:find(e[3], 1, true) then
            return { folder = key, model = e[1], anim = e[2], kind = "event", code = e[3] }
        end
    end
    local n = t.normal[1]
    if n then return { folder = key, model = n[1], anim = n[2], kind = "normal" } end
    return nil
end
function Fast.pvpMorphTick()
    if game.PlaceId ~= 5712833750 then return end
    local now = os.clock()
    if Fast.morphNext and now < Fast.morphNext then return end
    local char = LocalPlayer.Character
    if not char then return end
    -- the Human form has the "Human" StringValue child; an animal morph loses it
    if not char:FindFirstChild("Human") then return end
    if not Fast.morphPick then
        if Fast.morphChoosing then return end
        Fast.morphChoosing = true
        task.spawn(function()
            local ok, pick = pcall(Fast.pvpChooseAnimal)
            Fast.morphChoosing = false
            if ok and pick then Fast.morphPick = pick end
        end)
        return
    end
    Fast.morphNext = now + 6
    local okRs, rs = pcall(function() return game:GetService("ReplicatedStorage") end)
    local ev = okRs and rs and rs:FindFirstChild("Events")
    local spawn = ev and ev:FindFirstChild("SpawnEvent")
    if spawn then
        pcall(function() spawn:FireServer(Fast.morphPick.folder, Fast.morphPick.model, Fast.morphPick.anim) end)
        if Fast.log then
            Fast.log("pvp", string.format("morph %s/%s (%s%s)", Fast.morphPick.folder, Fast.morphPick.model, Fast.morphPick.kind,
                Fast.morphPick.code and (" " .. Fast.morphPick.code) or ""), 0)
        end
    end
end
function Fast.pvpPick()
    if game.PlaceId ~= 5712833750 or not CFG.pvpEnabled then return nil end
    local want = CFG.pvpTargetName or ""
    local clanWant = CFG.pvpClanId or ""
    for _, pl in ipairs(Players:GetPlayers()) do
        if pl ~= LocalPlayer and (want == "" or pl.Name == want) then
            local char = pl.Character
            local hum = char and char:FindFirstChildOfClass("Humanoid")
            if char and hum and hum.Health > 0 then
                local canDmg = Fast.pvpCanDamage(pl)
                local prot = Fast.pvpProtected(char)
                local lvlProt = Fast.pvpLevelProtected(pl, char)
                local clanOk = clanWant == "" or tostring(pl:GetAttribute("ClanId") or "") == clanWant
                if canDmg and not prot and not lvlProt and clanOk then
                    return { model = char, humanoid = hum, pvp = true, player = pl, name = pl.Name }
                end
                if Fast.log then
                    Fast.log("pvp", string.format("%s blocked: canDmg=%s safeZone=%s lvlProt=%s clanOk=%s clanPvP me=%s them=%s",
                        pl.Name, tostring(canDmg), tostring(prot), tostring(lvlProt), tostring(clanOk),
                        tostring(LocalPlayer:GetAttribute("ClanPvP")), tostring(pl:GetAttribute("ClanPvP"))), 6)
                end
                if not canDmg and want ~= "" then Fast.pvpSetClanPvp(true) end
            end
        end
    end
end

-- Position of the lobby Pet Shop pedestal (for walking there to hatch eggs: the
-- server rejects PetShop.Hatch with "Go to the Pet Shop to hatch eggs." when far).
function Fast.petShopSpot()
    local shop = Workspace:FindFirstChild("PetShop")
    if not shop then return nil end
    for _, name in ipairs({ "Pedestal", "RobotPedestal" }) do
        local ped = shop:FindFirstChild(name)
        local prompt = ped and ped:FindFirstChild("ShopPrompt")
        local part = prompt and prompt.Parent
        if part and part:IsA("BasePart") then return part.Position end
        if ped and ped:IsA("BasePart") then return ped.Position end
    end
    return nil
end

local function publishRoster()
    local members = {}
    for id, index in pairs(team) do members[tostring(id)] = index end
    if not teamLeader or team[teamLeader] == nil then
        coordination.publishStatus = "Select a leader AND give that account an index first"
        return
    end
    local response, err = teamRequest("POST", "/roster", { leader = tostring(teamLeader), members = members })
    coordination.publishStatus = response and "Roster published" or ("Publish failed: " .. tostring(err))
    if response then coordination.editing = false end
end

local function requestRosterPublish()
    coordination.publishStatus = "Publishing..."
    task.spawn(function()
        local ok, err = pcall(publishRoster)
        if not ok then coordination.publishStatus = "Publish error: " .. tostring(err) end
        print("[WIP team] " .. tostring(coordination.publishStatus))
    end)
end

local joinRosterButton
local joiningRoster = false
local function requestRosterJoin()
    if joiningRoster then return end
    joiningRoster = true
    if joinRosterButton then joinRosterButton.Text = "Adding account..." end
    task.spawn(function()
        local ok, response, err = pcall(teamRequest, "POST", "/roster/join", { user_id = tostring(LocalPlayer.UserId) })
        if ok and response and type(response.index) == "number" then
            team[LocalPlayer.UserId] = response.index
            if not teamLeader then teamLeader = tonumber(response.leader) end
            coordination.publishStatus = "Account in roster, index " .. tostring(response.index)
        else
            coordination.publishStatus = "Add failed: " .. tostring(ok and err or response)
        end
        if joinRosterButton and joinRosterButton.Parent then joinRosterButton.Text = coordination.publishStatus end
        print("[WIP team] " .. coordination.publishStatus)
        joiningRoster = false
    end)
end

local function showPrivateServers()
    local data, err = teamRequest("GET", "/private-servers?place=5712833750")
    if lifecycleEnv.WipStop ~= stopWip then return end
    local core = game:GetService("CoreGui")
    local old = core:FindFirstChild("wipPrivateServers")
    if old then old:Destroy() end
    local gui = Instance.new("ScreenGui")
    gui.Name = "wipPrivateServers"
    gui.ResetOnSpawn = false
    gui.Parent = core
    local frame = Instance.new("Frame")
    frame.Size = UDim2.new(0, 320, 0, 240)
    frame.Position = UDim2.new(0.5, -160, 0.5, -120)
    frame.BackgroundColor3 = Color3.fromRGB(25, 25, 25)
    frame.Active = true
    frame.Draggable = true
    frame.Parent = gui
    local title = Instance.new("TextLabel")
    title.Size = UDim2.new(1, -42, 0, 30)
    title.BackgroundTransparency = 1
    title.TextColor3 = Color3.new(1, 1, 1)
    title.TextSize = 17
    title.Text = "Shared private servers"
    title.Parent = frame
    local close = Instance.new("TextButton")
    close.Size = UDim2.new(0, 36, 0, 28)
    close.Position = UDim2.new(1, -38, 0, 1)
    close.Text = "X"
    close.Parent = frame
    close.MouseButton1Click:Connect(function() gui:Destroy() end)
    local scroll = Instance.new("ScrollingFrame")
    scroll.Size = UDim2.new(1, -12, 1, -40)
    scroll.Position = UDim2.new(0, 6, 0, 34)
    scroll.BackgroundTransparency = 1
    scroll.ScrollBarThickness = 5
    scroll.Parent = frame
    local list = Instance.new("TextLabel")
    list.BackgroundTransparency = 1
    list.TextColor3 = Color3.new(1, 1, 1)
    list.TextSize = 15
    list.TextWrapped = true
    list.TextXAlignment = Enum.TextXAlignment.Left
    list.TextYAlignment = Enum.TextYAlignment.Top
    local lines = 1
    if not data then
        list.Text = "Could not load: " .. tostring(err)
    elseif not data.complete then
        list.Text = "Waiting for fresh lists from all bots: " .. tostring(data.received) .. "/" .. tostring(data.expected)
    else
        local rows = {}
        for _, server in ipairs(data.servers or {}) do
            local prefix = server.id == data.preferred_id and "[Preferred] " or (server.team_owned and "[Team-owned] " or "")
            local detail = ""
            if server.team_live then detail = detail .. " - team live" end
            if type(server.playing) == "number" then detail = detail .. " - " .. tostring(server.playing) .. " playing" end
            rows[#rows + 1] = prefix .. tostring(server.name) .. " (" .. tostring(server.id) .. ")" .. detail
        end
        lines = math.max(1, #rows)
        list.Text = #rows > 0 and table.concat(rows, "\n") or "No shared servers reported."
    end
    local height = math.max(180, lines * 40)
    list.Size = UDim2.new(1, -8, 0, height)
    list.Parent = scroll
    scroll.CanvasSize = UDim2.new(0, 0, 0, height)
end

local function reportTeleportFailure(result, message)
    local reason = (tostring(result) .. " " .. tostring(message)):lower()
    local unauthorized = reason:find("unauthorized", 1, true) or reason:find("permission", 1, true) or reason:find("not authorized", 1, true)
    local gone = reason:find("no longer available", 1, true) or reason:find("not found", 1, true)
        or reason:find("game closed", 1, true) or reason:find("is closed", 1, true) or reason:find("does not exist", 1, true)
    if coordination.attemptedPrivate and unauthorized then
        coordination.deniedServer = coordination.attemptedPrivate
        publicDeniedServer = coordination.deniedServer
        saveSettings()
    elseif gone and coordination.attemptedPrivate and coordination.attemptedJob then
        -- 771 "Server is no longer available": the instance ended between extension syncs.
        -- Remember the dead job id so the selector stops re-teleporting to it every 30 s.
        coordination.deadJobs = coordination.deadJobs or {}
        coordination.deadJobs[coordination.attemptedJob] = os.clock()
    end
    if not coordination.attemptedPrivate and coordination.attemptedJob then
        -- A public server that rejected the teleport (full, gone, ...) is not worth retrying:
        -- remember it and let the leader select again (or stay in its current server).
        coordination.failedPublicJobs = coordination.failedPublicJobs or {}
        coordination.failedPublicJobs[coordination.attemptedJob] = os.clock()
        if LocalPlayer.UserId == teamLeader then
            coordination.publicJob = nil
            publicFallbackJob = nil
            saveSettings()
        end
    end
    coordination.joinStatus = "Join failed: " .. tostring(result) .. " " .. tostring(message)
    warn("[WIP team] Join failed: " .. tostring(result) .. " " .. tostring(message))
end

-- Join the leader: try the job the leader posted as its heartbeat `target` first; if that
-- teleport errors (now, or later via TeleportInitFailed) fall back to the leader's current job.
local function followLeader(leader)
    coordination.joinRetryNow = nil
    local tgt = leader.target
    coordination.failedTargets = coordination.failedTargets or {}
    local ok, err = false, "no target"
    if type(tgt) == "table" and type(tgt.job) == "string" and tgt.job ~= game.JobId
        and not coordination.failedTargets[tgt.job] then
        coordination.attemptedPrivate = nil
        coordination.attemptedJob = tgt.job
        coordination.tryingTarget = tgt.job
        coordination.joinStatus = "Joining leader's target server"
        ok, err = pcall(function() TeleportService:TeleportToPlaceInstance(tgt.place or leader.place, tgt.job, LocalPlayer) end)
        if not ok then
            coordination.failedTargets[tgt.job] = os.clock()
            coordination.tryingTarget = nil
        end
    end
    if not ok then
        coordination.attemptedPrivate = nil
        coordination.attemptedJob = leader.job
        if err ~= "no target" then coordination.joinStatus = "Target failed; joining leader's current server" end
        ok, err = pcall(function() TeleportService:TeleportToPlaceInstance(leader.place, leader.job, LocalPlayer) end)
    end
    return ok, err
end

local function startCoordination()
    track(TeleportService.TeleportInitFailed:Connect(function(player, result, message)
        if teamEnv.WipCoordinationGeneration == coordinationGeneration and player == LocalPlayer then
            if coordination.tryingTarget then
                -- the leader's target refused us: remember it and retry at once on the leader's job
                coordination.failedTargets = coordination.failedTargets or {}
                coordination.failedTargets[coordination.tryingTarget] = os.clock()
                coordination.tryingTarget = nil
                coordination.joinRetryNow = true
                coordination.joinStatus = "Target server refused; falling back to leader's server"
                return
            end
            reportTeleportFailure(result, message)
        end
    end))
    task.spawn(function()
        local startupAt = os.clock()
        while teamEnv.WipCoordinationGeneration == coordinationGeneration do
            if coordination.url ~= "" and coordination.token ~= "" then
                local state, err = teamRequest("GET", "/state?user=" .. tostring(LocalPlayer.UserId))
                if state and state.roster and type(state.roster.members) == "table" then
                    coordination.presence = state.presence
                    coordination.presenceReceivedAt = os.clock()
                    -- pairing mode: the server answers with this account's own group as the roster
                    local assignment = type(state.assignment) == "table" and state.assignment or nil
                    local label = assignment and (tostring(assignment.role) .. " / " .. tostring(assignment.status)) or nil
                    if label ~= coordination.assignmentLabel then
                        coordination.assignmentLabel = label
                        coordination.assignment = assignment
                        if label then teamLog("pairing", "assignment: " .. label, 0) end
                    end
                    local received = {}
                    for id, index in pairs(state.roster.members) do received[tonumber(id)] = index end
                    if not coordination.editing then
                        team = received
                        teamLeader = tonumber(state.roster.leader)
                    end
                    local remoteLeader = tonumber(state.roster.leader)
                    -- pairing mode: every account heartbeats (that is how it gets seated in a group)
                    local registered = received[LocalPlayer.UserId] ~= nil
                        or (type(state.assignment) == "table" and state.assignment.mode == "pairing")
                    -- Restart-dungeon request (panel button / [R] -> POST /restart).
                    -- Every bot sees the same counter in /state and leaves its dungeon.
                    local restart = state.restart
                    if type(restart) == "table" and type(restart.seq) == "number" then
                        if coordination.restartSeqSeen == nil then
                            coordination.restartSeqSeen = restart.seq
                        elseif restart.seq > coordination.restartSeqSeen then
                            coordination.restartSeqSeen = restart.seq
                            coordination.restartUntil = os.clock() + 180
                            teamLog("restart", "dungeon restart seq=" .. tostring(restart.seq) .. " by=" .. tostring(restart.by)
                                .. " pad=" .. tostring(dungeonEntrancePart and dungeonEntrancePart() ~= nil), 0)
                        end
                    end
                    if registered then
                        local char = LocalPlayer.Character
                        local hum = char and char:FindFirstChildOfClass("Humanoid")
                        local loaded = char and char:FindFirstChild("HumanoidRootPart") ~= nil and hum ~= nil and hum.Health > 0
                        local observations = {}
                        for id in pairs(received) do
                            if id ~= LocalPlayer.UserId then
                                local member = Players:GetPlayerByUserId(id)
                                local memberRoot = member and member.Character and member.Character:FindFirstChild("HumanoidRootPart")
                                if memberRoot then
                                    local p = memberRoot.Position
                                    observations[tostring(id)] = { p.X, p.Y, p.Z }
                                end
                            end
                        end
                        local lobby = game.PlaceId == 5712833750 and dungeonEntrancePart and isOutsideDungeon
                            and isOutsideDungeon(char and char:FindFirstChild("HumanoidRootPart"), dungeonEntrancePart())
                        -- ready position / queue gate: in the main place a bot is
                        -- only "ready" once it has spent its PetShards (no affordable
                        -- egg left) or owns the desired pet (Fast.hatchPending=false)
                        local hatchReady = not (game.PlaceId == 5712833750 and Fast.hatchPending ~= false)
                        local myLevelValue = LocalPlayer:FindFirstChild("leaderstats") and LocalPlayer.leaderstats:FindFirstChild("Level")
                        local myLevel = myLevelValue and tonumber(myLevelValue.Value) or nil
                        coordination.beatCount = (coordination.beatCount or 0) + 1
                        local heartbeat, hbErr = teamRequest("POST", "/heartbeat", {
                            stats = CFG.collectStats(),
                            profile = (coordination.beatCount % 20 == 1) and CFG.collectProfile() or nil,
                            user_id = tostring(LocalPlayer.UserId), place = game.PlaceId, job = game.JobId, ready = (not not loaded) and hatchReady,
                            level = (myLevel and myLevel >= 1 and myLevel <= 10000000) and math.floor(myLevel) or nil,
                            debug = { bot = botEnabled, follow = followEnabled, phase = coordination.phase or "starting",
                                allowPublic = usePublicEnabled, deniedServer = coordination.deniedServer, publicJob = coordination.publicJob,
                                privateTest = privateTestEnabled, launchPrivate = coordination.launchPrivate,
                                inDungeon = not lobby },
                            observations = next(observations) and observations or nil,
                            -- leader only: the server followers should enter first
                            target = (LocalPlayer.UserId == remoteLeader and type(coordination.routeJob) == "string"
                                and coordination.routeJob ~= game.JobId)
                                and { place = game.PlaceId, job = coordination.routeJob } or nil,
                        })
                        local present = true
                        for id in pairs(received) do
                            local member = Players:GetPlayerByUserId(id)
                            local memberChar = member and member.Character
                            local memberHum = memberChar and memberChar:FindFirstChildOfClass("Humanoid")
                            if not memberChar or not memberChar:FindFirstChild("HumanoidRootPart") or not memberHum or memberHum.Health <= 0 then
                                present = false
                                break
                            end
                        end
                        coordination.ready = state.all_ready == true and present
                        if coordination.ready then coordination.waitForTeam = false end
                        coordination.status = heartbeat and (coordination.ready and "All accounts ready" or "Waiting for team") or hbErr
                        coordination.allPresent = state.all_present == true
                        local leader = state.leader_location
                        local testing = (LocalPlayer.UserId == remoteLeader and privateTestEnabled)
                            or (leader and leader.debug and leader.debug.privateTest == true)
                        coordination.privateTest = not not testing
                        coordination.launchPrivate = nil
                        if lobby then coordination.leaveDungeon = false end
                        if (autoDungeonEnabled or testing) and lobby and coordination.allPresent
                            and LocalPlayer.UserId ~= remoteLeader and leader and leader.debug
                            and leader.debug.inDungeon == true and leader.place ~= game.PlaceId
                            and leader.ready and loaded then
                            -- The leader is already inside a dungeon instance: join them there
                            -- instead of waiting in the lobby forever.
                            coordination.routeJob = leader.job
                            coordination.routeStatus = "Following leader into the dungeon"
                            if os.clock() - lastJoinAttempt >= 30 or coordination.joinRetryNow then
                                lastJoinAttempt = os.clock()
                                coordination.joinStatus = "Joining leader's dungeon"
                                local okJ, joinErr = followLeader(leader)
                                if not okJ then
                                    coordination.joinStatus = "Join failed: " .. tostring(joinErr)
                                    reportTeleportFailure("Error", joinErr)
                                end
                            end
                        elseif (autoDungeonEnabled or testing) and lobby and coordination.allPresent then
                            local leaderSettingsReady = LocalPlayer.UserId == remoteLeader
                                or (leader and leader.debug and type(leader.debug.allowPublic) == "boolean")
                            local allowPublic = LocalPlayer.UserId == remoteLeader and usePublicEnabled
                                or (LocalPlayer.UserId ~= remoteLeader and leaderSettingsReady and leader.debug.allowPublic == true)
                            coordination.usingPublic = not not allowPublic
                            local data, selected, denied = nil, nil, false
                            if leaderSettingsReady and not allowPublic then
                                if not coordination.privateChecked or os.clock() - coordination.privateChecked > 10 then
                                    coordination.privateData = teamRequest("GET", "/private-servers?place=5712833750")
                                    coordination.privateChecked = os.clock()
                                end
                                data = coordination.privateData
                                if data and data.complete and type(data.servers) == "table" then
                                    local deniedIds = {}
                                    for _, peer in pairs(state.presence or {}) do
                                        if peer.debug and type(peer.debug.deniedServer) == "string" then deniedIds[peer.debug.deniedServer] = true end
                                    end
                                    local now = os.clock()
                                    coordination.deadJobs = coordination.deadJobs or {}
                                    for job, at in pairs(coordination.deadJobs) do
                                        if now - at > 600 then coordination.deadJobs[job] = nil end
                                    end
                                    local deadInstance, deniedServer = nil, nil
                                    for _, server in ipairs(data.servers) do
                                        if deniedIds[server.id] then
                                            deniedServer = deniedServer or server
                                        elseif server.job_id and coordination.deadJobs[server.job_id] then
                                            deadInstance = deadInstance or server
                                        else
                                            selected = server
                                            break
                                        end
                                    end
                                    if not selected and deadInstance then
                                        -- Its instance ended: drop the dead job_id so the branch below
                                        -- relaunches it (testing) instead of retrying the same dead job.
                                        selected = { id = deadInstance.id, name = deadInstance.name, owner_id = deadInstance.owner_id,
                                            team_owned = deadInstance.team_owned, job_id = nil, dead_job = deadInstance.job_id }
                                    elseif not selected and deniedServer then
                                        selected, denied = deniedServer, true
                                    end
                                end
                            end
                            local target, targetPrivate
                            if not leaderSettingsReady then
                                coordination.routeStatus = "Waiting for leader server settings"
                            else
                                if allowPublic then
                                    -- Room check: the leader must not keep the team in (or jump back to) a
                                    -- public server that cannot hold the whole roster. roomNow = free slots in
                                    -- my current server; needRoom = the followers that still have to join me.
                                    local teamCount = 0
                                    for _ in pairs(received) do teamCount = teamCount + 1 end
                                    local roomNow = nil
                                    pcall(function()
                                        local psvc = game:GetService("Players")
                                        local maxP = tonumber(psvc.MaxPlayers)
                                        if maxP and maxP > 0 then roomNow = maxP - #psvc:GetPlayers() end
                                    end)
                                    local needRoom = math.max(0, teamCount - 1)
                                    if LocalPlayer.UserId == remoteLeader and coordination.publicJob == game.JobId
                                        and roomNow ~= nil and roomNow < needRoom then
                                        coordination.publicJob = nil
                                        publicFallbackJob = nil
                                        saveSettings()
                                        coordination.publicListStatus = "Current public server is full; picking another"
                                        coordination.nextPublicCheck = nil
                                    end
                                    if LocalPlayer.UserId == remoteLeader and not coordination.publicJob
                                        and (not coordination.nextPublicCheck or os.clock() >= coordination.nextPublicCheck) then
                                        coordination.nextPublicCheck = os.clock() + 30
                                        -- pairing: servers another team's leader is in or has requested are off limits
                                        local takenJobs = {}
                                        local claimInfo = teamRequest("GET", "/claims?user=" .. tostring(LocalPlayer.UserId))
                                        if type(claimInfo) == "table" and type(claimInfo.taken) == "table" then
                                            for _, takenJob in ipairs(claimInfo.taken) do takenJobs[takenJob] = true end
                                        end
                                        -- Stay in the server the leader is already in unless it is a shared
                                        -- private server: moving the team to another public server can fail
                                        -- (full / gone) and leaves everyone paused there. Followers join the
                                        -- leader's current job.
                                        local currentIsPrivate = false
                                        if game.JobId ~= "" then
                                            local reports = teamRequest("GET", "/private-servers?place=5712833750")
                                            if reports and reports.complete and type(reports.servers) == "table" then
                                                for _, server in ipairs(reports.servers) do
                                                    if server.job_id == game.JobId then currentIsPrivate = true break end
                                                end
                                            end
                                        end
                                        if game.JobId ~= "" and not currentIsPrivate and not takenJobs[game.JobId] and (roomNow == nil or roomNow >= needRoom) then
                                            coordination.publicJob = game.JobId
                                            coordination.publicListStatus = "Using current public server"
                                        else
                                            local requestFn = request or http_request or (syn and syn.request)
                                            local ok, res = pcall(function()
                                                return requestFn({ Url = "https://games.roblox.com/v1/games/5712833750/servers/Public?sortOrder=Asc&limit=100", Method = "GET" })
                                            end)
                                            if ok and type(res) == "table" and (res.StatusCode or res.Status) == 429 then
                                                coordination.publicListStatus = "Public server list rate limited; retrying"
                                            elseif not ok or type(res) ~= "table" or (res.StatusCode or res.Status) ~= 200 then
                                                coordination.publicListStatus = "Public server list unavailable; retrying"
                                            elseif (res.StatusCode or res.Status) == 200 then
                                                coordination.publicListStatus = "No public server with enough room; retrying"
                                                local decoded, response = pcall(function() return HttpService:JSONDecode(res.Body) end)
                                                if decoded and type(response) == "table" then
                                                    local count = 0
                                                    for _ in pairs(received) do count = count + 1 end
                                                    local now = os.clock()
                                                    coordination.failedPublicJobs = coordination.failedPublicJobs or {}
                                                    for job, at in pairs(coordination.failedPublicJobs) do
                                                        if now - at > 600 then coordination.failedPublicJobs[job] = nil end
                                                    end
                                                    -- prefer the lowest-player public server that still
                                                    -- fits the team AND looks alive (fps/ping from the
                                                    -- list): skip dead/crashed instances (fps < 20 or
                                                    -- ping > 400) and prefer servers that have players
                                                    local bestSrv, bestPlaying, bestPing, bestScore = nil, nil, nil, nil
                                                    local fbSrv, fbPlaying = nil, math.huge
                                                    for _, server in ipairs(response.data or {}) do
                                                        if type(server.id) == "string" and type(server.playing) == "number" and type(server.maxPlayers) == "number"
                                                            and server.maxPlayers - server.playing >= count
                                                            and not coordination.failedPublicJobs[server.id] and not takenJobs[server.id] then
                                                            local fps = tonumber(server.fps) or 60
                                                            local ping = tonumber(server.ping) or 0
                                                            local healthy = fps >= 20 and ping <= 400
                                                            if healthy then
                                                                local score = (server.playing > 0 and 0 or 1000000) + server.playing * 10000 + ping
                                                                if not bestScore or score < bestScore then
                                                                    bestScore, bestSrv, bestPlaying, bestPing = score, server.id, server.playing, ping
                                                                end
                                                            end
                                                            if server.playing < fbPlaying then
                                                                fbSrv, fbPlaying = server.id, server.playing
                                                            end
                                                        end
                                                    end
                                                    if not bestSrv then bestSrv, bestPlaying = fbSrv, fbPlaying end
                                                    if bestSrv then
                                                        coordination.publicJob = bestSrv
                                                        coordination.publicListStatus = string.format("Lowest-player public server (playing=%s, team=%d%s)",
                                                            tostring(bestPlaying), count, bestPing and (", ping=" .. tostring(bestPing)) or "")
                                                    end
                                                end
                                            end
                                        end
                                    end
                                    if LocalPlayer.UserId == remoteLeader and coordination.publicJob
                                        and (coordination.claimedJob ~= coordination.publicJob or os.clock() - (coordination.claimedAt or 0) > 40) then
                                        -- claim (and keep refreshing) the chosen server; the coordinator refuses one another team holds
                                        local claim = teamRequest("POST", "/claim", { user_id = tostring(LocalPlayer.UserId), job = coordination.publicJob })
                                        if type(claim) == "table" and claim.ok == true then
                                            coordination.claimedJob, coordination.claimedAt = coordination.publicJob, os.clock()
                                        elseif type(claim) == "table" then
                                            coordination.publicJob, coordination.claimedJob = nil, nil
                                            publicFallbackJob = nil
                                            coordination.nextPublicCheck = os.clock() + 3
                                            coordination.publicListStatus = "Server taken by another team; picking another"
                                        end
                                    end
                                    if LocalPlayer.UserId == remoteLeader then
                                        target = coordination.publicJob
                                    else
                                        target = leader and leader.debug and leader.debug.publicJob
                                    end
                                    if LocalPlayer.UserId == remoteLeader and target and publicFallbackJob ~= target then
                                        publicFallbackJob = target
                                        saveSettings()
                                    end
                                    coordination.routeStatus = target and "Public server selected"
                                        or (LocalPlayer.UserId == remoteLeader and coordination.publicListStatus or "Waiting for leader to select a public server")
                                elseif not data or not data.complete then
                                    coordination.routeStatus = "Waiting for private-server reports from every bot"
                                elseif denied and testing and LocalPlayer.UserId == remoteLeader then
                                    coordination.launchPrivate = selected.id
                                    coordination.routeStatus = "Direct private join failed; trying leader browser"
                                elseif denied then
                                    coordination.routeStatus = "Direct private join rejected; check server access"
                                elseif not selected then
                                    coordination.routeStatus = "No shared private server; Use public is off"
                                elseif selected.job_conflict then
                                    coordination.routeStatus = "Conflicting private instance reports; waiting for sync"
                                elseif not selected.job_id then
                                    if testing and LocalPlayer.UserId == remoteLeader then coordination.launchPrivate = selected.id end
                                    if selected.dead_job then
                                        coordination.routeStatus = (testing and LocalPlayer.UserId == remoteLeader)
                                            and "Private instance ended; asking leader browser to restart it"
                                            or "Private server instance ended; waiting for a new one"
                                    else
                                        coordination.routeStatus = "Waiting for leader browser to start private server"
                                    end
                                else
                                    target, targetPrivate = selected.job_id, selected.id
                                    coordination.publicJob = nil
                                    coordination.routeStatus = "Preferred private server: " .. tostring(selected.name)
                                end
                            end
                            coordination.routeJob = target
                            if target and target ~= game.JobId and heartbeat and loaded then
                                local leaderReady = LocalPlayer.UserId == remoteLeader or (leader and leader.place == game.PlaceId and leader.job == target and leader.ready)
                                if leaderReady and os.clock() - lastJoinAttempt >= 30 then
                                    lastJoinAttempt = os.clock()
                                    coordination.attemptedPrivate = targetPrivate
                                    coordination.attemptedJob = target
                                    coordination.joinStatus = "Joining " .. (targetPrivate and "preferred private server" or "public server")
                                    local ok, joinErr = pcall(function() TeleportService:TeleportToPlaceInstance(game.PlaceId, target, LocalPlayer) end)
                                    if not ok then
                                        coordination.joinStatus = "Join failed: " .. tostring(joinErr)
                                        reportTeleportFailure("Error", joinErr)
                                    end
                                end
                            elseif target == game.JobId then
                                coordination.attemptedPrivate, coordination.attemptedJob = nil, nil
                                coordination.joinStatus = nil
                            end
                        elseif (autoDungeonEnabled or testing) and lobby then
                            coordination.routeJob = nil
                            coordination.routeStatus = "Waiting for all selected accounts to come online"
                        elseif (autoDungeonEnabled or testing) then
                            -- In a dungeon (not in the lobby). If the leader is not in a dungeon,
                            -- leave the dungeon and rejoin the leader instead of staying here.
                            local leaderInDungeon = leader ~= nil and leader.debug ~= nil and leader.debug.inDungeon == true
                            -- grace: the other bots often enter the dungeon a few seconds
                            -- before the leader's heartbeat says inDungeon=true; do not
                            -- bounce back to the lobby for that. Only leave/rejoin when the
                            -- leader has been outside the dungeon continuously for a while.
                            if leader and not leaderInDungeon then
                                coordination.leaderOutSince = coordination.leaderOutSince or os.clock()
                            else
                                coordination.leaderOutSince = nil
                            end
                            local leaderOutLongEnough = coordination.leaderOutSince ~= nil
                                and os.clock() - coordination.leaderOutSince >= (CFG.leaderOutGrace or 15)
                            if LocalPlayer.UserId ~= remoteLeader and leader and not leaderInDungeon and leaderOutLongEnough and loaded and heartbeat then
                                if leader.place ~= game.PlaceId or leader.job ~= game.JobId then
                                    coordination.leaveDungeon = true
                                    coordination.routeStatus = "Leader is not in the dungeon; rejoining leader"
                                    if leader.ready and (os.clock() - lastJoinAttempt >= 30 or coordination.joinRetryNow) then
                                        lastJoinAttempt = os.clock()
                                        coordination.attemptedPrivate = nil
                                        coordination.attemptedJob = leader.job
                                        coordination.joinStatus = "Joining leader after leaving the dungeon"
                                        local ok, joinErr = followLeader(leader)
                                        if not ok then
                                            coordination.joinStatus = "Join failed: " .. tostring(joinErr)
                                            reportTeleportFailure("Error", joinErr)
                                        end
                                    end
                                else
                                    coordination.leaveDungeon = true
                                    coordination.routeStatus = "Leader is outside the dungeon; leaving the dungeon"
                                end
                            elseif LocalPlayer.UserId == remoteLeader and state.all_ready ~= true and loaded and heartbeat then
                                -- Leader is in a dungeon while some teammates are not in this same
                                -- instance (e.g. waiting in the lobby). A dungeon that is already
                                -- running cannot be joined, so after a short grace the leader
                                -- leaves to regroup in the lobby instead of staying alone.
                                coordination.aloneSince = coordination.aloneSince or os.clock()
                                if os.clock() - coordination.aloneSince >= (CFG.leaderOutGrace or 15) then
                                    coordination.leaveDungeon = true
                                    coordination.routeStatus = "Team not in this dungeon; leaving to regroup"
                                else
                                    coordination.leaveDungeon = false
                                end
                            else
                                coordination.aloneSince = nil
                                coordination.leaveDungeon = false
                            end
                        elseif not autoDungeonEnabled and not testing then
                            coordination.routeJob = nil
                            coordination.routeStatus = nil
                        end
                        -- Restart-dungeon request: while pending and not yet back in
                        -- the lobby, force the leave-dungeon goal (entrance pad) or,
                        -- when the dungeon place has no entrance pad, teleport out.
                        if coordination.restartUntil then
                            if os.clock() >= coordination.restartUntil or lobby then
                                coordination.restartUntil = nil
                                if lobby then coordination.leaveDungeon = false end
                            else
                                local rpad = dungeonEntrancePart and dungeonEntrancePart()
                                if rpad then
                                    coordination.leaveDungeon = true
                                    coordination.routeStatus = "Restart: leaving dungeon"
                                else
                                    coordination.leaveDungeon = false
                                    coordination.routeStatus = "Restart: teleporting out"
                                    if not coordination.restartTeleportAt or os.clock() - coordination.restartTeleportAt >= 15 then
                                        coordination.restartTeleportAt = os.clock()
                                        local okR, errR = pcall(function()
                                            TeleportService:Teleport(5712833750, LocalPlayer)
                                        end)
                                        teamLog("restart", "teleport out to lobby: " .. (okR and "requested" or tostring(errR)), 0)
                                    end
                                end
                            end
                        end
                    else
                        coordination.ready = false
                        coordination.status = "Waiting for a roster containing this account"
                    end
                else
                    coordination.ready = false
                    coordination.presence = nil
                    coordination.presenceReceivedAt = nil
                    coordination.status = err or "Waiting for roster"
                end
            end
            task.wait(3)
        end
    end)
end

local function getTeamRank()
    local players = Players:GetPlayers()
    table.sort(players, function(a, b) return a.UserId < b.UserId end)
    for i, p in ipairs(players) do
        if p == LocalPlayer then return i - 1 end
    end
    return 0
end

-- My index: use the manually-configured team index if set, else auto-rank.
local function getMyIndex()
    local idx = team[LocalPlayer.UserId]
    if idx ~= nil then return idx end
    return getTeamRank()
end

local function instanceKey(inst)
    local pos = getPos(inst)
    if pos then
        return inst.Name .. "|" .. tostring(math.floor(pos.X * 4))
            .. "|" .. tostring(math.floor(pos.Z * 4))
    end
    return inst.Name
end

-- Sticky target assignment: keep the current target while it is still a valid
-- candidate. The candidate list changes constantly (enemies die or spawn), and the
-- old index-based pick (myIndex % #list) switched targets every time that happened.
local stickyTargets = {}

local function pickMine(list, keyFn, category, identityFn)
    local current = category and stickyTargets[category] or nil
    if current ~= nil then
        for _, item in ipairs(list) do
            if (identityFn and identityFn(item) or item) == current then return item end
        end
        stickyTargets[category] = nil
    end
    if #list == 0 then return nil end
    table.sort(list, function(a, b) return keyFn(a) < keyFn(b) end)
    local picked = list[(getMyIndex() % #list) + 1]
    if category then
        stickyTargets[category] = identityFn and identityFn(picked) or picked
    end
    return picked
end

local function myEnemy()
    local alive = {}
    for _, e in ipairs(scanEnemies()) do
        if isAlive(e) then alive[#alive + 1] = e end
    end
    if #alive == 0 then return nil end
    if Fast and Fast.focusEnemy then return Fast.focusEnemy(alive) end
    return pickMine(alive, function(e) return e.model.Name end, "enemy", function(e) return e.model end)
end

local lastProximityActivate = 0
local failedPrompts = {}      -- prompt -> true: activated and did not clear, try another first
local promptActivatedAt = {}  -- prompt -> os.clock() when the pending activation should have cleared
local promptAttempts = {}     -- prompt -> activations since it last cleared
local failedPromptAt = {}     -- prompt -> os.clock() when it was marked failed
local knownPrompts = {}       -- prompt -> true from the previous scan

local function clearPromptState(prompt)
    promptActivatedAt[prompt] = nil
    promptAttempts[prompt] = nil
    failedPrompts[prompt] = nil
    failedPromptAt[prompt] = nil
end

local function tryActivateProximity(prompt, now)
    if not prompt or prompt.Enabled ~= true then return false end
    local attempts = promptAttempts[prompt] or 0
    if attempts >= CFG.proximityMaxAttempts then return false end
    if now - lastProximityActivate < CFG.proximityActivateCooldown then return false end
    lastProximityActivate = now
    promptActivatedAt[prompt] = now + math.max(0, tonumber(prompt.HoldDuration) or 0)
    promptAttempts[prompt] = attempts + 1
    activateProximityAsync(prompt)
    return true
end

local function myProximity()
    local candidates = {}
    local blocked = {}
    for _, p in ipairs(scanProximities()) do
        if failedPrompts[p] then
            blocked[#blocked + 1] = p
        else
            candidates[#candidates + 1] = p
        end
    end
    if #candidates == 0 and #blocked > 0 then
        -- Only prompts that already failed are left: nothing else can unlock
        -- them, so give the oldest failure another set of tries after a pause.
        local now = os.clock()
        for _, p in ipairs(blocked) do
            if now - (failedPromptAt[p] or 0) >= CFG.proximityRetryDelay then
                clearPromptState(p)
                candidates[#candidates + 1] = p
            end
        end
    end
    return pickMine(candidates, instanceKey, "proximity")
end

-- A prompt that was activated CFG.proximityMaxAttempts times and still has not
-- cleared is probably waiting on another prompt: skip it and try another one
-- first. A change in the prompt set (one cleared or a new one appeared) resets
-- the failures so the blocked prompt is retried after its prerequisite.
local function updatePromptFailures()
    local enabled = {}
    for _, p in ipairs(scanProximities()) do
        enabled[p] = true
    end

    local changed = false
    for p in pairs(knownPrompts) do
        if not enabled[p] then changed = true end
    end
    for p in pairs(enabled) do
        if not knownPrompts[p] then changed = true end
    end
    if changed then
        for p in pairs(knownPrompts) do
            if not enabled[p] then clearPromptState(p) end
        end
        for p in pairs(failedPrompts) do
            if enabled[p] then clearPromptState(p) end
        end
    end

    for prompt, t in pairs(promptActivatedAt) do
        if not enabled[prompt] then
            clearPromptState(prompt)
        elseif os.clock() - t >= CFG.proximityFailTimeout then
            promptActivatedAt[prompt] = nil
            if (promptAttempts[prompt] or 0) >= CFG.proximityMaxAttempts then
                failedPrompts[prompt] = true
                failedPromptAt[prompt] = os.clock()
            end
        end
    end
    knownPrompts = enabled
end

local function myPickup(needleLower)
    local pickups = scanPickups()
    if not pickups then return nil end
    local matches = {}
    for _, p in ipairs(pickups) do
        if p.Name:lower():find(needleLower, 1, true) then
            matches[#matches + 1] = p
        end
    end
    return pickMine(matches, instanceKey, "pickup:" .. needleLower)
end

local function getPlayerPos(player)
    local char = player.Character
    local root = char and char:FindFirstChild("HumanoidRootPart")
    return root and root.Position or nil
end

-- Nearest "non-set" (human) player, sharded so two bots split different targets.
local function getFollowTarget()
    local candidates = {}
    for _, p in ipairs(Players:GetPlayers()) do
        if p ~= LocalPlayer and team[p.UserId] == nil then
            candidates[#candidates + 1] = p
        end
    end
    if #candidates == 0 then return nil end
    return pickMine(candidates, function(p) return tostring(p.UserId) end, "follow")
end

-- ===== TEAM CONFIG UI =====

local function buildTeamUI()
    local CoreGui = game:GetService("CoreGui")
    local old = CoreGui:FindFirstChild("wipTeamUI")
    if old then old:Destroy() end

    local gui = Instance.new("ScreenGui")
    gui.Name = "wipTeamUI"
    gui.ResetOnSpawn = false
    gui.Parent = CoreGui

    local frame = Instance.new("Frame")
    frame.Size = UDim2.new(0, 310, 0, 560)
    frame.Position = UDim2.new(0, 8, 0.5, -150)
    frame.BackgroundColor3 = Color3.fromRGB(25, 25, 25)
    frame.BackgroundTransparency = 0.15
    frame.BorderSizePixel = 0
    frame.Active = true
    frame.Draggable = true
    frame.Parent = gui
    applyScreenScale(frame)

    local title = Instance.new("TextLabel")
    title.Size = UDim2.new(1, 0, 0, 24)
    title.BackgroundTransparency = 1
    title.Text = "Team: select indices and leader"
    title.TextColor3 = Color3.fromRGB(255, 255, 255)
    title.TextScaled = true
    title.Font = Enum.Font.SourceSansBold
    title.Parent = frame

    local scroll = Instance.new("ScrollingFrame")
    scroll.Size = UDim2.new(1, 0, 0, 170)
    scroll.Position = UDim2.new(0, 0, 0, 28)
    scroll.BackgroundTransparency = 1
    scroll.BorderSizePixel = 0
    scroll.ScrollBarThickness = 5
    scroll.CanvasSize = UDim2.new(0, 0, 0, 0)
    scroll.Parent = frame

    local list = Instance.new("UIListLayout")
    list.SortOrder = Enum.SortOrder.Name
    list.Padding = UDim.new(0, 4)
    list.Parent = scroll

    local function refresh()
        for _, c in ipairs(scroll:GetChildren()) do
            if c:IsA("Frame") then c:Destroy() end
        end

        local players = Players:GetPlayers()
        table.sort(players, function(a, b) return a.UserId < b.UserId end)

        for _, p in ipairs(players) do
            local btn = Instance.new("TextButton")
            btn.Size = UDim2.new(0.72, -8, 0, 30)
            btn.BackgroundColor3 = Color3.fromRGB(50, 50, 50)
            btn.BorderSizePixel = 0
            btn.AutoButtonColor = true
            btn.Font = Enum.Font.SourceSans
            btn.TextScaled = true
            btn.TextColor3 = Color3.fromRGB(255, 255, 255)
            local row = Instance.new("Frame")
            row.Name = p.Name
            row.Size = UDim2.new(1, -10, 0, 30)
            row.BackgroundTransparency = 1
            row.Parent = scroll
            btn.Parent = row

            local leadButton = Instance.new("TextButton")
            leadButton.Size = UDim2.new(0.28, 0, 1, 0)
            leadButton.Position = UDim2.new(0.72, 0, 0, 0)
            leadButton.TextColor3 = Color3.new(1, 1, 1)
            leadButton.TextScaled = true
            leadButton.Parent = row

            local function updateText()
                local idx = team[p.UserId]
                btn.Text = p.Name .. "  " .. (idx ~= nil and ("[" .. idx .. "]") or "off")
                btn.BackgroundColor3 = (idx ~= nil) and Color3.fromRGB(0, 120, 200) or Color3.fromRGB(50, 50, 50)
                leadButton.Text = teamLeader == p.UserId and "LEAD" or "Lead"
                leadButton.BackgroundColor3 = teamLeader == p.UserId and Color3.fromRGB(0, 120, 80) or Color3.fromRGB(50, 50, 50)
            end
            updateText()

            btn.MouseButton1Click:Connect(function()
                coordination.editing = true
                local cur = team[p.UserId]
                if cur == nil then
                    team[p.UserId] = 0
                elseif cur < 9 then
                    team[p.UserId] = cur + 1
                else
                    team[p.UserId] = nil
                end
                updateText()
            end)
            leadButton.MouseButton1Click:Connect(function()
                coordination.editing = true
                teamLeader = p.UserId
                updateText()
            end)
        end

        scroll.CanvasSize = UDim2.new(0, 0, 0, #players * 34 + 8)
    end

    local function field(y, placeholder, value)
        local box = Instance.new("TextBox")
        box.Size = UDim2.new(1, -10, 0, 26)
        box.Position = UDim2.new(0, 5, 0, y)
        box.BackgroundColor3 = Color3.fromRGB(45, 45, 45)
        box.TextColor3 = Color3.new(1, 1, 1)
        box.PlaceholderText = placeholder
        box.ClearTextOnFocus = false
        box.Text = value
        box.TextSize = 16
        box.Parent = frame
        return box
    end
    local address = field(202, "Coordinator URL, e.g. http://192.168.1.2:8765", coordination.url)
    local key = field(232, "Shared key (visible while entering)", coordination.token)
    local function action(y, text, callback)
        local btn = Instance.new("TextButton")
        btn.Size = UDim2.new(1, -10, 0, 28)
        btn.Position = UDim2.new(0, 5, 0, y)
        btn.Text = text
        btn.TextColor3 = Color3.new(1, 1, 1)
        btn.BackgroundColor3 = Color3.fromRGB(0, 100, 150)
        btn.Parent = frame
        btn.MouseButton1Click:Connect(callback)
        return btn
    end
    action(263, "Save connection", function()
        coordination.url = address.Text:gsub("%s+", "")
        coordination.token = key.Text
        if type(writefile) == "function" then
            local ok = pcall(writefile, coordinationFile, HttpService:JSONEncode({url = coordination.url, token = coordination.token}))
            coordination.status = ok and "Connection saved" or "Could not save connection"
        else
            coordination.status = "No writefile: connection will not persist"
        end
    end)
    action(295, "Publish roster [O]", requestRosterPublish)
    action(397, "Show shared private servers", function() task.spawn(showPrivateServers) end)
    joinRosterButton = action(429, "Add this account [N]", requestRosterJoin)
    local info = Instance.new("TextLabel")
    info.Size = UDim2.new(1, -10, 0, 155)
    info.Position = UDim2.new(0, 5, 0, 328)
    info.BackgroundTransparency = 1
    info.TextColor3 = Color3.new(1, 1, 1)
    info.TextWrapped = true
    info.TextSize = 15
    info.Parent = frame

    refresh()

    spawn(function()
        local lastRefresh = os.clock()
        while gui.Parent do
            info.Text = "WIP v" .. WIP_VERSION .. (coordination.revision and (" rev " .. coordination.revision) or "")
                .. "\nTeam: " .. coordination.status .. (coordination.editing and " (unsaved roster)" or "")
                .. (coordination.publishStatus and ("\n" .. coordination.publishStatus) or "")
                .. (coordination.routeStatus and ("\n" .. coordination.routeStatus) or "")
                .. (coordination.joinStatus and ("\n" .. coordination.joinStatus) or "")
                .. (coordination.dungeonStatus and ("\n" .. coordination.dungeonStatus) or "")
                .. (coordination.phase and ("\nGoal: " .. coordination.phase) or "")
                .. (coordination.updaterStatus and ("\nUpdater: " .. coordination.updaterStatus) or "")
            wait(0.5)
            if os.clock() - lastRefresh >= 3 then
                refresh()
                lastRefresh = os.clock()
            end
        end
    end)
end

-- ===== ATTACK ZONES =====

local activeZones = {}

local function isZonePart(inst)
    return inst:IsA("BasePart") and inst.Transparency < 0.99
end

local function initZoneWatch()
    local bossFX = Workspace:FindFirstChild(CFG.bossFxFolder)
    if not bossFX then return end

    track(bossFX.DescendantAdded:Connect(function(inst)
        if isZonePart(inst) then activeZones[inst] = true end
    end))
    track(bossFX.DescendantRemoving:Connect(function(inst)
        activeZones[inst] = nil
    end))

    for _, d in ipairs(bossFX:GetDescendants()) do
        if isZonePart(d) then activeZones[d] = true end
    end
end

-- ===== STEERING =====

local function nearestAliveDino(pos)
    local best, bestDist = nil, math.huge
    for _, e in ipairs(scanEnemies()) do
        if isAlive(e) then
            local ep = getEnemyPos(e)
            if ep then
                local d = (ep - pos).Magnitude
                if d < bestDist then
                    bestDist = d
                    best = e
                end
            end
        end
    end
    return best
end

-- Returns (dirUnit, inDanger). dirUnit is a horizontal Vector3, or nil.
local function computeBestDirection(pos)
    local toward = Vector3.zero
    local target = myEnemy()
    if target then
        local tp = getEnemyPos(target)
        if tp then
            toward = tp - pos
            toward = Vector3.new(toward.X, 0, toward.Z)
            if toward.Magnitude > 0.01 then toward = toward.Unit end
        end
    end

    local avoid = Vector3.zero
    local inDanger = false

    for zone in pairs(activeZones) do
        if zone and zone.Parent then
            if zone:IsA("Part") and zone.Shape == Enum.PartType.Block then
                -- lane telegraph: avoid sideways (local X), not as a huge circle
                local okP, lp = pcall(function() return zone.CFrame:PointToObjectSpace(pos) end)
                if okP and lp then
                    local hx = zone.Size.X / 2 + CFG.dangerMargin
                    local hz = zone.Size.Z / 2 + CFG.dangerMargin
                    local rx, rz = hx - math.abs(lp.X), hz - math.abs(lp.Z)
                    if rx > 0 and rz > 0 then
                        inDanger = true
                        local right = zone.CFrame.RightVector
                        local sign = lp.X >= 0 and 1 or -1
                        local weight = math.clamp(math.min(rx, rz) / math.max(hx, hz, 6), 0, 1)
                        avoid = avoid + Vector3.new(right.X * sign, 0, right.Z * sign) * weight
                    end
                end
            else
                local away = pos - zone.Position
                away = Vector3.new(away.X, 0, away.Z)
                local dist = away.Magnitude
                local radius = math.max(zone.Size.X, zone.Size.Z) / 2
                local reach = radius + CFG.dangerMargin

                if dist < reach then
                    inDanger = true
                    local weight = 1 - (dist / reach)
                    if dist > 0.01 then
                        avoid = avoid + away.Unit * weight
                    else
                        avoid = avoid + Vector3.new(1, 0, 0) * weight
                    end
                end
            end
        else
            activeZones[zone] = nil
        end
    end

    local dir = toward * CFG.towardWeight + avoid * CFG.avoidWeight
    if dir.Magnitude < 0.01 then dir = toward end
    if dir.Magnitude < 0.01 then return nil, inDanger end
    return dir.Unit, inDanger
end

-- ===== MAP DETECTION =====

local mapCenters = nil
local nextMapScan = 0

local function computeMapCenters()
    local dm = Workspace:FindFirstChild("DungeonMap")
    if not dm then return {} end

    local centers = {}
    for _, map in ipairs(dm:GetChildren()) do
        local minX, minY, minZ = math.huge, math.huge, math.huge
        local maxX, maxY, maxZ = -math.huge, -math.huge, -math.huge
        local found = false

        for _, d in ipairs(map:GetDescendants()) do
            if d:IsA("BasePart") then
                found = true
                local p = d.Position
                if p.X < minX then minX = p.X end
                if p.Y < minY then minY = p.Y end
                if p.Z < minZ then minZ = p.Z end
                if p.X > maxX then maxX = p.X end
                if p.Y > maxY then maxY = p.Y end
                if p.Z > maxZ then maxZ = p.Z end
            end
        end

        if found then
            centers[map.Name] = Vector3.new(
                (minX + maxX) / 2, (minY + maxY) / 2, (minZ + maxZ) / 2
            )
        end
    end
    return centers
end

-- Current map name (e.g. "City"), matched against the active dungeon center.
local function getCurrentMap()
    if not mapCenters or (not next(mapCenters) and os.clock() >= nextMapScan) then
        mapCenters = computeMapCenters()
        nextMapScan = os.clock() + 5
    end

    local ref = Workspace:GetAttribute("DungeonCentre")
    if type(ref) ~= "userdata" then
        local char = LocalPlayer.Character
        local root = char and char:FindFirstChild("HumanoidRootPart") or nil
        ref = root and root.Position or nil
    end
    if not ref then return nil end

    local best, bestDist = nil, math.huge
    for name, c in pairs(mapCenters) do
        local d = (c - ref).Magnitude
        if d < bestDist then
            bestDist = d
            best = name
        end
    end
    return best
end
Fast.getMap = getCurrentMap

-- ===== DODGE (avoid attack telegraphs) =====
-- BossClient builds every telegraph in BossFXLocal and the parts are the whole
-- truth (see game-scripts/BossClient.lua, no server probing needed):
--   * circleWarning(pos, r, dur, m): flat Cylinder Size = (0.2, 2r, 2r) at
--     ground + 0.12 — a static red disc (Transparency 0.7) plus an orange disc
--     (0.45) tweened from 0.2 to 2r over dur. When m (a character model) is
--     given, both discs follow its HumanoidRootPart every RenderStepped: a
--     homing circle on that player.
--   * lineWarning(pos, dir, length, width, dur): Block Size = (width, 0.2, length)
--     at lookAt(pos, pos + dir) * CFrame.new(0, 0.12, -length/2) — a lane from
--     pos to pos + dir * length with half-width width / 2, again a static red
--     part plus an orange one growing over dur.
-- Both are destroyed with task.delay(dur) at the moment the hit lands, so a
-- hazard only needs a short ghost after it disappears (dodgeCooldownSeconds
-- covers latency).
-- Tracked with instance events (DescendantAdded/Removed + Transparency/Position/
-- Size/Shape changes) instead of rescanning the folder every frame.

local circleActive = {}    -- part -> { pos, radius, maxRadius, homing }
local circleGhosts = {}    -- list of { pos, radius, goneAt }

-- Telegraph discs are flat Cylinder parts: Size = (thickness, diameter, diameter),
-- rotated 90 degrees about Z so the cylinder's X axis is vertical. The circular
-- radius is therefore Y/Z, not X. Ball parts use their full size.
local function circleRadius(part)
    local s = part.Size
    if part.Shape == Enum.PartType.Cylinder then
        return math.max(s.Y, s.Z) / 2
    end
    return math.max(s.X, s.Y, s.Z) / 2
end

-- Lane rectangles: Size = (width, 0.2, length) with the long axis along local Z.
-- Everything below lives on one table so the main chunk stays inside Luau's 200
-- top-level local register limit (a raw paste compiles the whole file as one
-- chunk: "Out of local registers ... exceeded limit 200" otherwise).
local Dodge = {
    rectActive = {},   -- part -> { cframe, halfX, halfZ, maxX, maxZ }
    rectGhosts = {},   -- list of { cframe, halfX, halfZ, goneAt }
    conns = {},        -- part -> list of connections
    folder = nil,
    folderConns = {},
    blockShape = (Enum.PartType.Block or "Block"),
    watch = {},        -- dodge responsiveness probe state (set in step)
}

function Dodge.isCircle(part)
    if not part:IsA("Part") then return false end
    return part.Shape == Enum.PartType.Cylinder or part.Shape == Enum.PartType.Ball
end

function Dodge.isRect(part)
    if not part:IsA("Part") then return false end
    return part.Shape == Dodge.blockShape
end

-- Lane rectangles: Size = (width, 0.2, length) with the long axis along local Z.
function Dodge.extents(part)
    local s = part.Size
    return s.X / 2, s.Z / 2
end

-- A homing circle (circleWarning's 4th argument) is moved onto a character's
-- root every frame. If its centre keeps sitting on my root while the centre is
-- moving, running away cannot lose it: the disc stays on me until it hits, so it
-- must not drive the dodge logic (and is not left behind as a ghost).
function Dodge.noteCentre(info, newPos)
    local last = info.pos
    info.pos = newPos
    if info.homing or not last then return end
    local char = LocalPlayer and LocalPlayer.Character
    local root = char and char:FindFirstChild("HumanoidRootPart")
    local rootPos = root and root.Position
    if not rootPos then return end
    local reach = CFG.homingRadius or 2
    local dx, dz = newPos.X - rootPos.X, newPos.Z - rootPos.Z
    if dx * dx + dz * dz > reach * reach then return end
    local mx, mz = newPos.X - last.X, newPos.Z - last.Z
    local move = CFG.homingMove or 0.6
    if mx * mx + mz * mz > move * move then
        info.homing = true
        teamLog("dodge", string.format("homing circle on me r=%.1f", info.maxRadius or info.radius), 2)
    end
end

function Dodge.pushGhost(info)
    if not info or info.homing then return end
    -- use the largest radius this telegraph reached (animated discs shrink)
    circleGhosts[#circleGhosts + 1] = { pos = info.pos, radius = info.maxRadius or info.radius, goneAt = os.clock() }
end

function Dodge.pushRectGhost(info)
    if not info then return end
    Dodge.rectGhosts[#Dodge.rectGhosts + 1] = {
        cframe = info.cframe,
        halfX = info.maxX or info.halfX,
        halfZ = info.maxZ or info.halfZ,
        goneAt = os.clock(),
    }
end

function Dodge.untrack(part, becomesGhost)
    local info = circleActive[part]
    if info then
        if becomesGhost then Dodge.pushGhost(info) end
        circleActive[part] = nil
    end
    local rectInfo = Dodge.rectActive[part]
    if rectInfo then
        if becomesGhost then Dodge.pushRectGhost(rectInfo) end
        Dodge.rectActive[part] = nil
    end
    local conns = Dodge.conns[part]
    if conns then
        for _, c in ipairs(conns) do c:Disconnect() end
        Dodge.conns[part] = nil
    end
end

function Dodge.updateRect(part)
    local visible = part.Transparency < 0.99
    local info = Dodge.rectActive[part]
    if visible then
        local hx, hz = Dodge.extents(part)
        if info then
            info.cframe = part.CFrame
            info.halfX, info.halfZ = hx, hz
            if hx > info.maxX then info.maxX = hx end
            if hz > info.maxZ then info.maxZ = hz end
        else
            Dodge.rectActive[part] = { cframe = part.CFrame, halfX = hx, halfZ = hz, maxX = hx, maxZ = hz, born = os.clock() }
        end
    elseif info then
        Dodge.pushRectGhost(info)
        Dodge.rectActive[part] = nil
    end
end

function Dodge.updateCircle(part)
    if Dodge.isRect(part) then
        if circleActive[part] then Dodge.untrack(part, true) end
        Dodge.updateRect(part)
        return
    end
    if not Dodge.isCircle(part) then
        Dodge.untrack(part, true)
        return
    end
    local visible = part.Transparency < 0.99
    local info = circleActive[part]
    if visible then
        local r = circleRadius(part)
        if info then
            Dodge.noteCentre(info, part.Position)
            info.radius = r
            if r > (info.maxRadius or 0) then info.maxRadius = r end
        else
            circleActive[part] = { pos = part.Position, radius = r, maxRadius = r, born = os.clock() }
        end
    elseif info then
        -- Hidden again: the telegraph ended and the hit lands now. Keep the area
        -- as a ghost for the short latency tail, but keep watching the part in
        -- case it is shown again.
        Dodge.pushGhost(info)
        circleActive[part] = nil
    end
end

function Dodge.track(part)
    Dodge.updateCircle(part)
    if Dodge.conns[part] or not part:IsA("Part") then return end
    local conns = {}
    conns[#conns + 1] = track(part:GetPropertyChangedSignal("Transparency"):Connect(function() Dodge.updateCircle(part) end))
    conns[#conns + 1] = track(part:GetPropertyChangedSignal("Position"):Connect(function()
        local info = circleActive[part]
        if info then
            Dodge.noteCentre(info, part.Position)
        elseif Dodge.rectActive[part] then
            Dodge.updateRect(part)
        end
    end))
    conns[#conns + 1] = track(part:GetPropertyChangedSignal("Size"):Connect(function()
        local info = circleActive[part]
        if info then
            info.radius = circleRadius(part)
            if info.radius > (info.maxRadius or 0) then info.maxRadius = info.radius end
        elseif Dodge.rectActive[part] then
            Dodge.updateRect(part)
        end
    end))
    conns[#conns + 1] = track(part:GetPropertyChangedSignal("Shape"):Connect(function() Dodge.updateCircle(part) end))
    conns[#conns + 1] = track(part.Destroying:Connect(function() Dodge.untrack(part, true) end))
    Dodge.conns[part] = conns
end

function Dodge.bind(folder)
    if Dodge.folder == folder then return end
    for part in pairs(Dodge.conns) do Dodge.untrack(part, true) end
    for _, c in ipairs(Dodge.folderConns) do c:Disconnect() end
    Dodge.folderConns = {}
    Dodge.folder = folder
    if not folder then return end
    for _, d in ipairs(folder:GetDescendants()) do
        if d:IsA("Part") then Dodge.track(d) end
    end
    Dodge.folderConns[#Dodge.folderConns + 1] = track(folder.DescendantAdded:Connect(function(inst)
        if inst:IsA("Part") then Dodge.track(inst) end
    end))
    Dodge.folderConns[#Dodge.folderConns + 1] = track(folder.DescendantRemoving:Connect(function(inst)
        if circleActive[inst] or Dodge.conns[inst] then Dodge.untrack(inst, true) end
    end))
    Dodge.folderConns[#Dodge.folderConns + 1] = track(folder.Destroying:Connect(function()
        if Dodge.folder == folder then Dodge.bind(nil) end
    end))
end

Dodge.bind(Workspace:FindFirstChild("BossFXLocal"))
track(Workspace.ChildAdded:Connect(function(inst)
    if inst.Name == "BossFXLocal" then Dodge.bind(inst) end
end))

local function getDodgeGoal(pos)
    -- prune expired ghosts
    local now = os.clock()
    local kept = {}
    for _, g in ipairs(circleGhosts) do
        if now - g.goneAt < CFG.dodgeCooldownSeconds then
            kept[#kept + 1] = g
        end
    end
    circleGhosts = kept
    local keptRects = {}
    for _, g in ipairs(Dodge.rectGhosts) do
        if now - g.goneAt < CFG.dodgeCooldownSeconds then
            keptRects[#keptRects + 1] = g
        end
    end
    Dodge.rectGhosts = keptRects

    local best = nil
    local bestDepth = -math.huge

    local function considerCircle(center, radius, homing, born)
        if homing then return end -- the disc is glued to me; running outward cannot help
        local dx, dz = pos.X - center.X, pos.Z - center.Z
        local d = math.sqrt(dx * dx + dz * dz)
        local safeR = radius + CFG.dodgeMargin
        -- deepest inside wins, so a big outer disc beats a small concentric one
        local depth = safeR - d
        if depth > 0 and depth > bestDepth then
            bestDepth = depth
            best = { center = center, safeR = safeR, born = born }
        end
    end

    -- Oriented lane rectangle: point-in-rectangle on the ground plane. lx / lz are
    -- the position in the lane's own frame; the expanded rectangle is
    -- |lx| < halfX + margin, |lz| < halfZ + margin. Escape through the nearer
    -- side — lanes are long and narrow, so that is almost always a sideways step.
    local function considerRect(cf, halfX, halfZ, born)
        local ok, localPos = pcall(function() return cf:PointToObjectSpace(pos) end)
        if not ok or not localPos then return end
        local lx, lz = localPos.X, localPos.Z
        local ex, ez = halfX + CFG.dodgeMargin, halfZ + CFG.dodgeMargin
        local rx, rz = ex - math.abs(lx), ez - math.abs(lz)
        local depth = math.min(rx, rz)
        if rx > 0 and rz > 0 and depth > bestDepth then
            bestDepth = depth
            best = {
                rect = true, cframe = cf, depth = depth, born = born,
                exitX = rx <= rz,
                signX = (lx >= 0) and 1 or -1,
                signZ = (lz >= 0) and 1 or -1,
            }
        end
    end

    for _, info in pairs(circleActive) do
        considerCircle(info.pos, info.radius, info.homing, info.born)
    end
    for _, g in ipairs(circleGhosts) do
        considerCircle(g.pos, g.radius)
    end
    for _, info in pairs(Dodge.rectActive) do
        considerRect(info.cframe, info.halfX, info.halfZ, info.born)
    end
    for _, g in ipairs(Dodge.rectGhosts) do
        considerRect(g.cframe, g.halfX, g.halfZ)
    end

    if not best then return nil end

    if best.rect then
        local dir
        if best.exitX then
            dir = best.cframe.RightVector * best.signX
        else
            dir = best.cframe.LookVector * best.signZ
        end
        dir = Vector3.new(dir.X, 0, dir.Z)
        if dir.Magnitude < 0.01 then dir = Vector3.new(1, 0, 0) end
        dir = dir.Unit
        local step = best.depth + 0.5
        teamLog("dodge", string.format("pos=(%.1f,%.1f) lane exit=(%.2f,%.2f) depth=%.1f age=%.2f", pos.X, pos.Z, dir.X, dir.Z, best.depth, now - (best.born or now)), 1)
        return {
            kind = "dodge",
            fixed = true,
            pos = Vector3.new(pos.X + dir.X * step, pos.Y, pos.Z + dir.Z * step),
        }
    end

    local away = Vector3.new(pos.X - best.center.X, 0, pos.Z - best.center.Z)
    if away.Magnitude < 0.01 then away = Vector3.new(1, 0, 0) end
    away = away.Unit
    teamLog("dodge", string.format("pos=(%.1f,%.1f) center=(%.1f,%.1f) safeR=%.1f age=%.2f", pos.X, pos.Z, best.center.X, best.center.Z, best.safeR, now - (best.born or now)), 1)
    return {
        kind = "dodge",
        fixed = true,
        pos = Vector3.new(best.center.X + away.X * best.safeR, pos.Y, best.center.Z + away.Z * best.safeR),
    }
end

local function pathCrossesCircle(from, target)
    local ax, az = from.X, from.Z
    local dx, dz = target.X - ax, target.Z - az
    local lengthSquared = dx * dx + dz * dz
    local function crosses(info)
        local cx, cz = info.pos.X - ax, info.pos.Z - az
        local t = lengthSquared > 0 and math.clamp((cx * dx + cz * dz) / lengthSquared, 0, 1) or 0
        local x, z = cx - t * dx, cz - t * dz
        local radius = info.radius + CFG.dodgeMargin
        return x * x + z * z < radius * radius
    end
    -- Segment vs lane rectangle: bring both endpoints into the lane's frame and
    -- clip the segment against the rectangle expanded by dodgeMargin
    -- (Liang-Barsky). Works for any lane rotation.
    local function crossesRect(cf, halfX, halfZ)
        local ok, l1, l2 = pcall(function()
            return cf:PointToObjectSpace(from), cf:PointToObjectSpace(target)
        end)
        if not ok or not l1 or not l2 then return false end
        local ex, ez = halfX + CFG.dodgeMargin, halfZ + CFG.dodgeMargin
        local px, pz = l2.X - l1.X, l2.Z - l1.Z
        local t0, t1 = 0, 1
        local function clip(p, q)
            if math.abs(p) < 1e-9 then return q >= 0 end
            local r = q / p
            if p < 0 then
                if r > t1 then return false end
                if r > t0 then t0 = r end
            else
                if r < t0 then return false end
                if r < t1 then t1 = r end
            end
            return true
        end
        return clip(-px, l1.X + ex) and clip(px, ex - l1.X)
            and clip(-pz, l1.Z + ez) and clip(pz, ez - l1.Z)
    end
    for _, info in pairs(circleActive) do
        if not info.homing and crosses(info) then return true end
    end
    for _, info in ipairs(circleGhosts) do if crosses(info) then return true end end
    for _, info in pairs(Dodge.rectActive) do
        if crossesRect(info.cframe, info.halfX, info.halfZ) then return true end
    end
    for _, g in ipairs(Dodge.rectGhosts) do
        if crossesRect(g.cframe, g.halfX, g.halfZ) then return true end
    end
    return false
end

-- My assigned enemy, preferring one whose straight path from pos does not cross
-- a dangerous circle. When the current target is behind a circle the bot switches
-- to an enemy outside the area instead of waiting for the circle to clear.
local function myEnemyFrom(pos)
    local clear, blocked = {}, {}
    for _, e in ipairs(scanEnemies()) do
        if isAlive(e) then
            local ep = pos and getEnemyPos(e)
            if ep and pathCrossesCircle(pos, ep) then
                blocked[#blocked + 1] = e
            else
                clear[#clear + 1] = e
            end
        end
    end
    -- focus fire: every client sees the same enemy list and HP, so the shared
    -- lowest-HP-first order makes the bots hit the same target (see Fast.focusEnemy)
    local function pickFrom(list)
        if Fast and Fast.focusEnemy then return Fast.focusEnemy(list, pos) end
        return pickMine(list, function(e) return e.model.Name end, "enemy", function(e) return e.model end)
    end
    if #clear > 0 then return pickFrom(clear) end
    return pickFrom(blocked)
end
-- END ENEMY SAFE TARGET

-- Steering step around the circle that blocks the straight path from pos to
-- target: walk along the circle's tangent in the shorter angular direction
-- toward the target side, with a small outward component so the straight step
-- never cuts back inside the safe ring (a chord to a point further around the
-- ring dips inside radius + dodgeMargin and would re-trigger the radial dodge).
-- Returns nil when the path is clear.
local function getFleeGoal(pos, target)
    -- lane (Block) blocker: route around the expanded lane rectangle instead of
    -- stopping (dodge_wait): step out sideways if inside its lateral band, then
    -- walk to the corner on the target's end of the lane and on to the target.
    if Dodge and type(Dodge.rectActive) == "table" then
        local bestRect, bestRectDist
        local function considerRect(cf, halfX, halfZ)
            local ok1, a = pcall(function() return cf:PointToObjectSpace(pos) end)
            local ok2, b = pcall(function() return cf:PointToObjectSpace(target) end)
            if not (ok1 and ok2 and a and b) then return end
            local ex, ez = halfX + CFG.dodgeMargin, halfZ + CFG.dodgeMargin
            local px, pz = b.X - a.X, b.Z - a.Z
            local t0, t1 = 0, 1
            local function clip(p, q)
                if math.abs(p) < 1e-9 then return q >= 0 end
                local r = q / p
                if p < 0 then
                    if r > t1 then return false end
                    if r > t0 then t0 = r end
                else
                    if r < t0 then return false end
                    if r < t1 then t1 = r end
                end
                return true
            end
            local hit = clip(-px, a.X + ex) and clip(px, ex - a.X) and clip(-pz, a.Z + ez) and clip(pz, ez - a.Z)
            if not hit then return end
            local d = math.abs(a.X) + math.abs(a.Z)
            if not bestRectDist or d < bestRectDist then
                bestRectDist = d
                bestRect = { cf = cf, ex = ex, ez = ez, a = a, b = b }
            end
        end
        for _, info in pairs(Dodge.rectActive) do considerRect(info.cframe, info.halfX, info.halfZ) end
        for _, g in ipairs(Dodge.rectGhosts) do considerRect(g.cframe, g.halfX, g.halfZ) end
        if bestRect then
            local a, b = bestRect.a, bestRect.b
            local ex, ez = bestRect.ex, bestRect.ez
            local sideX = a.X >= 0 and 1 or -1
            if math.abs(a.X) < 1.0 then sideX = b.X >= 0 and 1 or -1 end
            local sideZ = b.Z >= 0 and 1 or -1
            local wx, wz
            if math.abs(a.X) < ex then
                wx = sideX * (ex + 0.5)
                wz = a.Z
            else
                wx = sideX * (ex + 0.5)
                wz = sideZ * (ez + 0.5)
            end
            local okW, world = pcall(function() return bestRect.cf:PointToWorldSpace(Vector3.new(wx, 0, wz)) end)
            if okW and world then
                local ddx, ddz = world.X - pos.X, world.Z - pos.Z
                if ddx * ddx + ddz * ddz > 1 then
                    teamLog("lane-detour", string.format("pos=(%.1f,%.1f) wp=(%.1f,%.1f) out=%s", pos.X, pos.Z, world.X, world.Z, tostring(math.abs(a.X) >= ex)), 1)
                    return { kind = "dodge", pos = Vector3.new(world.X, pos.Y, world.Z) }
                end
            end
        end
    end
    local ax, az = pos.X, pos.Z
    local dx, dz = target.X - ax, target.Z - az
    local lengthSquared = dx * dx + dz * dz
    local best, bestDist = nil, math.huge
    local function consider(info)
        local cx, cz = info.pos.X - ax, info.pos.Z - az
        local t = lengthSquared > 0 and math.clamp((cx * dx + cz * dz) / lengthSquared, 0, 1) or 0
        local x, z = cx - t * dx, cz - t * dz
        local radius = (info.maxRadius or info.radius) + CFG.dodgeMargin
        local d2 = x * x + z * z
        if d2 < radius * radius and d2 < bestDist then
            bestDist = d2
            best = info
        end
    end
    for _, info in pairs(circleActive) do
        if not info.homing then consider(info) end
    end
    for _, g in ipairs(circleGhosts) do consider(g) end
    if not best then return nil end

    local cx, cz = best.pos.X, best.pos.Z
    local safeR = (best.maxRadius or best.radius) + CFG.dodgeMargin
    local rx, rz = pos.X - cx, pos.Z - cz
    local r = math.sqrt(rx * rx + rz * rz)
    if r < 0.01 then rx, rz, r = 1, 0, 1 end
    local ux, uz = rx / r, rz / r
    local fromAngle = math.atan2(uz, ux)
    local toAngle = math.atan2(target.Z - cz, target.X - cx)
    local tx, tz = target.X - cx, target.Z - cz
    local targetDist = math.sqrt(tx * tx + tz * tz)
    local delta = toAngle - fromAngle
    while delta > math.pi do delta -= 2 * math.pi end
    while delta < -math.pi do delta += 2 * math.pi end
    -- go around the short way; if the target itself is inside the ring keep
    -- orbiting in one direction instead of flipping sides every frame
    local dir = targetDist < safeR and 1 or (delta >= 0 and 1 or -1)
    local tanx, tanz = -uz * dir, ux * dir
    local vx, vz = tanx + ux * 0.2, tanz + uz * 0.2
    local vLen = math.sqrt(vx * vx + vz * vz)
    if vLen < 1e-6 then vx, vz, vLen = ux, uz, 1 end
    local step = CFG.walkStep / vLen
    teamLog("orbit", string.format("pos=(%.1f,%.1f) c=(%.1f,%.1f) r=%.1f safeR=%.1f dir=%d tdist=%.1f", pos.X, pos.Z, cx, cz, r, safeR, dir, targetDist), 1)
    return {
        kind = "dodge",
        pos = Vector3.new(pos.X + vx * step, pos.Y, pos.Z + vz * step),
    }
end
-- END FLEE GOAL

-- ===== GOAL DECISION =====

-- Returns a goal table or nil:
--   { kind="potion", pos=Vector3 }
--   { kind="weapon", pos=Vector3 }
--   { kind="chase",  pos=Vector3, dir=Vector3, danger=bool }
local weaponBuffUntil = 0
local weaponTouchConnections = {}
local armedWeapon = nil

local function disarmWeaponTouch()
    for _, c in ipairs(weaponTouchConnections) do
        c:Disconnect()
    end
    weaponTouchConnections = {}
    armedWeapon = nil
end

local function armWeaponTouch(pickup)
    if armedWeapon == pickup then return end
    disarmWeaponTouch()
    armedWeapon = pickup
    for _, d in ipairs(pickup:GetDescendants()) do
        if d:IsA("BasePart") then
            local conn = d.Touched:Connect(function(hit)
                local char = LocalPlayer.Character
                if char and hit:IsDescendantOf(char) then
                    weaponBuffUntil = os.clock() + CFG.weaponBuffDuration
                end
            end)
            table.insert(weaponTouchConnections, conn)
        end
    end
end

-- ===== DUNGEON AREA PROGRESSION =====
-- Each dungeon map (Workspace.DungeonMap.<Map>) is a chain of areas along +Z
-- (Areas.Area1 / Area2 / Area3, each with EnemySpawns parts) separated by gates
-- (Divider_Gate1 / Divider_Gate2). Walking through a gate triggers the next
-- wave; after a timeout the game also teleports the party into the next area.
-- Returns a per-account point near the centre of the nearest area ahead of pos
-- (skipping the one the bot is already in), or nil when no area is ahead.
-- Dungeon gate layout (static -- probed from DungeonMap): every themed map is
-- a chain of 3 areas along +Z at the same X:
--   Area1 centre z=35, Divider_Gate1 z=170, Area2 centre z=375,
--   Divider_Gate2 z=510, Area3 centre z=715.
-- The GateStreet opening is 70 studs wide in X (X-35 .. X+35) and 40 deep in Z
-- (gateZ-20 .. gateZ+20); GapWall flanks it at X-35.5 / X+35.5.
-- Toy (DungeonMap.ToyRoom, around the origin) has no gate: the game teleports
-- straight to City.
Fast.dungeonGateMaps = {
    City    = { x = 1200 },
    Neon    = { x = 2600 },
    Rainbow = { x = 4000 },
    Ice     = { x = 5400 },
    Volcano = { x = 6800 },
    Electro = { x = 8200 },
    Mecha   = { x = 9600 },
}
Fast.DUNGEON_GATE_Z = { 170, 510 }
Fast.DUNGEON_AREA_Z = { 35, 375, 715 }

-- Returns a per-account point near the centre of the nearest area ahead of pos
-- (through its gate), or nil when no area is ahead / we are in Toy.
local function dungeonGateGoal(pos)
    if game.PlaceId == 5712833750 then return nil end
    local mapFolder = Workspace:FindFirstChild("DungeonMap")
    local toy = mapFolder and mapFolder:FindFirstChild("ToyRoom")
    local toyFloor = toy and toy:FindFirstChild("Floor")
    if toyFloor and toyFloor:IsA("BasePart")
        and math.abs(pos.X - toyFloor.Position.X) <= toyFloor.Size.X / 2
        and math.abs(pos.Z - toyFloor.Position.Z) <= toyFloor.Size.Z / 2 then
        return nil
    end
    local bestX, bestDist = nil, math.huge
    for _, m in pairs(Fast.dungeonGateMaps) do
        local d = math.abs(pos.X - m.x)
        if d < bestDist then bestDist, bestX = d, m.x end
    end
    if not bestX or bestDist > 700 then return nil end
    local bestZ = nil
    for _, az in ipairs(Fast.DUNGEON_AREA_Z) do
        if az > pos.Z + 25 and (not bestZ or az < bestZ) then bestZ = az end
    end
    if not bestZ then return nil end
    -- Divider gate in the way: line up with the opening centre first, then walk
    -- through it (a diagonal line to the offset area centre clips the GapWall).
    local gateZ = nil
    for _, gz in ipairs(Fast.DUNGEON_GATE_Z) do
        if gz > pos.Z - 2 and gz < bestZ and (not gateZ or gz < gateZ) then gateZ = gz end
    end
    if gateZ then
        local jx = ((LocalPlayer.UserId % 5) - 2) * 6
        local aligned = math.abs(pos.X - (bestX + jx)) <= 14
        if not aligned then
            return Vector3.new(bestX + jx, pos.Y, gateZ - 25)
        end
        return Vector3.new(bestX + jx, pos.Y, gateZ + 25)
    end
    -- deterministic per-account offset near the area centre so bots do not stack
    local angle = (LocalPlayer.UserId % 360) * math.rad(1)
    local radius = 8 + (LocalPlayer.UserId % 9)
    return Vector3.new(bestX + math.cos(angle) * radius, pos.Y, bestZ + math.sin(angle) * radius)
end

local function decideGoal(pos, humanoid)
    -- Leaving a dungeon to rejoin a leader that is not in a dungeon: head for the
    -- entrance pad until we are outside the map.
    if coordination.leaveDungeon and dungeonEntrancePart then
        local pad = dungeonEntrancePart()
        if pad then return { kind = "leave", pos = pad.Position } end
    end
    local hpPct = humanoid.Health / humanoid.MaxHealth

    -- 1) heal when low
    if hpPct < CFG.potionHpPct then
        local potion = myPickup("pickup_potion")
        if potion then
            local pp = getPos(potion)
            if pp then return { kind = "potion", pos = pp } end
        end
    end

    -- 2) grab weapon powerups (skip while the weapon buff is active)
    if os.clock() >= weaponBuffUntil then
        local weapon = myPickup("pickup_weapon")
        if weapon then
            local wp = getPos(weapon)
            if wp then
                armWeaponTouch(weapon)
                return { kind = "weapon", pos = wp, pickup = weapon }
            end
        end
    end

    -- 3) activate proximity prompts (wave objectives)
    local prox = myProximity()
    if prox then
        local pp = getPos(prox.Parent)
        if pp then return { kind = "proximity", pos = pp, prompt = prox } end
    end

    -- 4) chase my assigned enemy, preferring a target outside dangerous circles
    local enemy = myEnemyFrom(pos)
    if enemy then
        local dir, danger = computeBestDirection(pos)
        if dir then
            return { kind = "chase", pos = pos + dir * CFG.walkStep, dir = dir, danger = danger }
        end
    end

    -- 4b) no enemy alive: when follow is off, head for a random-ish point near the
    -- centre of the next area ahead (through the gate) to trigger the next wave
    -- and wait there for the game's timeout teleport. With follow on, the follow
    -- step below leads instead; with enemies alive the bot stays in the fight.
    if not enemy and not followEnabled then
        local gatePos = dungeonGateGoal(pos)
        if gatePos then
            teamLog("gate", string.format("next area (%.0f,%.0f) from (%.0f,%.0f)", gatePos.X, gatePos.Z, pos.X, pos.Z), 2)
            return { kind = "gate", pos = gatePos }
        end
    end

    -- 5) follow nearest non-set (human) player when idle
    if followEnabled then
        local target = getFollowTarget()
        if target then
            local tpos = getPlayerPos(target)
            if tpos then return { kind = "follow", pos = tpos } end
        end
    end

    return nil
end

-- A goal whose path runs through a dangerous circle must not leave the bot frozen
-- in place: pick an enemy outside the area if one exists, otherwise flee away
-- from the blocking circle like a dodge (dodge_wait is only a last resort when
-- even the flee direction cannot be computed).
local function avoidBlockedGoal(goal, rootPos, origin)
    if not goal or goal.kind == "dodge" or not rootPos then return goal end
    if not pathCrossesCircle(rootPos, goal.pos) then return goal end
    if goal.kind ~= "chase" and origin and myEnemyFrom(rootPos) then
        local dir, danger = computeBestDirection(origin)
        if dir then
            local chase = { kind = "chase", pos = origin + dir * CFG.walkStep, dir = dir, danger = danger }
            if not pathCrossesCircle(rootPos, chase.pos) then return chase end
        end
    end
    return getFleeGoal(rootPos, goal.pos) or { kind = "dodge_wait", pos = rootPos }
end

local function goalDirection(pos, goal)
    if goal.kind == "chase" then
        return goal.dir
    end
    local d = goal.pos - pos
    d = Vector3.new(d.X, 0, d.Z)
    if d.Magnitude > 0.01 then return d.Unit end
    return nil
end

local function goalColor(goal)
    if goal.kind == "chase" then
        return goal.danger and CFG.arrowDangerColor or CFG.arrowSafeColor
    elseif goal.kind == "potion" then
        return CFG.arrowPotionColor
    elseif goal.kind == "weapon" then
        return CFG.arrowWeaponColor
    elseif goal.kind == "proximity" then
        return CFG.proximityColor
    elseif goal.kind == "dodge" then
        return CFG.arrowDangerColor
    end
    return CFG.arrowSafeColor
end

-- ===== ESCAPE ARROW =====

local arrowParts = {}

local function buildArrow()
    local LEN = CFG.arrowLength
    local function part(name, size)
        local p = Instance.new("Part")
        p.Name = name
        p.Anchored = true
        p.CanCollide = false
        p.CanQuery = false
        p.CastShadow = false
        p.Material = Enum.Material.Neon
        p.Size = size
        p.Transparency = 1
        p.Parent = Workspace
        return p
    end

    arrowParts.shaft = part("wipArrowShaft", Vector3.new(0.25, 0.25, LEN))
    arrowParts.fin1  = part("wipArrowFin1",  Vector3.new(0.25, 0.25, LEN * 0.3))
    arrowParts.fin2  = part("wipArrowFin2",  Vector3.new(0.25, 0.25, LEN * 0.3))
end

local function updateArrow(origin, dir, color)
    local LEN = CFG.arrowLength
    local tip = origin + dir * LEN

    arrowParts.shaft.CFrame = CFrame.lookAt(origin + dir * (LEN / 2), tip)
    arrowParts.shaft.Color = color
    arrowParts.shaft.Transparency = 0

    local finLen = LEN * 0.3
    local ang = math.rad(38)
    local rev = -dir
    local f1 = CFrame.Angles(0, ang, 0) * rev
    local f2 = CFrame.Angles(0, -ang, 0) * rev

    arrowParts.fin1.CFrame = CFrame.lookAt(tip + f1 * (finLen / 2), tip + f1 * finLen)
    arrowParts.fin2.CFrame = CFrame.lookAt(tip + f2 * (finLen / 2), tip + f2 * finLen)
    arrowParts.fin1.Color = color
    arrowParts.fin2.Color = color
    arrowParts.fin1.Transparency = 0
    arrowParts.fin2.Transparency = 0
end

local function hideArrow()
    for _, p in pairs(arrowParts) do
        p.Transparency = 1
    end
end

-- ===== ESP (enemy highlights + HP, pickup labels) =====

local enemyESP = {}
local pickupLabels = {}
local proximityVisuals = {}

local currentMapLabel = nil
local currentMapLabelChar = nil

local function updateMapLabel()
    local char = LocalPlayer.Character
    if not char then
        if currentMapLabel then
            currentMapLabel:Destroy()
            currentMapLabel = nil
        end
        currentMapLabelChar = nil
        return
    end

    if currentMapLabelChar ~= char then
        if currentMapLabel then currentMapLabel:Destroy() end
        currentMapLabel = makeBillboard("Map: ?", char, Color3.fromRGB(255, 255, 255), 5.5)
        currentMapLabelChar = char
    end

    currentMapLabel.TextLabel.Text = "Map: " .. (getCurrentMap() or "Unknown - dungeon start needed")
end

local function updateESP()
    -- enemies
    local seen = {}
    for _, e in ipairs(scanEnemies()) do
        seen[e.model] = true
        local entry = enemyESP[e.model]
        if isAlive(e) then
            local hp = tostring(math.floor(e.humanoid.Health))
                .. " / " .. tostring(math.floor(e.humanoid.MaxHealth))
            if not entry then
                entry = {
                    highlights = highlightModel(e.model, CFG.aliveColor),
                    label = makeBillboard(e.model.Name .. "\n" .. hp, e.model, CFG.aliveColor, 4),
                }
                enemyESP[e.model] = entry
            else
                entry.label.TextLabel.Text = e.model.Name .. "\n" .. hp
            end
        elseif entry then
            clearHighlight(entry.highlights)
            entry.label:Destroy()
            enemyESP[e.model] = nil
        end
    end
    for model, entry in pairs(enemyESP) do
        if not seen[model] then
            clearHighlight(entry.highlights)
            entry.label:Destroy()
            enemyESP[model] = nil
        end
    end

    -- pickups
    local seenP = {}
    local pickups = scanPickups()
    if pickups then
        for _, p in ipairs(pickups) do
            seenP[p] = true
            if not pickupLabels[p] then
                pickupLabels[p] = makeBillboard(p.Name, p, CFG.pickupColor, 3)
            end
        end
    end
    for p, label in pairs(pickupLabels) do
        if not seenP[p] then
            label:Destroy()
            pickupLabels[p] = nil
        end
    end

    -- proximity prompts
    local seenProx = {}
    for _, p in ipairs(scanProximities()) do
        seenProx[p] = true
        if not proximityVisuals[p] then
            local host = p.Parent
            if host then
                proximityVisuals[p] = {
                    label = makeBillboard(p.Name, host, CFG.proximityColor, 3.5),
                    highlights = highlightHost(host, CFG.proximityColor),
                }
            end
        end
    end
    for p, v in pairs(proximityVisuals) do
        if not seenProx[p] then
            v.label:Destroy()
            clearHighlight(v.highlights)
            proximityVisuals[p] = nil
        end
    end

    updateMapLabel()
end

local function clearAllESP()
    for _, entry in pairs(enemyESP) do
        clearHighlight(entry.highlights)
        entry.label:Destroy()
    end
    enemyESP = {}

    for _, label in pairs(pickupLabels) do
        label:Destroy()
    end
    pickupLabels = {}

    for _, v in pairs(proximityVisuals) do
        v.label:Destroy()
        clearHighlight(v.highlights)
    end
    proximityVisuals = {}

    if currentMapLabel then
        currentMapLabel:Destroy()
        currentMapLabel = nil
    end
    currentMapLabelChar = nil
end

-- ===== AUTOWALK =====

local currentGoal = nil

-- anti-stuck state
local lastPos = nil
local stuckTime = 0
local recoveryUntil = 0
local recoveryDir = nil
local recoveryIndex = 0

local function controlBot(humanoid, root)
    updatePromptFailures()

    if not humanoid or not root then return end

    if currentGoal and currentGoal.kind == "dodge_wait" then
        humanoid:MoveTo(root.Position)
        return
    end
    if currentGoal and currentGoal.kind ~= "dodge" and os.clock() < recoveryUntil and recoveryDir then
        local recoveryTarget = root.Position + recoveryDir * CFG.stuckSideStep
        if not pathCrossesCircle(root.Position, recoveryTarget) then
            humanoid:MoveTo(recoveryTarget)
            return
        end
    end

    if currentGoal and currentGoal.pos then
        humanoid:MoveTo(currentGoal.pos)

        if currentGoal.kind == "proximity" and currentGoal.prompt then
            local p = currentGoal.prompt
            local d = (root.Position - currentGoal.pos).Magnitude
            if d <= (p.MaxActivationDistance or 10) then
                tryActivateProximity(p, os.clock())
            end
        end

    else
        humanoid:MoveTo(root.Position)
    end
end

-- ===== ANTI-IDLE =====
-- Roblox disconnects players that have been idle for 20 minutes. The bot moves with
-- Humanoid:MoveTo and can wait on the dungeon pad without sending any client input,
-- so reset the idle timer when the client reports Idled and nudge it every 10 minutes.
local idleResetCount = 0
local lastIdleReset = os.clock()
local function resetIdleTimer()
    lastIdleReset = os.clock()
    local ok, virtualUser = pcall(function() return game:GetService("VirtualUser") end)
    if ok and virtualUser then
        if pcall(function() virtualUser:ClickButton2(Vector2.new()) end) then return true end
        local cam = Workspace.CurrentCamera
        if cam and pcall(function() virtualUser:Button2Down(Vector2.new(0, 0), cam.CFrame) end) then
            task.delay(0.5, function()
                pcall(function() virtualUser:Button2Up(Vector2.new(0, 0), cam.CFrame) end)
            end)
            return true
        end
    end
    -- Last resort for executors that restrict VirtualUser: a tiny native mouse move.
    local moveRel = mousemoverel or (type(getgenv) == "function" and getgenv().mousemoverel) or nil
    if type(moveRel) == "function" then
        pcall(moveRel, 1, 0)
        pcall(moveRel, -1, 0)
        return true
    end
    return false
end
track(LocalPlayer.Idled:Connect(function()
    idleResetCount = idleResetCount + 1
    local reset = resetIdleTimer()
    print("[WIP] Idle reset #" .. tostring(idleResetCount) .. ": " .. (reset and "sent virtual input" or "no input method available"))
end))
task.spawn(function()
    while updaterActive do
        task.wait(30)
        if botEnabled and os.clock() - lastIdleReset >= 600 then
            resetIdleTimer()
        end
    end
end)

-- ===== CONTROLS (keybinds + status) =====

local UserInputService = game:GetService("UserInputService")
local statusLabel = nil
local clickButton = nil
local dungeonButton = nil
local updateButton = nil
local publicButton = nil
local privateTestButton = nil
local inputConnection = nil

local function updateStatus()
    if statusLabel then
        statusLabel.Text = "[" .. CFG.keyToggleMaster.Name .. "] Bot: " .. (botEnabled and "ON" or "OFF")
            .. "   [" .. CFG.keyToggleFollow.Name .. "] Follow: " .. (followEnabled and "ON" or "OFF")
            .. "   [" .. CFG.keyToggleAim.Name .. "] Skill: " .. (aimClickEnabled and "ON" or "OFF")
            .. "   WIP v" .. WIP_VERSION
            .. (coordination.revision and (" rev " .. coordination.revision) or "")
    end
    if clickButton then
        clickButton.Text = "[" .. CFG.keyToggleAim.Name .. "] Skill cast: " .. (aimClickEnabled and "ON" or "OFF")
        clickButton.BackgroundColor3 = aimClickEnabled and Color3.fromRGB(0, 120, 80) or Color3.fromRGB(75, 75, 75)
    end
    if dungeonButton then
        dungeonButton.Text = "[I] Dungeon: " .. (autoDungeonEnabled and "ON" or "OFF")
        dungeonButton.BackgroundColor3 = autoDungeonEnabled and Color3.fromRGB(0, 120, 80) or Color3.fromRGB(75, 75, 75)
    end
    if privateTestButton then
        privateTestButton.Text = "[B] Private test: " .. (privateTestEnabled and "ON" or "OFF")
        privateTestButton.BackgroundColor3 = privateTestEnabled and Color3.fromRGB(0, 120, 80) or Color3.fromRGB(75, 75, 75)
    end
    if publicButton then
        publicButton.Text = "[P] Use public: " .. (usePublicEnabled and "ON" or "OFF")
        publicButton.BackgroundColor3 = usePublicEnabled and Color3.fromRGB(0, 120, 80) or Color3.fromRGB(75, 75, 75)
    end
    if updateButton then
        updateButton.Text = "[H] Auto update: " .. (autoUpdateEnabled and "ON" or "OFF")
        updateButton.BackgroundColor3 = autoUpdateEnabled and Color3.fromRGB(0, 120, 80) or Color3.fromRGB(75, 75, 75)
    end
    if coordination.autoStopButton then
        local stopOn = CFG.autoStopTheme and CFG.autoStopTheme ~= ""
        coordination.autoStopButton.Text = "[V] Auto-reset at: " .. (stopOn and CFG.autoStopTheme or "off")
        coordination.autoStopButton.BackgroundColor3 = stopOn and Color3.fromRGB(0, 120, 80) or Color3.fromRGB(75, 75, 75)
    end
    if coordination.pvpButton then
        coordination.pvpButton.Text = "[X] PvP: " .. (CFG.pvpEnabled and "ON" or "OFF")
        coordination.pvpButton.BackgroundColor3 = CFG.pvpEnabled and Color3.fromRGB(150, 60, 60) or Color3.fromRGB(75, 75, 75)
    end
    if coordination.clanPvpButton then
        local cp = LocalPlayer:GetAttribute("ClanPvP") == true
        coordination.clanPvpButton.Text = "[C] ClanPvP: " .. (cp and "ON" or "OFF")
        coordination.clanPvpButton.BackgroundColor3 = cp and Color3.fromRGB(0, 120, 80) or Color3.fromRGB(75, 75, 75)
    end
    if coordination.pvpTargetButton then
        local nm = CFG.pvpTargetName or ""
        coordination.pvpTargetButton.Text = "[T] Target: " .. (nm ~= "" and nm or "any enemy")
    end
end

local function initControls()
    local CoreGui = game:GetService("CoreGui")
    local old = CoreGui:FindFirstChild("wipStatus")
    if old then old:Destroy() end

    local gui = Instance.new("ScreenGui")
    gui.Name = "wipStatus"
    gui.ResetOnSpawn = false
    gui.Parent = CoreGui

    local panel = Instance.new("Frame")
    panel.Size = UDim2.new(0, 480, 0, 200)
    panel.Position = UDim2.new(0, 8, 0, 4)
    panel.BackgroundColor3 = Color3.fromRGB(25, 25, 25)
    panel.BackgroundTransparency = 0.2
    panel.BorderSizePixel = 0
    panel.Active = true
    panel.Draggable = true
    panel.Parent = gui
    applyScreenScale(panel)

    local lbl = Instance.new("TextLabel")
    lbl.Size = UDim2.new(1, 0, 0, 22)
    lbl.BackgroundTransparency = 1
    lbl.TextColor3 = Color3.fromRGB(255, 255, 255)
    lbl.TextScaled = true
    lbl.Font = Enum.Font.SourceSansBold
    lbl.Parent = panel
    statusLabel = lbl

    local button = Instance.new("TextButton")
    button.Size = UDim2.new(0, 190, 0, 25)
    button.Position = UDim2.new(0, 4, 0, 24)
    button.BorderSizePixel = 0
    button.TextColor3 = Color3.fromRGB(255, 255, 255)
    button.TextScaled = true
    button.Font = Enum.Font.SourceSansBold
    button.Parent = panel
    clickButton = button
    button.MouseButton1Click:Connect(function()
        aimClickEnabled = not aimClickEnabled
        saveSettings()
        updateStatus()
    end)
    local stopButton = Instance.new("TextButton")
    stopButton.Size = UDim2.new(0, 120, 0, 25)
    stopButton.Position = UDim2.new(0, 198, 0, 24)
    stopButton.Text = "[U] Stop WIP"
    stopButton.TextColor3 = Color3.new(1, 1, 1)
    stopButton.BackgroundColor3 = Color3.fromRGB(140, 45, 45)
    stopButton.Parent = panel
    stopButton.MouseButton1Click:Connect(function() if stopWip then stopWip() end end)
    dungeonButton = Instance.new("TextButton")
    dungeonButton.Size = UDim2.new(0, 150, 0, 25)
    dungeonButton.Position = UDim2.new(0, 324, 0, 24)
    dungeonButton.TextColor3 = Color3.new(1, 1, 1)
    dungeonButton.Parent = panel
    dungeonButton.MouseButton1Click:Connect(function()
        autoDungeonEnabled = not autoDungeonEnabled
        saveSettings()
        updateStatus()
    end)
    updateButton = Instance.new("TextButton")
    updateButton.Size = UDim2.new(0, 190, 0, 25)
    updateButton.Position = UDim2.new(0, 4, 0, 53)
    updateButton.TextColor3 = Color3.new(1, 1, 1)
    updateButton.Parent = panel
    updateButton.MouseButton1Click:Connect(function()
        autoUpdateEnabled = not autoUpdateEnabled
        nextUpdateCheck = 0
        saveSettings()
        updateStatus()
    end)
    publicButton = Instance.new("TextButton")
    publicButton.Size = UDim2.new(0, 190, 0, 25)
    publicButton.Position = UDim2.new(0, 198, 0, 53)
    publicButton.TextColor3 = Color3.new(1, 1, 1)
    publicButton.Parent = panel
    publicButton.MouseButton1Click:Connect(function()
        usePublicEnabled = not usePublicEnabled
        publicFallbackJob, publicDeniedServer = nil, nil
        coordination.publicJob, coordination.deniedServer = nil, nil
        saveSettings()
        updateStatus()
    end)
    privateTestButton = Instance.new("TextButton")
    privateTestButton.Size = UDim2.new(0, 190, 0, 25)
    privateTestButton.Position = UDim2.new(0, 4, 0, 81)
    privateTestButton.TextColor3 = Color3.new(1, 1, 1)
    privateTestButton.Parent = panel
    privateTestButton.MouseButton1Click:Connect(function()
        privateTestEnabled = not privateTestEnabled
        coordination.launchPrivate = nil
        coordination.deniedServer = nil
        publicDeniedServer = nil
        saveSettings()
        updateStatus()
    end)
    local function requestDungeonRestart()
        task.spawn(function()
            local response, err = teamRequest("POST", "/restart", { user_id = tostring(LocalPlayer.UserId) })
            if response and type(response.seq) == "number" then
                coordination.restartSeqSeen = response.seq
                coordination.restartUntil = os.clock() + 180
                coordination.routeStatus = "Restart: leaving dungeon"
                teamLog("restart", "restart requested from panel seq=" .. tostring(response.seq), 0)
            else
                coordination.routeStatus = "Restart failed: " .. tostring(err)
            end
        end)
    end
    local restartButton = Instance.new("TextButton")
    restartButton.Size = UDim2.new(0, 190, 0, 25)
    restartButton.Position = UDim2.new(0, 198, 0, 81)
    restartButton.Text = "[R] Restart dungeon"
    restartButton.TextColor3 = Color3.new(1, 1, 1)
    restartButton.BackgroundColor3 = Color3.fromRGB(140, 90, 30)
    restartButton.Parent = panel
    restartButton.MouseButton1Click:Connect(requestDungeonRestart)
    local stopThemes = { "", "Volcano", "Electro", "Mecha" }
    local function cycleAutoStopTheme()
        local cur = CFG.autoStopTheme or ""
        local idx = 1
        for i, name in ipairs(stopThemes) do
            if name == cur then idx = i end
        end
        CFG.autoStopTheme = stopThemes[idx % #stopThemes + 1]
    end
    local autoStopButton = Instance.new("TextButton")
    autoStopButton.Size = UDim2.new(0, 190, 0, 25)
    autoStopButton.Position = UDim2.new(0, 4, 0, 109)
    autoStopButton.TextColor3 = Color3.new(1, 1, 1)
    autoStopButton.Parent = panel
    autoStopButton.MouseButton1Click:Connect(function()
        cycleAutoStopTheme()
        saveSettings()
        updateStatus()
    end)
    coordination.autoStopButton = autoStopButton
    local pvpButton = Instance.new("TextButton")
    pvpButton.Size = UDim2.new(0, 190, 0, 25)
    pvpButton.Position = UDim2.new(0, 4, 0, 137)
    pvpButton.Text = "[X] PvP: OFF"
    pvpButton.TextColor3 = Color3.new(1, 1, 1)
    pvpButton.Parent = panel
    pvpButton.MouseButton1Click:Connect(function()
        CFG.pvpEnabled = not CFG.pvpEnabled
        saveSettings()
        updateStatus()
    end)
    coordination.pvpButton = pvpButton
    local clanPvpButton = Instance.new("TextButton")
    clanPvpButton.Size = UDim2.new(0, 190, 0, 25)
    clanPvpButton.Position = UDim2.new(0, 198, 0, 137)
    clanPvpButton.Text = "[C] ClanPvP"
    clanPvpButton.TextColor3 = Color3.new(1, 1, 1)
    clanPvpButton.Parent = panel
    clanPvpButton.MouseButton1Click:Connect(function()
        Fast.pvpSetClanPvp(LocalPlayer:GetAttribute("ClanPvP") ~= true)
        task.delay(1.5, updateStatus)
    end)
    coordination.clanPvpButton = clanPvpButton
    local function cyclePvpTarget()
        local names = {}
        for _, pl in ipairs(Players:GetPlayers()) do
            if pl ~= LocalPlayer then names[#names + 1] = pl.Name end
        end
        table.sort(names)
        names[#names + 1] = "" -- any enemy last in the cycle
        local cur = CFG.pvpTargetName or ""
        local idx = 0
        for i, n in ipairs(names) do
            if n == cur then idx = i end
        end
        local nextName = idx == 0 and names[1] or names[idx % #names + 1]
        CFG.pvpTargetName = nextName
        teamLog("pvp", "target -> " .. (nextName ~= "" and nextName or "any enemy"), 0)
        saveSettings()
        updateStatus()
    end
    coordination.cyclePvpTarget = cyclePvpTarget
    local pvpTargetButton = Instance.new("TextButton")
    pvpTargetButton.Size = UDim2.new(0, 190, 0, 25)
    pvpTargetButton.Position = UDim2.new(0, 4, 0, 165)
    pvpTargetButton.Text = "[T] Target: ..."
    pvpTargetButton.TextColor3 = Color3.new(1, 1, 1)
    pvpTargetButton.Parent = panel
    pvpTargetButton.MouseButton1Click:Connect(function()
        cyclePvpTarget()
    end)
    coordination.pvpTargetButton = pvpTargetButton
    updateStatus()

    if inputConnection then inputConnection:Disconnect() end
    inputConnection = UserInputService.InputBegan:Connect(function(input)
        if input.UserInputType ~= Enum.UserInputType.Keyboard then return end
        if UserInputService:GetFocusedTextBox() then return end
        if input.KeyCode == Enum.KeyCode.B then
            privateTestEnabled = not privateTestEnabled
            coordination.launchPrivate = nil
            coordination.deniedServer = nil
            publicDeniedServer = nil
            saveSettings()
            updateStatus()
            return
        end
        if input.KeyCode == Enum.KeyCode.P then
            usePublicEnabled = not usePublicEnabled
            publicFallbackJob, publicDeniedServer = nil, nil
            coordination.publicJob, coordination.deniedServer = nil, nil
            saveSettings()
            updateStatus()
            return
        end
        if input.KeyCode == Enum.KeyCode.H then
            autoUpdateEnabled = not autoUpdateEnabled
            nextUpdateCheck = 0
            saveSettings()
            updateStatus()
            return
        end
        if input.KeyCode == Enum.KeyCode.U then
            if stopWip then stopWip() end
            return
        end
        if input.KeyCode == Enum.KeyCode.O then
            requestRosterPublish()
            return
        end
        if input.KeyCode == Enum.KeyCode.N then
            requestRosterJoin()
            return
        end
        if input.KeyCode == Enum.KeyCode.R then
            requestDungeonRestart()
            return
        end
        if input.KeyCode == Enum.KeyCode.V then
            cycleAutoStopTheme()
            saveSettings()
            updateStatus()
            return
        end
        if input.KeyCode == Enum.KeyCode.X then
            CFG.pvpEnabled = not CFG.pvpEnabled
            saveSettings()
            updateStatus()
            return
        end
        if input.KeyCode == Enum.KeyCode.C then
            Fast.pvpSetClanPvp(LocalPlayer:GetAttribute("ClanPvP") ~= true)
            task.delay(1.5, updateStatus)
            return
        end
        if input.KeyCode == Enum.KeyCode.T then
            teamLog("pvp", "T key (cur=" .. tostring(CFG.pvpTargetName or "") .. ")", 0)
            local okT, errT = pcall(function()
                if coordination.cyclePvpTarget then coordination.cyclePvpTarget() end
            end)
            if not okT then teamLog("pvp", "cycle error: " .. tostring(errT), 0) end
            return
        end
        if input.KeyCode == Enum.KeyCode.I then
            autoDungeonEnabled = not autoDungeonEnabled
            saveSettings()
            updateStatus()
            return
        end
        if input.KeyCode == CFG.keyToggleMaster then
            botEnabled = not botEnabled
            saveSettings()
            updateStatus()
        elseif input.KeyCode == CFG.keyToggleFollow then
            followEnabled = not followEnabled
            saveSettings()
            updateStatus()
        elseif input.KeyCode == CFG.keyToggleAim then
            aimClickEnabled = not aimClickEnabled
            saveSettings()
            updateStatus()
        end
    end)
end

-- ===== ATTACK (attack hitbox math + dungeon weapon styles) =====
-- The game has two attack entry points (see game-scripts/combatHandler.lua,
-- LocalAttackHandler.lua, WeaponConfig.lua, WeaponClient.lua):
--   * normal Q attack: LocalAttackHandler.FireAttack(Vector3.new(5, 7, 6.18),
--     character, counter, "None", HumanoidRootPart.CFrame * CFrame.new(0, 0.5, -2))
--     builds an invisible Part 5 x 7 x 6.18 studs centred 2 studs in front of the
--     root; whatever part touches it is hit.
--   * dungeon weapon: when the character has a DStyle attribute, WeaponClient.Swing
--     plays the combo attack from WeaponConfig.Styles[style] (cooldown, per-attack
--     shape arc / line / circle, range, width) and fires the swing remote.
-- The bot calls those functions directly when the modules are available (falling
-- back to pressing Q through the executor) and tests the enemy against the real
-- hitboxes instead of a flat melee range.

-- Everything lives on one table so the main chunk stays inside Luau's 200
-- top-level local register limit (raw paste compiles the whole file as one chunk).
local Combat = {
    last = 0,        -- os.clock() of the last attack attempt
    held = false,    -- key press in flight (executor keypress fallback)
    counter = 0,     -- combo counter sent to LocalAttackHandler.FireAttack
    modules = nil,   -- { fireAttack = fn, weaponSwing = fn } once resolved
    modulesRetry = 0,
    boxOffset = CFrame.new(0, 0.5, -2),
    boxSize = Vector3.new(5, 7, 6.18),
    configCache = nil,
    configTried = false,
    styleSeen = nil, -- last DStyle logged (telemetry)
    attacks = 0,     -- direct attacks fired (telemetry)
    -- fallback numbers (from WeaponConfig.Styles) in case the config cannot be read
    fallback = {
        Blade = { cooldown = 0.42, range = 12 },
        Heavy = { cooldown = 0.78, range = 14 },
        Spear = { cooldown = 0.5, range = 20 },
    },
}

function Combat.loadConfig()
    if Combat.configTried then return Combat.configCache end
    Combat.configTried = true
    local ok, cfg = pcall(function()
        local rs = game:GetService("ReplicatedStorage")
        local shared = rs:FindFirstChild("DungeonShared")
        local wc = shared and shared:FindFirstChild("WeaponConfig")
        if not wc then return nil end
        return require(wc)
    end)
    if ok and type(cfg) == "table" and type(cfg.Styles) == "table" then
        Combat.configCache = cfg
    end
    return Combat.configCache
end

-- Weapon profile for a DStyle: cooldown + attack shapes (falls back to the static
-- table when the game config is missing).
function Combat.profile(style)
    if type(style) ~= "string" then return nil end
    local cfg = Combat.loadConfig()
    local entry = cfg and cfg.Styles[style] or nil
    if type(entry) == "table" then
        local profile = { style = style, cooldown = tonumber(entry.cooldown) or 0.5, range = CFG.meleeRange, attacks = entry.attacks }
        if type(entry.attacks) == "table" then
            local maxRange = 0
            for _, a in ipairs(entry.attacks) do
                local r = tonumber(a.range) or 0
                if r > maxRange then maxRange = r end
            end
            if maxRange > 0 then profile.range = maxRange end
        end
        return profile
    end
    local fb = Combat.fallback[style]
    if fb then
        return { style = style, cooldown = fb.cooldown, range = fb.range, attacks = nil }
    end
    return nil
end

function Combat.current(character)
    if not character then return nil end
    local ok, style = pcall(function() return character:GetAttribute("DStyle") end)
    if not ok then return nil end
    local profile = Combat.profile(style)
    if profile and Combat.styleSeen ~= profile.style then
        Combat.styleSeen = profile.style
        teamLog("attack", string.format("DStyle=%s cooldown=%.2f range=%.1f shapes=%d",
            profile.style, profile.cooldown, profile.range, profile.attacks and #profile.attacks or 0), 3)
    end
    return profile
end

-- Oriented bounding-box overlap (separating axis test, 15 axes).
function Combat.obbOverlap(cfA, sizeA, cfB, sizeB)
    local a = { cfA.RightVector, cfA.UpVector, cfA.LookVector }
    local b = { cfB.RightVector, cfB.UpVector, cfB.LookVector }
    local ah = { sizeA.X / 2, sizeA.Y / 2, sizeA.Z / 2 }
    local bh = { sizeB.X / 2, sizeB.Y / 2, sizeB.Z / 2 }
    local delta = cfB.Position - cfA.Position
    local function separated(axis)
        if axis.Magnitude < 1e-6 then return false end
        axis = axis.Unit
        local ra, rb = 0, 0
        for i = 1, 3 do
            ra = ra + ah[i] * math.abs(axis:Dot(a[i]))
            rb = rb + bh[i] * math.abs(axis:Dot(b[i]))
        end
        return math.abs(delta:Dot(axis)) > ra + rb + 0.01
    end
    for i = 1, 3 do
        if separated(a[i]) or separated(b[i]) then return false end
        for j = 1, 3 do
            if separated(a[i]:Cross(b[j])) then return false end
        end
    end
    return true
end

function Combat.enemyBox(enemy)
    local ok, cf, size = pcall(function()
        local c, s = enemy.model:GetBoundingBox()
        return c, s
    end)
    if ok and cf then return cf, size end
    return nil
end

-- Horizontal radius of the enemy's oriented bounding box (arc / line / circle tests).
function Combat.enemyRadius(enemy)
    local cf, size = Combat.enemyBox(enemy)
    if not cf then return 0 end
    local rx, rz = cf.RightVector, cf.LookVector
    local ex, ez = size.X / 2, size.Z / 2
    local ax = math.abs(rx.X) * ex + math.abs(rz.X) * ez
    local az = math.abs(rx.Z) * ex + math.abs(rz.Z) * ez
    return math.max(ax, az)
end

-- Does the enemy sit inside any of the style's swing hitboxes?
--   arc    : range + frontal cone of `width` degrees
--   line   : strip `width` wide from the root forward up to `range`
--   circle : everything within `range` around the root
function Combat.canHit(enemy, root, profile, ep)
    local r = Combat.enemyRadius(enemy)
    local dx, dz = ep.X - root.Position.X, ep.Z - root.Position.Z
    local dist = math.sqrt(dx * dx + dz * dz)
    if not (profile and type(profile.attacks) == "table") then
        return dist <= (profile and profile.range or CFG.meleeRange) + r
    end
    local cf = root.CFrame
    local look, right = cf.LookVector, cf.RightVector
    local lm = math.sqrt(look.X * look.X + look.Z * look.Z)
    local fwdx, fwdz = look.X, look.Z
    if lm > 0.01 then fwdx, fwdz = fwdx / lm, fwdz / lm else fwdx, fwdz = 0, -1 end
    local rm = math.sqrt(right.X * right.X + right.Z * right.Z)
    local rtx, rtz = right.X, right.Z
    if rm > 0.01 then rtx, rtz = rtx / rm, rtz / rm else rtx, rtz = 1, 0 end
    local fwd = dx * fwdx + dz * fwdz -- along facing
    local lat = dx * rtx + dz * rtz    -- sideways
    for _, a in ipairs(profile.attacks) do
        local range = tonumber(a.range) or 0
        local width = tonumber(a.width) or 0
        local shape = a.shape
        if shape == "circle" then
            if dist <= range + r then return true end
        elseif shape == "line" then
            local halfW = width / 2 + r
            if fwd >= -r and fwd <= range + r and math.abs(lat) <= halfW then return true end
        else
            -- arc (or default): frontal cone of `width` degrees
            if dist <= r + 0.01 then return true end
            if dist <= range + r then
                local half = math.rad((width > 0 and width or 120) / 2)
                if fwd / dist >= math.cos(half) - 1e-6 then return true end
            end
        end
    end
    return false
end

-- Direct calls into the game's own attack code (cached; retried every 2 s when missing).
function Combat.resolveModules()
    if Combat.modules then return Combat.modules end
    local now = os.clock()
    if now < Combat.modulesRetry then return nil end
    Combat.modulesRetry = now + 2
    local mods = {}
    local okFire, fireAttack = pcall(function()
        local rs = game:GetService("ReplicatedStorage")
        local modules = rs:FindFirstChild("Modules")
        local mod = modules and modules:FindFirstChild("LocalAttackHandler")
        if not mod then return nil end
        local handler = require(mod)
        if type(handler) == "table" and type(handler.FireAttack) == "function" then
            return handler.FireAttack
        end
        return nil
    end)
    if okFire and fireAttack then mods.fireAttack = fireAttack end
    local okSwing, weaponSwing = pcall(function()
        local rs = game:GetService("ReplicatedStorage")
        local shared = rs:FindFirstChild("DungeonShared")
        if not shared then return nil end
        -- WeaponClient waits for these at load; only require it when the dungeon
        -- place actually provides them (otherwise the require would yield)
        if not (rs:FindFirstChild("DungeonWeaponRemote") and rs:FindFirstChild("DungeonSFX")) then return nil end
        local mod = shared:FindFirstChild("WeaponClient")
        if not mod then return nil end
        local wc = require(mod)
        if type(wc) == "table" and type(wc.Swing) == "function" then
            return wc.Swing
        end
        return nil
    end)
    if okSwing and weaponSwing then mods.weaponSwing = weaponSwing end
    if mods.fireAttack or mods.weaponSwing then
        Combat.modules = mods
        teamLog("attack", string.format("modules direct fire=%s swing=%s",
            tostring(mods.fireAttack ~= nil), tostring(mods.weaponSwing ~= nil)), 5)
        return mods
    end
    return nil
end

-- VirtualInputManager:SendKeyEvent feeds this client's own UserInputService /
-- ContextActionService handlers inside the game process, so the Q attack action
-- runs even while this Roblox window is not focused (the executor keypress /
-- keyrelease is an OS-level key press: it only reaches the focused window).
local attackVim
local function getAttackVim()
    if attackVim == nil then
        local ok, vim = pcall(function() return game:GetService("VirtualInputManager") end)
        attackVim = (ok and vim) or false
    end
    return attackVim or nil
end

local function sendKey(key)
    if Combat.held then return end
    Combat.held = true
    task.spawn(function()
        if key == CFG.attackKey then
            local vim = getAttackVim()
            if vim then
                local okVim = pcall(function()
                    vim:SendKeyEvent(true, Enum.KeyCode.Q, false, game)
                    task.wait(CFG.attackHold)
                    vim:SendKeyEvent(false, Enum.KeyCode.Q, false, game)
                end)
                if okVim then
                    Combat.last = os.clock()
                    Combat.held = false
                    return
                end
            end
        end
        if type(keypress) == "function" and type(keyrelease) == "function" then
            local pressed = pcall(keypress, key)
            if pressed then task.wait(CFG.attackHold) end
            pcall(keyrelease, key)
        end
        Combat.last = os.clock()
        Combat.held = false
    end)
end

local function enemyTouchesCharacter(enemy, character)
    if not enemy or not enemy.model or not enemy.model.Parent or not character then return false end
    local ok, aCF, aSize = pcall(function()
        local c, s = character:GetBoundingBox()
        return c, s
    end)
    if not ok or not aCF then return false end
    local bCF, bSize = Combat.enemyBox(enemy)
    if not bCF then return false end
    return Combat.obbOverlap(aCF, aSize, bCF, bSize)
end

function Combat.inMeleeBox(enemy, root)
    local bCF, bSize = Combat.enemyBox(enemy)
    if not bCF then return false end
    return Combat.obbOverlap(root.CFrame * Combat.boxOffset, Combat.boxSize, bCF, bSize)
end

local function doAttack(enemy, root)
    if not enemy or not root then return end
    local character = root.Parent
    local profile = Combat.current(character)
    local mods = Combat.resolveModules()

    if profile then
        -- dungeon weapon: attack when the enemy is inside one of the style's swings
        local ep = getEnemyPos(enemy)
        if not ep or not Combat.canHit(enemy, root, profile, ep) then return end
        local now = os.clock()
        if now - Combat.last < profile.cooldown + CFG.attackInterval then return end
        if mods and mods.weaponSwing then
            -- Swing checks the style cooldown itself, advances the combo and fires the remote
            Combat.last = now
            pcall(mods.weaponSwing, character)
            Combat.attacks = Combat.attacks + 1
            teamLog("combat", string.format("attacks=%d style=%s", Combat.attacks, profile.style), 10)
            return
        end
        if Combat.held then return end
        sendKey(CFG.attackKey)
        return
    end

    -- normal melee: the enemy bounding box must overlap the game's attack box
    -- (5 x 7 x 6.18 studs at 2 studs in front of the root)
    if not Combat.inMeleeBox(enemy, root) then return end
    local now = os.clock()
    if now - Combat.last < CFG.attackInterval then return end
    -- Press Q (VirtualInputManager, Focus independent) so the game's own attack
    -- action runs: it plays the 3-step punch/sword animation cycle, calls
    -- FireAttack itself and gates the cadence with its own 0.6 s wait.
    -- Direct FireAttack plays no animation, so it is only the fallback when
    -- VirtualInputManager is unavailable, or when PvP wants direct (pvpUseKey=false).
    local wantKey = (enemy.pvp and CFG.pvpUseKey) or (not enemy.pvp and getAttackVim() ~= nil)
    if mods and mods.fireAttack and not wantKey then
        Combat.counter = Combat.counter % 60 + 1
        Combat.last = now
        -- 6th argument true skips the AutoAttack icon deselect the Q action does
        pcall(mods.fireAttack, Combat.boxSize, character, Combat.counter, "None", root.CFrame * Combat.boxOffset, true)
        Combat.attacks = Combat.attacks + 1
        teamLog("combat", string.format("attacks=%d style=melee combo=%d", Combat.attacks, Combat.counter), 10)
        return
    end
    if Combat.held then return end
    Combat.attacks = Combat.attacks + 1
    teamLog("combat", string.format("attacks=%d style=melee-q vim=%s", Combat.attacks, tostring(getAttackVim() ~= nil)), 10)
    sendKey(CFG.attackKey)
end

-- ===== CAMERA + CLICK AIM =====

local lastClick = 0
local cameraSavedFov = nil -- player FOV restored when the scripted camera is released

local function faceWorld(pos)
    local cam = workspace.CurrentCamera
    if not cam or not pos then return end
    Fast.lastAimAt = os.clock()
    if cam.CameraType ~= Enum.CameraType.Scriptable then
        if cameraSavedFov == nil then cameraSavedFov = cam.FieldOfView end
        cam.CameraType = Enum.CameraType.Scriptable
    end

    -- anchor the camera to the player (head/root) so it follows them
    local char = LocalPlayer.Character
    local root = char and char:FindFirstChild("HumanoidRootPart") or nil
    local head = char and char:FindFirstChild("Head") or nil
    local anchor = (head and head.Position) or (root and root.Position) or cam.CFrame.Position

    local delta = pos - anchor
    local dist = delta.Magnitude
    if dist < 0.01 then delta = Vector3.new(0, 0, -1); dist = 0.01 end
    local dir = delta.Unit

    -- third-person chase camera: sit behind and above the character looking at
    -- the same aim point, so a viewer sees the character fight (the old
    -- head-anchored camera was first person: hair/neck/accessories fill the view).
    local back = CFG.cameraBack or 14
    if dist < CFG.cameraCloseDistance then
        back = back + CFG.cameraCloseBack * (1 - dist / CFG.cameraCloseDistance)
    end
    local desired = anchor - dir * back + Vector3.new(0, CFG.cameraUp or 7, 0)
    -- keep the camera out of walls: ray from the head to the desired spot
    local camAnchor = desired
    local okRay, hit = pcall(function()
        local params = RaycastParams.new()
        params.FilterType = Enum.RaycastFilterType.Exclude
        params.FilterDescendantsInstances = char and { char } or {}
        return Workspace:Raycast(anchor, desired - anchor, params)
    end)
    if okRay and hit then
        camAnchor = hit.Position + hit.Normal * 1.5
    end

    -- zoom: widen the FOV when the target is close (so it does not fill the
    -- screen), narrow it for distant targets (aim precision). First person at
    -- the head is kept for nearby proximity prompts.
    local wantFov = CFG.cameraFov
    if dist < CFG.cameraNearFovDistance then
        local t = 1 - dist / CFG.cameraNearFovDistance
        wantFov = CFG.cameraFov + (CFG.cameraNearFovMax - CFG.cameraFov) * t
    elseif dist > CFG.cameraFarFovDistance then
        wantFov = CFG.cameraFarFov
    end
    cam.FieldOfView = cam.FieldOfView + (wantFov - cam.FieldOfView) * CFG.cameraFovSmooth

    local target = CFrame.lookAt(camAnchor, pos)
    local currentRotation = cam.CFrame - cam.CFrame.Position
    local targetRotation = target - target.Position
    local rotation = currentRotation:Lerp(targetRotation, CFG.cameraSmooth)
    cam.CFrame = CFrame.new(camAnchor) * rotation
end

local function releaseCamera()
    local cam = workspace.CurrentCamera
    if cam and cam.CameraType == Enum.CameraType.Scriptable then
        cam.CameraType = Enum.CameraType.Custom
    end
    if cam and cameraSavedFov ~= nil then
        cam.FieldOfView = cameraSavedFov
        cameraSavedFov = nil
    end
end

-- Keep the real cursor inside an inset of the viewport: the KVM edge switch
-- (Input Director on this PC) steals the mouse to the other PC when the cursor
-- reaches the screen edge, so never send it there. x/y are screen coordinates;
-- viewport coordinate = x - Fast.cursorBias (see Skill.aimAt).
local function safeCursorPoint(x, y)
    local cam = workspace.CurrentCamera
    local margin = CFG.cursorEdgeMargin or 80
    if not cam then return x, y end
    local vx, vy = cam.ViewportSize.X, cam.ViewportSize.Y
    local bias = Fast.cursorBias
    local bx = bias and bias.X or 0
    local by = bias and bias.Y or 0
    local minX, maxX = margin + bx, math.max(margin + bx, vx - margin + bx)
    local minY, maxY = margin + by, math.max(margin + by, vy - margin + by)
    return math.clamp(x, minX, maxX), math.clamp(y, minY, maxY)
end

local function mouseMoveTo(x, y)
    x, y = safeCursorPoint(x, y)
    if type(mousemoveabs) == "function" then
        if pcall(mousemoveabs, x, y) then return true end
    end
    if type(mousemoverel) == "function" then
        local mloc = UserInputService:GetMouseLocation()
        return pcall(mousemoverel, x - mloc.X, y - mloc.Y)
    end
    return false
end

local function mouseClick()
    if type(mouse1click) == "function" then
        if pcall(mouse1click) then return end
    end
    if type(mouse1press) == "function" and type(mouse1release) == "function" then
        pcall(mouse1press)
        pcall(mouse1release)
    end
end

local function rayHitsEnemy(cam, x, y, enemy, character)
    local ray = cam:ScreenPointToRay(x, y)
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = { character }
    local hit = Workspace:Raycast(ray.Origin, ray.Direction * 1000, params)
    return hit and hit.Instance:IsDescendantOf(enemy.model)
end

local function clickEnemy(enemy, character)
    local cam = workspace.CurrentCamera
    if not cam or not enemy.model or not enemy.model.Parent then return end
    local cursor = UserInputService:GetMouseLocation()
    if rayHitsEnemy(cam, cursor.X, cursor.Y, enemy, character) then
        mouseClick()
        return
    end
    -- Try visible part centers. A ray must reach the NPC before anything else.
    for _, part in ipairs(enemy.model:GetDescendants()) do
        if part:IsA("BasePart") and part.Transparency < 1 then
            local point, onScreen = cam:WorldToScreenPoint(part.Position)
            if onScreen and point.Z > 0 and rayHitsEnemy(cam, point.X, point.Y, enemy, character) then
                mouseMoveTo(point.X, point.Y)
                return -- verify the actual cursor ray on a later frame before clicking
            end
        end
    end
end

-- ===== SKILLS (toolbar skill Tool -> SkillConfig -> auto cast) =====
-- SkillClient (PlayerScripts.SkillSystemClient.SkillClient) watches the character
-- for Tools with Attribute SkillTool == true and SkillName = <name>:
--   tool.Activated -> tryCast(mouse location)
-- tryCast raycasts the cursor into the world, clamps to the skill Range and for
-- channel kinds (Beam, Cone) starts a local channel that sends Cast "aim" every
-- 0.1 s until Duration + 0.75 or tool.Deactivated ("stop"); the other kinds cast
-- once (SkillPredict.Cast -> Cast remote). So the bot only has to equip the skill
-- Tool (Humanoid:EquipTool), put the cursor on the enemy (mousemoveabs at
-- WorldToScreenPoint; the camera already faces the enemy) and call
-- tool:Activate(). Skill numbers come from
-- ReplicatedStorage.SkillsInRS.SkillSystem.SkillConfig.Skills[name].
-- ===== SKILLS (toolbar skill Tool -> SkillConfig -> auto cast) =====
-- SkillClient (PlayerScripts.SkillSystemClient.SkillClient) watches the character
-- for Tools with Attribute SkillTool == true and SkillName = <name>:
--   tool.Activated -> tryCast(mouse location)
-- tryCast raycasts the cursor into the world, clamps to the skill Range and for
-- channel kinds (Beam, Cone) starts a local channel that sends Cast "aim" every
-- 0.1 s until Duration + 0.75 or tool.Deactivated ("stop"); the other kinds cast
-- once (SkillPredict.Cast -> Cast remote). So the bot only has to equip the skill
-- Tool (Humanoid:EquipTool), put the cursor on the enemy (mousemoveabs at
-- WorldToScreenPoint; the camera already faces the enemy) and call
-- tool:Activate(). Skill numbers come from
-- ReplicatedStorage.SkillsInRS.SkillSystem.SkillConfig.Skills[name].
-- Skills are ranked by DPS (damage per use / cycle) and AoE footprint; when
-- several enemies are close the biggest AoE skill in reach is picked, otherwise
-- the highest DPS skill in reach.
local Skill = {
    tool = nil, name = nil, def = nil, skills = nil, cfg = nil,
    rows = nil, aoeRows = nil, byName = nil, nextByName = {},
    channel = nil, channelUntil = 0, equipAt = 0,
    cursorBias = nil, calibWant = nil,
    petLoaded = false, petQuery = false, petRemote = false, petList = false, petDefs = false,
    petOwned = nil, petEquipped = nil, petSkillOnly = nil, petAt = 0, petTryAt = 0,
}

function Skill.load()
    if Skill.cfg then return Skill.cfg end
    local ok, cfg = pcall(function()
        local rs = game:GetService("ReplicatedStorage")
        local srs = rs:FindFirstChild("SkillsInRS")
        local sys = srs and srs:FindFirstChild("SkillSystem")
        local mod = sys and sys:FindFirstChild("SkillConfig")
        if not mod then return nil end
        return require(mod)
    end)
    if ok and type(cfg) == "table" and type(cfg.Skills) == "table" then
        Skill.cfg = cfg
        Skill.skills = cfg.Skills
        Skill.buildRanking()
        Skill.hookState()
    end
    return Skill.cfg
end

-- DPS = DamagePerUse / cycle, cycle = Cooldown (+ Duration for channel kinds);
-- DamagePerUse comes from SkillConfig (sums ticks for Zone/Cone/Beam, multiplies
-- Count for Projectile). AoE footprint = ground area covered in studs^2.
function Skill.buildRanking()
    local cfg = Skill.cfg
    if not cfg then return nil end
    local rows = {}
    for name, d in pairs(cfg.Skills) do
        local perUse, multi = 0, false
        local okD, dmg, mul = pcall(function() return cfg.DamagePerUse(d) end)
        if okD and type(dmg) == "number" then perUse, multi = dmg, mul == true end
        if perUse == 0 then
            perUse = (tonumber(d.Damage) or 0) * (tonumber(d.Count) or 1)
            local dur, tick = tonumber(d.Duration), tonumber(d.TickInterval)
            if dur and tick and tick > 0 then
                perUse = (tonumber(d.Damage) or 0) * math.floor(dur / tick + 1e-6)
            end
        end
        local kind = d.Kind or "?"
        local cd = tonumber(d.Cooldown) or 0
        local dur = tonumber(d.Duration) or 0
        local cycle = cd + (((kind == "Beam" or kind == "Cone") and dur) or 0)
        if cycle <= 0 then cycle = 1 end
        local area = 0
        if d.AoE == true then
            local radius, length, width = tonumber(d.Radius) or 0, tonumber(d.Length) or 0, tonumber(d.Width) or 0
            if kind == "Strike" or kind == "Zone" then
                area = math.pi * radius * radius
            elseif kind == "Line" or kind == "Beam" then
                area = length * width
            elseif kind == "Cone" then
                local half = math.rad(tonumber(d.HalfAngleDeg) or 30)
                area = length * length * half
            elseif kind == "Chain" then
                local first = tonumber(d.FirstSearchRadius) or 14
                local jump = tonumber(d.JumpRadius) or 0
                area = math.pi * first * first + (tonumber(d.Jumps) or 1) * math.pi * jump * jump * 0.5
            elseif kind == "Boomerang" then
                area = (tonumber(d.Range) or 0) * 2 * (tonumber(d.HitRadius) or 3)
            else
                area = math.pi * math.max(radius, 1) * math.max(radius, 1)
            end
        end
        rows[#rows + 1] = {
            name = name, kind = kind, cd = cd, dur = dur, perUse = perUse, multi = multi,
            dps = perUse / cycle, area = area, aoe = d.AoE == true,
        }
    end
    table.sort(rows, function(a, b) if a.dps == b.dps then return a.name < b.name end return a.dps > b.dps end)
    for i, r in ipairs(rows) do r.dpsRank = i end
    local aoeRows = {}
    for _, r in ipairs(rows) do aoeRows[#aoeRows + 1] = r end
    table.sort(aoeRows, function(a, b) if a.area == b.area then return a.dps > b.dps end return a.area > b.area end)
    for i, r in ipairs(aoeRows) do r.aoeRank = i end
    Skill.rows, Skill.aoeRows, Skill.byName = rows, aoeRows, {}
    for _, r in ipairs(rows) do Skill.byName[r.name] = r end
    return rows
end

function Skill.logRanking()
    if not Skill.cfg and not Skill.load() then return end
    if not Skill.rows then return end
    local function fmt(list, field, n)
        local parts = {}
        for i = 1, math.min(n, #list) do
            local r = list[i]
            if field == "area" then
                if r.area <= 0 then break end
                parts[#parts + 1] = string.format("#%d %s(%s) area=%.0f dps=%.2f", i, r.name, r.kind, r.area, r.dps)
            else
                parts[#parts + 1] = string.format("#%d %s(%s) dps=%.2f cd=%.1f area=%.0f", i, r.name, r.kind, r.dps, r.cd, r.area)
            end
        end
        return table.concat(parts, " | ")
    end
    teamLog("skillrank", "DPS " .. fmt(Skill.rows, "dps", 12) .. "\nAOE " .. fmt(Skill.aoeRows, "area", 12))
end

-- Sync our per-skill cooldown clocks with the server's State pushes
-- ("cooldown", name, seconds) and ("reject", name, castId, cooldown) so a slow
-- frame or a rejected cast does not make us keep trying to cast.
function Skill.hookState()
    if Skill.stateHooked then return end
    Skill.stateHooked = true
    local ok, ev = pcall(function()
        local rs = game:GetService("ReplicatedStorage")
        local srs = rs:FindFirstChild("SkillsInRS")
        local sys = srs and srs:FindFirstChild("SkillSystem")
        local rem = sys and sys:FindFirstChild("Remotes")
        return rem and rem:FindFirstChild("State")
    end)
    if not (ok and ev) then return end
    pcall(function()
        ev.OnClientEvent:Connect(function(kind, a, b, c)
            local now = os.clock()
            if kind == "cooldown" and type(a) == "string" and type(b) == "number" then
                Skill.nextByName[a] = math.max(Skill.nextByName[a] or 0, now + b)
            elseif kind == "reject" and type(a) == "string" then
                local cd = (type(c) == "number" and c) or 0
                Skill.nextByName[a] = math.max(Skill.nextByName[a] or 0, now + cd + 0.25)
            end
        end)
    end)
end

-- Best aim point for an AoE skill: the alive enemy with the most neighbours
-- inside this skill's footprint (Strike/Zone radius, Chain first search radius,
-- Cone/Beam forward corridor from me through the candidate).
function Skill.clusterAim(alive, def, root)
    local kind = def.Kind or ""
    local radius = tonumber(def.Radius) or 0
    local length = tonumber(def.Length) or 0
    local width = tonumber(def.Width) or 0
    local firstR = tonumber(def.FirstSearchRadius) or 14
    local half = math.rad(tonumber(def.HalfAngleDeg) or 30)
    local best, bestCount, bestDist = nil, 0, math.huge
    local function inFootprint(cp, op)
        local dx, dz = op.X - cp.X, op.Z - cp.Z
        local d = math.sqrt(dx * dx + dz * dz)
        if kind == "Strike" or kind == "Zone" then
            return d <= radius
        elseif kind == "Chain" then
            return d <= firstR
        elseif kind == "Cone" or kind == "Beam" then
            -- the cone/beam apex is the player: measure the enemy from root
            if not root then return false end
            local rx, rz = op.X - root.Position.X, op.Z - root.Position.Z
            local fx, fz = cp.X - root.Position.X, cp.Z - root.Position.Z
            local fm = math.sqrt(fx * fx + fz * fz)
            if fm < 0.01 then return d <= 3 end
            local ux, uz = fx / fm, fz / fm
            local fwd = rx * ux + rz * uz
            local lat = -rx * uz + rz * ux
            if fwd < -1 or fwd > length then return false end
            if kind == "Cone" then
                return math.abs(lat) <= math.tan(half) * math.max(fwd, 0.01)
            end
            return math.abs(lat) <= width / 2 + 2
        end
        return d <= math.max(radius, 3)
    end
    for _, cand in ipairs(alive) do
        local cp = getEnemyPos(cand)
        if cp then
            local count = 0
            for _, other in ipairs(alive) do
                local op = getEnemyPos(other)
                if op and inFootprint(cp, op) then count = count + 1 end
            end
            local myDist = root and (cp - root.Position).Magnitude or 0
            if count > bestCount or (count == bestCount and count > 0 and myDist < bestDist) then
                best, bestCount, bestDist = cand, count, myDist
            end
        end
    end
    return best, bestCount
end

-- usable reach per skill kind (studs); Line/Cone/Beam are aimed with the cursor.
-- Range/Length can be 0 in SkillConfig (e.g. ShockPulse: Range = 0, Radius 13),
-- so 0 falls back to Radius / a default instead of producing reach 0.
function Skill.reach(def)
    if not def then return 0 end
    local kind = def.Kind or ""
    local range = tonumber(def.Range)
    local length = tonumber(def.Length)
    local radius = tonumber(def.Radius)
    if kind == "Chain" then return (def.FirstSearchRadius or 14) + 6 end
    if kind == "Projectile" then return (range and range > 0) and range or 120 end
    if kind == "Strike" then
        local r = (range and range > 0) and range or ((radius and radius > 0) and radius or 50)
        return r * 0.95
    end
    if kind == "Line" or kind == "Cone" or kind == "Beam" then
        return ((length and length > 0) and length or 40) * 0.95
    end
    if kind == "Zone" then return (range and range > 0) and range or 32 end
    if kind == "Boomerang" then return (range and range > 0) and range or 42 end
    return 60
end

-- pick the best usable skill Tool for the current target: highest DPS, unless
-- several enemies are close, where the biggest AoE footprint wins; skills on
-- cooldown (per-name clock in nextByName) or out of reach are skipped
function Skill.pick(char, dist, aoeWanted, now, moving)
    local list = {}
    local backpack = LocalPlayer:FindFirstChildOfClass("Backpack")
    for _, container in ipairs({ char, backpack }) do
        if container then
            for _, child in ipairs(container:GetChildren()) do
                if child:IsA("Tool") and child:GetAttribute("SkillTool") == true then
                    local name = child:GetAttribute("SkillName")
                    local def = name and Skill.skills and Skill.skills[name]
                    -- Beam channels lock movement: never pick one while moving/dodging
                    local blocked = moving and def ~= nil and def.Kind == "Beam"
                    if def and not blocked and now >= (Skill.nextByName[name] or 0) and dist <= Skill.reach(def) then
                        list[#list + 1] = { tool = child, name = name, def = def }
                    end
                end
            end
        end
    end
    if #list == 0 then return nil end
    local function score(e)
        local row = Skill.byName and Skill.byName[e.name]
        if not row then return 0 end
        if aoeWanted then return (row.area or 0) + (row.dps or 0) end
        return row.dps or 0
    end
    table.sort(list, function(a, b) return score(a) > score(b) end)
    return list[1]
end

-- Put the real cursor on a world point as the game reads it. SkillClient casts
-- from ViewportPointToRay(UserInputService:GetMouseLocation()), i.e. viewport
-- space (excludes the top bar), while executor mousemoveabs can differ by the
-- top-bar inset - using WorldToScreenPoint directly made the ray hit above the
-- enemy. So: wanted = WorldToViewportPoint(pos); first move guesses with
-- WorldToScreenPoint, the next call measures where GetMouseLocation() actually
-- landed and stores the bias; every move after that is want + bias. Returns true
-- once the cursor is on the point.
function Skill.aimAt(cam, pos)
    local vp = cam:WorldToViewportPoint(pos)
    if vp.Z <= 0 then return false end
    -- never move the real cursor near the screen edge (KVM edge switch): if the
    -- target is still off-centre because the camera is turning to it, wait.
    local edge = CFG.cursorEdgeMargin or 80
    local vs = cam.ViewportSize
    if vp.X < edge or vp.X > vs.X - edge or vp.Y < edge or vp.Y > vs.Y - edge then
        return false
    end
    local want = Vector2.new(vp.X, vp.Y)
    if not Skill.cursorBias then
        if Skill.calibWant then
            local cur = UserInputService:GetMouseLocation()
            local bias = Vector2.new(cur.X - Skill.calibWant.X, cur.Y - Skill.calibWant.Y)
            Skill.calibWant = nil
            if math.abs(bias.X) < 300 and math.abs(bias.Y) < 300 then
                Skill.cursorBias = bias
                Fast.cursorBias = bias
            end
            return false
        end
        local sp = cam:WorldToScreenPoint(pos)
        mouseMoveTo(sp.X, sp.Y)
        Skill.calibWant = want
        return false
    end
    mouseMoveTo(want.X + Skill.cursorBias.X, want.Y + Skill.cursorBias.Y)
    return true
end

-- Aim point on the target's footprint: cast straight down from above the enemy
-- so the point is on the ground / enemy top at the enemy's X/Z.
function Skill.groundPoint(enemyPos)
    local origin = Vector3.new(enemyPos.X, enemyPos.Y + 6, enemyPos.Z)
    local ok, hit = pcall(function()
        local params = RaycastParams.new()
        params.FilterType = Enum.RaycastFilterType.Exclude
        local char = LocalPlayer.Character
        params.FilterDescendantsInstances = char and { char } or {}
        return Workspace:Raycast(origin, Vector3.new(0, -1, 0) * 60, params)
    end)
    if ok and hit then return hit.Position end
    return enemyPos
end

-- AoE skills: tip the camera to a top-down angle over the target (above and on
-- the player's side, ~65 deg down) before the cursor aim, so the cursor ray
-- lands on the enemy's footprint from above instead of skimming its body.
function Skill.topDownCam(cam, root, ground)
    Fast.lastAimAt = os.clock()
    local height = CFG.skillTopDownHeight or 26
    local flat = root and Vector3.new(root.Position.X - ground.X, 0, root.Position.Z - ground.Z) or nil
    if not flat or flat.Magnitude < 0.5 then flat = Vector3.new(0, 0, 1) end
    flat = flat.Unit
    local origin = ground + Vector3.new(0, height, 0) + flat * (height * 0.45)
    cam.CFrame = CFrame.lookAt(origin, ground)
end

-- ===== PETS (auto equip the best owned pet) =====
-- Pets carry a SkillKey (PetList.Pets[pet].SkillKey, filled in from the second
-- table in PetList); equipping a pet is what gives the toolbar SkillTool.
-- PetMenuClient reads SkillPets.Query:InvokeServer() -> {owned = {pet=true},
-- equipped, skillOnly} and equips with
-- SkillPets.Remote:FireServer({action = "equip", pet = pet, skillOnly = bool});
-- the equipped pet is also LocalPlayer:GetAttribute("Pet").
function Skill.pets()
    if Skill.petLoaded then return Skill.petQuery or nil, Skill.petRemote or nil, Skill.petList or nil end
    Skill.petLoaded = true
    local ok, res = pcall(function()
        local rs = game:GetService("ReplicatedStorage")
        local sp = rs:FindFirstChild("SkillPets")
        if not sp then return nil end
        local q = sp:FindFirstChild("Query")
        local r = sp:FindFirstChild("Remote")
        local list = sp:FindFirstChild("PetList")
        local pets = nil
        local defs = nil
        if list then
            local okL, pl = pcall(function() return require(list) end)
            if okL and type(pl) == "table" and type(pl.Pets) == "table" then
                pets = pl.Pets
                defs = pl
            end
        end
        return { q = q, r = r, pets = pets, defs = defs }
    end)
    if ok and type(res) == "table" then
        Skill.petQuery = res.q or false
        Skill.petRemote = res.r or false
        Skill.petList = res.pets or false
        Skill.petDefs = res.defs or false
    else
        Skill.petQuery, Skill.petRemote, Skill.petList, Skill.petDefs = false, false, false, false
    end
    return Skill.petQuery or nil, Skill.petRemote or nil, Skill.petList or nil
end

function Skill.refreshPets()
    local now = os.clock()
    if now - (Skill.petAt or 0) < 5 then return end
    Skill.petAt = now
    local q = Skill.pets()
    if not q then return end
    local ok, res = pcall(function() return q:InvokeServer() end)
    if ok and type(res) == "table" then
        Skill.petOwned = type(res.owned) == "table" and res.owned or {}
        Skill.petEquipped = type(res.equipped) == "string" and res.equipped or ""
        Skill.petSkillOnly = res.skillOnly == true
    end
end

-- best owned pet: its skill (SkillKey) ranked best for the situation
function Skill.bestPet(aoeWanted)
    if type(Skill.petOwned) ~= "table" or type(Skill.petList) ~= "table" then return nil end
    local best, bestScore = nil, -1
    for pet, has in pairs(Skill.petOwned) do
        if has == true and type(pet) == "string" then
            local info = Skill.petList[pet]
            local key = type(info) == "table" and info.SkillKey or nil
            local row = key and Skill.byName and Skill.byName[key]
            if row then
                local score = row.dps or 0
                if aoeWanted then score = (row.area or 0) + score end
                if score > bestScore then best, bestScore = pet, score end
            end
        end
    end
    return best, bestScore
end

function Skill.ensurePet(aoeWanted)
    Skill.refreshPets()
    local best, bestScore = Skill.bestPet(aoeWanted)
    if not best then return end
    local equipped = LocalPlayer:GetAttribute("Pet") or Skill.petEquipped or ""
    if best == equipped then return end
    -- hysteresis: stay on the current pet unless the ranked alternative is
    -- clearly better in the current mode (stops equip/unequip thrash when the
    -- nearby enemy count flickers around 2)
    local curInfo = type(Skill.petList) == "table" and Skill.petList[equipped] or nil
    local curKey = type(curInfo) == "table" and curInfo.SkillKey or nil
    local curRow = curKey and Skill.byName and Skill.byName[curKey]
    if curRow then
        local curScore = curRow.dps or 0
        if aoeWanted then curScore = (curRow.area or 0) + curScore end
        if (bestScore or 0) < curScore * 1.25 + 1 then return end
    end
    local now = os.clock()
    if now - (Skill.petTryAt or 0) < 2.5 then return end
    local _, remote = Skill.pets()
    if not remote then return end
    Skill.petTryAt = now
    local skillOnly = Skill.petSkillOnly == true
    pcall(function() remote:FireServer({ action = "equip", pet = best, skillOnly = skillOnly }) end)
    teamLog("pet", string.format("equip %s (was %s) skillOnly=%s", tostring(best), tostring(equipped), tostring(skillOnly)), 2)
    Skill.petAt = 0
end

-- Auto hatch: spend PetShards at the lobby pet shop
-- (ReplicatedStorage.PetShop.Hatch:InvokeServer(eggName) -> {ok, pet}) on the egg
-- whose unowned pets still beat what we own in the skill ranking (dpsRank or
-- aoeRank better than the best owned pet's skill). Stops when shards run low or
-- nothing better is left.
function Skill.hatchTick()
    local now = os.clock()
    if now - (Skill.hatchAt or 0) < (CFG.hatchInterval or 1.5) then return end
    Skill.hatchAt = now
    -- only in the main (lobby) place: in the dungeon place PetShop.Hatch can
    -- yield forever and block the caller
    if game.PlaceId ~= 5712833750 then return end
    Skill.load()
    local okRs, rs = pcall(function() return game:GetService("ReplicatedStorage") end)
    local shop = okRs and rs and rs:FindFirstChild("PetShop") or nil
    local hatch = shop and shop:FindFirstChild("Hatch") or nil
    if not hatch then Fast.hatchPending = false return end
    local q = Skill.pets()
    if not q or type(Skill.petList) ~= "table" or type(Skill.petDefs) ~= "table" or type(Skill.petDefs.EGGS) ~= "table" then
        Fast.hatchPending = false
        return
    end
    Skill.refreshPets()
    local owned = type(Skill.petOwned) == "table" and Skill.petOwned or {}
    local pets = Skill.petList
    local bestDps, bestAoe = math.huge, math.huge
    for pet, has in pairs(owned) do
        if has == true then
            local info = pets[pet]
            local row = info and info.SkillKey and Skill.byName and Skill.byName[info.SkillKey]
            if row then
                bestDps = math.min(bestDps, row.dpsRank or math.huge)
                bestAoe = math.min(bestAoe, row.aoeRank or math.huge)
            end
        end
    end
    local shards = tonumber(LocalPlayer:GetAttribute("PetShards")) or 0
    local bestEgg, bestRank = nil, math.huge
    for eggName, egg in pairs(Skill.petDefs.EGGS) do
        local price = tonumber(egg.Price) or math.huge
        if shards >= price + (CFG.hatchReserve or 0) then
            for _, pair in ipairs(egg.Odds or {}) do
                local pet = pair[1]
                if owned[pet] ~= true then
                    local info = pets[pet]
                    local row = info and info.SkillKey and Skill.byName and Skill.byName[info.SkillKey]
                    if row then
                        local dpsR = row.dpsRank or math.huge
                        local aoeR = row.aoeRank or math.huge
                        if dpsR < bestDps or aoeR < bestAoe then
                            local rank = math.min(dpsR, aoeR)
                            if rank < bestRank then bestRank = rank; bestEgg = eggName end
                        end
                    end
                end
            end
        end
    end
    if not bestEgg then
        -- nothing affordable / no unowned pet better than what we own (the
        -- desired item is already ours): the bot may report ready for the dungeon
        if Fast.hatchPending ~= false then
            teamLog("hatch", string.format("done: shards=%d nothing affordable or better left", shards), 5)
        end
        Fast.hatchPending = false
        return
    end
    Fast.hatchPending = true
    if now - (Skill.hatchLogAt or 0) >= 5 then
        Skill.hatchLogAt = now
        teamLog("hatch", string.format("hatching %s shards=%d bestRank=%d", bestEgg, shards, bestRank), 5)
    end
    local ok, res = pcall(function() return hatch:InvokeServer(bestEgg) end)
    if not ok then
        teamLog("hatchres", bestEgg .. " invoke error: " .. tostring(res), 1)
        Skill.hatchAt = now + 8
        return
    end
    if type(res) == "table" and res.ok then
        teamLog("hatchres", string.format("%s got pet=%s shards=%s", bestEgg, tostring(res.pet), tostring(LocalPlayer:GetAttribute("PetShards"))))
        if type(res.pet) == "string" then
            if type(Skill.petOwned) ~= "table" then Skill.petOwned = {} end
            Skill.petOwned[res.pet] = true
        end
    else
        teamLog("hatchres", bestEgg .. " rejected: " .. (type(res) == "table" and tostring(res.err) or tostring(res)), 1)
        Skill.hatchAt = now + 3
    end
    Skill.petAt = 0
    Skill.petTryAt = 0
end

-- throttled diagnostic so a bot that silently stops casting tells us why
function Skill.diag(reason, extra)
    local now = os.clock()
    if now - (Skill.diagAt or 0) < 10 then return end
    Skill.diagAt = now
    teamLog("skill", reason .. (extra and (" " .. extra) or ""), 10)
end

function Skill.tick(root, humanoid, char, enemy, enemyPos, nearEnemies, dodging)
    if not char or not humanoid then return end
    Skill.load()
    local now = os.clock()
    -- 25 Hz is plenty for casting/aiming and keeps the frame light
    if now < (Skill.tickNext or 0) then return end
    Skill.tickNext = now + 0.04
    local aoeWanted = (nearEnemies or 0) >= 2
    -- auto equip the best pet (its SkillKey is the skill the toolbar Tool casts)
    Skill.ensurePet(aoeWanted)
    -- an active channel (Beam/Cone) keeps the cursor on the enemy until it ends;
    -- a Beam locks movement, so it is released as soon as a dodge needs to move
    if Skill.channel then
        local def = Skill.def
        local kind = def and def.Kind or ""
        local inRange = false
        if enemyPos and root then
            local dx, dz = enemyPos.X - root.Position.X, enemyPos.Z - root.Position.Z
            inRange = math.sqrt(dx * dx + dz * dz) <= Skill.reach(def)
        end
        local keep = (kind == "Beam" or kind == "Cone") and inRange and now < Skill.channelUntil and enemyPos ~= nil
            and (kind ~= "Beam" or not dodging)
        if keep then
            local cam = workspace.CurrentCamera
            if cam then Skill.aimAt(cam, enemyPos) end
            return
        end
        if Skill.tool then pcall(function() Skill.tool:Deactivate() end) end
        Skill.channel = nil
    end
    if not enemy or not enemyPos or not root then
        Skill.diag("no-target", "root=" .. tostring(root ~= nil) .. " enemy=" .. tostring(enemy ~= nil) .. " epos=" .. tostring(enemyPos ~= nil))
        return
    end
    local dx, dz = enemyPos.X - root.Position.X, enemyPos.Z - root.Position.Z
    local dist = math.sqrt(dx * dx + dz * dz)
    local picked = Skill.pick(char, dist, aoeWanted, now, dodging)
    if not picked then
        local parts = {}
        local backpack = LocalPlayer:FindFirstChildOfClass("Backpack")
        for _, container in ipairs({ char, backpack }) do
            if container then
                for _, ch in ipairs(container:GetChildren()) do
                    if ch:IsA("Tool") then
                        local nm = ch:GetAttribute("SkillName")
                        local d2 = nm and Skill.skills and Skill.skills[nm]
                        parts[#parts + 1] = string.format("%s[st=%s nm=%s %s reach=%.0f in=%s next=%.1f]",
                            tostring(ch.Name), tostring(ch:GetAttribute("SkillTool")), tostring(nm),
                            d2 and tostring(d2.Kind) or "?", d2 and Skill.reach(d2) or -1, container.Name,
                            (Skill.nextByName[nm or ""] or 0) - now)
                    end
                end
            end
        end
        Skill.diag(string.format("no-pick dist=%.1f aoe=%s dodge=%s", dist, tostring(aoeWanted), tostring(dodging)), table.concat(parts, " | "))
        return
    end
    local tool, name, def = picked.tool, picked.name, picked.def
    if tool ~= Skill.tool or name ~= Skill.name then
        Skill.tool, Skill.name, Skill.def = tool, name, def
        local row = Skill.byName and Skill.byName[name]
        teamLog("skill", string.format("tool=%s skill=%s kind=%s cd=%s reach=%.0f%s",
            tostring(tool.Name), name, tostring(def.Kind), tostring(def.Cooldown), Skill.reach(def),
            row and string.format(" dpsRank=%d aoeRank=%d dps=%.2f area=%.0f", row.dpsRank or 0, row.aoeRank or 0, row.dps, row.area) or ""), 2)
    end
    if tool.Parent ~= char then
        pcall(function() humanoid:EquipTool(tool) end)
        Skill.equipAt = now
        return
    end
    if now - Skill.equipAt < 0.3 then return end
    -- AoE: aim at the enemy with the most neighbours inside the skill footprint
    Skill.cluster = nil
    if def.AoE == true then
        local alive = {}
        for _, e in ipairs(scanEnemies()) do
            if isAlive(e) then alive[#alive + 1] = e end
        end
        if #alive > 1 then
            local cand, count = Skill.clusterAim(alive, def, root)
            if cand then
                local cp = getEnemyPos(cand)
                -- only aim at the cluster candidate when it projects inside the
                -- safe cursor area (not off to the screen edge); otherwise keep
                -- the camera target as the aim point
                local keep = false
                local camc = workspace.CurrentCamera
                if cp and camc then
                    local cvp = camc:WorldToViewportPoint(cp)
                    local m2 = (CFG.cursorEdgeMargin or 80) + 20
                    local cvs = camc.ViewportSize
                    keep = cvp.Z > 0 and cvp.X >= m2 and cvp.X <= cvs.X - m2
                        and cvp.Y >= m2 and cvp.Y <= cvs.Y - m2
                end
                if cp and keep then
                    enemyPos = cp
                    Skill.cluster = count
                end
            end
        end
    end
    local cam = workspace.CurrentCamera
    if not cam then return end
    local kind = def.Kind or "Projectile"
    local aimPos = enemyPos
    if def.AoE == true and kind ~= "Beam" and kind ~= "Cone" then
        -- AoE: top-down angle over the target first, then click the footprint
        aimPos = Skill.groundPoint(enemyPos)
        Skill.topDownCam(cam, root, aimPos)
    end
    if not Skill.aimAt(cam, aimPos) then return end
    local cd = tonumber(def.Cooldown) or 2
    local nextAt = now + cd + 0.2
    if kind == "Beam" or kind == "Cone" then
        Skill.channel = name
        Skill.channelUntil = now + (tonumber(def.Duration) or 1) + 0.5
        nextAt = Skill.channelUntil + cd
    end
    Skill.nextByName[name] = nextAt
    pcall(function() tool:Activate() end)
    teamLog("skill", string.format("cast %s %s dist=%.1f reach=%.1f%s%s cluster=%d", name, kind, dist, Skill.reach(def), def.AoE and " topdown" or "", dodging and " while-dodge" or "", Skill.cluster or 0), 2)
end

-- ===== MAIN LOOP =====

local WIP_ARROW_NAMES = { "wipArrowShaft", "wipArrowFin1", "wipArrowFin2" }
local loopConnection = nil
local walkSpeedConnection = nil
local walkSpeedActive = true

-- Track the humanoid's WalkSpeed. Do NOT force CFG.walkSpeed any more: animal
-- variants have different WalkSpeed/JumpPower and the LeftShift sprint (char
-- RunHandler) flips 16/30 + 55/60 - only the dungeon place (human form) keeps
-- the old forced 30.
local function watchWalkSpeed(character)
    if walkSpeedConnection then walkSpeedConnection:Disconnect(); walkSpeedConnection = nil end
    task.spawn(function()
        local humanoid = character:WaitForChild("Humanoid", 15)
        if not walkSpeedActive or character ~= LocalPlayer.Character or not humanoid or not humanoid:IsA("Humanoid") then return end
        local pending = false
        local function restore()
            if pending then return end
            pending = true
            task.defer(function()
                pending = false
                if not walkSpeedActive or character ~= LocalPlayer.Character or not humanoid.Parent or humanoid.Health <= 0 then return end
                Fast.liveWalkSpeed = humanoid.WalkSpeed
                if game.PlaceId == 119326657442704 and humanoid.WalkSpeed ~= CFG.walkSpeed then
                    local ok, err = pcall(function() humanoid.WalkSpeed = CFG.walkSpeed end)
                    if not ok then warn("[WIP] Could not restore WalkSpeed: " .. tostring(err)) end
                end
            end)
        end
        walkSpeedConnection = humanoid:GetPropertyChangedSignal("WalkSpeed"):Connect(restore)
        restore()
    end)
end
local espAccum = 0
local controlAccum = 0
local stuckCheckAccum = 0
local movementPaused = false

local function pauseMovement(humanoid, root)
    if not movementPaused then
        movementPaused = true
        if humanoid and root then humanoid:MoveTo(root.Position) end
    end
end

local function cleanupWipInstances()
    for _, name in ipairs(WIP_ARROW_NAMES) do
        local old = Workspace:FindFirstChild(name)
        if old then old:Destroy() end
    end
end

dungeonEntrancePart = function()
    local entrance = Workspace:FindFirstChild("DungeonEntrance")
    if not entrance then return nil end
    local trigger = entrance:FindFirstChild("PadTrigger")
    if trigger and trigger:IsA("BasePart") then return trigger end
    return nil
end

isOutsideDungeon = function(root, pad)
    local map = getCurrentMap()
    if not map then return true end
    if not root or not pad or not mapCenters then return false end
    local nearestMap = math.huge
    for _, center in pairs(mapCenters) do
        nearestMap = math.min(nearestMap, (root.Position - center).Magnitude)
    end
    return (root.Position - pad.Position).Magnitude < nearestMap
end

local lastDungeonJump = 0
local stillPosition = nil
local stillSince = nil
local teleportLastPos = nil
local function jumpWhileWaitingAtPad(root, humanoid, pad)
    if not autoDungeonEnabled or not root or not humanoid or humanoid.Health <= 0 or not pad then
        stillPosition, stillSince = nil, nil
        return
    end
    local offset = root.Position - pad.Position
    local horizontalDistance = Vector3.new(offset.X, 0, offset.Z).Magnitude
    local nearby = math.max(pad.Size.X, pad.Size.Z) / 2 + 8
    if horizontalDistance > nearby or math.abs(offset.Y) > 15 then
        stillPosition, stillSince = nil, nil
        return
    end
    local now = os.clock()
    if not stillPosition or (root.Position - stillPosition).Magnitude > 1 then
        stillPosition, stillSince = root.Position, now
        return
    end
    if now - stillSince < 6 or now - lastDungeonJump < 10 then return end
    if type(coordination.presence) ~= "table" or not coordination.presenceReceivedAt
        or now - coordination.presenceReceivedAt > 5 then return end
    local myId = tostring(LocalPlayer.UserId)
    for id, peer in pairs(coordination.presence) do
        if id ~= myId and team[tonumber(id)] ~= nil and peer.ready and peer.place == game.PlaceId
            and peer.job == game.JobId and type(peer.age) == "number" and peer.age <= 7
            and type(peer.observations) == "table" then
            local seen = peer.observations[myId]
            if type(seen) == "table" and type(seen[1]) == "number" and type(seen[2]) == "number" and type(seen[3]) == "number" then
                local observed = Vector3.new(seen[1], seen[2], seen[3])
                if (root.Position - observed).Magnitude > 5 then
                    lastDungeonJump = now
                    stillPosition, stillSince = nil, nil
                    humanoid.Jump = true
                    print("[WIP] Jumping to resync dungeon pad position.")
                    return
                end
            end
        end
    end
end

-- Give each roster index a different cell, with a stable per-account jitter.
local function dungeonPadOffset(count, rank, width, depth, seed)
    local insetX = math.min(1.5, width * 0.2)
    local insetZ = math.min(1.5, depth * 0.2)
    local usableX, usableZ = math.max(0, width - insetX * 2), math.max(0, depth - insetZ * 2)
    local aspect = math.max(0.1, usableX) / math.max(0.1, usableZ)
    local columns = math.clamp(math.ceil(math.sqrt(count * aspect)), 1, count)
    local rows = math.ceil(count / columns)
    local col, row = (rank - 1) % columns, math.floor((rank - 1) / columns)
    local rng = Random.new(seed)
    local x = ((col + 0.5 + rng:NextNumber(-0.15, 0.15)) / columns - 0.5) * usableX
    local z = ((row + 0.5 + rng:NextNumber(-0.15, 0.15)) / rows - 0.5) * usableZ
    return x, z
end
-- END DUNGEON PAD OFFSET

local function dungeonRosterRank()
    local roster = {}
    for id, index in pairs(team) do roster[#roster + 1] = { id = id, index = index } end
    table.sort(roster, function(a, b)
        if a.index ~= b.index then return a.index < b.index end
        return a.id < b.id
    end)
    local rank
    for i, member in ipairs(roster) do if member.id == LocalPlayer.UserId then rank = i; break end end
    return #roster, rank
end

local function dungeonPadTarget(pad)
    local count, rank = dungeonRosterRank()
    if not rank then return nil end
    local seed = LocalPlayer.UserId % 2147483647
    for i = 1, #game.JobId do seed = (seed * 31 + string.byte(game.JobId, i)) % 2147483647 end
    local x, z = dungeonPadOffset(count, rank, pad.Size.X, pad.Size.Z, seed)
    return pad.CFrame:PointToWorldSpace(Vector3.new(x, 0, z))
end

-- Waiting slots are distributed around the pad instead of sharing an approach point.
local function dungeonStageOffset(count, rank, radius, seed)
    local base = Random.new(seed):NextNumber(0, math.pi * 2)
    local angle = base + (rank - 1) * math.pi * 2 / count
    return math.cos(angle) * radius, math.sin(angle) * radius
end
-- END DUNGEON STAGE OFFSET

local function dungeonStageTarget(pad, radius)
    local count, rank = dungeonRosterRank()
    if not rank then return nil end
    local seed = 1
    for i = 1, #game.JobId do seed = (seed * 31 + string.byte(game.JobId, i)) % 2147483647 end
    local x, z = dungeonStageOffset(count, rank, radius + 4, seed)
    return Vector3.new(pad.Position.X + x, pad.Position.Y, pad.Position.Z + z)
end

local function moveToDungeonPad(root, humanoid, pad, dt)
    hideArrow()
    currentGoal = nil
    disarmWeaponTouch()
    releaseCamera()
    if privateTestEnabled or coordination.privateTest then
        coordination.dungeonStatus = "Private server test: dungeon paused"
        pauseMovement(humanoid, root)
        return
    end
    if not autoDungeonEnabled then
        coordination.dungeonStatus = "Auto Dungeon off"
        pauseMovement(humanoid, root)
        return
    end
    if not pad then
        coordination.dungeonStatus = "Waiting for DungeonEntrance.PadTrigger"
        pauseMovement(humanoid, root)
        return
    end
    jumpWhileWaitingAtPad(root, humanoid, pad)
    if game.PlaceId == 5712833750 and (not coordination.allPresent
        or (not coordination.usingPublic and (not coordination.privateChecked or os.clock() - coordination.privateChecked > 20))
        or coordination.routeJob ~= game.JobId) then
        coordination.dungeonStatus = coordination.routeStatus or "Waiting for server selection"
        pauseMovement(humanoid, root)
        return
    end
    if not coordination.ready or not teamLeader or team[LocalPlayer.UserId] == nil then
        coordination.dungeonStatus = "Waiting for all selected accounts"
        pauseMovement(humanoid, root)
        return
    end

    local center = pad.Position
    local radius = math.max(pad.Size.X, pad.Size.Z) / 2
    local stagingRadius = radius + 8
    local allNearby = true
    for id in pairs(team) do
        local member = Players:GetPlayerByUserId(id)
        local memberRoot = member and member.Character and member.Character:FindFirstChild("HumanoidRootPart")
        if not memberRoot then allNearby = false; break end
        local offset = memberRoot.Position - center
        if Vector3.new(offset.X, 0, offset.Z).Magnitude > stagingRadius then allNearby = false; break end
    end

    local target = center
    if not allNearby then
        coordination.dungeonStatus = "Gathering team at dungeon pad"
        target = dungeonStageTarget(pad, radius)
        if not target then
            coordination.dungeonStatus = "Waiting for local roster index"
            pauseMovement(humanoid, root)
            return
        end
        local remaining = target - root.Position
        if Vector3.new(remaining.X, 0, remaining.Z).Magnitude <= 1 then
            pauseMovement(humanoid, root)
            return
        end
    else
        target = dungeonPadTarget(pad)
        if not target then
            coordination.dungeonStatus = "Waiting for local roster index"
            pauseMovement(humanoid, root)
            return
        end
        coordination.dungeonStatus = "Team ready: spreading out on dungeon pad"
        -- Fast start: the party leader (first player on the pad) picks the
        -- configured world (CFG.partyWorld, clamped to reached) and presses
        -- START once the whole roster is in the party -- no 20 s wait.
        local rosterCount = dungeonRosterRank()
        local party, remote = Fast.party, Fast.partyRemote
        if remote and party and type(party.members) == "table" and #party.members > 0 then
            local nowParty = os.clock()
            if party.leader == LocalPlayer.UserId and not party.launching then
                if #party.members < rosterCount then
                    coordination.dungeonStatus = string.format("Party %d/%d (waiting for team)", #party.members, rosterCount)
                else
                    local reached = tonumber(party.reached) or 1
                    local want = math.clamp(tonumber(CFG.partyWorld) or 0, 0, reached)
                    if want > 0 and tonumber(party.world) ~= want and nowParty - (Fast.partyWorldAt or 0) >= 0.7 then
                        Fast.partyWorldAt = nowParty
                        pcall(function() remote:FireServer("world", want) end)
                        teamLog("party", string.format("world -> %d (%s) members=%d", want, tostring(party.worlds and party.worlds[want] or "?"), #party.members), 3)
                    elseif (want == 0 or tonumber(party.world) == want) and nowParty - (Fast.partyStartAt or 0) >= 6 then
                        Fast.partyStartAt = nowParty
                        pcall(function() remote:FireServer("start") end)
                        teamLog("party", string.format("start fired world=%s reached=%s members=%d", tostring(party.world), tostring(party.reached), #party.members), 3)
                    end
                end
            else
                coordination.dungeonStatus = "Waiting for party leader to start"
            end
        end
        local remaining = target - root.Position
        if Vector3.new(remaining.X, 0, remaining.Z).Magnitude <= 1 then
            pauseMovement(humanoid, root)
            return
        end
    end
    movementPaused = false
    controlAccum = controlAccum + dt
    if controlAccum >= CFG.controlInterval then
        controlAccum = 0
        humanoid:MoveTo(Vector3.new(target.X, root.Position.Y, target.Z))
    end
end

local function step(dt)
    if not Fast.partyHooked then Fast.hookParty() end
    -- perf probe: sampled frame time over 10 s windows (see the perf log tag)
    Fast.frames = Fast.frames + 1
    Fast.accum = Fast.accum + dt
    if Fast.accum >= 10 then
        local fps = Fast.frames / Fast.accum
        teamLog("perf", string.format("fps=%.1f dt=%.3fms", fps, Fast.accum / Fast.frames * 1000), 10)
        -- adaptive refresh rates: slow devices get lighter ESP / control loops
        if fps < 40 then
            CFG.espInterval, CFG.controlInterval = 0.5, 0.25
        elseif fps >= 50 then
            CFG.espInterval, CFG.controlInterval = 0.25, 0.2
        end
        Fast.frames, Fast.accum = 0, 0
    end
    local char = LocalPlayer.Character
    local root = char and char:FindFirstChild("HumanoidRootPart") or nil
    local humanoid = char and char:FindFirstChildOfClass("Humanoid") or nil
    -- teleport detector: the game auto-teleports the party into the next area
    -- after a timeout (and on wave transitions); log big position jumps
    if root then
        local tpNow = root.Position
        if teleportLastPos then
            local jump = (tpNow - teleportLastPos).Magnitude
            if jump > 60 then
                teamLog("teleport", string.format("from=(%.0f,%.0f) to=(%.0f,%.0f) dist=%.0f phase=%s", teleportLastPos.X, teleportLastPos.Z, tpNow.X, tpNow.Z, jump, tostring(coordination.phase)), 1)
            end
        end
        teleportLastPos = tpNow
    end
    -- Use the same root position as the path blocker, and escape even when a
    -- team or dungeon wait would otherwise hold the character in place.
    local emergencyDodge = botEnabled and root and humanoid and humanoid.Health > 0
        and getDodgeGoal(root.Position) or nil

    -- PvP: keep the LeftShift sprint on while chasing the target; morph into the
    -- preferred animal variant (gamepass > event > normal)
    if CFG.pvpEnabled and game.PlaceId == 5712833750 and humanoid and humanoid.Health > 0 and not emergencyDodge then
        Fast.pvpSprint(humanoid)
        Fast.pvpMorphTick()
    end

    -- Hatch gate BEFORE the wait-for-team pause: a bot waiting for the team
    -- must still walk to the Pet Shop and spend its PetShards (hatchPending).
    if botEnabled and root and humanoid and not emergencyDodge and game.PlaceId == 5712833750 and Fast.hatchPending then
        local spot = Fast.petShopSpot and Fast.petShopSpot() or nil
        if spot then
            local hx, hz = spot.X - root.Position.X, spot.Z - root.Position.Z
            if math.sqrt(hx * hx + hz * hz) > 8 then
                coordination.phase = "pet shop"
                hideArrow()
                currentGoal = nil
                movementPaused = false
                humanoid:MoveTo(spot)
            else
                coordination.phase = "hatching"
                pauseMovement(humanoid, root)
            end
            coordination.dungeonStatus = "Hatching: spending PetShards"
            return
        end
    end

    -- wait-for-team after teleport must not block forever when a roster member is
    -- elsewhere (e.g. a PvP/probe account): clear it after 25 s
    if coordination.waitForTeam and coordination.waitForTeamAt and os.clock() - coordination.waitForTeamAt > 25 then
        coordination.waitForTeam = false
    end
    if not botEnabled or (not emergencyDodge and coordination.waitForTeam and coordination.url ~= "" and coordination.token ~= "") then
        coordination.phase = not botEnabled and "bot paused" or "waiting for team after teleport"
        hideArrow()
        currentGoal = nil
        disarmWeaponTouch()
        releaseCamera()
        pauseMovement(humanoid, root)
        if botEnabled then
            local pad = dungeonEntrancePart()
            if pad and isOutsideDungeon(root, pad) then jumpWhileWaitingAtPad(root, humanoid, pad) end
        end
        clearAllESP()
        return
    end

    local origin = nil
    if root then
        local torso = char:FindFirstChild("UpperTorso") or char:FindFirstChild("Torso")
        origin = (torso and torso:IsA("BasePart")) and torso.Position or root.Position
    end

    local pad = dungeonEntrancePart()
    -- Hatch gate: in the main place, while PetShards can still be spent
    -- (Fast.hatchPending), walk to the Pet Shop first. The server rejects
    -- PetShop.Hatch with "Go to the Pet Shop to hatch eggs." when far away.
    if game.PlaceId == 5712833750 and origin and humanoid and not emergencyDodge and Fast.hatchPending then
        local shop = Workspace:FindFirstChild("PetShop")
        local spot = nil
        if shop then
            for _, name in ipairs({ "Pedestal", "RobotPedestal" }) do
                local ped = shop:FindFirstChild(name)
                local prompt = ped and ped:FindFirstChild("ShopPrompt")
                local part = prompt and prompt.Parent
                if part and part:IsA("BasePart") then spot = part.Position break end
                if ped and ped:IsA("BasePart") then spot = ped.Position break end
            end
        end
        if spot then
            local hx, hz = spot.X - root.Position.X, spot.Z - root.Position.Z
            if math.sqrt(hx * hx + hz * hz) > 8 then
                coordination.phase = "pet shop"
                hideArrow()
                currentGoal = nil
                movementPaused = false
                humanoid:MoveTo(spot)
            else
                coordination.phase = "hatching"
                pauseMovement(humanoid, root)
            end
            coordination.dungeonStatus = "Hatching: spending PetShards"
            espAccum = espAccum + dt
            if espAccum >= CFG.espInterval then
                espAccum = 0
                updateMapLabel()
            end
            return
        end
    end
    if origin and humanoid and not emergencyDodge and isOutsideDungeon(root, pad)
        and not (CFG.pvpEnabled and game.PlaceId == 5712833750) then
        coordination.phase = autoDungeonEnabled and "dungeon entrance" or "unknown map; dungeon off"
        moveToDungeonPad(root, humanoid, pad, dt)
        espAccum = espAccum + dt
        if espAccum >= CFG.espInterval then
            espAccum = 0
            updateMapLabel()
        end
        return
    end
    coordination.dungeonStatus = nil
    movementPaused = false

    -- decide goal (reused for 0.08 s unless the emergency dodge takes over)
    if origin and humanoid and humanoid.Health > 0 then
        if emergencyDodge then
            currentGoal = emergencyDodge
            Fast.goalAt = nil
        else
            local gnow = os.clock()
            if not Fast.goalAt or gnow - Fast.goalAt >= 0.08 then
                Fast.cachedGoal = decideGoal(origin, humanoid)
                Fast.goalAt = gnow
            end
            currentGoal = Fast.cachedGoal
        end
    else
        currentGoal = nil
        Fast.goalAt = nil
    end
    currentGoal = avoidBlockedGoal(currentGoal, root and root.Position, origin)
    coordination.phase = currentGoal and currentGoal.kind or (followEnabled and "idle: no target" or "idle: follow off")

    -- Dodge responsiveness probe: if a dodge goal is active but the character
    -- moves far less than walkSpeed allows in 0.5 s (stall or oscillation),
    -- log why (walk speed, velocity, humanoid state, attack age) and try an
    -- alternate escape rotated off the blocked direction plus a jump, so a
    -- blocked or oscillating dodge still resolves. The alternate direction is
    -- kept for dodgeStuckAltSeconds and flips side on every attempt.
    -- (getDodgeGoal goals carry fixed = true; orbit goals move with the bot every
    -- frame so their distance to goal never shrinks and must not be probed here)
    local dodgeWatch = Dodge.watch
    if root and humanoid and currentGoal and currentGoal.kind == "dodge" and currentGoal.fixed and currentGoal.pos then
        local now = os.clock()
        local p = root.Position
        if dodgeWatch.altUntil and now < dodgeWatch.altUntil and dodgeWatch.altDir then
            currentGoal = {
                kind = "dodge",
                fixed = true,
                pos = Vector3.new(p.X + dodgeWatch.altDir.X * CFG.dodgeStuckStep, p.Y, p.Z + dodgeWatch.altDir.Z * CFG.dodgeStuckStep),
            }
        end
        local goalPos = currentGoal.pos
        local dgoalNow = (goalPos - p).Magnitude
        if not dodgeWatch.since then
            dodgeWatch.since, dodgeWatch.pos, dodgeWatch.logged, dodgeWatch.dgoal = now, p, false, dgoalNow
        else
            local elapsed = now - dodgeWatch.since
            if elapsed >= (CFG.dodgeStuckWindow or 0.4) then
                local moved = (p - dodgeWatch.pos).Magnitude
                local dgoal = dgoalNow
                -- progress toward the goal (not raw travel): walking around in
                -- place or flipping between two hazards shows no progress
                local progress = (dodgeWatch.dgoal or dgoal) - dgoal
                if dgoal > 3 and progress < (humanoid.WalkSpeed or CFG.walkSpeed) * elapsed * 0.4 then
                    if not dodgeWatch.logged then
                        dodgeWatch.logged = true
                        local vel = root.AssemblyLinearVelocity or root.Velocity
                        local speed = vel and math.sqrt(vel.X * vel.X + vel.Z * vel.Z) or 0
                        local state = "?"
                        local okState, st = pcall(function() return humanoid:GetState().Name end)
                        if okState and type(st) == "string" then state = st end
                        teamLog("dodge-stuck", string.format(
                            "moved=%.1f in=%.2fs gain=%.1f speed=%.0f ws=%.0f state=%s pos=(%.1f,%.1f) goal=(%.1f,%.1f) dgoal=%.1f swingAge=%.2f",
                            moved, elapsed, progress, speed, humanoid.WalkSpeed or 0, state, p.X, p.Z,
                            goalPos.X, goalPos.Z, dgoal, now - (Combat.last or 0)), 1)
                    end
                    local dir = goalPos - p
                    dir = Vector3.new(dir.X, 0, dir.Z)
                    if dir.Magnitude > 0.01 then
                        dir = dir.Unit
                        dodgeWatch.flip = -(dodgeWatch.flip or 1)
                        local ang = dodgeWatch.flip * math.rad(CFG.dodgeStuckAngle or 50)
                        local cosA, sinA = math.cos(ang), math.sin(ang)
                        dodgeWatch.altDir = Vector3.new(dir.X * cosA - dir.Z * sinA, 0, dir.X * sinA + dir.Z * cosA)
                        dodgeWatch.altUntil = now + (CFG.dodgeStuckAltSeconds or 0.6)
                        pcall(function() humanoid.Jump = true end)
                        currentGoal = {
                            kind = "dodge",
                            fixed = true,
                            pos = Vector3.new(p.X + dodgeWatch.altDir.X * CFG.dodgeStuckStep, p.Y, p.Z + dodgeWatch.altDir.Z * CFG.dodgeStuckStep),
                        }
                    end
                elseif progress >= (humanoid.WalkSpeed or CFG.walkSpeed) * elapsed * 0.4 then
                    dodgeWatch.logged = false
                end
                dodgeWatch.since, dodgeWatch.pos, dodgeWatch.dgoal = now, p, dgoal
            end
        end
    else
        dodgeWatch.since = nil
        dodgeWatch.altUntil = nil
        dodgeWatch.altDir = nil
    end

    -- keep the weapon touch watcher armed only while chasing a weapon
    if currentGoal and currentGoal.kind == "weapon" then
        -- armed by decideGoal
    else
        disarmWeaponTouch()
    end

    -- attack my assigned enemy when in melee range (skip while escaping a circle;
    -- a dodge_wait is already outside the circle, so keep fighting from there)
    if not (currentGoal and currentGoal.kind == "dodge") then
        doAttack(myEnemy(), root)
    end

    -- aim camera at the current target (smooth)
    local enemy = myEnemy()
    local enemyPos = enemy and getEnemyPos(enemy) or nil
    -- weapon + skill reach: an enemy inside either is an aim target so the
    -- camera faces it (the skill aim is cursor based: WorldToScreenPoint)
    local profile = Combat.current(root and root.Parent)
    local aimReach = math.max((profile and profile.range) or CFG.clickRange, Skill.reach(Skill.def))
    local aimAtEnemy = aimClickEnabled and root and enemyPos
        and (enemyPos - root.Position).Magnitude <= aimReach
    local aimTarget = aimAtEnemy and enemyPos
        or (currentGoal and currentGoal.kind ~= "dodge_wait" and currentGoal.pos or nil)
    if not aimTarget and enemy then
        aimTarget = getEnemyPos(enemy)
    end
    if aimTarget then
        faceWorld(aimTarget)
    else
        releaseCamera()
    end

    -- skill cast (replaces the old mouse-click-on-enemy): [J] toggles; the best
    -- skill Tool in the toolbar (DPS, or AoE when enemies are grouped) is
    -- equipped and activated with the cursor on the assigned enemy. Movement is
    -- independent of casting: while dodging only skills usable while moving are
    -- allowed (instant casts, and Cone keeps walking; Beam locks movement).
    if aimClickEnabled then
        local nearEnemies = 0
        if root and enemy then
            for _, e in ipairs(scanEnemies()) do
                if isAlive(e) then
                    local ep = getEnemyPos(e)
                    if ep and (ep - root.Position).Magnitude <= 25 then
                        nearEnemies = nearEnemies + 1
                    end
                end
            end
        end
        local dodging = currentGoal ~= nil and currentGoal.kind == "dodge"
        Skill.tick(root, humanoid, char, enemy, enemyPos, nearEnemies, dodging)
    else
        Skill.diag("cast toggle off ([J])")
    end

    -- arrow
    if currentGoal then
        local dir = goalDirection(origin, currentGoal)
        if dir then
            updateArrow(origin, dir, goalColor(currentGoal))
        else
            hideArrow()
        end
    else
        hideArrow()
    end

    -- anti-stuck (throttled position check)
    stuckCheckAccum = stuckCheckAccum + dt
    if stuckCheckAccum >= CFG.stuckCheckInterval then
        stuckCheckAccum = 0
        if currentGoal and currentGoal.kind ~= "dodge_wait" and currentGoal.pos and root and humanoid then
            local pos = root.Position
            if lastPos then
                local moved = (pos - lastPos).Magnitude
                if moved < CFG.stuckMoveThreshold then
                    stuckTime = stuckTime + CFG.stuckCheckInterval
                else
                    stuckTime = 0
                end
            end
            lastPos = pos

            if stuckTime >= CFG.stuckTimeThreshold then
                stuckTime = 0
                humanoid.Jump = true
                local dir = currentGoal.pos - pos
                dir = Vector3.new(dir.X, 0, dir.Z)
                if dir.Magnitude < 0.1 then dir = Vector3.new(1, 0, 0) end
                dir = dir.Unit
                local side = Vector3.new(-dir.Z, 0, dir.X)
                local escapes = { side, -side, -dir }
                recoveryIndex = recoveryIndex + 1
                recoveryDir = escapes[((recoveryIndex - 1) % 3) + 1]
                recoveryUntil = os.clock() + CFG.stuckRecoverTime
            end
        else
            lastPos = nil
            stuckTime = 0
        end
    end

    -- autowalk (throttled)
    controlAccum = controlAccum + dt
    if controlAccum >= CFG.controlInterval then
        controlAccum = 0
        controlBot(humanoid, root)
    end

    -- enemy/pickup ESP (throttled)
    espAccum = espAccum + dt
    if espAccum >= CFG.espInterval then
        espAccum = 0
        updateESP()
    end
end

local function start()
    cleanupWipInstances()
    buildTeamUI()
    initControls()
    buildArrow()
    initZoneWatch()
    if LocalPlayer.Character then watchWalkSpeed(LocalPlayer.Character) end
    espAccum = 0
    controlAccum = 0

    if loopConnection then
        loopConnection:Disconnect()
    end
    loopConnection = RunService.RenderStepped:Connect(step)
end

stopWip = function()
    updaterActive = false
    walkSpeedActive = false
    if walkSpeedConnection then walkSpeedConnection:Disconnect(); walkSpeedConnection = nil end
    teamEnv.WipCoordinationGeneration = coordinationGeneration + 1
    if loopConnection then loopConnection:Disconnect(); loopConnection = nil end
    if inputConnection then inputConnection:Disconnect(); inputConnection = nil end
    for _, connection in ipairs(lifecycleConnections) do connection:Disconnect() end
    disarmWeaponTouch()
    clearAllESP()
    releaseCamera()
    cleanupWipInstances()
    local char = LocalPlayer.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    local root = char and char:FindFirstChild("HumanoidRootPart")
    if hum and root then hum:MoveTo(root.Position) end
    if Combat.held and type(keyrelease) == "function" then pcall(keyrelease, CFG.attackKey) end
    local core = game:GetService("CoreGui")
    for _, name in ipairs({"wipTeamUI", "wipStatus", "wipPrivateServers"}) do
        local gui = core:FindFirstChild(name)
        if gui then gui:Destroy() end
    end
    if lifecycleEnv.WipStop == stopWip then lifecycleEnv.WipStop = nil end
    print("[WIP] Stopped current copy.")
end
lifecycleEnv.WipStop = stopWip

-- ===== AUTO UPDATER =====
-- Compare normalized source so Git's line endings do not cause reload loops.
local function selectUpdate(source, installed)
    if type(source) ~= "string" or not source:find("Toy Dinos helper", 1, true) then
        return nil, "invalid WIP source"
    end
    if type(installed) ~= "string" or installed == "" then return nil, "installed copy unavailable" end
    if source:gsub("\r\n", "\n") == installed:gsub("\r\n", "\n") then return nil, "unchanged" end
    local ok, chunk, err = pcall(loadstring, source)
    if not ok or type(chunk) ~= "function" then return nil, "compile failed: " .. tostring(err or chunk) end
    return chunk
end
-- END AUTO UPDATE SELECTOR

local function fetchUpdate(url)
    local requestFn = request or http_request or (syn and syn.request)
    if type(requestFn) == "function" then
        local ok, response = pcall(requestFn, { Url = url, Method = "GET", Headers = { ["User-Agent"] = "RobloxLua-WIP", ["Cache-Control"] = "no-cache" } })
        if not ok or type(response) ~= "table" then return nil, "HTTP request failed" end
        local code = response.StatusCode or response.Status
        if code ~= 200 then return nil, "HTTP " .. tostring(code) end
        if type(response.Body) ~= "string" then return nil, "empty HTTP response" end
        return response.Body
    end
    local ok, body = pcall(function() return game:HttpGet(url) end)
    if not ok or type(body) ~= "string" then return nil, "HTTP unavailable" end
    return body
end

-- Latest wip branch tip from the public atom feed (no GitHub API rate limit;
-- the first Grit::Commit id in the feed is the newest commit).
local function fetchLatestSha()
    local feed, err = fetchUpdate("https://github.com/gaston1799/RobloxLua/commits/wip.atom?t=" .. tostring(os.time()))
    if not feed then return nil, err end
    local sha = string.match(feed, "Grit::Commit/(%x+)")
    if type(sha) ~= "string" or #sha ~= 40 then return nil, "invalid revision" end
    return sha
end

-- Poll the atom feed every UPDATE_POLL_SECONDS; when the branch tip changes,
-- fetch that exact commit's raw wip.lua (immutable URL - no CDN staleness) and
-- apply it. A source with an older WIP_VERSION than the running build is
-- ignored so a stale tip can never downgrade a bot.
local UPDATE_POLL_SECONDS = 20
local function versionNumber(v)
    local a, b, c = string.match(tostring(v), "^(%d+)%.(%d+)%.(%d+)$")
    if not a then return nil end
    return tonumber(a) * 10000 + tonumber(b) * 100 + tonumber(c)
end
local currentVersionNumber = versionNumber(WIP_VERSION) or 0
local function sourceVersionNumber(source)
    local a, b, c = string.match(source or "", 'WIP_VERSION%s*=%s*"(%d+)%.(%d+)%.(%d+)"')
    if not a then return nil end
    return tonumber(a) * 10000 + tonumber(b) * 100 + tonumber(c)
end

local function startUpdater()
    task.spawn(function()
        nextUpdateCheck = os.clock() + 10
        local lastCheckedSha = nil
        while updaterActive do
            if autoUpdateEnabled and os.clock() >= nextUpdateCheck then
                nextUpdateCheck = os.clock() + UPDATE_POLL_SECONDS
                local sha, shaErr = fetchLatestSha()
                if not updaterActive then return end
                if not sha then
                    local text = "check failed: " .. tostring(shaErr)
                    coordination.updaterStatus = text
                    teamLog("update-error", text, 60)
                elseif sha == lastCheckedSha or sha == lifecycleEnv.WipRejectedRevision then
                    coordination.updaterStatus = sha == lifecycleEnv.WipRejectedRevision and "update failed; awaiting a new revision" or "up to date"
                    if sha ~= lifecycleEnv.WipRejectedRevision then
                        lastCheckedSha = sha
                        if not coordination.revision then
                            coordination.revision = sha:sub(1, 8)
                            updateStatus()
                        end
                    end
                elseif type(readfile) ~= "function" or type(writefile) ~= "function" then
                    coordination.updaterStatus = "readfile/writefile unavailable"
                    teamLog("update-error", "readfile/writefile unavailable", 60)
                else
                    local source, sourceErr = fetchUpdate("https://raw.githubusercontent.com/gaston1799/RobloxLua/" .. sha .. "/wip.lua")
                    if not updaterActive then return end
                    local readOk, previous = pcall(readfile, "robloxlua-wip-teleport.lua")
                    local chunk, reason = selectUpdate(source, readOk and previous or nil)
                    local srcVersion = sourceVersionNumber(source)
                    if not source then
                        local text = "download failed: " .. tostring(sourceErr)
                        coordination.updaterStatus = text
                        teamLog("update-error", text, 60)
                    elseif not chunk then
                        coordination.updaterStatus = reason == "unchanged" and "up to date" or tostring(reason)
                        if reason ~= "unchanged" then
                            teamLog("update-error", "select: " .. tostring(reason), 60)
                        end
                        if reason == "unchanged" then
                            lastCheckedSha = sha
                            if not coordination.revision then
                                coordination.revision = sha:sub(1, 8)
                                updateStatus()
                            end
                        end
                    elseif srcVersion and srcVersion < currentVersionNumber then
                        -- older build than the running one: ignore, do not downgrade
                        lastCheckedSha = sha
                        coordination.updaterStatus = "up to date"
                    elseif autoUpdateEnabled and lifecycleEnv.WipStop == stopWip then
                        local oldOk, oldChunk = pcall(loadstring, previous)
                        if not oldOk or type(oldChunk) ~= "function" then
                            coordination.updaterStatus = "installed copy cannot be restored"
                            teamLog("update-error", "installed copy cannot be restored", 60)
                        else
                            local saved, saveErr = pcall(writefile, "robloxlua-wip-teleport.lua", source)
                            if not saved or not updaterActive or not autoUpdateEnabled then
                                pcall(writefile, "robloxlua-wip-teleport.lua", previous)
                                coordination.updaterStatus = saved and "update cancelled" or ("save failed: " .. tostring(saveErr))
                            else
                                print("[WIP updater] Applying update " .. sha:sub(1, 8))
                                teamLog("update", "applying " .. sha:sub(1, 8) .. " from " .. tostring(coordination.revision))
                                stopWip()
                                local started, startErr = pcall(chunk)
                                if not started then
                                    warn("[WIP updater] Update failed; restoring previous copy: " .. tostring(startErr))
                                    lifecycleEnv.WipRejectedRevision = sha
                                    if type(lifecycleEnv.WipStop) == "function" then pcall(lifecycleEnv.WipStop) end
                                    local restored, restoreErr = pcall(writefile, "robloxlua-wip-teleport.lua", previous)
                                    if not restored then warn("[WIP updater] Could not restore saved file: " .. tostring(restoreErr)) end
                                    local restarted, restartErr = pcall(oldChunk)
                                    if not restarted then warn("[WIP updater] Could not restart previous copy: " .. tostring(restartErr)) end
                                end
                                return
                            end
                        end
                    end
                end
            end
            task.wait(2)
        end
    end)
end

-- Queue the locally installed copy for the next server in this experience.
-- Run tools/install-wip-teleport.lua after changes to refresh that copy.
local function queueWipTeleport()
    local queue = queue_on_teleport or queueonteleport or (syn and syn.queue_on_teleport)
    if type(queue) ~= "function" then
        warn("[WIP] Teleport persistence unavailable: executor has no queue_on_teleport.")
        return
    end
    if type(readfile) ~= "function" then
        warn("[WIP] Teleport persistence unavailable: executor has no readfile.")
        return
    end
    local ok, source = pcall(readfile, "robloxlua-wip-teleport.lua")
    if not ok or type(source) ~= "string" or #source == 0 then
        warn("[WIP] Teleport copy missing; run the generated teleport installer first.")
        return
    end
    local env = type(getgenv) == "function" and getgenv() or _G
    if env.WipTeleportQueuedForJob == game.JobId then return end
    local payload = ([=[
        if not game:IsLoaded() then game.Loaded:Wait() end
        if game.GameId ~= %s then return end
        local env = type(getgenv) == "function" and getgenv() or _G
        env.WipPreviousJob = %q
        local ok, source = pcall(readfile, "robloxlua-wip-teleport.lua")
        if not ok then warn("[WIP] Teleport reload failed: " .. tostring(source)); return end
        local chunk, err = loadstring(source)
        if not chunk then warn("[WIP] Teleport reload compile failed: " .. tostring(err)); return end
        chunk()
    ]=]):format(tostring(game.GameId), game.JobId)
    local queued, err = pcall(queue, payload)
    if queued then
        env.WipTeleportQueuedForJob = game.JobId
        print("[WIP] Queued for the next server in this experience.")
    else
        warn("[WIP] Could not queue teleport reload: " .. tostring(err))
    end
end

-- ===== GAME PROBES (post results to the coordinator /logs) =====
-- Remove or quiet these once we have learned what we need.
local PROBE_CHUNK = 3500

local function sendProbe(tag, text)
    if type(text) ~= "string" or text == "" then return end
    -- send the chunks sequentially in one task so they arrive in order
    task.spawn(function()
        local i = 1
        while i <= #text do
            pcall(teamRequest, "POST", "/log", { user_id = tostring(LocalPlayer.UserId), tag = tag, text = string.sub(text, i, i + PROBE_CHUNK - 1) })
            i = i + PROBE_CHUNK
            task.wait(0.05)
        end
    end)
end

local function collectGameScripts()
    local roots = {}
    local okRs, rs = pcall(function() return game:GetService("ReplicatedStorage") end)
    if okRs and rs then roots[#roots + 1] = rs end
    local okRf, rf = pcall(function() return game:GetService("ReplicatedFirst") end)
    if okRf and rf then roots[#roots + 1] = rf end
    -- client-side scripts live in PlayerScripts / PlayerGui on the client
    local ps = LocalPlayer and LocalPlayer:FindFirstChild("PlayerScripts")
    if ps then roots[#roots + 1] = ps end
    local pg = LocalPlayer and LocalPlayer:FindFirstChild("PlayerGui")
    if pg then roots[#roots + 1] = pg end
    roots[#roots + 1] = Workspace
    local list = {}
    for _, root in ipairs(roots) do
        local ok, descendants = pcall(function() return root:GetDescendants() end)
        if ok then
            for _, d in ipairs(descendants) do
                if d:IsA("LuaSourceContainer") then list[#list + 1] = d end
            end
        end
    end
    return list
end

local function runGameProbe()
    local lines = {}
    local function add(s) lines[#lines + 1] = s end

    add("== game probe v" .. WIP_VERSION .. " place=" .. tostring(game.PlaceId) .. " job=" .. tostring(game.JobId))

    -- workspace attributes (DungeonActive, WaveActive, DungeonCentre, ...)
    local okA, attrs = pcall(function() return Workspace:GetAttributes() end)
    if okA and type(attrs) == "table" then
        local parts = {}
        for k, v in pairs(attrs) do parts[#parts + 1] = tostring(k) .. "=" .. tostring(v) end
        table.sort(parts)
        add("Workspace attrs: " .. table.concat(parts, ", "))
    end

    -- remotes in ReplicatedStorage (attack remotes hint)
    local okR, rs = pcall(function() return game:GetService("ReplicatedStorage") end)
    if okR and rs then
        local remotes = {}
        local okD, desc = pcall(function() return rs:GetDescendants() end)
        if okD then
            for _, d in ipairs(desc) do
                if d:IsA("RemoteEvent") or d:IsA("RemoteFunction") or d:IsA("UnreliableRemoteEvent") then
                    remotes[#remotes + 1] = d.ClassName .. ":" .. d.Name
                    if #remotes >= 60 then break end
                end
            end
        end
        add("remotes (" .. #remotes .. "): " .. table.concat(remotes, ", "))
    end

    -- HUD text with wave / map / dungeon hints
    local pg = LocalPlayer and LocalPlayer:FindFirstChild("PlayerGui")
    if pg then
        local texts = {}
        for _, d in ipairs(pg:GetDescendants()) do
            if d:IsA("TextLabel") or d:IsA("TextButton") then
                local okT, t = pcall(function() return d.Text end)
                if okT and type(t) == "string" and #t > 0 and #t <= 80 then
                    local low = string.lower(t)
                    if low:find("wave") or low:find("dungeon") or low:find("boss") or low:find("stage") or low:find("room") or low:find("enem") then
                        texts[#texts + 1] = t
                        if #texts >= 20 then break end
                    end
                end
            end
        end
        add("HUD: " .. table.concat(texts, " | "))
    end

    -- scripts: names, classes, source availability, keyword snippets
    local scripts = collectGameScripts()
    add("scripts found: " .. #scripts)
    local keywords = { "bossfx", "attack", "damage", "telegraph", "cooldown", "dungeon", "wave", "proximityprompt", "hitbox", "radius", "takedamage" }
    local seenHits = {}
    local hits = {}
    local readable = 0
    for i, inst in ipairs(scripts) do
        if i <= 120 then
            local okN, name = pcall(function() return inst:GetFullName() end)
            name = okN and name or tostring(inst.Name)
            local okS, src = pcall(function() return inst.Source end)
            if okS and type(src) == "string" and #src > 0 then
                readable = readable + 1
                add(string.format("script[%d] %s (%s) src=%d", i, name, inst.ClassName, #src))
                local low = string.lower(src)
                for _, kw in ipairs(keywords) do
                    local init = 1
                    local count = 0
                    while count < 2 do
                        local s = string.find(low, kw, init, true)
                        if not s then break end
                        local snip = string.sub(src, math.max(1, s - 80), math.min(#src, s + #kw + 120))
                        snip = snip:gsub("[\r\n]+", " ")
                        if not seenHits[snip] then
                            seenHits[snip] = true
                            hits[#hits + 1] = name .. " [" .. kw .. "] " .. snip
                        end
                        init = s + #kw
                        count = count + 1
                    end
                end
                -- show short sources in full
                if #src <= 900 then
                    hits[#hits + 1] = name .. " FULL: " .. (src:gsub("[\r\n]+", " "))
                end
            else
                add(string.format("script[%d] %s (%s) source=unreadable", i, name, inst.ClassName))
            end
        end
    end
    add("readable sources: " .. readable .. "/" .. math.min(#scripts, 120))
    for i = 1, math.min(#hits, 50) do
        add("hit: " .. hits[i])
    end

    sendProbe("gameprobe", table.concat(lines, "\n"))
end

-- Deep probe: executor capabilities, decompiled sources of interesting
-- modules (boss / skills / dungeon), and the tables returned by requiring the
-- config modules (attack shapes, radii, timings).
local function valueToText(v, depth, budget)
    local t = type(v)
    if t == "table" then
        if depth <= 0 then return "{...}" end
        local parts = {}
        for k, val in pairs(v) do
            budget.n = budget.n + 1
            if budget.n > 180 then parts[#parts + 1] = "..."; break end
            parts[#parts + 1] = tostring(k) .. "=" .. valueToText(val, depth - 1, budget)
        end
        return "{" .. table.concat(parts, ",") .. "}"
    elseif t == "string" then
        if #v > 160 then v = string.sub(v, 1, 160) .. "..." end
        return string.format("%q", v)
    elseif t == "number" or t == "boolean" then
        return tostring(v)
    else
        return tostring(v)
    end
end

local function runDeepProbe()
    local lines = {}
    local function add(s) lines[#lines + 1] = s end
    add("== deep probe v" .. WIP_VERSION .. " place=" .. tostring(game.PlaceId))

    local env = type(getgenv) == "function" and getgenv() or _G
    local caps = {}
    for _, name in ipairs({ "getscriptbytecode", "decompile", "getloadedmodules", "getscripts", "getnilinstances", "getconnections", "dumpstring", "hookfunction", "getgc", "debug", "require" }) do
        local ok, v = pcall(function() return env[name] end)
        if not ok or v == nil then pcall(function() v = _G[name] end) end
        caps[#caps + 1] = name .. "=" .. (type(v) == "function" and "yes" or "no")
    end
    add("caps: " .. table.concat(caps, " "))

    local getBytecode = env.getscriptbytecode or getscriptbytecode
    local decompileFn = env.decompile or decompile
    local dumpFn = env.dumpstring or dumpstring

    local scripts = collectGameScripts()
    local interesting = {}
    for _, inst in ipairs(scripts) do
        local okN, name = pcall(function() return inst:GetFullName() end)
        name = okN and name or tostring(inst.Name)
        local low = string.lower(name)
        if low:find("boss", 1, true) or low:find("skill", 1, true) or low:find("dungeon", 1, true)
            or low:find("wave", 1, true) or low:find("damage", 1, true) or low:find("weapon", 1, true)
            or low:find("combat", 1, true) or low:find("attack", 1, true) or low:find("shape", 1, true) then
            interesting[#interesting + 1] = inst
            if #interesting >= 40 then break end
        end
    end
    add("interesting scripts: " .. #interesting)

    local keywords = { "attack", "damage", "telegraph", "cooldown", "radius", "circle", "shape", "wave", "hitbox", "bossfx" }
    for i, inst in ipairs(interesting) do
        local okN, name = pcall(function() return inst:GetFullName() end)
        name = okN and name or tostring(inst.Name)
        local src = nil
        if type(getBytecode) == "function" then
            local okB, bytes = pcall(getBytecode, inst)
            if okB and type(bytes) == "string" and #bytes > 0 then
                add(string.format("[%d] %s bytecode=%d", i, name, #bytes))
                if type(decompileFn) == "function" then
                    local okD, text = pcall(decompileFn, bytes)
                    if okD and type(text) == "string" and #text > 0 then
                        src = text
                    else
                        local okD2, text2 = pcall(decompileFn, inst)
                        if okD2 and type(text2) == "string" and #text2 > 0 then
                            src = text2
                        else
                            add("  decompile failed: bytes->" .. tostring(okD and text or text) .. " inst->" .. tostring(okD2 and text2 or text2))
                        end
                    end
                end
                -- dumpstring on the key modules only
                if type(dumpFn) == "function" and (#interesting > 0) then
                    local lname = string.lower(name)
                    if lname:find("localattackhandler", 1, true) or lname:find("tweenindicator", 1, true)
                        or lname:find("bossfxlib", 1, true) or lname:find("skillshapes", 1, true)
                        or lname:find("skillconfig", 1, true) or lname:find("bossclient", 1, true) then
                        local okS, strs = pcall(dumpFn, bytes)
                        if okS and type(strs) == "table" then
                            local parts = {}
                            for j = 1, math.min(#strs, 40) do
                                local s = tostring(strs[j])
                                if #s > 60 then s = s:sub(1, 60) .. "..." end
                                parts[#parts + 1] = s
                            end
                            add("  dumpstring(" .. #strs .. "): " .. table.concat(parts, " | "))
                        elseif okS and type(strs) == "string" then
                            add("  dumpstring: " .. strs:sub(1, 300))
                        end
                    end
                end
            else
                add(string.format("[%d] %s bytecode=unavailable", i, name))
            end
        end
        if src then
            add(string.format("[%d] %s decompiled=%d", i, name, #src))
            local low = string.lower(src)
            for _, kw in ipairs(keywords) do
                local s = string.find(low, kw, 1, true)
                if s then
                    local snip = string.sub(src, math.max(1, s - 60), math.min(#src, s + #kw + 110))
                    snip = snip:gsub("[\r\n]+", " ")
                    add("  " .. kw .. ": " .. snip)
                end
            end
        end
    end

    -- require the shape/config modules: their tables tell us attack timings/radii
    local rs = game:GetService("ReplicatedStorage")
    local required = 0
    for _, d in ipairs(rs:GetDescendants()) do
        if d:IsA("ModuleScript") then
            local low = string.lower(d.Name)
            if low == "skillconfig" or low == "skillshapes" or low == "bossfxlib"
                or low == "bossconfig" or low:find("attackshape", 1, true) then
                local okR, result = pcall(require, d)
                required = required + 1
                if okR then
                    add("require " .. d:GetFullName() .. " => " .. valueToText(result, 4, { n = 0 }))
                else
                    add("require " .. d:GetFullName() .. " failed: " .. tostring(result))
                end
                if required >= 8 then break end
            end
        end
    end

    sendProbe("deepprobe", table.concat(lines, "\n"))
end

-- Skill probe: full decompiled source of the client skill menu + cast client
-- (how skills sit in the toolbar / which keys trigger them / which remote starts
-- a cast), plus the SkillsInRS layout (remotes and modules).
local function runSkillProbe()
    local lines = {}
    local function add(s) lines[#lines + 1] = s end
    add("== skill probe v" .. WIP_VERSION .. " place=" .. tostring(game.PlaceId))
    local env = type(getgenv) == "function" and getgenv() or _G
    local decompileFn = env.decompile or decompile
    local getBytecode = env.getscriptbytecode or getscriptbytecode

    local okRs, rs = pcall(function() return game:GetService("ReplicatedStorage") end)
    if okRs and rs then
        local srs = rs:FindFirstChild("SkillsInRS")
        add("SkillsInRS: " .. (srs and "found" or "missing"))
        if srs then
            for _, d in ipairs(srs:GetDescendants()) do
                local okC, cls = pcall(function() return d.ClassName end)
                if okC and (cls == "RemoteEvent" or cls == "RemoteFunction" or cls == "ModuleScript" or cls == "BindableEvent") then
                    local okF, full = pcall(function() return d:GetFullName() end)
                    add("  " .. cls .. " " .. tostring(okF and full or d.Name))
                end
            end
        end
    end

    local ps = LocalPlayer and LocalPlayer:FindFirstChild("PlayerScripts")

    -- toolbar / backpack tools (skill tools carry SkillTool + SkillName attributes)
    local charNow = LocalPlayer and LocalPlayer.Character
    local backpack = LocalPlayer and LocalPlayer:FindFirstChildOfClass("Backpack")
    for _, container in ipairs({ charNow, backpack }) do
        if container then
            for _, child in ipairs(container:GetChildren()) do
                if child:IsA("Tool") then
                    local attrs = {}
                    local okA, attrList = pcall(function() return child:GetAttributes() end)
                    if okA and type(attrList) == "table" then
                        for _, a in ipairs(attrList) do attrs[#attrs + 1] = tostring(a) .. "=" .. tostring(child:GetAttribute(a)) end
                    end
                    add("  " .. container.Name .. " Tool " .. tostring(child.Name) .. " attrs: " .. table.concat(attrs, ", "))
                end
            end
        end
    end
    local okS, state = pcall(function()
        local rs = game:GetService("ReplicatedStorage")
        local srs = rs:FindFirstChild("SkillsInRS")
        local sys = srs and srs:FindFirstChild("SkillSystem")
        local remotes = sys and sys:FindFirstChild("Remotes")
        local req = remotes and remotes:FindFirstChild("Request")
        if not req then return nil end
        return req:InvokeServer("get")
    end)
    if okS and type(state) == "table" then
        local owned = {}
        for k, v in pairs(state.owned or {}) do owned[#owned + 1] = tostring(k) .. "=" .. tostring(v) end
        add("skill state: equipped=" .. tostring(state.equipped) .. " owned=" .. table.concat(owned, ","))
    else
        add("skill state unavailable: " .. tostring(okS and "nil" or state))
    end

    local targets = {}
    if ps then
        for _, d in ipairs(ps:GetDescendants()) do
            local okN, name = pcall(function() return d.Name end)
            if okN and (name == "SkillClient" or name == "SkillMenu") and targets[name] == nil then
                targets[name] = d
            end
        end
    end
    for _, name in ipairs({ "SkillClient", "SkillMenu" }) do
        local inst = targets[name]
        if inst then
            local src = nil
            if type(getBytecode) == "function" then
                local okB, bytes = pcall(getBytecode, inst)
                if okB and type(bytes) == "string" and #bytes > 0 and type(decompileFn) == "function" then
                    local okD, text = pcall(decompileFn, bytes)
                    if okD and type(text) == "string" and #text > 0 then src = text end
                end
            end
            if not src and type(decompileFn) == "function" then
                local okD, text = pcall(decompileFn, inst)
                if okD and type(text) == "string" and #text > 0 then src = text end
            end
            add("== " .. name .. " source (" .. tostring(src and #src or 0) .. " chars)")
            if src then
                local cap = 26000
                if #src > cap then src = src:sub(1, cap) .. "\n...[truncated]" end
                add(src)
            else
                add("decompile unavailable")
            end
            task.wait(1.5)
        else
            add("== " .. name .. ": not found under PlayerScripts")
        end
    end
    sendProbe("skillprobe", table.concat(lines, "\n"))
end

-- Pet probe: full source of SkillPets.PetList (roster + stats) and
-- PlayerScripts.SkillPetClient (how pets are equipped / which remote), plus the
-- SkillPets layout.
local function runPetProbe()
    local lines = {}
    local function add(s) lines[#lines + 1] = s end
    add("== pet probe v" .. WIP_VERSION .. " place=" .. tostring(game.PlaceId))
    local env = type(getgenv) == "function" and getgenv() or _G
    local decompileFn = env.decompile or decompile
    local getBytecode = env.getscriptbytecode or getscriptbytecode

    local petsFolder = nil
    local okRs, rs = pcall(function() return game:GetService("ReplicatedStorage") end)
    if okRs and rs then
        petsFolder = rs:FindFirstChild("SkillPets")
        add("SkillPets: " .. (petsFolder and "found" or "missing"))
        if petsFolder then
            for _, d in ipairs(petsFolder:GetDescendants()) do
                local okC, cls = pcall(function() return d.ClassName end)
                if okC and (cls == "RemoteEvent" or cls == "RemoteFunction" or cls == "ModuleScript") then
                    local okF, full = pcall(function() return d:GetFullName() end)
                    add("  " .. cls .. " " .. tostring(okF and full or d.Name))
                end
            end
        end
    end

    local targets = {}
    if petsFolder then
        local list = petsFolder:FindFirstChild("PetList")
        if list then targets[#targets + 1] = { name = "PetList", inst = list } end
    end
    local ps = LocalPlayer and LocalPlayer:FindFirstChild("PlayerScripts")
    if ps then
        for _, d in ipairs(ps:GetDescendants()) do
            local okN, name = pcall(function() return d.Name end)
            if okN and name == "SkillPetClient" then
                targets[#targets + 1] = { name = "SkillPetClient", inst = d }
                break
            end
        end
    end
    add("LocalPlayer Pet attr: " .. tostring(LocalPlayer and LocalPlayer:GetAttribute("Pet"))
        .. " HideOtherPets: " .. tostring(LocalPlayer and LocalPlayer:GetAttribute("HideOtherPets")))

    -- any other pet scripts (pet menu UI, inventory client) under PlayerGui / PlayerScripts
    local seenPet = {}
    for _, root in ipairs({ ps, LocalPlayer and LocalPlayer:FindFirstChild("PlayerGui") }) do
        if root then
            for _, d in ipairs(root:GetDescendants()) do
                if d:IsA("LuaSourceContainer") then
                    local okN, name = pcall(function() return d.Name end)
                    if okN and type(name) == "string" and string.find(string.lower(name), "pet", 1, true)
                        and name ~= "SkillPetClient" and name ~= "PetSkillFX" and name ~= "PetList" then
                        local okF, full = pcall(function() return d:GetFullName() end)
                        local key = okF and full or name
                        if not seenPet[key] then
                            seenPet[key] = true
                            targets[#targets + 1] = { name = key, inst = d, extra = true }
                        end
                    end
                end
            end
        end
    end
    for _, t in ipairs(targets) do
        if t.extra then add("pet script: " .. t.name) end
    end
    for _, t in ipairs(targets) do
        local src = nil
        if type(getBytecode) == "function" then
            local okB, bytes = pcall(getBytecode, t.inst)
            if okB and type(bytes) == "string" and #bytes > 0 and type(decompileFn) == "function" then
                local okD, text = pcall(decompileFn, bytes)
                if okD and type(text) == "string" and #text > 0 then src = text end
            end
        end
        if not src and type(decompileFn) == "function" then
            local okD, text = pcall(decompileFn, t.inst)
            if okD and type(text) == "string" and #text > 0 then src = text end
        end
        add("== " .. t.name .. " source (" .. tostring(src and #src or 0) .. " chars)")
        if src then
            local cap = 26000
            if #src > cap then src = src:sub(1, cap) .. "\n...[truncated]" end
            add(src)
        else
            add("decompile unavailable")
        end
        task.wait(1.5)
    end
    sendProbe("petprobe", table.concat(lines, "\n"))
end

-- Pet shop probe: shards, PetShop / PetGrass folders (Hatch remote etc.), the
-- egg table (price + odds from PetList.EGGS) and lobby proximity prompts
-- (egg machines / grass). Runs at boot in any place (lobby = 5712833750).
local function runPetShopProbe()
    local lines = {}
    local function add(s) lines[#lines + 1] = s end
    add("== petshop probe v" .. WIP_VERSION .. " place=" .. tostring(game.PlaceId))
    add("PetShards=" .. tostring(LocalPlayer and LocalPlayer:GetAttribute("PetShards"))
        .. " Pet=" .. tostring(LocalPlayer and LocalPlayer:GetAttribute("Pet")))

    local okRs, rs = pcall(function() return game:GetService("ReplicatedStorage") end)
    if okRs and rs then
        for _, folderName in ipairs({ "PetShop", "PetGrass" }) do
            local f = rs:FindFirstChild(folderName)
            add(folderName .. ": " .. (f and "found" or "missing"))
            if f then
                for _, d in ipairs(f:GetDescendants()) do
                    local okC, cls = pcall(function() return d.ClassName end)
                    if okC and (string.find(cls, "Remote", 1, true) or cls == "ModuleScript" or cls == "ProximityPrompt") then
                        local okF, full = pcall(function() return d:GetFullName() end)
                        add("  " .. cls .. " " .. tostring(okF and full or d.Name))
                    end
                end
            end
        end
        local sp = rs:FindFirstChild("SkillPets")
        local pl = sp and sp:FindFirstChild("PetList")
        if pl then
            local okL, list = pcall(function() return require(pl) end)
            if okL and type(list) == "table" then
                local sh = list.SHARDS or {}
                add("SHARDS: " .. tostring(sh.Common) .. "/" .. tostring(sh.Uncommon) .. "/" .. tostring(sh.Rare) .. "/" .. tostring(sh.Epic) .. "/" .. tostring(sh.Legendary))
                for eggName, egg in pairs(list.EGGS or {}) do
                    local odds = {}
                    for _, o in ipairs(egg.Odds or {}) do odds[#odds + 1] = tostring(o[1]) .. ":" .. tostring(o[2]) end
                    add(string.format("egg %s name=%s price=%s odds=%s", tostring(eggName), tostring(egg.Name), tostring(egg.Price), table.concat(odds, ",")))
                end
            end
        end
    end

    local okW, desc = pcall(function() return Workspace:GetDescendants() end)
    if okW and type(desc) == "table" then
        local n, shown = 0, 0
        local char = LocalPlayer.Character
        local root = char and char:FindFirstChild("HumanoidRootPart")
        for _, d in ipairs(desc) do
            if d:IsA("ProximityPrompt") then
                n = n + 1
                if shown < 25 then
                    shown = shown + 1
                    local okF, full = pcall(function() return d:GetFullName() end)
                    local okP, pos = pcall(function() return d.Parent and d.Parent.Position end)
                    local dist = ""
                    if okP and pos and root then dist = string.format(" d=%.0f", (root.Position - pos).Magnitude) end
                    add("prompt " .. tostring(okF and full or d.Name) .. " action=" .. tostring(d.ActionText) .. " obj=" .. tostring(d.ObjectText) .. dist)
                end
            end
        end
        add("prompts total: " .. n)
    end
    sendProbe("petshopprobe", table.concat(lines, "\n"))
end

-- Boss probe: BossShared / BossFSM layout, full source of BossConfig and
-- BossFSM (boss types and their abilities), live boss instances (CollectionService
-- tags + non-player models with a Humanoid) and the current map name.
local function runBossProbe()
    local lines = {}
    local function add(s) lines[#lines + 1] = s end
    local okMap, mapName = pcall(getCurrentMap)
    add("== boss probe v" .. WIP_VERSION .. " place=" .. tostring(game.PlaceId) .. " map=" .. tostring(okMap and mapName or "?"))
    local env = type(getgenv) == "function" and getgenv() or _G
    local decompileFn = env.decompile or decompile
    local getBytecode = env.getscriptbytecode or getscriptbytecode

    local okRs, rs = pcall(function() return game:GetService("ReplicatedStorage") end)
    local targets = {}
    if okRs and rs then
        local shared = rs:FindFirstChild("BossShared")
        add("BossShared: " .. (shared and "found" or "missing"))
        if shared then
            for _, d in ipairs(shared:GetChildren()) do
                local okC, cls = pcall(function() return d.ClassName end)
                add("  " .. tostring(cls) .. " " .. tostring(d.Name))
                if cls == "ModuleScript" and (d.Name == "BossConfig" or d.Name == "BossFXLib") then
                    targets[#targets + 1] = { name = "BossShared." .. d.Name, inst = d }
                end
            end
        end
        local fsm = rs:FindFirstChild("BossFSM")
        add("BossFSM: " .. (fsm and (tostring(fsm.ClassName) .. " " .. tostring(fsm.Name)) or "missing"))
        if fsm then
            local okC, cls = pcall(function() return fsm.ClassName end)
            if cls == "ModuleScript" then
                targets[#targets + 1] = { name = "BossFSM", inst = fsm }
            else
                for _, d in ipairs(fsm:GetDescendants()) do
                    local okC2, cls2 = pcall(function() return d.ClassName end)
                    if cls2 == "ModuleScript" or cls2 == "RemoteEvent" or cls2 == "RemoteFunction" then
                        local okF, full = pcall(function() return d:GetFullName() end)
                        add("  " .. tostring(cls2) .. " " .. tostring(okF and full or d.Name))
                    end
                end
            end
        end
        for _, nm in ipairs({ "BossFX", "BossFXFast", "BossConfig" }) do
            local x = rs:FindFirstChild(nm)
            if x then add("RS child " .. nm .. " : " .. tostring(x.ClassName)) end
        end
    end

    local okCS, cs = pcall(function() return game:GetService("CollectionService") end)
    if okCS and cs then
        for _, tag in ipairs({ "Boss", "NPC", "Enemy", "Dummy", "Dummy2" }) do
            local okT, list = pcall(function() return cs:GetTagged(tag) end)
            if okT and type(list) == "table" then
                add("tag " .. tag .. ": " .. #list)
                for i = 1, math.min(#list, 8) do
                    local okF, full = pcall(function() return list[i]:GetFullName() end)
                    add("  " .. tostring(okF and full or list[i]))
                end
            end
        end
    end
    local okW, children = pcall(function() return Workspace:GetChildren() end)
    if okW then
        for _, c in ipairs(children) do
            if c:IsA("Model") and Players:GetPlayerFromCharacter(c) == nil then
                local h = c:FindFirstChildOfClass("Humanoid")
                if h then
                    local attrs = {}
                    local okA, names = pcall(function() return c:GetAttributes() end)
                    if okA and type(names) == "table" then
                        for _, a in ipairs(names) do attrs[#attrs + 1] = tostring(a) .. "=" .. tostring(c:GetAttribute(a)) end
                    end
                    add("model " .. tostring(c.Name) .. " hp=" .. tostring(h.MaxHealth) .. " attrs: " .. table.concat(attrs, ", "))
                end
            end
        end
    end

    for _, t in ipairs(targets) do
        local src = nil
        if type(getBytecode) == "function" then
            local okB, bytes = pcall(getBytecode, t.inst)
            if okB and type(bytes) == "string" and #bytes > 0 and type(decompileFn) == "function" then
                local okD, text = pcall(decompileFn, bytes)
                if okD and type(text) == "string" and #text > 0 then src = text end
            end
        end
        if not src and type(decompileFn) == "function" then
            local okD, text = pcall(decompileFn, t.inst)
            if okD and type(text) == "string" and #text > 0 then src = text end
        end
        add("== " .. t.name .. " source (" .. tostring(src and #src or 0) .. " chars)")
        if src then
            local cap = 26000
            if #src > cap then src = src:sub(1, cap) .. "\n...[truncated]" end
            add(src)
        else
            add("decompile unavailable")
        end
        task.wait(1.5)
    end
    sendProbe("bossprobe", table.concat(lines, "\n"))
end

-- Gate/trigger probe: the dungeon is linear (Wave N -> walk through the gate /
-- ZonePlus region to trigger Wave N+1). Finds the gate/trigger/zone parts in
-- Workspace (name keywords) with class, position, size, transparency and
-- attributes, plus the top-level Workspace children.
local function runGateProbe()
    local lines = {}
    local function add(s) lines[#lines + 1] = s end
    add("== gate probe v" .. WIP_VERSION .. " place=" .. tostring(game.PlaceId))
    local okW, desc = pcall(function() return Workspace:GetDescendants() end)
    if not okW or type(desc) ~= "table" then
        sendProbe("gateprobe", table.concat(lines, "\n"))
        return
    end
    local words = { "gate", "trigger", "wave", "zone", "barrier", "door", "next", "portal", "exit", "arena", "spawn" }
    local char = LocalPlayer.Character
    local root = char and char:FindFirstChild("HumanoidRootPart")
    local rx, rz = 0, 0
    if root then rx, rz = root.Position.X, root.Position.Z end
    local n = 0
    for _, d in ipairs(desc) do
        if d:IsA("BasePart") then
            local okN, nm = pcall(function() return d.Name end)
            local low = string.lower(tostring(okN and nm or ""))
            local hit = false
            for _, w in ipairs(words) do
                if string.find(low, w, 1, true) then hit = true; break end
            end
            if hit then
                n = n + 1
                if n <= 80 then
                    local okF, full = pcall(function() return d:GetFullName() end)
                    local p = d.Position
                    local s = d.Size
                    local attrs = {}
                    local okA, names = pcall(function() return d:GetAttributes() end)
                    if okA and type(names) == "table" then
                        for _, a in ipairs(names) do attrs[#attrs + 1] = tostring(a) .. "=" .. tostring(d:GetAttribute(a)) end
                    end
                    add(string.format("%s [%s] pos=(%.0f,%.0f,%.0f) dist=%.0f size=(%.0f,%.0f,%.0f) transp=%.2f collide=%s attrs=%s",
                        tostring(okF and full or nm), tostring(d.ClassName), p.X, p.Y, p.Z,
                        math.sqrt((p.X - rx) ^ 2 + (p.Z - rz) ^ 2), s.X, s.Y, s.Z, d.Transparency, tostring(d.CanCollide), table.concat(attrs, ",")))
                end
            end
        end
    end
    add("matched parts: " .. n)
    local okC, kids = pcall(function() return Workspace:GetChildren() end)
    if okC then
        for _, c in ipairs(kids) do
            local okCl, cls = pcall(function() return c.ClassName end)
            add("ws child " .. tostring(c.Name) .. " [" .. tostring(cls) .. "] children=" .. tostring(#c:GetChildren()))
        end
    end
    sendProbe("gateprobe", table.concat(lines, "\n"))
end

-- Grass probe: PetGrass patches in the main world (Center/Radii/Biome/Yaw from
-- ReplicatedStorage.PetGrass.Patches), LocalPlayer encounter attributes, and the
-- PetEncounterClient source (the wild-pet encounter client).
local function runGrassProbe()
    local lines = {}
    local function add(s) lines[#lines + 1] = s end
    add("== grass probe v" .. WIP_VERSION .. " place=" .. tostring(game.PlaceId))
    local okRs, rs = pcall(function() return game:GetService("ReplicatedStorage") end)
    if not okRs or not rs then
        sendProbe("grassprobe", table.concat(lines, "\n"))
        return
    end
    local pg = rs:FindFirstChild("PetGrass")
    add("PetGrass: " .. (pg and "found" or "missing"))
    if pg then
        for _, d in ipairs(pg:GetChildren()) do
            add("  " .. tostring(d.ClassName) .. " " .. tostring(d.Name))
        end
        local patches = pg:FindFirstChild("Patches")
        local char = LocalPlayer.Character
        local root = char and char:FindFirstChild("HumanoidRootPart")
        local px, pz = 0, 0
        if root then px, pz = root.Position.X, root.Position.Z end
        if patches then
            add("Patches children: " .. tostring(#patches:GetChildren()))
            local n = 0
            for _, p in ipairs(patches:GetChildren()) do
                n = n + 1
                if n <= 40 then
                    local c = p:GetAttribute("Center")
                    local r = p:GetAttribute("Radii")
                    local b = p:GetAttribute("Biome")
                    local val = nil
                    if p:IsA("StringValue") then val = p.Value end
                    local tufts = 0
                    if type(val) == "string" then
                        for _ in string.gmatch(val, "[^\n]+") do tufts = tufts + 1 end
                    end
                    local dist = ""
                    if typeof(c) == "Vector3" then
                        dist = string.format(" dist=%.0f", math.sqrt((c.X - px) ^ 2 + (c.Z - pz) ^ 2))
                    end
                    add(string.format("%s [%s] biome=%s center=%s radii=%s yaw=%s tufts=%d%s",
                        tostring(p.Name), tostring(p.ClassName), tostring(b), tostring(c), tostring(r),
                        tostring(p:GetAttribute("Yaw")), tufts, dist))
                end
            end
            add("Patches listed: " .. n)
        end
    end
    add("LocalPlayer attrs: PetEncounter=" .. tostring(LocalPlayer:GetAttribute("PetEncounter"))
        .. " GrassQuality=" .. tostring(LocalPlayer:GetAttribute("GrassQuality"))
        .. " Pet=" .. tostring(LocalPlayer:GetAttribute("Pet")))
    local ps = LocalPlayer and LocalPlayer:FindFirstChild("PlayerScripts")
    local enc = nil
    if ps then
        for _, d in ipairs(ps:GetDescendants()) do
            local okN, nm = pcall(function() return d.Name end)
            if okN and nm == "PetEncounterClient" then enc = d; break end
        end
    end
    if enc then
        local env = type(getgenv) == "function" and getgenv() or _G
        local decompileFn = env.decompile or decompile
        local okD, text = pcall(function() return decompileFn(enc) end)
        if okD and type(text) == "string" and #text > 0 then
            add("== PetEncounterClient source " .. tostring(#text) .. " chars")
            add(string.sub(text, 24000, 90000))
            add("== PetEncounterClient source part 2")
            add(string.sub(text, 90000, 160000))
        end
    end
    sendProbe("grassprobe", table.concat(lines, "\n"))
end

-- Mainland grass probe 3 (live, while the bots wait in the main place):
-- encounter attrs, the patch the bot stands in / nearest patches (ellipse test
-- in patch-local space with Yaw), and one raw patch sample.
function Fast.probeGrass3()
    local lines = {}
    local function add(s) lines[#lines + 1] = tostring(s) end
    add("== grass probe3 v" .. WIP_VERSION .. " place=" .. tostring(game.PlaceId) .. " job=" .. tostring(game.JobId))
    local char = LocalPlayer.Character
    local root = char and char:FindFirstChild("HumanoidRootPart")
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    local px, py, pz = 0, 0, 0
    if root then px, py, pz = root.Position.X, root.Position.Y, root.Position.Z end
    add(string.format("root=(%.0f,%.0f,%.0f) moveDir=%.2f floor=%s seat=%s", px, py, pz,
        hum and hum.MoveDirection.Magnitude or -1, tostring(hum and hum.FloorMaterial), tostring(hum and hum.SeatPart)))
    local now = workspace:GetServerTimeNow()
    local readyAt = LocalPlayer:GetAttribute("PetEncounterReadyAt")
    add("attrs: PetEncounter=" .. tostring(LocalPlayer:GetAttribute("PetEncounter"))
        .. " readyAt=" .. tostring(readyAt) .. " ready=" .. tostring(readyAt == nil or readyAt <= now)
        .. " GrassQuality=" .. tostring(LocalPlayer:GetAttribute("GrassQuality"))
        .. " Pet=" .. tostring(LocalPlayer:GetAttribute("Pet"))
        .. " serverTime=" .. string.format("%.1f", now))
    local okRs, rs = pcall(function() return game:GetService("ReplicatedStorage") end)
    local pg = okRs and rs and rs:FindFirstChild("PetGrass")
    add("PetGrass: " .. (pg and "found" or "missing"))
    if pg then
        local enc = pg:FindFirstChild("Encounter")
        local lh = pg:FindFirstChild("LocalHit")
        add("Encounter=" .. tostring(enc and enc.ClassName) .. " LocalHit=" .. tostring(lh and lh.ClassName))
        local patches = pg:FindFirstChild("Patches")
        local rows, insideNow = {}, {}
        if patches then
            for _, p in ipairs(patches:GetChildren()) do
                local c = p:GetAttribute("Center")
                local r = p:GetAttribute("Radii")
                local yaw = tonumber(p:GetAttribute("Yaw")) or 0
                if typeof(c) == "Vector3" and r and r.X then
                    local dx, dz = px - c.X, pz - c.Z
                    local cs, sn = math.cos(yaw), math.sin(yaw)
                    local lx = dx * cs + dz * sn
                    local lz = -dx * sn + dz * cs
                    local norm = (lx / r.X) ^ 2 + (lz / r.Y) ^ 2
                    local d = math.sqrt(dx * dx + dz * dz)
                    rows[#rows + 1] = { name = p.Name, d = d, norm = norm, biome = p:GetAttribute("Biome") }
                    if norm <= 1 then insideNow[#insideNow + 1] = string.format("%s norm=%.2f", p.Name, norm) end
                end
            end
        end
        table.sort(rows, function(a, b) return a.d < b.d end)
        add("patches=" .. #rows .. " insideNow=" .. (#insideNow > 0 and table.concat(insideNow, ", ") or "none"))
        for i = 1, math.min(#rows, 8) do
            local row = rows[i]
            add(string.format("near %s biome=%s dist=%.0f norm=%.2f", row.name, tostring(row.biome), row.d, row.norm))
        end
        if patches then
            local first = patches:GetChildren()[1]
            if first then
                local c, r = first:GetAttribute("Center"), first:GetAttribute("Radii")
                add("sample " .. first.Name .. " Center=" .. typeof(c) .. ":" .. tostring(c)
                    .. " Radii=" .. typeof(r) .. ":" .. tostring(r)
                    .. " Yaw=" .. tostring(first:GetAttribute("Yaw"))
                    .. " Value=" .. string.sub(tostring(first:IsA("StringValue") and first.Value or ""), 1, 200))
            end
        end
    end
    local wsNames = {}
    for _, c in ipairs(Workspace:GetChildren()) do
        local n = tostring(c.Name)
        local ln = n:lower()
        if ln:find("grass") or ln:find("tuft") then wsNames[#wsNames + 1] = n end
    end
    add("Workspace grass parts: " .. (#wsNames > 0 and table.concat(wsNames, ",") or "none"))
    sendProbe("grassprobe3", table.concat(lines, "\n"))
end

-- Mainland PvP + animal-selection probe (run in the main place): safe-zone
-- part, SafeZoneCheck / ClanRules modules, player attributes, PvP/animal
-- related scripts, remotes and GUI names.

-- Mainland dungeon-start probe: how does the game start a dungeon run? Lists the
-- DungeonEntrance subtree (parts / prompts / detectors, attributes), every
-- ProximityPrompt and ClickDetector in Workspace, the PlayerGui buttons whose
-- name or text mentions dungeon/start/play/enter (plus all ScreenGui names and
-- the first text buttons), and ReplicatedStorage / Workspace dungeon remotes.
-- Runs on EVERY account while it is in the main place (5712833750) and posts
-- the findings to /logs under tag "dstartprobe".
function Fast.probeDungeonStart()
    if game.PlaceId ~= 5712833750 then return end
    if Fast.dstartProbeDone then return end
    Fast.dstartProbeDone = true
    local out = {}
    local function add(t) out[#out + 1] = tostring(t) end
    local function attrs(inst)
        local o = {}
        local ok, a = pcall(function() return inst:GetAttributes() end)
        if ok and type(a) == "table" then
            for k, v in pairs(a) do o[#o + 1] = tostring(k) .. "=" .. tostring(v) end
        end
        table.sort(o)
        return table.concat(o, " ")
    end
    add("== dstart probe v" .. WIP_VERSION .. " " .. LocalPlayer.Name .. " place=" .. tostring(game.PlaceId) .. " job=" .. tostring(game.JobId))
    -- DungeonPartyGui (the START button): full descendant list + decompiled
    -- scripts so we can see exactly what pressing START fires.
    local pgx = LocalPlayer:FindFirstChild("PlayerGui")
    if pgx then
        for _, gname in ipairs({ "DungeonPartyGui", "DungeonRejoinGui" }) do
            local g = pgx:FindFirstChild(gname)
            add(gname .. "=" .. tostring(g ~= nil))
            if g then
                for _, d in ipairs(g:GetDescendants()) do
                    local nm = ""
                    pcall(function() nm = tostring(d:GetFullName()):gsub(LocalPlayer.Name, "ME") end)
                    local tx = ""
                    pcall(function() tx = tostring(d.Text or "") end)
                    add("  " .. gname .. " " .. nm .. " [" .. d.ClassName .. "] text=" .. tx:gsub("\n", " "):sub(1, 40))
                    if d:IsA("LocalScript") or d:IsA("Script") or d:IsA("ModuleScript") then
                        local okD, src = pcall(function() return decompile(d) end)
                        if okD and type(src) == "string" then
                            add(gname .. " SRC " .. d.Name .. " len=" .. #src)
                            add(src:sub(1, 9000))
                        else
                            add(gname .. " SRC fail " .. d.Name .. ": " .. tostring(src))
                        end
                    end
                end
            end
        end
    end
    local de = Workspace:FindFirstChild("DungeonEntrance")
    add("DungeonEntrance=" .. tostring(de ~= nil) .. (de and (" children=" .. tostring(#de:GetChildren()) .. " attrs={" .. attrs(de) .. "}") or ""))
    if de then
        for _, d in ipairs(de:GetDescendants()) do
            local extra = ""
            if d:IsA("BasePart") then
                extra = string.format(" size=(%.1f,%.1f,%.1f) pos=(%.0f,%.0f,%.0f)", d.Size.X, d.Size.Y, d.Size.Z, d.Position.X, d.Position.Y, d.Position.Z)
            elseif d:IsA("ProximityPrompt") then
                extra = string.format(" action=%q object=%q enabled=%s hold=%.2f dist=%.0f", tostring(d.ActionText), tostring(d.ObjectText), tostring(d.Enabled), d.HoldDuration or -1, d.MaxActivationDistance or -1)
            elseif d:IsA("ClickDetector") then
                extra = string.format(" dist=%.0f", d.MaxActivationDistance or -1)
            end
            add("  DE " .. d:GetFullName() .. " [" .. d.ClassName .. "]" .. extra .. " attrs={" .. attrs(d) .. "}")
        end
    end
    for _, d in ipairs(Workspace:GetDescendants()) do
        if d:IsA("ProximityPrompt") then
            add(string.format("prompt %s parent=%s action=%q object=%q enabled=%s hold=%.2f dist=%.0f", d:GetFullName(), d.Parent.Name, tostring(d.ActionText), tostring(d.ObjectText), tostring(d.Enabled), d.HoldDuration or -1, d.MaxActivationDistance or -1))
        elseif d:IsA("ClickDetector") then
            add("click " .. d:GetFullName() .. " parent=" .. d.Parent.Name .. " dist=" .. tostring(d.MaxActivationDistance))
        end
    end
    local pg = LocalPlayer:FindFirstChild("PlayerGui")
    if pg then
        local sg = {}
        for _, d in ipairs(pg:GetChildren()) do
            if d:IsA("ScreenGui") then sg[#sg + 1] = d.Name end
        end
        table.sort(sg)
        add("ScreenGuis(" .. #sg .. "): " .. table.concat(sg, ","))
        local nb = 0
        for _, d in ipairs(pg:GetDescendants()) do
            if d:IsA("TextButton") or d:IsA("ImageButton") then
                local txt = ""
                pcall(function() txt = tostring(d.Text) end)
                local key = string.lower(d.Name .. " " .. txt)
                if key:find("dungeon", 1, true) or key:find("donjon", 1, true) or key:find("start", 1, true) or key:find("enter", 1, true) or key:find("ready", 1, true) then
                    nb = nb + 1
                    if nb <= 30 then
                        add("btn " .. d:GetFullName() .. " [" .. d.ClassName .. "] text=" .. txt:gsub("\n", " ") .. " visible=" .. tostring(d.Visible) .. " attrs={" .. attrs(d) .. "}")
                    end
                end
            end
        end
        local ng = 0
        for _, d in ipairs(pg:GetDescendants()) do
            local n = string.lower(d.Name)
            if (n:find("dungeon", 1, true) or n:find("donjon", 1, true)) and not d:IsA("TextButton") then
                ng = ng + 1
                if ng <= 25 then
                    local vis = "?"
                    pcall(function() vis = tostring(d.Visible) end)
                    add("gui " .. d:GetFullName() .. " [" .. d.ClassName .. "] visible=" .. vis)
                end
            end
        end
        local tb = 0
        for _, d in ipairs(pg:GetDescendants()) do
            if d:IsA("TextButton") then
                local txt = ""
                pcall(function() txt = tostring(d.Text) end)
                if txt ~= "" then
                    tb = tb + 1
                    if tb <= 40 then add("textbtn " .. d:GetFullName() .. " text=" .. txt:gsub("\n", " "):sub(1, 50) .. " vis=" .. tostring(d.Visible)) end
                end
            end
        end
    end
    local rs = game:GetService("ReplicatedStorage")
    for _, c in ipairs(rs:GetChildren()) do
        local n = string.lower(c.Name)
        if n:find("dungeon", 1, true) or n:find("portal", 1, true) or n:find("teleport", 1, true) or n:find("start", 1, true) then
            local kids = {}
            for _, k in ipairs(c:GetChildren()) do kids[#kids + 1] = k.Name .. "[" .. k.ClassName .. "]" end
            add("RS " .. c.Name .. " [" .. c.ClassName .. "] kids=" .. table.concat(kids, ","))
        end
    end
    for _, c in ipairs(Workspace:GetChildren()) do
        local n = string.lower(c.Name)
        if n:find("dungeon", 1, true) or n:find("portal", 1, true) then
            add("WS " .. c.Name .. " [" .. c.ClassName .. "] kids=" .. tostring(#c:GetChildren()))
        end
    end
    sendProbe("dstartprobe", table.concat(out, "\n"))
end

function Fast.probeMainland()
    local lines = {}
    local function add(s) lines[#lines + 1] = tostring(s) end
    local function listKeys(t, maxN)
        local out = {}
        for k in pairs(t) do
            out[#out + 1] = tostring(k)
            if #out >= (maxN or 40) then break end
        end
        table.sort(out)
        return table.concat(out, ",")
    end
    local function attrs(inst)
        local out = {}
        local okA, a = pcall(function() return inst:GetAttributes() end)
        if okA and type(a) == "table" then
            for k, v in pairs(a) do
                out[#out + 1] = tostring(k) .. "=" .. tostring(v)
                if #out >= 24 then break end
            end
        end
        table.sort(out)
        return table.concat(out, " ")
    end
    local function lvlOf(pl)
        local ls = pl:FindFirstChild("leaderstats")
        local lv = ls and ls:FindFirstChild("Level")
        return lv and lv.Value or nil
    end
    local function kwMatch(name)
        local ln = string.lower(tostring(name))
        for _, k in ipairs({ "animal", "morph", "dino", "pvp", "safe", "clan", "select", "team", "attack", "combat", "weapon" }) do
            if ln:find(k, 1, true) then return true end
        end
        return false
    end
    add("== mainland probe v" .. WIP_VERSION .. " place=" .. tostring(game.PlaceId) .. " job=" .. tostring(game.JobId))
    local char = LocalPlayer.Character
    local root = char and char:FindFirstChild("HumanoidRootPart")
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    add(string.format("me=%s lvl=%s hp=%s/%s pos=%s", LocalPlayer.Name, tostring(lvlOf(LocalPlayer)),
        tostring(hum and hum.Health), tostring(hum and hum.MaxHealth),
        root and string.format("(%.0f,%.0f,%.0f)", root.Position.X, root.Position.Y, root.Position.Z) or "nil"))
    add("me attrs: " .. attrs(LocalPlayer))
    if char then add("char attrs: " .. attrs(char)) end
    local okRs, rs = pcall(function() return game:GetService("ReplicatedStorage") end)
    local zoneMod = nil
    if okRs and rs then
        local fa = Workspace:FindFirstChild("FightingArea")
        add("FightingArea: " .. (fa and "found" or "missing"))
        if fa then
            for _, c in ipairs(fa:GetChildren()) do
                if c:IsA("BasePart") then
                    add(string.format("  part %s [%s] pos=(%.0f,%.0f,%.0f) size=(%.0f,%.0f,%.0f) rot=(%.0f,%.0f,%.0f) transp=%.2f",
                        c.Name, c.ClassName, c.Position.X, c.Position.Y, c.Position.Z,
                        c.Size.X, c.Size.Y, c.Size.Z, c.Orientation.X, c.Orientation.Y, c.Orientation.Z, c.Transparency))
                    if root and c.Name == "FightingZonePart" then
                        local rel = c.CFrame:PointToObjectSpace(root.Position)
                        local half = c.Size / 2
                        add(string.format("  inside FightingZonePart=%s rel=(%.1f,%.1f,%.1f)",
                            tostring(math.abs(rel.X) <= half.X and math.abs(rel.Z) <= half.Z), rel.X, rel.Y, rel.Z))
                    end
                else
                    add("  child " .. c.Name .. " [" .. c.ClassName .. "]")
                end
            end
        end
        local sz = rs:FindFirstChild("SafeZoneCheck")
        add("SafeZoneCheck: " .. (sz and sz.ClassName or "missing"))
        if sz then
            local okM, mod = pcall(require, sz)
            if okM and type(mod) == "table" then
                zoneMod = mod
                add("  keys: " .. listKeys(mod))
                if char and type(mod.IsProtected) == "function" then
                    local okP, prot = pcall(mod.IsProtected, char)
                    add("  IsProtected(me)=" .. tostring(okP and prot or ("err " .. tostring(prot))))
                end
                if root and type(mod.IsProtected) == "function" then
                    local okP2, prot2 = pcall(mod.IsProtected, root)
                    add("  IsProtected(me.root)=" .. tostring(okP2 and prot2 or ("err " .. tostring(prot2))))
                end
            else
                add("  require failed: " .. tostring(mod))
            end
        end
        local cs = rs:FindFirstChild("ClanShared")
        local cr = cs and cs:FindFirstChild("ClanRules")
        if cr then
            local okC, cmod = pcall(require, cr)
            if okC and type(cmod) == "table" then
                add("ClanRules keys: " .. listKeys(cmod))
                for _, pl in ipairs(Players:GetPlayers()) do
                    if pl ~= LocalPlayer then
                        local okD, v = pcall(cmod.CanDamage, LocalPlayer, pl)
                        add("  CanDamage(me," .. pl.Name .. ")=" .. tostring(okD and v or ("err " .. tostring(v))))
                    end
                end
            else
                add("ClanRules require failed: " .. tostring(cmod))
            end
        else
            add("ClanRules: missing")
        end
        for _, pl in ipairs(Players:GetPlayers()) do
            local pc = pl.Character
            local ph = pc and pc:FindFirstChildOfClass("Humanoid")
            local prot = "?"
            if pc and zoneMod and type(zoneMod.IsProtected) == "function" then
                local okP, v = pcall(zoneMod.IsProtected, pc)
                prot = tostring(okP and v or ("err " .. tostring(v)))
            end
            add(string.format("player %s uid=%d lvl=%s hp=%s/%s protected=%s attrs[%s]", pl.Name, pl.UserId, tostring(lvlOf(pl)),
                tostring(ph and ph.Health), tostring(ph and ph.MaxHealth), prot, attrs(pl)))
        end
        local rsNames = {}
        for _, c in ipairs(rs:GetChildren()) do rsNames[#rsNames + 1] = c.Name .. "[" .. c.ClassName .. "]" end
        add("ReplicatedStorage children(" .. #rsNames .. "): " .. string.sub(table.concat(rsNames, ","), 1, 3000))
        local ps = LocalPlayer:FindFirstChild("PlayerScripts")
        if ps then
            local names = {}
            for _, d in ipairs(ps:GetDescendants()) do
                if d:IsA("LuaSourceContainer") then names[#names + 1] = d.Name end
            end
            add("PlayerScripts scripts(" .. #names .. "): " .. string.sub(table.concat(names, ","), 1, 3000))
        end
        local pg = LocalPlayer:FindFirstChild("PlayerGui")
        if pg then
            local names = {}
            for _, c in ipairs(pg:GetChildren()) do names[#names + 1] = c.Name .. "[" .. c.ClassName .. "]" end
            add("PlayerGui(" .. #names .. "): " .. string.sub(table.concat(names, ","), 1, 2500))
        end
        local wsMatch = {}
        for _, c in ipairs(Workspace:GetChildren()) do
            if kwMatch(c.Name) then wsMatch[#wsMatch + 1] = c.Name .. "[" .. c.ClassName .. "]" end
        end
        add("Workspace kw: " .. table.concat(wsMatch, ","))
        local hits = {}
        for _, d in ipairs(rs:GetDescendants()) do
            local ln = string.lower(d.Name)
            if ln:find("animal", 1, true) or ln:find("morph", 1, true) or ln:find("select", 1, true) then
                hits[#hits + 1] = d:GetFullName() .. "[" .. d.ClassName .. "]"
                if #hits >= 40 then break end
            end
        end
        add("animal/morph/select rs hits: " .. table.concat(hits, " | "))
        if ps then
            local hits2 = {}
            for _, d in ipairs(ps:GetDescendants()) do
                local ln = string.lower(d.Name)
                if ln:find("animal", 1, true) or ln:find("morph", 1, true) or ln:find("select", 1, true) then
                    hits2[#hits2 + 1] = d.Name .. "[" .. d.ClassName .. "]"
                    if #hits2 >= 20 then break end
                end
            end
            add("animal/morph/select ps hits: " .. table.concat(hits2, ","))
        end
    end
    sendProbe("mainlandprobe", table.concat(lines, "\n"))
end

-- PvP + animal-selection probe 2: sources of SafeZoneCheck / ClanRules /
-- PvPProtectionClient / MorphHints / AvatarEditor / AnimalCalls, the
-- AnimalsGUI & MorphHints UI trees (texts, buttons, embedded scripts), the
-- character children (is there a morph/animal model?) and Workspace.Teams.
function Fast.probePvp2()
    local lines = {}
    local function add(s) lines[#lines + 1] = tostring(s) end
    local function flush()
        if #lines > 0 then
            sendProbe("pvp2probe", table.concat(lines, "\n"))
            lines = {}
        end
    end
    local env = type(getgenv) == "function" and getgenv() or _G
    local decompileFn = env.decompile or decompile
    local getBytecode = env.getscriptbytecode or getscriptbytecode
    local function sourceOf(inst, cap)
        local src = nil
        if type(getBytecode) == "function" then
            local okB, bytes = pcall(getBytecode, inst)
            if okB and type(bytes) == "string" and #bytes > 0 and type(decompileFn) == "function" then
                local okD, text = pcall(decompileFn, bytes)
                if okD and type(text) == "string" and #text > 0 then src = text end
            end
        end
        if not src and type(decompileFn) == "function" then
            local okD, text = pcall(decompileFn, inst)
            if okD and type(text) == "string" and #text > 0 then src = text end
        end
        cap = cap or 9000
        if src and #src > cap then src = src:sub(1, cap) .. "\n...[truncated]" end
        return src
    end
    add("== pvp/animal probe2 v" .. WIP_VERSION .. " place=" .. tostring(game.PlaceId))
    local okAll, allScripts = pcall(collectGameScripts)
    local scripts = (okAll and type(allScripts) == "table") and allScripts or {}
    local wanted = { "SafeZoneCheck", "ClanRules", "AnimalCalls", "PvPProtectionClient", "MorphHints",
        "AvatarEditorClient", "AnimalCallClient", "ClanClient", "AvatarEditorShared", "DinoPackDisplayClient", "SkinClickHandler" }
    local found, seen = {}, {}
    for _, nm in ipairs(wanted) do
        for _, inst in ipairs(scripts) do
            local okN, iname = pcall(function() return inst.Name end)
            if okN and iname == nm and not seen[inst] then
                seen[inst] = true
                found[#found + 1] = { name = nm, inst = inst }
                break
            end
        end
    end
    for _, t in ipairs(found) do
        local okF, full = pcall(function() return t.inst:GetFullName() end)
        add("== " .. t.name .. " [" .. tostring(t.inst.ClassName) .. "] " .. tostring(okF and full or "?") .. " START")
        flush()
        local src = sourceOf(t.inst)
        add("== " .. t.name .. " source=" .. tostring(src and #src or 0))
        if src then add(src) end
        flush()
        task.wait(0.6)
    end
    local pg = LocalPlayer:FindFirstChild("PlayerGui")
    local function dumpGui(gui, maxN)
        local n = 0
        for _, d in ipairs(gui:GetDescendants()) do
            n = n + 1
            if n > maxN then add("  ...gui truncated"); break end
            local okP, p = pcall(function() return d:GetFullName() end)
            local rel = okP and tostring(p):gsub("^.*PlayerGui%.?", "") or tostring(d.Name)
            local extra = ""
            if d:IsA("TextLabel") or d:IsA("TextButton") then
                extra = " text=\"" .. tostring(d.Text):gsub("\n", " "):sub(1, 70) .. "\""
            end
            add("  " .. rel .. " [" .. tostring(d.ClassName) .. "]" .. extra)
        end
        add("  gui total=" .. n)
    end
    for _, gname in ipairs({ "AnimalsGUI", "MorphHints", "PvPProtectionToast", "WingsMenu" }) do
        flush()
        local g = pg and pg:FindFirstChild(gname)
        add("GUI " .. gname .. ": " .. (g and "found" or "missing"))
        if g then
            dumpGui(g, 140)
            flush()
            for _, d in ipairs(g:GetDescendants()) do
                if d:IsA("LuaSourceContainer") then
                    add("  gui script " .. d.Name .. " [" .. d.ClassName .. "] START")
                    flush()
                    local src = sourceOf(d)
                    add("  gui script " .. d.Name .. " source=" .. tostring(src and #src or 0))
                    if src then add(src) end
                    flush()
                    task.wait(0.5)
                end
            end
        end
    end
    local char = LocalPlayer.Character
    if char then
        local kids = {}
        for _, c in ipairs(char:GetChildren()) do
            kids[#kids + 1] = c.Name .. "[" .. c.ClassName .. "]"
            if #kids >= 80 then break end
        end
        add("char children: " .. table.concat(kids, ","))
    end
    local teams = Workspace:FindFirstChild("Teams")
    if teams then
        for _, t in ipairs(teams:GetChildren()) do
            local mem = {}
            for _, m in ipairs(t:GetChildren()) do mem[#mem + 1] = m.Name end
            add("team " .. t.Name .. ": " .. table.concat(mem, ","))
        end
    end
    local pod = Workspace:FindFirstChild("DinoPackPodiums")
    if pod then
        local names = {}
        for _, c in ipairs(pod:GetChildren()) do names[#names + 1] = c.Name .. "[" .. c.ClassName .. "]" end
        add("DinoPackPodiums: " .. table.concat(names, ","))
    end
    sendProbe("pvp2probe", table.concat(lines, "\n"))
end

-- Clan / animal-skin selection probe: SkinButton attributes (SkinKind,
-- SkinFolder, SkinModel -> Events.SkinButtonRequest), ClanShared modules
-- (ClanConfig etc.), ClanClient keyword excerpts (war/pvp/team), and the
-- Workspace clan boards/signs texts.
function Fast.probeClan()
    local lines = {}
    local function add(s) lines[#lines + 1] = tostring(s) end
    local function flush()
        if #lines > 0 then
            sendProbe("clanprobe", table.concat(lines, "\n"))
            lines = {}
        end
    end
    local env = type(getgenv) == "function" and getgenv() or _G
    local decompileFn = env.decompile or decompile
    local getBytecode = env.getscriptbytecode or getscriptbytecode
    local function sourceOf(inst, cap)
        local src = nil
        if type(getBytecode) == "function" then
            local okB, bytes = pcall(getBytecode, inst)
            if okB and type(bytes) == "string" and #bytes > 0 and type(decompileFn) == "function" then
                local okD, text = pcall(decompileFn, bytes)
                if okD and type(text) == "string" and #text > 0 then src = text end
            end
        end
        if not src and type(decompileFn) == "function" then
            local okD, text = pcall(decompileFn, inst)
            if okD and type(text) == "string" and #text > 0 then src = text end
        end
        cap = cap or 12000
        if src and #src > cap then src = src:sub(1, cap) .. "\n...[truncated]" end
        return src
    end
    add("== clan/skin probe v" .. WIP_VERSION .. " place=" .. tostring(game.PlaceId))
    local pg = LocalPlayer:FindFirstChild("PlayerGui")
    if pg then
        local n = 0
        for _, d in ipairs(pg:GetDescendants()) do
            if d:IsA("GuiButton") and d:GetAttribute("SkinKind") ~= nil then
                n = n + 1
                if n <= 90 then
                    local okF, full = pcall(function() return d:GetFullName() end)
                    add(string.format("skinbtn %s kind=%s folder=%s model=%s lockedItem=%s price=%s", tostring(okF and full or d.Name),
                        tostring(d:GetAttribute("SkinKind")), tostring(d:GetAttribute("SkinFolder")), tostring(d:GetAttribute("SkinModel")),
                        tostring(d:GetAttribute("LockedItem")), tostring(d:GetAttribute("LockedPrice"))))
                end
            end
        end
        add("skin buttons total=" .. n)
    end
    local char = LocalPlayer.Character
    if char then
        local hm = char:FindFirstChild("hasMorph")
        local hu = char:FindFirstChild("Human")
        add("char hasMorph=" .. tostring(hm and hm.Value) .. " Human=" .. tostring(hu and hu.Value))
    end
    flush()
    local okRs, rs = pcall(function() return game:GetService("ReplicatedStorage") end)
    if okRs and rs then
        local cs = rs:FindFirstChild("ClanShared")
        add("ClanShared: " .. (cs and "found" or "missing"))
        if cs then
            for _, c in ipairs(cs:GetChildren()) do add("  " .. c.Name .. " [" .. c.ClassName .. "]") end
            flush()
            local remotes = cs:FindFirstChild("Remotes")
            if remotes then
                for _, c in ipairs(remotes:GetChildren()) do add("  remote " .. c.Name .. " [" .. c.ClassName .. "]") end
                flush()
            end
            for _, c in ipairs(cs:GetChildren()) do
                if c:IsA("ModuleScript") and c.Name ~= "ClanRules" then
                    add("== " .. c.Name .. " START")
                    flush()
                    local src = sourceOf(c, 16000)
                    add("== " .. c.Name .. " source=" .. tostring(src and #src or 0))
                    if src then add(src) end
                    flush()
                    task.wait(0.5)
                end
            end
        end
        local ev = rs:FindFirstChild("Events")
        if ev then
            for _, c in ipairs(ev:GetChildren()) do add("event " .. c.Name .. " [" .. c.ClassName .. "]") end
            flush()
        end
    end
    local okAll, allScripts = pcall(collectGameScripts)
    local scripts = (okAll and type(allScripts) == "table") and allScripts or {}
    for _, inst in ipairs(scripts) do
        local okN, nm = pcall(function() return inst.Name end)
        if okN and nm == "ClanClient" then
            add("== ClanClient keyword excerpts START")
            flush()
            local src = sourceOf(inst, 60000)
            add("== ClanClient full=" .. tostring(src and #src or 0))
            if src then
                local out = {}
                for line in string.gmatch(src, "[^\n]+") do out[#out + 1] = line end
                local kw = { "war", "War", "pvp", "PvP", "attack", "Attack", "enemy", "Enemy", "truce", "ally", "Ally", "team", "Team" }
                local marks, hits = {}, {}
                for i, line in ipairs(out) do
                    for _, k in ipairs(kw) do
                        if string.find(line, k, 1, true) then marks[i] = true break end
                    end
                end
                for i in pairs(marks) do
                    for j = math.max(1, i - 2), math.min(#out, i + 2) do hits[j] = true end
                end
                local buf = {}
                for i = 1, #out do if hits[i] then buf[#buf + 1] = i .. ": " .. out[i] end end
                add(string.sub(table.concat(buf, "\n"), 1, 14000))
            end
            flush()
            break
        end
    end
    for _, nm in ipairs({ "ClanLeaderboardBoard", "ClanRewardsSign" }) do
        local m = Workspace:FindFirstChild(nm)
        add("ws " .. nm .. ": " .. (m and "found" or "missing"))
        if m then
            local cnt = 0
            for _, d in ipairs(m:GetDescendants()) do
                if d:IsA("TextLabel") or d:IsA("TextButton") or d:IsA("SurfaceGui") or d:IsA("BillboardGui") then
                    cnt = cnt + 1
                    if cnt <= 30 then
                        local txt = ""
                        if d:IsA("TextLabel") or d:IsA("TextButton") then txt = " text=" .. string.sub(tostring(d.Text):gsub("\n", " "), 1, 120) end
                        add("  " .. d:GetFullName() .. " [" .. d.ClassName .. "]" .. txt)
                    end
                end
            end
        end
    end
    flush()
end

-- Clan probe 2: full ClanClient source (clan actions like SetPvP, anything
-- war/team related) and the ClanUI tree (buttons/pages).
function Fast.probeClan2()
    local lines = {}
    local function add(s) lines[#lines + 1] = tostring(s) end
    local function flush()
        if #lines > 0 then
            sendProbe("clanprobe2", table.concat(lines, "\n"))
            lines = {}
        end
    end
    local env = type(getgenv) == "function" and getgenv() or _G
    local decompileFn = env.decompile or decompile
    local getBytecode = env.getscriptbytecode or getscriptbytecode
    local function sourceOf(inst, cap)
        local src = nil
        if type(getBytecode) == "function" then
            local okB, bytes = pcall(getBytecode, inst)
            if okB and type(bytes) == "string" and #bytes > 0 and type(decompileFn) == "function" then
                local okD, text = pcall(decompileFn, bytes)
                if okD and type(text) == "string" and #text > 0 then src = text end
            end
        end
        if not src and type(decompileFn) == "function" then
            local okD, text = pcall(decompileFn, inst)
            if okD and type(text) == "string" and #text > 0 then src = text end
        end
        cap = cap or 120000
        if src and #src > cap then src = src:sub(1, cap) .. "\n...[truncated]" end
        return src
    end
    add("== clan probe2 v" .. WIP_VERSION)
    local pg = LocalPlayer:FindFirstChild("PlayerGui")
    local cu = pg and pg:FindFirstChild("ClanUI")
    if cu then
        local n = 0
        for _, d in ipairs(cu:GetDescendants()) do
            if d:IsA("TextButton") or d:IsA("TextLabel") then
                n = n + 1
                if n <= 140 then
                    local okF, full = pcall(function() return d:GetFullName() end)
                    add("clanui " .. tostring(okF and full or d.Name):gsub("^.*ClanUI%.?", "") .. " [" .. d.ClassName .. "] text="
                        .. string.sub(tostring(d.Text):gsub("\n", " "), 1, 60))
                end
            end
        end
        add("clanui items=" .. n)
    end
    flush()
    local okAll, allScripts = pcall(collectGameScripts)
    local scripts = (okAll and type(allScripts) == "table") and allScripts or {}
    for _, inst in ipairs(scripts) do
        local okN, nm = pcall(function() return inst.Name end)
        if okN and nm == "ClanClient" then
            add("== ClanClient full START")
            flush()
            local src = sourceOf(inst, 120000)
            add("== ClanClient source=" .. tostring(src and #src or 0))
            if src then add(src) end
            flush()
            break
        end
    end
end

-- PvP probe 3: humanoid WalkSpeed/JumpPower/JumpHeight (animal forms, sprint),
-- character RunHandler/combatHandler sources, AnimalsGUI Giraffe/Eagle/Penguin
-- nodes (skin buttons + attrs), sprint/speed/morph script names, AnimalCalls
-- module and the ClanRequest GetState reply shape.
function Fast.probePvp3()
    local lines = {}
    local function add(s) lines[#lines + 1] = tostring(s) end
    local function flush()
        if #lines > 0 then
            sendProbe("pvp3probe", table.concat(lines, "\n"))
            lines = {}
        end
    end
    local env = type(getgenv) == "function" and getgenv() or _G
    local decompileFn = env.decompile or decompile
    local getBytecode = env.getscriptbytecode or getscriptbytecode
    local function sourceOf(inst, cap)
        local src = nil
        if type(getBytecode) == "function" then
            local okB, bytes = pcall(getBytecode, inst)
            if okB and type(bytes) == "string" and #bytes > 0 and type(decompileFn) == "function" then
                local okD, text = pcall(decompileFn, bytes)
                if okD and type(text) == "string" and #text > 0 then src = text end
            end
        end
        if not src and type(decompileFn) == "function" then
            local okD, text = pcall(decompileFn, inst)
            if okD and type(text) == "string" and #text > 0 then src = text end
        end
        cap = cap or 12000
        if src and #src > cap then src = src:sub(1, cap) .. "\n...[truncated]" end
        return src
    end
    add("== pvp3 probe v" .. WIP_VERSION .. " place=" .. tostring(game.PlaceId))
    local char = LocalPlayer.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    if hum then
        add(string.format("humanoid WalkSpeed=%s JumpPower=%s JumpHeight=%s UseJumpPower=%s HipHeight=%s",
            tostring(hum.WalkSpeed), tostring(hum.JumpPower), tostring(hum.JumpHeight), tostring(hum.UseJumpPower), tostring(hum.HipHeight)))
        local out = {}
        local okA, a = pcall(function() return hum:GetAttributes() end)
        if okA and type(a) == "table" then
            for k, v in pairs(a) do out[#out + 1] = tostring(k) .. "=" .. tostring(v) end
        end
        add("humanoid attrs: " .. table.concat(out, " "))
    end
    flush()
    for _, nm in ipairs({ "RunHandler", "combatHandler" }) do
        local inst = char and char:FindFirstChild(nm)
        if inst and inst:IsA("LuaSourceContainer") then
            add("== char script " .. nm .. " START")
            flush()
            local src = sourceOf(inst, 9000)
            add("== " .. nm .. " source=" .. tostring(src and #src or 0))
            if src then add(src) end
            flush()
            task.wait(0.4)
        end
    end
    local pg = LocalPlayer:FindFirstChild("PlayerGui")
    local ag = pg and pg:FindFirstChild("AnimalsGUI")
    local animalsNode = ag and ag:FindFirstChild("Animals", true)
    if animalsNode then
        local names = {}
        for _, c in ipairs(animalsNode:GetChildren()) do names[#names + 1] = c.Name .. "[" .. c.ClassName .. "]" end
        add("Animals node children(" .. #names .. "): " .. table.concat(names, ","))
        flush()
        for _, c in ipairs(animalsNode:GetChildren()) do
            local ln = string.lower(c.Name)
            if ln:find("giraffe", 1, true) or ln:find("eagle", 1, true) or ln:find("penguin", 1, true) or ln == "human" then
                add("== animal node " .. c.Name)
                local n = 0
                for _, d in ipairs(c:GetDescendants()) do
                    if d:IsA("GuiButton") or d:IsA("TextLabel") or d:IsA("ImageLabel") then
                        n = n + 1
                        if n <= 40 then
                            local attrsOut = {}
                            local okA2, a2 = pcall(function() return d:GetAttributes() end)
                            if okA2 and type(a2) == "table" then
                                for k, v in pairs(a2) do attrsOut[#attrsOut + 1] = tostring(k) .. "=" .. tostring(v) end
                            end
                            local tx = ""
                            if d:IsA("TextLabel") or d:IsA("GuiButton") then tx = " text=" .. string.sub(tostring(d.Text or ""):gsub("\n", " "), 1, 40) end
                            add("  " .. tostring(d:GetFullName()):gsub("^.*Animals%.?", "") .. " [" .. d.ClassName .. "]" .. tx
                                .. (#attrsOut > 0 and (" {" .. table.concat(attrsOut, ",") .. "}") or ""))
                        end
                    end
                end
                add("  items=" .. n)
                flush()
            end
        end
    else
        add("Animals node: not found")
    end
    local okAll, allScripts = pcall(collectGameScripts)
    local scripts = (okAll and type(allScripts) == "table") and allScripts or {}
    local hits = {}
    for _, inst in ipairs(scripts) do
        local okN, nm = pcall(function() return inst.Name end)
        if okN and type(nm) == "string" then
            local ln = string.lower(nm)
            if ln:find("sprint", 1, true) or ln:find("speed", 1, true) or ln:find("animalcall", 1, true) or ln:find("morph", 1, true) then
                local okF, full = pcall(function() return inst:GetFullName() end)
                hits[#hits + 1] = tostring(okF and full or nm) .. "[" .. inst.ClassName .. "]"
            end
        end
    end
    add("scripts sprint/speed/animalcall/morph: " .. table.concat(hits, " | "))
    flush()
    local okRs, rs = pcall(function() return game:GetService("ReplicatedStorage") end)
    if okRs and rs then
        local ac = rs:FindFirstChild("AnimalCalls")
        if ac then
            add("== AnimalCalls START")
            flush()
            local src = sourceOf(ac, 30000)
            add("== AnimalCalls source=" .. tostring(src and #src or 0))
            if src then add(src) end
            flush()
        end
        local cs = rs:FindFirstChild("ClanShared")
        local rem = cs and cs:FindFirstChild("Remotes")
        local req = rem and rem:FindFirstChild("ClanRequest")
        if req then
            local okI, res = pcall(function() return req:InvokeServer("GetState", nil) end)
            if okI and type(res) == "table" then
                local keys = {}
                for k, v in pairs(res) do
                    if type(v) == "table" then
                        local kk = {}
                        for k2 in pairs(v) do kk[#kk + 1] = tostring(k2); if #kk > 12 then break end end
                        keys[#keys + 1] = tostring(k) .. "={" .. table.concat(kk, ",") .. "}"
                    else
                        keys[#keys + 1] = tostring(k) .. "=" .. tostring(v)
                    end
                    if #keys > 30 then break end
                end
                add("GetState: " .. table.concat(keys, " "))
            else
                add("GetState failed: " .. tostring(res))
            end
            flush()
        end
    end
end

-- Animal skin handler probe: SkinsHandler module source (the Giraffe / Eagle /
-- Penguin buttons call SkinsHandler.SpawnSkin(folder, model, anim)), plus the
-- AnimalsGUI top-level children.
function Fast.probeSkins()
    local lines = {}
    local function add(s) lines[#lines + 1] = tostring(s) end
    local function flush()
        if #lines > 0 then
            sendProbe("skinsprobe", table.concat(lines, "\n"))
            lines = {}
        end
    end
    local env = type(getgenv) == "function" and getgenv() or _G
    local decompileFn = env.decompile or decompile
    local getBytecode = env.getscriptbytecode or getscriptbytecode
    local function sourceOf(inst, cap)
        local src = nil
        if type(getBytecode) == "function" then
            local okB, bytes = pcall(getBytecode, inst)
            if okB and type(bytes) == "string" and #bytes > 0 and type(decompileFn) == "function" then
                local okD, text = pcall(decompileFn, bytes)
                if okD and type(text) == "string" and #text > 0 then src = text end
            end
        end
        if not src and type(decompileFn) == "function" then
            local okD, text = pcall(decompileFn, inst)
            if okD and type(text) == "string" and #text > 0 then src = text end
        end
        cap = cap or 24000
        if src and #src > cap then src = src:sub(1, cap) .. "\n...[truncated]" end
        return src
    end
    add("== skins probe v" .. WIP_VERSION)
    local pg = LocalPlayer:FindFirstChild("PlayerGui")
    local ag = pg and pg:FindFirstChild("AnimalsGUI")
    if ag then
        local names = {}
        for _, c in ipairs(ag:GetChildren()) do names[#names + 1] = c.Name .. "[" .. c.ClassName .. "]" end
        add("AnimalsGUI children: " .. table.concat(names, ","))
        local sh = ag:FindFirstChild("SkinsHandler", true)
        if not sh then
            for _, d in ipairs(ag:GetDescendants()) do
                if d:IsA("ModuleScript") then sh = d break end
            end
        end
        add("SkinsHandler: " .. (sh and sh:GetFullName() or "not found"))
        flush()
        if sh then
            local src = sourceOf(sh, 30000)
            add("== SkinsHandler source=" .. tostring(src and #src or 0))
            if src then add(src) end
            flush()
        end
    else
        add("AnimalsGUI not found")
    end
end

-- PvP probe 4: players' ClanId/ClanRole/ClanPvP + CanDamage(me, other) +
-- IsProtected(other), SafeZonePart tagged parts, and the animal morph test: fire
-- Events.SpawnEvent:FireServer(folder, model, anim) for Giraffe / Eagle /
-- Penguin and log Humanoid WalkSpeed/JumpPower/JumpHeight + hasMorph/Human each
-- time, then restore the human form via Events.SkinButtonRequest("Human").
function Fast.probePvp4()
    local lines = {}
    local function add(s) lines[#lines + 1] = tostring(s) end
    local function flush()
        if #lines > 0 then
            sendProbe("pvp4probe", table.concat(lines, "\n"))
            lines = {}
        end
    end
    add("== pvp4 probe v" .. WIP_VERSION .. " place=" .. tostring(game.PlaceId))
    local okRs, rs = pcall(function() return game:GetService("ReplicatedStorage") end)
    for _, pl in ipairs(Players:GetPlayers()) do
        local ls = pl:FindFirstChild("leaderstats")
        local lv = ls and ls:FindFirstChild("Level")
        local pc = pl.Character
        local hum = pc and pc:FindFirstChildOfClass("Humanoid")
        add(string.format("player %s uid=%d lvl=%s hp=%s/%s clan=%s role=%s clanpvp=%s", pl.Name, pl.UserId,
            tostring(lv and lv.Value), tostring(hum and hum.Health), tostring(hum and hum.MaxHealth),
            tostring(pl:GetAttribute("ClanId")), tostring(pl:GetAttribute("ClanRole")), tostring(pl:GetAttribute("ClanPvP"))))
    end
    if okRs and rs then
        local cs = rs:FindFirstChild("ClanShared")
        local cr = cs and cs:FindFirstChild("ClanRules")
        if cr then
            local okC, mod = pcall(require, cr)
            if okC and type(mod) == "table" then
                for _, pl in ipairs(Players:GetPlayers()) do
                    if pl ~= LocalPlayer then
                        local okD, v = pcall(mod.CanDamage, LocalPlayer, pl)
                        add("CanDamage(me," .. pl.Name .. ")=" .. tostring(okD and v or ("err " .. tostring(v))))
                    end
                end
            end
        end
        local sz = rs:FindFirstChild("SafeZoneCheck")
        if sz then
            local okM, zmod = pcall(require, sz)
            if okM and type(zmod) == "table" and type(zmod.IsProtected) == "function" then
                for _, pl in ipairs(Players:GetPlayers()) do
                    local pc = pl.Character
                    if pc then
                        local okP, v = pcall(zmod.IsProtected, pc)
                        add("IsProtected(" .. pl.Name .. ")=" .. tostring(okP and v or ("err " .. tostring(v))))
                    end
                end
            end
        end
    end
    local okCS, CS = pcall(function() return game:GetService("CollectionService") end)
    if okCS and CS then
        local tagged = CS:GetTagged("SafeZonePart")
        add("SafeZonePart tagged: " .. #tagged)
        for i, p in ipairs(tagged) do
            if i <= 20 then
                if p:IsA("BasePart") then
                    add(string.format("  %s pos=(%.0f,%.0f,%.0f) size=(%.0f,%.0f,%.0f) rot=(%.0f,%.0f,%.0f)", p:GetFullName(),
                        p.Position.X, p.Position.Y, p.Position.Z, p.Size.X, p.Size.Y, p.Size.Z, p.Orientation.X, p.Orientation.Y, p.Orientation.Z))
                else
                    add("  " .. p:GetFullName() .. " [" .. p.ClassName .. "]")
                end
            end
        end
    end
    local function stats(tag)
        local char = LocalPlayer.Character
        local hum = char and char:FindFirstChildOfClass("Humanoid")
        local hm = char and char:FindFirstChild("hasMorph")
        local hu = char and char:FindFirstChild("Human")
        add(string.format("[%s] WalkSpeed=%s JumpPower=%s JumpHeight=%s hasMorph=%s Human=%s char=%s", tag,
            tostring(hum and hum.WalkSpeed), tostring(hum and hum.JumpPower), tostring(hum and hum.JumpHeight),
            tostring(hm and hm.Value), tostring(hu and hu.Value), char and char.Name or "nil"))
    end
    stats("before")
    flush()
    local ev = okRs and rs and rs:FindFirstChild("Events")
    local spawn = ev and ev:FindFirstChild("SpawnEvent")
    local sbr = ev and ev:FindFirstChild("SkinButtonRequest")
    if spawn then
        for _, t in ipairs({ { "giraffe", "giraffe1", "giraffeAnim" }, { "eagle", "eagle1", "eagleAnim" }, { "penguin", "normal_penguin", "penguinAnim" } }) do
            add("== morph try " .. t[1])
            local okS, errS = pcall(function() spawn:FireServer(t[1], t[2], t[3]) end)
            add("FireServer " .. t[1] .. ": " .. tostring(okS and "sent" or errS))
            task.wait(2.5)
            stats(t[1])
            flush()
            task.wait(0.5)
        end
        add("== restore human via SkinButtonRequest")
        if sbr then
            local okI, res = pcall(function() return sbr:InvokeServer("Human", nil, nil) end)
            add("SkinButtonRequest Human -> " .. tostring(okI and res or res))
            task.wait(2)
            stats("after-human")
        end
        flush()
    else
        add("SpawnEvent not found")
        flush()
    end
end

-- Variants probe: owned skin codes (skinStats / skinStats2 / otherstats) and,
-- with the WalkSpeed forcing removed in the main place, the real Humanoid
-- WalkSpeed/JumpPower/JumpHeight of a few Giraffe / Eagle / Penguin variants
-- (normal + gamepass), then restores the human form.
function Fast.probeVariants()
    local lines = {}
    local function add(s) lines[#lines + 1] = tostring(s) end
    local function flush()
        if #lines > 0 then
            sendProbe("variantsprobe", table.concat(lines, "\n"))
            lines = {}
        end
    end
    add("== variants probe v" .. WIP_VERSION .. " place=" .. tostring(game.PlaceId))
    local function dumpFolder(obj, tag)
        if not obj then add(tag .. ": missing") return end
        local names = {}
        for _, c in ipairs(obj:GetChildren()) do
            names[#names + 1] = c.Name .. "=" .. tostring(c.Value)
        end
        add(tag .. "(" .. #names .. "): " .. table.concat(names, ","))
    end
    dumpFolder(LocalPlayer:FindFirstChild("skinStats"), "skinStats")
    dumpFolder(LocalPlayer:FindFirstChild("skinStats2"), "skinStats2")
    local os_ = LocalPlayer:FindFirstChild("otherstats")
    if os_ then
        local parts = {}
        for _, c in ipairs(os_:GetChildren()) do
            local v = ""
            if c:IsA("ValueBase") then v = tostring(c.Value) end
            parts[#parts + 1] = c.Name .. "=" .. v
        end
        add("otherstats: " .. table.concat(parts, " | "))
    else
        add("otherstats: missing")
    end
    flush()
    local okRs, rs = pcall(function() return game:GetService("ReplicatedStorage") end)
    local ev = okRs and rs and rs:FindFirstChild("Events")
    local spawn = ev and ev:FindFirstChild("SpawnEvent")
    local sbr = ev and ev:FindFirstChild("SkinButtonRequest")
    if spawn then
        local tests = {
            { "giraffe", "giraffe1", "giraffeAnim" },
            { "giraffe", "giraffe2", "giraffeAnim" },
            { "giraffe", "gamepass1", "giraffe2Anim" },
            { "eagle", "eagle1", "eagleAnim" },
            { "eagle", "eagle2", "eagleAnim" },
            { "eagle", "gamepass1", "eagle2Anim" },
            { "penguin", "normal_penguin", "penguinAnim" },
            { "penguin", "cowboy_penguin", "penguinAnim" },
            { "penguin", "gamepass1", "premPenguinAnim" },
        }
        for _, t in ipairs(tests) do
            pcall(function() spawn:FireServer(t[1], t[2], t[3]) end)
            task.wait(2.0)
            local char = LocalPlayer.Character
            local hum = char and char:FindFirstChildOfClass("Humanoid")
            local hm = char and char:FindFirstChild("hasMorph")
            local hu = char and char:FindFirstChild("Human")
            add(string.format("[%s/%s] WalkSpeed=%s JumpPower=%s JumpHeight=%s hasMorph=%s Human=%s", t[1], t[2],
                tostring(hum and hum.WalkSpeed), tostring(hum and hum.JumpPower), tostring(hum and hum.JumpHeight),
                tostring(hm and hm.Value), tostring(hu and hu.Value)))
            flush()
        end
        if sbr then
            local ok, res = pcall(function() return sbr:InvokeServer("Human", nil, nil) end)
            add("restore human -> " .. tostring(ok and res or res))
        end
        flush()
    else
        add("SpawnEvent not found")
        flush()
    end
end

-- Sprint probe: what does LeftShift (char RunHandler, ContextActionService
-- "runAction") do to WalkSpeed / JumpPower on human, giraffe, eagle, penguin.
-- keypress 0xA0 = LeftShift (same keypress path as the Q attack).
function Fast.probeSprint()
    local lines = {}
    local function add(s) lines[#lines + 1] = tostring(s) end
    local function flush()
        if #lines > 0 then
            sendProbe("sprintprobe", table.concat(lines, "\n"))
            lines = {}
        end
    end
    local function stats(tag)
        local char = LocalPlayer.Character
        local hum = char and char:FindFirstChildOfClass("Humanoid")
        add(string.format("[%s] WalkSpeed=%s JumpPower=%s JumpHeight=%s", tag,
            tostring(hum and hum.WalkSpeed), tostring(hum and hum.JumpPower), tostring(hum and hum.JumpHeight)))
    end
    local function pressShift()
        -- VK_SHIFT 0x10 (0xA0 did nothing; measured: 0x10 toggles WalkSpeed 16<->30)
        if type(keypress) == "function" then
            pcall(keypress, 0x10)
            task.wait(0.1)
            pcall(keyrelease, 0x10)
        end
    end
    add("== sprint probe v" .. WIP_VERSION .. " keypress=" .. tostring(type(keypress) == "function"))
    local okRs, rs = pcall(function() return game:GetService("ReplicatedStorage") end)
    local ev = okRs and rs and rs:FindFirstChild("Events")
    local spawn = ev and ev:FindFirstChild("SpawnEvent")
    local sbr = ev and ev:FindFirstChild("SkinButtonRequest")
    stats("human-start")
    flush()
    if spawn then
        for _, t in ipairs({ { "giraffe", "giraffe1", "giraffeAnim" }, { "eagle", "eagle1", "eagleAnim" }, { "penguin", "normal_penguin", "penguinAnim" } }) do
            pcall(function() spawn:FireServer(t[1], t[2], t[3]) end)
            task.wait(2.0)
            stats(t[1] .. "-nosprint")
            pressShift()
            task.wait(0.6)
            stats(t[1] .. "-shift1")
            pressShift()
            task.wait(0.6)
            stats(t[1] .. "-shift2")
            flush()
        end
    end
    if sbr then pcall(function() sbr:InvokeServer("Human", nil, nil) end) end
    task.wait(1.5)
    stats("human-again")
    flush()
end

-- Sprint probe 2: LeftShift keycode variants (VK_SHIFT 0x10 / LSHIFT 0xA0 /
-- RSHIFT 0xA1) + ContextActionService "runAction" button state (title text).
function Fast.probeSprint2()
    local lines = {}
    local function add(s) lines[#lines + 1] = tostring(s) end
    local function flush()
        if #lines > 0 then
            sendProbe("sprintprobe2", table.concat(lines, "\n"))
            lines = {}
        end
    end
    local function stats(tag)
        local char = LocalPlayer.Character
        local hum = char and char:FindFirstChildOfClass("Humanoid")
        add(string.format("[%s] WalkSpeed=%s JumpPower=%s JumpHeight=%s", tag,
            tostring(hum and hum.WalkSpeed), tostring(hum and hum.JumpPower), tostring(hum and hum.JumpHeight)))
    end
    local cas = game:GetService("ContextActionService")
    local okB, btn = pcall(function() return cas:GetButton("runAction") end)
    local function btnText()
        if not (okB and btn) then return "no-button" end
        local l = btn:FindFirstChildWhichIsA("TextLabel", true)
        return l and tostring(l.Text) or "?"
    end
    add("== sprint probe2 v" .. WIP_VERSION .. " keypress=" .. tostring(type(keypress) == "function") .. " runAction button=" .. tostring(okB and btn ~= nil) .. " title=" .. btnText())
    stats("start")
    flush()
    for _, code in ipairs({ 0x10, 0xA0, 0xA1 }) do
        if type(keypress) == "function" then
            pcall(keypress, code)
            task.wait(0.12)
            pcall(keyrelease, code)
        end
        task.wait(0.6)
        stats(string.format("after key 0x%X title=%s", code, btnText()))
        flush()
    end
end

-- Animal-attack probe: after morphing (giraffe7), dump character children /
-- attributes, tools in char & Backpack (SkillTool tools), ability/attack/hitbox
-- script names and the AvatarAbilitiesInterface source.
function Fast.probeAnimalAtk()
    local lines = {}
    local function add(s) lines[#lines + 1] = tostring(s) end
    local function flush()
        if #lines > 0 then
            sendProbe("animalatkprobe", table.concat(lines, "\n"))
            lines = {}
        end
    end
    local env = type(getgenv) == "function" and getgenv() or _G
    local decompileFn = env.decompile or decompile
    local getBytecode = env.getscriptbytecode or getscriptbytecode
    local function sourceOf(inst, cap)
        local src = nil
        if type(getBytecode) == "function" then
            local okB, bytes = pcall(getBytecode, inst)
            if okB and type(bytes) == "string" and #bytes > 0 and type(decompileFn) == "function" then
                local okD, text = pcall(decompileFn, bytes)
                if okD and type(text) == "string" and #text > 0 then src = text end
            end
        end
        if not src and type(decompileFn) == "function" then
            local okD, text = pcall(decompileFn, inst)
            if okD and type(text) == "string" and #text > 0 then src = text end
        end
        cap = cap or 14000
        if src and #src > cap then src = src:sub(1, cap) .. "\n...[truncated]" end
        return src
    end
    add("== animal attack probe v" .. WIP_VERSION)
    local sh = LocalPlayer.Character
    if sh and sh:FindFirstChild("Human") then
        local okRs, rs = pcall(function() return game:GetService("ReplicatedStorage") end)
        local ev = okRs and rs and rs:FindFirstChild("Events")
        local spawn = ev and ev:FindFirstChild("SpawnEvent")
        if spawn then
            pcall(function() spawn:FireServer("giraffe", "giraffe7", "giraffeAnim") end)
            task.wait(2.0)
        end
    end
    local char = LocalPlayer.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    if char then
        local kids = {}
        for _, c in ipairs(char:GetChildren()) do kids[#kids + 1] = c.Name .. "[" .. c.ClassName .. "]" end
        add("char=" .. char.Name .. " children(" .. #kids .. "): " .. table.concat(kids, ","))
        local attrs = {}
        local okA, a = pcall(function() return char:GetAttributes() end)
        if okA and type(a) == "table" then for k, v in pairs(a) do attrs[#attrs + 1] = tostring(k) .. "=" .. tostring(v) end end
        add("char attrs: " .. table.concat(attrs, " "))
    end
    if hum then
        add(string.format("hum WalkSpeed=%s JumpPower=%s JumpHeight=%s HipHeight=%s", tostring(hum.WalkSpeed), tostring(hum.JumpPower), tostring(hum.JumpHeight), tostring(hum.HipHeight)))
    end
    local function dumpTools(container, tag)
        if not container then add(tag .. ": missing") return end
        local parts = {}
        for _, ch in ipairs(container:GetChildren()) do
            if ch:IsA("Tool") then
                parts[#parts + 1] = string.format("%s[SkillTool=%s SkillName=%s]", ch.Name, tostring(ch:GetAttribute("SkillTool")), tostring(ch:GetAttribute("SkillName")))
            end
        end
        add(tag .. " tools(" .. #parts .. "): " .. table.concat(parts, ", "))
    end
    dumpTools(char, "char")
    dumpTools(LocalPlayer:FindFirstChildOfClass("Backpack"), "backpack")
    flush()
    local okAll, allScripts = pcall(collectGameScripts)
    local scripts = (okAll and type(allScripts) == "table") and allScripts or {}
    local hits, ability = {}, nil
    for _, inst in ipairs(scripts) do
        local okN, nm = pcall(function() return inst.Name end)
        if okN and type(nm) == "string" then
            local ln = string.lower(nm)
            if ln:find("abilit", 1, true) or ln:find("attack", 1, true) or ln:find("hitbox", 1, true)
                or ln:find("combat", 1, true) or ln:find("animal", 1, true) then
                local okF, full = pcall(function() return inst:GetFullName() end)
                hits[#hits + 1] = tostring(okF and full or nm) .. "[" .. inst.ClassName .. "]"
                if ln:find("abilit", 1, true) and not ability then ability = inst end
            end
        end
    end
    add("ability/attack/hitbox scripts: " .. table.concat(hits, " | "))
    flush()
    if ability then
        add("== " .. ability:GetFullName() .. " START")
        flush()
        local src = sourceOf(ability, 20000)
        add("== " .. ability.Name .. " source=" .. tostring(src and #src or 0))
        if src then add(src) end
        flush()
    end
end

-- Title probe: title-related scripts/modules (name contains "title"), their
-- decompiled sources, title-related ReplicatedStorage instances and attributes.
function Fast.titleProbe()
    local lines = {}
    local function add(s) lines[#lines + 1] = s end
    add("== title probe v" .. WIP_VERSION .. " place=" .. tostring(game.PlaceId))
    local env = type(getgenv) == "function" and getgenv() or _G
    local decompileFn = env.decompile or decompile
    local getBytecode = env.getscriptbytecode or getscriptbytecode
    add("LocalPlayer Title attr: " .. tostring(LocalPlayer:GetAttribute("Title"))
        .. " Titles: " .. tostring(LocalPlayer:GetAttribute("Titles"))
        .. " EquippedTitle: " .. tostring(LocalPlayer:GetAttribute("EquippedTitle")))
    local okRs, rs = pcall(function() return game:GetService("ReplicatedStorage") end)
    if okRs and rs then
        for _, d in ipairs(rs:GetDescendants()) do
            local okN, nm = pcall(function() return d.Name end)
            if okN and type(nm) == "string" and string.find(string.lower(nm), "title", 1, true) then
                local okF, full = pcall(function() return d:GetFullName() end)
                add("RS " .. tostring(d.ClassName) .. " " .. tostring(okF and full or nm))
            end
        end
    end
    local targets = {}
    for _, inst in ipairs(collectGameScripts()) do
        local okN, nm = pcall(function() return inst:GetFullName() end)
        if okN and type(nm) == "string" then
            local low = string.lower(nm)
            if string.find(low, "title", 1, true) or string.find(low, "trophy", 1, true)
                or (string.find(low, "kill", 1, true) and not string.find(low, "skillsinrs", 1, true)) then
                targets[#targets + 1] = { name = nm, inst = inst }
                if #targets >= 8 then break end
            end
        end
    end
    add("title scripts: " .. #targets)
    for _, t in ipairs(targets) do
        local src = nil
        if type(getBytecode) == "function" then
            local okB, bytes = pcall(getBytecode, t.inst)
            if okB and type(bytes) == "string" and #bytes > 0 and type(decompileFn) == "function" then
                local okD, text = pcall(decompileFn, bytes)
                if okD and type(text) == "string" and #text > 0 then src = text end
            end
        end
        if not src and type(decompileFn) == "function" then
            local okD, text = pcall(decompileFn, t.inst)
            if okD and type(text) == "string" and #text > 0 then src = text end
        end
        add("== " .. t.name .. " source (" .. tostring(src and #src or 0) .. " chars)")
        if src then
            local cap = 30000
            if #src > cap then src = src:sub(1, cap) .. "\n...[truncated]" end
            add(src)
        else
            add("decompile unavailable")
        end
        task.wait(1.5)
    end
    -- UI scan: ScreenGuis, title-labelled elements and comma-formatted numbers
    -- (the kill count / title requirement text)
    local pg = LocalPlayer:FindFirstChild("PlayerGui")
    if pg then
        for _, d in ipairs(pg:GetChildren()) do
            add("gui " .. tostring(d.Name) .. " [" .. tostring(d.ClassName) .. "]")
        end
        local seenNum = 0
        for _, d in ipairs(pg:GetDescendants()) do
            local cl = d.ClassName
            if cl == "TextLabel" or cl == "TextButton" then
                local txt = tostring(d.Text)
                local lowName = string.lower(tostring(d.Name))
                local lowTxt = string.lower(txt)
                if string.find(lowName, "title", 1, true) or string.find(lowTxt, "title", 1, true) then
                    add("titleUI " .. tostring(d:GetFullName()) .. " text=\"" .. txt .. "\"")
                elseif string.match(txt, "%d,%d%d%d") then
                    seenNum = seenNum + 1
                    if seenNum <= 30 then
                        add("numUI " .. tostring(d:GetFullName()) .. " text=\"" .. txt .. "\"")
                    end
                end
            end
        end
        add("numUI total: " .. seenNum)
    end
    -- leaderstats + ControlsGUI (killsframe) scripts, and hook TitleEvent payloads
    local ls = LocalPlayer:FindFirstChild("leaderstats")
    if ls then
        for _, v in ipairs(ls:GetChildren()) do
            add("leaderstats " .. tostring(v.Name) .. "=" .. tostring(v.Value))
        end
    end
    local cg = pg and pg:FindFirstChild("ControlsGUI")
    if cg then
        local kf = cg:FindFirstChild("killsframe")
        if kf then
            local nT = 0
            for _, d in ipairs(kf:GetDescendants()) do
                if d:IsA("TextLabel") or d:IsA("TextButton") then
                    nT = nT + 1
                    if nT <= 45 then
                        local okF, full = pcall(function() return d:GetFullName() end)
                        add("kfText " .. tostring(okF and full or d.Name) .. " = \"" .. tostring(d.Text) .. "\"")
                    end
                end
            end
            add("kfText count: " .. nT)
        end
        local ctrl = {}
        for _, d in ipairs(cg:GetDescendants()) do
            if d:IsA("LuaSourceContainer") then ctrl[#ctrl + 1] = d end
        end
        add("ControlsGUI scripts: " .. #ctrl)
        for i, d in ipairs(ctrl) do
            local okF, full = pcall(function() return d:GetFullName() end)
            local label = tostring(okF and full or d.Name)
            add("controls script " .. label .. " [" .. tostring(d.ClassName) .. "]")
            if i <= 4 then
                local src2 = nil
                if type(getBytecode) == "function" then
                    local okB, bytes = pcall(getBytecode, d)
                    if okB and type(bytes) == "string" and #bytes > 0 and type(decompileFn) == "function" then
                        local okD, text = pcall(decompileFn, bytes)
                        if okD and type(text) == "string" and #text > 0 then src2 = text end
                    end
                end
                if not src2 and type(decompileFn) == "function" then
                    local okD, text = pcall(decompileFn, d)
                    if okD and type(text) == "string" and #text > 0 then src2 = text end
                end
                if src2 then
                    local cap2 = 26000
                    if #src2 > cap2 then src2 = src2:sub(1, cap2) .. "\n...[truncated]" end
                    add("== " .. label .. " source (" .. tostring(#src2) .. " chars)\n" .. src2)
                else
                    add("decompile unavailable: " .. label)
                end
            end
        end
    end
    local okEv, rsEv = pcall(function() return game:GetService("ReplicatedStorage") end)
    if okEv and rsEv then
        local evs = rsEv:FindFirstChild("Events")
        local te = evs and evs:FindFirstChild("TitleEvent")
        if te and not Fast.titleEventHooked then
            Fast.titleEventHooked = true
            pcall(function()
                te.OnClientEvent:Connect(function(...)
                    local now = os.clock()
                    if now - (Fast.titleEventAt or 0) < 1 then return end
                    Fast.titleEventAt = now
                    local parts = {}
                    for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end
                    teamLog("titleevent", table.concat(parts, " | "), 1)
                end)
            end)
        end
    end
    sendProbe("titleprobe", table.concat(lines, "\n"))
end

-- Health-drop probe: tells us when damage lands relative to the telegraphs, and
-- what state the bot was in (speed / walk speed / humanoid state / whether a
-- lane or a homing circle was on it) so failed dodges can be diagnosed from
-- /logs alone.
local function watchDamage(char)
    if not char then return end
    local hum = char:FindFirstChildOfClass("Humanoid")
    if not hum then return end
    local last = hum.Health
    track(hum.HealthChanged:Connect(function(hp)
        if hp < last then
            local dmg = last - hp
            local root = char:FindFirstChild("HumanoidRootPart")
            local px, pz = 0, 0
            local speed = 0
            if root then
                px, pz = root.Position.X, root.Position.Z
                local vel = root.AssemblyLinearVelocity or root.Velocity
                if vel then speed = math.sqrt(vel.X * vel.X + vel.Z * vel.Z) end
            end
            local bestDesc = nil
            local bestDist = math.huge
            for _, info in pairs(circleActive) do
                local dx, dz = px - info.pos.X, pz - info.pos.Z
                local d = math.sqrt(dx * dx + dz * dz)
                if d < bestDist then
                    bestDist = d
                    bestDesc = string.format("active r=%.1f d=%.1f%s", info.maxRadius or info.radius, d, info.homing and " homing" or "")
                end
            end
            for _, g in ipairs(circleGhosts) do
                local dx, dz = px - g.pos.X, pz - g.pos.Z
                local d = math.sqrt(dx * dx + dz * dz)
                if d < bestDist then
                    bestDist = d
                    bestDesc = string.format("ghost r=%.1f d=%.1f", g.radius, d)
                end
            end
            local laneDesc = nil
            if root then
                local rp = root.Position
                for _, info in pairs(Dodge.rectActive) do
                    local ok, lp = pcall(function() return info.cframe:PointToObjectSpace(rp) end)
                    if ok and lp then
                        local ex, ez = info.halfX + CFG.dodgeMargin, info.halfZ + CFG.dodgeMargin
                        local rx, rz = ex - math.abs(lp.X), ez - math.abs(lp.Z)
                        if rx > 0 and rz > 0 then
                            laneDesc = string.format("lane depth=%.1f hx=%.1f hz=%.1f", math.min(rx, rz), info.halfX, info.halfZ)
                            break
                        end
                    end
                end
            end
            local state = "?"
            local okState, st = pcall(function() return hum:GetState().Name end)
            if okState and type(st) == "string" then state = st end
            teamLog("damage", string.format(
                "dmg=%.0f hp=%.0f pos=(%.1f,%.1f) near=%s phase=%s ws=%.0f speed=%.0f state=%s swingAge=%.2f%s",
                dmg, hp, px, pz, bestDesc or "none", tostring(coordination.phase),
                hum.WalkSpeed or 0, speed, state, os.clock() - (Combat.last or 0),
                laneDesc and (" " .. laneDesc) or ""))
        end
        last = hp
    end))
end

-- Boot and register the next teleport after the game has loaded.
if game:IsLoaded() then
    start()
else
    game.Loaded:Wait()
    start()
end
queueWipTeleport()
startCoordination()
teamLog("boot", "WIP v" .. WIP_VERSION .. " place=" .. tostring(game.PlaceId) .. " job=" .. tostring(game.JobId))

-- Probes: one game snapshot a few seconds after start, then damage events.
task.delay(8, function()
    if lifecycleEnv.WipStop == stopWip and getMyIndex() == 0 then
        local ok, err = pcall(runGameProbe)
        if not ok then teamLog("probe-error", "gameprobe: " .. tostring(err)) end
    end
end)
task.delay(14, function()
    if lifecycleEnv.WipStop == stopWip and getMyIndex() == 0 then
        local ok, err = pcall(runDeepProbe)
        if not ok then teamLog("probe-error", "deepprobe: " .. tostring(err)) end
    end
end)
task.delay(20, function()
    if lifecycleEnv.WipStop == stopWip and getMyIndex() == 0 then
        local ok, err = pcall(runSkillProbe)
        if not ok then teamLog("probe-error", "skillprobe: " .. tostring(err)) end
    end
end)
task.delay(22, function()
    if lifecycleEnv.WipStop == stopWip then
        local ok, err = pcall(Skill.logRanking)
        if not ok then teamLog("probe-error", "skillrank: " .. tostring(err)) end
    end
end)
task.delay(26, function()
    if lifecycleEnv.WipStop == stopWip and getMyIndex() == 0 then
        local ok, err = pcall(runPetProbe)
        if not ok then teamLog("probe-error", "petprobe: " .. tostring(err)) end
    end
end)
task.delay(30, function()
    if lifecycleEnv.WipStop == stopWip and getMyIndex() == 0 then
        local ok, err = pcall(runPetShopProbe)
        if not ok then teamLog("probe-error", "petshopprobe: " .. tostring(err)) end
    end
end)
task.delay(34, function()
    if lifecycleEnv.WipStop == stopWip and getMyIndex() == 0 then
        local ok, err = pcall(runBossProbe)
        if not ok then teamLog("probe-error", "bossprobe: " .. tostring(err)) end
    end
end)
task.delay(38, function()
    if lifecycleEnv.WipStop == stopWip and getMyIndex() == 0 then
        local ok, err = pcall(runGateProbe)
        if not ok then teamLog("probe-error", "gateprobe: " .. tostring(err)) end
    end
end)
task.delay(42, function()
    if lifecycleEnv.WipStop == stopWip and getMyIndex() == 0 then
        local ok, err = pcall(runGrassProbe)
        if not ok then teamLog("probe-error", "grassprobe: " .. tostring(err)) end
    end
end)
task.delay(46, function()
    if lifecycleEnv.WipStop == stopWip and getMyIndex() == 0 then
        local ok, err = pcall(Fast.titleProbe)
        if not ok then teamLog("probe-error", "titleprobe: " .. tostring(err)) end
    end
end)
task.delay(50, function()
    if lifecycleEnv.WipStop == stopWip and getMyIndex() == 0 then
        local ok, err = pcall(Fast.probeGrass3)
        if not ok then teamLog("probe-error", "grassprobe3: " .. tostring(err)) end
    end
end)
task.delay(56, function()
    if lifecycleEnv.WipStop == stopWip and getMyIndex() == 0 then
        local ok, err = pcall(Fast.probeMainland)
        if not ok then teamLog("probe-error", "mainlandprobe: " .. tostring(err)) end
    end
end)
-- Mainland dungeon-start probe: every account that boots in the main place
-- reports how the game's dungeon start works (pad / prompts / start button).
task.delay(10, function()
    if lifecycleEnv.WipStop == stopWip and game.PlaceId == 5712833750 then
        local ok, err = pcall(Fast.probeDungeonStart)
        if not ok then teamLog("probe-error", "dstartprobe: " .. tostring(err)) end
    end
end)
-- PvP probes (pvp2/clan/clan2/pvp3/skins/pvp4/variants/sprint/animalatk) are
-- disabled: they decompile scripts and morph the character; PvP mode now picks
-- the morph. (probeAnimalAtk is kept in the file for ad-hoc use.)

-- auto hatch loop: spends PetShards on pet eggs in the lobby (see Skill.hatchTick)
task.spawn(function()
    task.wait(6)
    while updaterActive do
        local ok, err = pcall(Skill.hatchTick)
        if not ok then teamLog("probe-error", "hatch: " .. tostring(err)) end
        task.wait(0.5)
    end
end)
-- exp / metric loop: own thread, so a slow hatch InvokeServer cannot stop the
-- exp watch (already seen: hatch in the dungeon hung and froze the whole loop)
task.spawn(function()
    task.wait(6)
    while updaterActive do
        pcall(Fast.expWatch)
        pcall(Fast.expMetric)
        pcall(Fast.killXpMetric)
        task.wait(0.5)
    end
end)
-- title loop: own thread so a slow hatch/Query cannot delay the title attempts
task.spawn(function()
    task.wait(8)
    while updaterActive and not Fast.titleDone do
        local okT, errT = pcall(Fast.titleTick)
        if not okT then teamLog("probe-error", "title: " .. tostring(errT)) end
        task.wait(2)
    end
end)
pcall(Fast.probeBossFx)
watchDamage(LocalPlayer.Character)

-- Re-attach character-dependent visuals after a respawn (soft teleport).
track(LocalPlayer.CharacterAdded:Connect(function()
    currentMapLabelChar = nil
    watchWalkSpeed(LocalPlayer.Character)
    task.delay(0.5, function() if lifecycleEnv.WipStop == stopWip then watchDamage(LocalPlayer.Character) end end)
    task.delay(0.5, function()
        -- after a respawn / morph the game can lose the camera subject
        local cam = Workspace.CurrentCamera
        local char = LocalPlayer.Character
        local hum = char and char:FindFirstChildOfClass("Humanoid")
        if cam and hum then
            cam.CameraType = Enum.CameraType.Custom
            cam.CameraSubject = hum
        end
    end)
end))
-- camera watchdog: rebuild the camera subject if the game lost it (respawn /
-- animal morph) and release a scripted camera nobody refreshed for 3 s
task.spawn(function()
    while updaterActive do
        task.wait(1)
        local cam = Workspace.CurrentCamera
        local char = LocalPlayer.Character
        local hum = char and char:FindFirstChildOfClass("Humanoid")
        if cam and hum then
            local subj = cam.CameraSubject
            if subj == nil or (not subj:IsDescendantOf(char)) then
                cam.CameraType = Enum.CameraType.Custom
                cam.CameraSubject = hum
                teamLog("camera", "subject was missing - restored to humanoid", 5)
            elseif cam.CameraType == Enum.CameraType.Scriptable and os.clock() - (Fast.lastAimAt or 0) > 3 then
                releaseCamera()
                cam.CameraSubject = hum
                teamLog("camera", "stale scriptable camera released", 5)
            end
        end
    end
end)
startUpdater()
]====]
if type(writefile) ~= "function" then
    warn("[WIP installer] Executor does not support writefile; no teleport copy installed.")
    return
end
local chunk, compileError = loadstring(source)
if not chunk then warn("[WIP installer] Compile failed: " .. tostring(compileError)); return end
local ok, err = pcall(writefile, "robloxlua-wip-teleport.lua", source)
if not ok then warn("[WIP installer] Write failed: " .. tostring(err)); return end
local env = type(getgenv) == "function" and getgenv() or _G
local core = game:GetService("CoreGui")
if core:FindFirstChild("wipStatus") and type(env.WipStop) ~= "function" then
    warn("[WIP installer] Updated copy saved. An older WIP is running without a stop hook; leave and rejoin once, then run this installer again if needed.")
    return
end
print("[WIP installer] Saved local teleport copy; starting WIP.")
chunk()