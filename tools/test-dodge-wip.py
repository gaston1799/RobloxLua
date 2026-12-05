"""Exercise WIP's actual circle tracking and path checks with a Luau stub world."""
from pathlib import Path
import subprocess
import tempfile

source = Path(__file__).resolve().parent.parent.joinpath("wip.lua").read_text(encoding="utf-8")
start = source.index("local circleActive =")
end = source.index("-- ===== GOAL DECISION =====", start)
logic = source[start:end]

prelude = r'''
local now = 0
local os = { clock = function() return now end }
local CFG = { dodgeGhostSeconds = 3, dodgeMargin = 3 }
local vecmeta = {}
function vecmeta.__index(v, k)
    if k == "Magnitude" then return math.sqrt(v.X*v.X + v.Y*v.Y + v.Z*v.Z) end
    if k == "Unit" then local m = v.Magnitude; return setmetatable({X=v.X/m,Y=v.Y/m,Z=v.Z/m}, vecmeta) end
end
local Vector3 = { new = function(x,y,z) return setmetatable({X=x,Y=y,Z=z}, vecmeta) end }
local Enum = { PartType = { Cylinder = "Cylinder", Ball = "Ball" } }
local part = { Shape="Cylinder", Transparency=0, Position=Vector3.new(0,0,0), Size=Vector3.new(10,1,10) }
function part:IsA(k) return k == "Part" end
local contents = {part}
local folder = { GetDescendants = function() return contents end }
local Workspace = { FindFirstChild = function(_, name) if name == "BossFXLocal" then return folder end end }
'''
checks = r'''
local inside = Vector3.new(0, 0, 0)
local left = Vector3.new(-20, 0, 0)
local right = Vector3.new(20, 0, 0)
local clear = Vector3.new(-20, 0, 20)
assert(getDodgeGoal(inside) ~= nil, "inside active circle should dodge")
local rootAtEdge = Vector3.new(7.9, 0, 0)
local torsoOutside = Vector3.new(8.1, 0, 0)
assert(getDodgeGoal(rootAtEdge) ~= nil and getDodgeGoal(torsoOutside) == nil, "root and torso can fall on opposite sides of the danger boundary")
assert(pathCrossesCircle(left, right), "crossing active circle should be blocked")
assert(not pathCrossesCircle(left, clear), "clear path should remain open")
now = 1; part.Position = Vector3.new(1,0,0); getDodgeGoal(inside)
now = 2; part.Transparency = 1; getDodgeGoal(inside)
assert(#circleGhosts == 1 and circleGhosts[1].pos.X == 1, "hidden circle should retain its latest position")
now = 4.9; getDodgeGoal(left)
assert(pathCrossesCircle(left, right), "retained circle should block crossing before 3 seconds")
now = 5.1; getDodgeGoal(left)
assert(not pathCrossesCircle(left, right), "retained circle should expire after 3 seconds")
now = 6; part.Transparency = 0; getDodgeGoal(inside)
now = 7; contents = {}; getDodgeGoal(inside)
assert(#circleGhosts == 1, "removed circle should also be retained")
print("WIP circle detection, path blocking, and retention passed")
'''
with tempfile.TemporaryDirectory() as directory:
    test = Path(directory) / "dodge-test.luau"
    test.write_text(prelude + logic + checks, encoding="utf-8")
    subprocess.run(["luau", str(test)], check=True)
