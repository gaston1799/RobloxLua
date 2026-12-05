$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$src = [IO.File]::ReadAllText((Join-Path $root 'wip.lua'))
$eq = '===='
while ($src.Contains(']' + $eq + ']')) { $eq += '=' }
$header = '-- Generated from wip.lua. Run this installer again after editing wip.lua.' + "`n" + 'local source = [' + $eq + '['
$tail = ']' + $eq + ']' + "`n" + @'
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
'@
[IO.File]::WriteAllText((Join-Path $root 'tools\install-wip-teleport.lua'), $header + $src + $tail, [Text.UTF8Encoding]::new($false))
Write-Host 'Updated tools/install-wip-teleport.lua from wip.lua'
