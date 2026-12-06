-- Stable CDN entry point: resolve the current WIP commit before fetching it.
local function fetch(url)
    local requestFn = request or http_request or (syn and syn.request)
    if type(requestFn) == "function" then
        local ok, response = pcall(requestFn, {
            Url = url, Method = "GET",
            Headers = { ["User-Agent"] = "RobloxLua-WIP", ["Cache-Control"] = "no-cache" },
        })
        if not ok or type(response) ~= "table" or (response.StatusCode or response.Status) ~= 200 then
            return nil, "request failed: " .. tostring(ok and type(response) == "table" and (response.StatusCode or response.Status) or response)
        end
        return response.Body
    end
    local ok, body = pcall(function() return game:HttpGet(url) end)
    if not ok or type(body) ~= "string" then return nil, "HTTP request unavailable" end
    return body
end

local api, apiError = fetch("https://api.github.com/repos/gaston1799/RobloxLua/commits/wip?check=" .. tostring(os.time()))
if not api then warn("[WIP CDN] Could not resolve latest version: " .. tostring(apiError)); return end
local ok, metadata = pcall(function() return game:GetService("HttpService"):JSONDecode(api) end)
local sha = ok and type(metadata) == "table" and metadata.sha or nil
if type(sha) ~= "string" or #sha ~= 40 or not sha:match("^[0-9a-f]+$") then
    warn("[WIP CDN] GitHub returned an invalid revision; try again later.")
    return
end
local url = "https://cdn.jsdelivr.net/gh/gaston1799/RobloxLua@" .. sha .. "/tools/install-wip-teleport.lua"
local source, downloadError = fetch(url)
if type(source) ~= "string" or not source:find("Toy Dinos helper", 1, true) then
    warn("[WIP CDN] Could not download the installer: " .. tostring(downloadError or "invalid content"))
    return
end
local chunk, compileError = loadstring(source)
if not chunk then warn("[WIP CDN] Installer compile failed: " .. tostring(compileError)); return end
print("[WIP CDN] Loading revision " .. sha:sub(1, 8))
chunk()
