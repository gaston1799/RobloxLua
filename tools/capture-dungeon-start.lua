-- Stand at the dungeon start spot, then run this script. Copies coordinates.
local player = game:GetService("Players").LocalPlayer
local character = player.Character
local root = character and character:FindFirstChild("HumanoidRootPart")
if not root then
    warn("[Dungeon spot] Character root not found. Wait for your character to load.")
    return
end
local p = root.Position
local message = string.format("[Dungeon spot] X = %.2f, Y = %.2f, Z = %.2f; place = %d", p.X, p.Y, p.Z, game.PlaceId)
print(message)
local copy = type(setclipboard) == "function" and setclipboard or set_clipboard
if type(copy) == "function" then
    local ok = pcall(copy, message)
    if ok then print("[Dungeon spot] Coordinates copied to clipboard.") end
end
