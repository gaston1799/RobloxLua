"""Focus-fire ordering: all bots pick the same enemy (lowest HP% first)."""
from pathlib import Path
import subprocess, tempfile

s = Path(__file__).resolve().parent.parent.joinpath("wip.lua").read_text(encoding="utf-8")
a = s.index("function Fast.focusEnemy(list, pos)")
b = s.index("-- Boss FX payload probe", a)
section = s[a:b]

pre = r'''
local Fast = {}
local function getEnemyPos(e) return e.pos end
local vecmeta = {}
function vecmeta.__index(v, k)
    if k == "Magnitude" then return math.sqrt(v.X * v.X + v.Z * v.Z) end
end
function vecmeta.__sub(a, b) return setmetatable({ X = a.X - b.X, Y = 0, Z = a.Z - b.Z }, vecmeta) end
local function V(x, z) return setmetatable({ X = x, Y = 0, Z = z }, vecmeta) end
local function enemy(name, hp, maxHp, x, z)
    return { model = { Name = name }, humanoid = { Health = hp, MaxHealth = maxHp }, pos = V(x or 0, z or 0) }
end
'''

post = r'''
local A = enemy("Rex", 900, 1000, 0, 0)      -- 90%
local B = enemy("Raptor", 400, 1000, 0, 0)   -- 40%
local C = enemy("Carno", 500, 1000, 0, 0)    -- 50%
assert(Fast.focusEnemy({ A, B, C }).model.Name == "Raptor", "lowest HP% wins")

-- tie on HP%: lower absolute HP
local D = enemy("Rex", 200, 500, 0, 0)       -- 40% but 200 hp < 400
assert(Fast.focusEnemy({ A, B, C, D }).model.Name == "Rex")

-- tie on HP and %: name decides (stable across clients)
local E = enemy("Alpha", 200, 500, 0, 0)
assert(Fast.focusEnemy({ D, E }).model.Name == "Alpha")

-- same name & hp: nearest to pos wins
local F1 = enemy("Same", 100, 100, 10, 0)
local F2 = enemy("Same", 100, 100, 2, 0)
local picked = Fast.focusEnemy({ F1, F2 }, V(0, 0))
assert(picked == F2, "nearest wins the last tie")

-- order independence: the same set in any order yields the same pick
assert(Fast.focusEnemy({ C, A, B }) == B)
print("Focus-fire order picks the shared target deterministically")
'''

with tempfile.TemporaryDirectory() as d:
    p = Path(d) / "focus.luau"
    p.write_text(pre + section + post, encoding="utf-8")
    subprocess.run(["luau", str(p)], check=True)
