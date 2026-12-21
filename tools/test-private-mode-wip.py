from pathlib import Path
import subprocess, tempfile
source=Path(__file__).resolve().parent.parent.joinpath('wip.lua').read_text(encoding='utf-8')
start=source.index('local function moveToDungeonPad(')
end=source.index('\nlocal function step(',start)
logic=source[start:end]
prelude=r'''
local paused = 0
local moves = 0
local coordination = { privateTest = false }
local privateTestEnabled = false
local autoDungeonEnabled = true
local function hideArrow() end
local function disarmWeaponTouch() end
local function releaseCamera() end
local function pauseMovement() paused += 1 end
local function jumpWhileWaitingAtPad() error("test mode must not jump onto the pad") end
local currentGoal
'''
checks=r'''
local humanoid = { MoveTo = function() moves += 1 end }
privateTestEnabled = true
moveToDungeonPad({}, humanoid, {}, 1)
assert(paused == 1 and moves == 0 and coordination.dungeonStatus == "Private server test: dungeon paused")
privateTestEnabled = false
coordination.privateTest = true
moveToDungeonPad({}, humanoid, {}, 1)
assert(paused == 2 and moves == 0 and coordination.dungeonStatus == "Private server test: dungeon paused")
print("Private test pauses dungeon entry for leader and follower")
'''
with tempfile.TemporaryDirectory() as d:
    test=Path(d)/'private-test.luau'; test.write_text(prelude+logic+checks,encoding='utf-8')
    subprocess.run(['luau',str(test)],check=True)
