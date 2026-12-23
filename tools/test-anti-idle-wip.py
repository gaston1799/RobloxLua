from pathlib import Path
import subprocess, tempfile

s = Path('wip.lua').read_text(encoding='utf-8')
a = s.index('-- ===== ANTI-IDLE =====')
b = s.index('-- ===== CONTROLS (keybinds + status) =====', a)
section = s[a:b]

pre = r'''
local clicks, moves, spawned = 0, 0, 0
local clickMode = 'ok'
local Vector2 = { new = function(x, y) return { X = x or 0, Y = y or 0 } end }
local Workspace = { CurrentCamera = { CFrame = 'cam' } }
local vu = { ClickButton2 = function(self, pos) clicks += 1 end }
local game = { GetService = function(self, name)
    if name ~= 'VirtualUser' then error('unexpected service') end
    if clickMode == 'restricted' then error('lacking capability') end
    if clickMode == 'empty' then return {} end
    return vu
end }
local function track(c) return c end
local function getgenv() return {} end
local botEnabled = true
local updaterActive = true
local task = { spawn = function(fn) spawned += 1 end, delay = function(s, fn) end }
function mousemoverel(dx, dy) moves += 1 end
local printed = {}
local function print(...) printed[#printed + 1] = table.concat({ ... }, ' ') end
local idleHandler
local LocalPlayer = { Idled = { Connect = function(self, fn) idleHandler = fn; return { Disconnect = function() end } end } }
'''

post = r'''
assert(type(idleHandler) == 'function', 'Idled handler must be connected')
assert(spawned == 1, 'periodic idle nudge loop must start')
-- VirtualUser right click is the primary idle reset
assert(resetIdleTimer() == true and clicks == 1 and moves == 0)
idleHandler()
assert(clicks == 2 and idleResetCount == 1 and #printed == 1)
-- a restricted executor falls back to a native mouse move
clickMode = 'restricted'
moves = 0
assert(resetIdleTimer() == true and moves == 2 and clicks == 2)
-- VirtualUser without the click method also falls through
clickMode = 'empty'
moves = 0
assert(resetIdleTimer() == true and moves == 2 and clicks == 2)
-- nothing available reports failure without throwing
mousemoverel = nil
assert(resetIdleTimer() == false)
print('Anti-idle resets through VirtualUser and falls back to a native mouse move')
'''

with tempfile.TemporaryDirectory() as d:
    p = Path(d) / 'anti-idle.luau'
    p.write_text(pre + section + post, encoding='utf-8')
    subprocess.run(['luau', str(p)], check=True)
