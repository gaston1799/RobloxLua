from pathlib import Path
import subprocess, tempfile

s = Path('wip.lua').read_text(encoding='utf-8')

pick_a = s.index('local stickyTargets = {}')
pick_b = s.index('local function myEnemy()', pick_a)
pick_section = s[pick_a:pick_b]

enemy_a = s.index('local function myEnemyFrom(pos)')
enemy_b = s.index('-- END ENEMY SAFE TARGET', enemy_a)
enemy_section = s[enemy_a:enemy_b]

flee_a = s.index('local function getFleeGoal(pos, target)')
flee_b = s.index('-- END FLEE GOAL', flee_a)
flee_section = s[flee_a:flee_b]

goal_a = s.index('local function avoidBlockedGoal(goal, rootPos, origin)')
goal_b = s.index('local function goalDirection(pos, goal)', goal_a)
goal_section = s[goal_a:goal_b]

pre = r'''
local myIndex = 0
local function getMyIndex() return myIndex end
local function teamLog() end
local Vector3 = {}
Vector3.__index = function(v, k)
    if k == "Magnitude" then return math.sqrt(v.X * v.X + v.Y * v.Y + v.Z * v.Z) end
    if k == "Unit" then
        local m = math.sqrt(v.X * v.X + v.Y * v.Y + v.Z * v.Z)
        if m < 1e-12 then return Vector3.new(0, 0, 0) end
        return Vector3.new(v.X / m, v.Y / m, v.Z / m)
    end
    return nil
end
function Vector3.new(x, y, z) return setmetatable({ X = x or 0, Y = y or 0, Z = z or 0 }, Vector3) end
function Vector3.__add(a, b) return Vector3.new(a.X + b.X, a.Y + b.Y, a.Z + b.Z) end
function Vector3.__mul(a, b)
    if type(a) == "number" then return Vector3.new(a * b.X, a * b.Y, a * b.Z) end
    return Vector3.new(a.X * b, a.Y * b, a.Z * b)
end
local CFG = { walkStep = 15, dodgeMargin = 3 }
local circleActive = {}
local circleGhosts = {}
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
local function segDist(a, b, c)
    local ax, az = a.X, a.Z
    local dx, dz = b.X - ax, b.Z - a.Z
    local l2 = dx * dx + dz * dz
    local cx, cz = c.X - ax, c.Z - az
    local t = l2 > 0 and math.clamp((cx * dx + cz * dz) / l2, 0, 1) or 0
    local x, z = cx - t * dx, cz - t * dz
    return math.sqrt(x * x + z * z)
end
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

-- a blocked chase with a blocking circle steers tangentially around the circle
-- centre (8,0), radius 2 -> safeR 5; bot at r=8, target inside -> dir +1
local blockedChase = { kind = "chase", pos = blockedPos, dir = Vector3.new(1, 0, 0) }
local centre = Vector3.new(8, 0, 0)
circleActive = { { pos = centre, radius = 2 } }
local fled = avoidBlockedGoal(blockedChase, rootPos, origin)
assert(fled.kind == "dodge", "blocked chase must steer around the circle")
assert(math.abs(fled.pos.X + 2.9418) < 1e-3 and math.abs(fled.pos.Z + 14.7088) < 1e-3,
    "waypoint must be one tangent step with a slight outward push")
-- the straight move must not cut back inside the safe ring (old chord bug)
assert(segDist(rootPos, fled.pos, centre) >= 5 - 1e-6, "orbit step must stay outside safeR")
-- angular progress must be counterclockwise here
local function angleOf(v, c) return math.atan2(v.Z - c.Z, v.X - c.X) end
local progress = angleOf(fled.pos, centre) - angleOf(rootPos, centre)
while progress <= -math.pi do progress = progress + 2 * math.pi end
while progress > math.pi do progress = progress - 2 * math.pi end
assert(progress > 0.5, "must advance around the circle")

-- a target outside the circle goes around the shorter side
circleActive = { { pos = Vector3.new(0, 0, 0), radius = 2 } }
local around = getFleeGoal(Vector3.new(-10, 0, 0), Vector3.new(10, 0, 3))
assert(around ~= nil and around.kind == "dodge")
assert(math.abs(around.pos.X + 12.9418) < 1e-3 and math.abs(around.pos.Z - 14.7088) < 1e-3,
    "must take the shorter angular side toward the target")
local aroundOther = getFleeGoal(Vector3.new(-10, 0, 0), Vector3.new(10, 0, -3))
assert(math.abs(aroundOther.pos.X + 12.9418) < 1e-3 and math.abs(aroundOther.pos.Z + 14.7088) < 1e-3)

-- the same works for a ghost circle (cooldown tail)
circleActive = {}
circleGhosts = { { pos = centre, radius = 2, goneAt = 0 } }
local fledGhost = avoidBlockedGoal(blockedChase, rootPos, origin)
assert(fledGhost.kind == "dodge")
assert(math.abs(fledGhost.pos.X + 2.9418) < 1e-3 and math.abs(fledGhost.pos.Z + 14.7088) < 1e-3)

-- getFleeGoal is nil when the path misses the circle
assert(getFleeGoal(Vector3.new(-10, 0, 0), Vector3.new(-20, 0, 0)) == nil)
-- without any circle to flee from it still falls back to dodge_wait
circleGhosts = {}
local waiting = avoidBlockedGoal(blockedChase, rootPos, origin)
assert(waiting.kind == "dodge_wait" and waiting.pos == rootPos)
-- an active dodge is never replaced
local dodgeGoal = { kind = "dodge", pos = blockedPos }
assert(avoidBlockedGoal(dodgeGoal, rootPos, origin) == dodgeGoal)
assert(avoidBlockedGoal(nil, rootPos, origin) == nil)
print("Blocked goals switch enemy or steer around the circle tangentially instead of waiting")
'''

with tempfile.TemporaryDirectory() as d:
    p = Path(d) / 'dodge-target.luau'
    p.write_text(pre + pick_section + enemy_section + flee_section + goal_section + post, encoding='utf-8')
    subprocess.run(['luau', str(p)], check=True)
