"""Run the actual CDN loader against mocked GitHub/CDN responses."""
from pathlib import Path
import subprocess
import tempfile

source = Path(__file__).resolve().parent.parent.joinpath("cdn.lua").read_text(encoding="utf-8")
prelude = r'''
local sha = string.rep("a", 40)
local scenario = "ok"
local executed, cdnUrl, warnings = false, nil, 0
local env = { os = {time = function() return 123 end}, print = function() end,
    warn = function() warnings += 1 end, pcall = pcall, type = type, tostring = tostring, loadstring = loadstring,
    game = { GetService = function() return { JSONDecode = function()
        if scenario == "badsha" then return {sha = "bad"} end
        return {sha = sha}
    end } end },
}
env.request = function(args)
    if args.Url:find("api.github.com", 1, true) then
        if scenario == "apierror" then return {StatusCode=403, Body=""} end
        return {StatusCode=200, Body="metadata"}
    end
    cdnUrl = args.Url
    if scenario == "badinstaller" then return {StatusCode=200, Body="404: Not Found"} end
    return {StatusCode=200, Body="-- Toy Dinos helper\nreturn 1"}
end
env.loadstring = function(text)
    assert(text:find("Toy Dinos helper", 1, true))
    return function() executed = true end
end
'''
checks = r'''
local function run()
    local f = assert(loadstring(loaderSource))
    setfenv(f, env)
    f()
end
run()
assert(executed and cdnUrl:find("@" .. sha .. "/tools/install%-wip%-teleport%.lua"), "latest immutable CDN installer should run")
executed = false; scenario = "badsha"; run()
assert(not executed and warnings == 1, "invalid revision must not run")
scenario = "apierror"; run()
assert(not executed and warnings == 2, "failed metadata request must not run")
scenario = "badinstaller"; run()
assert(not executed and warnings == 3, "invalid CDN content must not run")
print("WIP CDN loader passed current revision and failure checks")
'''
with tempfile.TemporaryDirectory() as directory:
    test = Path(directory) / "cdn-test.luau"
    test.write_text(prelude + "\nlocal loaderSource = [====[" + source + "]====]\n" + checks, encoding="utf-8")
    subprocess.run(["luau", str(test)], check=True)
