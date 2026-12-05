-- Standalone WIP entry point. Downloads the WIP teleport installer from the WIP branch.
local url = "https://raw.githubusercontent.com/gaston1799/RobloxLua/77f23c34532198d3e255e6991a2fc71885b3ce49/tools/install-wip-teleport.lua"
local ok, source = pcall(function() return game:HttpGet(url) end)
if not ok or type(source) ~= "string" or source == "" or source:sub(1, 3) == "404" then
    warn("[WIP loader] Could not download the installer: " .. tostring(source))
    return
end
local chunk, err = loadstring(source)
if not chunk then warn("[WIP loader] Compile failed: " .. tostring(err)); return end
chunk()
