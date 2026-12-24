"""Exercise WIP's weapon hit-shape tests (arc / line / circle from WeaponConfig)."""
from pathlib import Path
import subprocess
import tempfile

source = Path(__file__).resolve().parent.parent.joinpath("wip.lua").read_text(encoding="utf-8")
start = source.index("function Combat.enemyBox(enemy)")
end = source.index("-- Direct calls into the game's own attack code", start)
logic = source[start:end]

prelude = r'''
local CFG = { meleeRange = 5 }
local Combat = {}

local function V(x, y, z) return { X = x, Y = y, Z = z } end

-- enemy with an axis aligned 4 x 6 x 4 bounding box at ep
local function makeEnemy(ep)
    return {
        model = {
            GetBoundingBox = function()
                return { Position = ep, RightVector = V(1, 0, 0), UpVector = V(0, 1, 0), LookVector = V(0, 0, -1) },
                    V(4, 6, 4)
            end,
        },
    }
end

-- root at the origin facing -Z
local root = {
    Position = V(0, 0, 0),
    CFrame = { RightVector = V(1, 0, 0), UpVector = V(0, 1, 0), LookVector = V(0, 0, -1) },
}
'''

checks = r'''
local blade = { attacks = {
    { shape = "arc", range = 11, width = 160 },
    { shape = "arc", range = 11, width = 160 },
    { shape = "arc", range = 12, width = 90 },
} }
local spear = { attacks = {
    { shape = "line", range = 20, width = 6 },
    { shape = "line", range = 20, width = 6 },
    { shape = "arc", range = 16, width = 170 },
} }
local spearLine = { attacks = { { shape = "line", range = 20, width = 6 } } }
local heavy = { attacks = {
    { shape = "arc", range = 13, width = 200 },
    { shape = "circle", range = 14 },
    { shape = "circle", range = 13 },
} }

local function hit(profile, ex, ez)
    local ep = V(ex, 0, ez)
    return Combat.canHit(makeEnemy(ep), root, profile, ep)
end

-- Blade: frontal 160 deg cone, max range 12 (+ enemy radius 2)
assert(hit(blade, 0, -10) == true, "blade reaches 10 studs straight ahead")
assert(hit(blade, 0, 10) == false, "blade cone does not reach behind")
assert(hit(blade, 0, -15) == false, "blade out of range")
assert(hit(blade, 7, 0) == false, "blade cone (80 deg half) misses 90 degrees to the side")
assert(hit(blade, -7, 0) == false)

-- Spear: 20 long strip 6 wide in front
assert(hit(spear, 0, -15) == true, "spear reaches 15 ahead")
assert(hit(spear, 0, -25) == false, "spear out of range")
assert(hit(spear, 0, 6) == false, "spear never hits behind")
assert(hit(spearLine, 0, -15) == true, "spear line reaches 15 ahead")
assert(hit(spearLine, 5, -15) == true, "spear line hits at lateral 5 (half width 3 + radius 2)")
assert(hit(spearLine, 6, -15) == false, "spear line misses at lateral 6")
assert(hit(spearLine, 0, -25) == false, "spear line out of range")
assert(hit(spearLine, 0, 6) == false, "spear line never hits behind")
-- the full spear set also hits sideways at 15 via its 170 deg sweep (range 16)
assert(hit(spear, 6, -15) == true, "spear sweep reaches sideways")

-- Heavy: circle attacks ignore facing
assert(hit(heavy, 5, 5) == true, "heavy circle hits beside/behind")
assert(hit(heavy, 0, 20) == false, "heavy circle out of range")
assert(hit(heavy, -14, 0) == true, "heavy circle hits behind at radius")

-- profile without attacks: flat range fallback
local flat = { range = 10 }
assert(Combat.canHit(makeEnemy(V(0, 0, -9)), root, flat, V(0, 0, -9)) == true)
assert(Combat.canHit(makeEnemy(V(0, 0, -13)), root, flat, V(0, 0, -13)) == false)
assert(Combat.canHit(makeEnemy(V(0, 0, -4)), root, nil, V(0, 0, -4)) == true, "nil profile uses CFG.meleeRange (5 + radius 2)")
assert(Combat.canHit(makeEnemy(V(0, 0, -9)), root, nil, V(0, 0, -9)) == false, "nil profile out of CFG.meleeRange")
print("Weapon swing hit-shape tests passed")
'''

with tempfile.TemporaryDirectory() as directory:
    test = Path(directory) / "hitbox-test.luau"
    test.write_text(prelude + logic + checks, encoding="utf-8")
    subprocess.run(["luau", str(test)], check=True)
