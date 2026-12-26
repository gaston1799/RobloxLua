"""AoE cluster aim: pick the enemy with the most neighbours inside the skill footprint."""
from pathlib import Path
import subprocess, tempfile

s = Path(__file__).resolve().parent.parent.joinpath("wip.lua").read_text(encoding="utf-8")
a = s.index("function Skill.clusterAim(alive, def, root)")
b = s.index("-- usable reach per skill kind", a)
section = s[a:b]

pre = r'''
local Skill = {}
local function getEnemyPos(e) return e.pos end
local vecmeta = {}
function vecmeta.__index(v, k)
    if k == "Magnitude" then return math.sqrt(v.X * v.X + v.Z * v.Z) end
end
function vecmeta.__sub(a, b) return setmetatable({ X = a.X - b.X, Y = 0, Z = a.Z - b.Z }, vecmeta) end
local function V(x, z) return setmetatable({ X = x, Y = 0, Z = z }, vecmeta) end
local function enemy(x, z) return { pos = V(x, z) } end
local root = { Position = V(0, 0) }
'''

post = r'''
-- Strike (radius 10): three enemies clustered at x=50, one lone at x=-50
local e1, e2, e3 = enemy(50, 0), enemy(52, 0), enemy(49, 1)
local lone = enemy(-50, 0)
local strike = { Kind = "Strike", Radius = 10 }
local best, count = Skill.clusterAim({ lone, e1, e2, e3 }, strike, root)
assert(best == e1 or best == e2 or best == e3, "must aim at the cluster, not the lone enemy")
assert(count == 3, "cluster count is 3, got " .. tostring(count))
assert(Skill.clusterAim({ lone }, strike, root) == lone)

-- Chain: first search radius 14 decides the cluster
local c1, c2 = enemy(30, 0), enemy(32, 1)
local cLone = enemy(80, 0)
local chain = { Kind = "Chain", FirstSearchRadius = 14 }
local cb, cc = Skill.clusterAim({ cLone, c1, c2 }, chain, root)
assert(cb == c1 or cb == c2)
assert(cc == 2)

-- Cone from root toward +X: enemies ahead within the 30 deg half angle count
local cone = { Kind = "Cone", Length = 40, HalfAngleDeg = 30 }
local front1, front2 = enemy(20, 1), enemy(22, -1)
local side = enemy(20, 18)   -- 42 deg off axis -> outside the cone
local cb2, cc2 = Skill.clusterAim({ side, front1, front2 }, cone, root)
assert(cb2 == front1 or cb2 == front2, "cone candidate beats the side enemy")
assert(cc2 == 2, "cone count 2, got " .. tostring(cc2))

-- Line/Beam: forward corridor of Width/2 + 2
local beam = { Kind = "Beam", Length = 50, Width = 4 }
local b1, b2 = enemy(10, 2), enemy(12, 3)
local b3 = enemy(10, 12)
local bb, bc = Skill.clusterAim({ b3, b1, b2 }, beam, root)
assert(bb == b1 or bb == b2)
assert(bc == 2, "beam corridor count 2, got " .. tostring(bc))
print("AoE cluster aim picks the densest enemy inside the skill footprint")
'''

with tempfile.TemporaryDirectory() as d:
    p = Path(d) / "cluster.luau"
    p.write_text(pre + section + post, encoding="utf-8")
    subprocess.run(["luau", str(p)], check=True)
