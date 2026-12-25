from pathlib import Path
import subprocess, tempfile

s = Path('wip.lua').read_text(encoding='utf-8')
a = s.index('local function decideGoal(pos, humanoid)')
b = s.index('local function avoidBlockedGoal(goal, rootPos, origin)', a)
section = s[a:b]

pre = r'''
local coordination = { leaveDungeon = true }
local dungeonEntrancePart = function() return nil end
local CFG = { potionHpPct = 0.6 }
local weaponBuffUntil = 0
local os = { clock = function() return 100 end }
local function myPickup() return nil end
local function myProximity() return nil end
local function myEnemyFrom() return nil end
local function computeBestDirection() return nil end
local function dungeonGateGoal() return nil end
local function teamLog() end
local function getFollowTarget() return nil end
local followEnabled = true
'''

post = r'''
local humanoid = { Health = 100, MaxHealth = 100 }
local pos = { X = 0, Y = 0, Z = 0 }

-- not leaving: normal decision, nothing available here -> nil
coordination.leaveDungeon = false
assert(decideGoal(pos, humanoid) == nil)

-- leaving the dungeon: the entrance pad wins over everything else
local pad = { Position = { X = 5, Y = 0, Z = 0 } }
dungeonEntrancePart = function() return pad end
coordination.leaveDungeon = true
local goal = decideGoal(pos, humanoid)
assert(goal ~= nil and goal.kind == "leave" and goal.pos == pad.Position, "leave goal must target the pad")

-- leave flag off -> back to normal decision
coordination.leaveDungeon = false
assert(decideGoal(pos, humanoid) == nil)

-- leave flag on but no pad -> normal decision
coordination.leaveDungeon = true
dungeonEntrancePart = function() return nil end
assert(decideGoal(pos, humanoid) == nil)
print("Leave-dungeon goal uses the entrance pad only while leaveDungeon is set")
'''

with tempfile.TemporaryDirectory() as d:
    p = Path(d) / 'leave-dungeon.luau'
    p.write_text(pre + section + post, encoding='utf-8')
    subprocess.run(['luau', str(p)], check=True)
