-- Read-only WalkSpeed probe. Run again to replace the previous probe.
-- Reports the current value, changes, and the value after each respawn.
local Players = game:GetService("Players")
local player = Players.LocalPlayer
local env = type(getgenv) == "function" and getgenv() or _G
if type(env.WipWalkSpeedProbeStop) == "function" then pcall(env.WipWalkSpeedProbeStop) end

local active = true
local characterConnection
local speedConnection
local lines = {}
local function report(message)
    local line = "[WalkSpeed probe] " .. message
    lines[#lines + 1] = line
    print(line)
    local copy = type(setclipboard) == "function" and setclipboard or set_clipboard
    if type(copy) == "function" then pcall(copy, table.concat(lines, "\n")) end
end

local function watchCharacter(character, label)
    if speedConnection then speedConnection:Disconnect(); speedConnection = nil end
    task.spawn(function()
        local humanoid = character:WaitForChild("Humanoid", 15)
        if not active or character ~= player.Character then return end
        if not humanoid or not humanoid:IsA("Humanoid") then
            report(label .. ": humanoid unavailable")
            return
        end
        report(label .. ": WalkSpeed = " .. tostring(humanoid.WalkSpeed))
        speedConnection = humanoid:GetPropertyChangedSignal("WalkSpeed"):Connect(function()
            report("WalkSpeed changed to " .. tostring(humanoid.WalkSpeed))
        end)
        task.wait(3)
        if active and character == player.Character and humanoid.Parent then
            report(label .. " after 3 seconds: WalkSpeed = " .. tostring(humanoid.WalkSpeed))
        end
    end)
end

env.WipWalkSpeedProbeStop = function()
    active = false
    if characterConnection then characterConnection:Disconnect() end
    if speedConnection then speedConnection:Disconnect() end
    env.WipWalkSpeedProbeStop = nil
end
characterConnection = player.CharacterAdded:Connect(function(character)
    watchCharacter(character, "After respawn")
end)
if player.Character then
    watchCharacter(player.Character, "Current character")
else
    report("Waiting for character to spawn")
end
report("Watching for changes and respawns; output is copied to clipboard when available.")
