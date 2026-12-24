from pathlib import Path
import subprocess, tempfile

s = Path('wip.lua').read_text(encoding='utf-8')
a = s.index('local function circleRadius(part)')
b = s.index('local function untrackCirclePart', a)
section = s[a:b]

pre = r'''
local Enum = { PartType = { Cylinder = "Cylinder", Ball = "Ball", Block = "Block" } }
'''

post = r'''
-- probe data: flat telegraph cylinder Size = (0.20, 16.00, 16.00), rotated 90 deg
local cyl = { Shape = Enum.PartType.Cylinder, Size = { X = 0.20, Y = 16.00, Z = 16.00 } }
assert(circleRadius(cyl) == 8.00, "cylinder radius must come from the Y/Z diameter, not X thickness")
local shrunk = { Shape = Enum.PartType.Cylinder, Size = { X = 0.20, Y = 14.77, Z = 14.77 } }
assert(math.abs(circleRadius(shrunk) - 7.385) < 1e-9)
local ball = { Shape = Enum.PartType.Ball, Size = { X = 5, Y = 5, Z = 5 } }
assert(circleRadius(ball) == 2.5)
local scaledBall = { Shape = Enum.PartType.Ball, Size = { X = 4, Y = 6, Z = 8 } }
assert(circleRadius(scaledBall) == 4)
print("Circle radius uses the cylinder Y/Z diameter, not its thickness")
'''

with tempfile.TemporaryDirectory() as d:
    p = Path(d) / 'circle-radius.luau'
    p.write_text(pre + section + post, encoding='utf-8')
    subprocess.run(['luau', str(p)], check=True)
