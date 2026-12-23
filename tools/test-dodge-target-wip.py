from pathlib import Path
import subprocess, tempfile

s = Path('wip.lua').read_text(encoding='utf-8')

pick_a = s.index('local stickyTargets = {}')
pick_b = s.index('local function myEnemy()', pick_a)
pick_section = s[pick_a:pick_b]

enemy_a = s.index('local function myEnemyFrom(pos)')
enemy_b = s.index('-- END ENEMY SAFE TARGET', enemy_a)
enemy_section = s[enemy_a:enemy_b]

goal_a = s.index('local function avoidBlockedGoal(goal, rootPos, origin)')
goal_b = s.index('local function goalDirection(pos, goal)', goal_a)
goal_section = s[goal_a:goal_b]

pre = r'''
local myIndex = 0
local function getMyIndex() return myIndex end
local Vector3 = {}
Vector3.__index = Vector3
function Vector3.new(x, y, z) return setmetatable({ X = x or 0, Y = y or 0, Z = z or 0 }, Vector3) end
function Vector3.__add(a, b) return Vector3.new(a.X + b.X, a.Y + b.Y, a.Z + b.Z) end
function Vector3.__mul(a, b)
    if type(a) == "number" then return Vector3.new(a * b.X, a * b.Y, a * b.Z) end
    return Vector3.new(a.X * b, a.Y * b, a.Z * b)
end
local CFG = { walkStep = 15 }
local blocked = {}
local function pathCrossesCircle(from, target) return blocked[target] == true end
local enemies = {}
local function scanEnemies() return enemies end
local function isAlive(e) return true end
local function getEnemyPos(e) return e.model.Pos end
local function make(name, pos)
    return { model = { Name = name, Pos = pos } }
end
local function computeBestDirection(origin) return Vector3.new(1, 0, 0), false end
'''

post = r'''
local posA, posB, posC, posAA = {}, {}, {}, {}
local A, B, C = make("A", posA), make("B", posB), make("C", posC)
enemies = { A, B, C }
blocked[posA] = true

-- the blocked enemy is skipped in favour of an enemy outside the area
assert(myEnemyFrom({}) == B, "must pick a clear enemy when the target is behind a circle")
-- a new clear enemy sorting first must not steal the sticky pick
local AA = make("AA", posAA)
enemies = { AA, A, B, C }
assert(myEnemyFrom({}) == B, "sticky target must survive a new spawn")
-- the current target becomes blocked: switch to another clear enemy
blocked[posB] = true
local picked = myEnemyFrom({})
assert(picked == AA, "must switch to a clear enemy when the target is blocked")
-- unblocking the old target does not flip the bot back
blocked[posB] = nil
assert(myEnemyFrom({}) == picked, "sticky target stays after the circle clears")
-- every enemy blocked: fall back to a blocked target instead of returning nil
blocked[posA], blocked[posB], blocked[posC], blocked[posAA] = true, true, true, true
assert(myEnemyFrom({}) ~= nil)
-- no enemies: nil
enemies = {}
assert(myEnemyFrom({}) == nil)

-- avoidBlockedGoal: a clear goal passes through unchanged
local rootPos = Vector3.new(0, 0, 0)
local origin = Vector3.new(0, 0, 0)
local clearPos, blockedPos = Vector3.new(5, 0, 0), Vector3.new(9, 0, 0)
local clearGoal = { kind = "chase", pos = clearPos, dir = Vector3.new(1, 0, 0) }
assert(avoidBlockedGoal(clearGoal, rootPos, origin) == clearGoal)
-- a blocked non-chase goal switches to an enemy outside the area
enemies = { B }
blocked[blockedPos] = true
local potionGoal = { kind = "potion", pos = blockedPos }
local switched = avoidBlockedGoal(potionGoal, rootPos, origin)
assert(switched.kind == "chase" and switched.dir ~= nil, "blocked pickup should switch to a chase")
-- a blocked chase with no clear option falls back to waiting at the current spot
local blockedChase = { kind = "chase", pos = blockedPos, dir = Vector3.new(1, 0, 0) }
local waiting = avoidBlockedGoal(blockedChase, rootPos, origin)
assert(waiting.kind == "dodge_wait" and waiting.pos == rootPos)
-- an active dodge is never replaced by a wait
local dodgeGoal = { kind = "dodge", pos = blockedPos }
assert(avoidBlockedGoal(dodgeGoal, rootPos, origin) == dodgeGoal)
assert(avoidBlockedGoal(nil, rootPos, origin) == nil)
print("Dodge targets pick enemies outside dangerous circles and only wait when blocked")
'''

with tempfile.TemporaryDirectory() as d:
    p = Path(d) / 'dodge-target.luau'
    p.write_text(pre + pick_section + enemy_section + goal_section + post, encoding='utf-8')
    subprocess.run(['luau', str(p)], check=True)
