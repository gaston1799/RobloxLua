"""Exercise WIP's lane (Block) telegraph avoidance and homing-circle detection."""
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
local function teamLog() end
local CFG = { dodgeCooldownSeconds = 0.7, dodgeMargin = 3, homingRadius = 2, homingMove = 0.6 }
local LocalPlayer = nil

local vecmeta = {}
function vecmeta.__index(v, k)
    if k == "Magnitude" then return math.sqrt(v.X*v.X + v.Y*v.Y + v.Z*v.Z) end
    if k == "Unit" then local m = v.Magnitude; return setmetatable({X=v.X/m,Y=v.Y/m,Z=v.Z/m}, vecmeta) end
end
function vecmeta.__mul(v, n) return setmetatable({X=v.X*n, Y=v.Y*n, Z=v.Z*n}, vecmeta) end
local Vector3 = { new = function(x,y,z) return setmetatable({X=x or 0,Y=y or 0,Z=z or 0}, vecmeta) end }
local Enum = { PartType = { Cylinder = "Cylinder", Ball = "Ball", Block = "Block" } }

local function signal()
    local s = { handlers = {} }
    s.Connect = function(_, fn)
        local conn = { fn = fn, connected = true }
        conn.Disconnect = function() conn.connected = false end
        s.handlers[#s.handlers + 1] = conn
        return conn
    end
    s.fire = function(_, ...)
        for _, c in ipairs(s.handlers) do
            if c.connected then c.fn(...) end
        end
    end
    return s
end
local function track(c) return c end

local cfmeta = {}
function cfmeta.__index(cf, k)
    if k == "PointToObjectSpace" then
        return function(self, p)
            local dx, dz = p.X - self.pos.X, p.Z - self.pos.Z
            return Vector3.new(dx * self.right.X + dz * self.right.Z, 0, dx * self.look.X + dz * self.look.Z)
        end
    elseif k == "RightVector" then
        return Vector3.new(cf.right.X, 0, cf.right.Z)
    elseif k == "LookVector" then
        return Vector3.new(cf.look.X, 0, cf.look.Z)
    end
    return nil
end
local function newCF(pos, lookX, lookZ)
    local m = math.sqrt(lookX * lookX + lookZ * lookZ)
    local lx, lz = lookX / m, lookZ / m
    return setmetatable({ pos = pos, look = { X = lx, Z = lz }, right = { X = -lz, Z = lx } }, cfmeta)
end

local function newPart(props)
    local p = { Shape = "Cylinder", Transparency = 0, Position = Vector3.new(0, 0, 0), Size = Vector3.new(0.2, 10, 10),
        CFrame = newCF(Vector3.new(0, 0, 0), 1, 0) }
    p._signals = {}
    for _, name in ipairs({ "Transparency", "Position", "Size", "Shape" }) do p._signals[name] = signal() end
    p.Destroying = signal()
    function p:IsA(k) return k == "Part" end
    function p:GetPropertyChangedSignal(name) return p._signals[name] end
    function p:set(name, value)
        p[name] = value
        if name == "CFrame" then p.Position = value.pos end
        p._signals[name]:fire()
    end
    for k, v in pairs(props or {}) do p[k] = v end
    return p
end

local function newFolder(name)
    local f = { Name = name, descendants = {} }
    f.DescendantAdded = signal()
    f.DescendantRemoving = signal()
    f.Destroying = signal()
    function f:GetDescendants() return self.descendants end
    function f:add(part)
        self.descendants[#self.descendants + 1] = part
        self.DescendantAdded:fire(part)
    end
    function f:remove(part)
        for i, p in ipairs(self.descendants) do
            if p == part then table.remove(self.descendants, i); break end
        end
        self.DescendantRemoving:fire(part)
    end
    return f
end

local folder = newFolder("BossFXLocal")
local Workspace = { ChildAdded = signal() }
function Workspace:FindFirstChild(name)
    if name == "BossFXLocal" then return folder end
    return nil
end
'''

checks = r'''
-- ===== lane rectangle (Block) =====
-- lane from (0,0) along +X, 40 long, 8 wide -> centre (20,0), halfX 4, halfZ 20
local lane = newPart({
    Shape = "Block", Size = Vector3.new(8, 0.2, 40),
    CFrame = newCF(Vector3.new(20, 0, 0), 1, 0), Position = Vector3.new(20, 0, 0),
})
folder:add(lane)
local goal = getDodgeGoal(Vector3.new(20, 0, 0))
assert(goal ~= nil and goal.kind == "dodge", "inside a lane must dodge")
assert(math.abs(goal.pos.X - 20) < 1e-6 and math.abs(goal.pos.Z - 7.5) < 1e-6,
    "lane exit must step sideways out of margin: " .. tostring(goal.pos.X) .. "," .. tostring(goal.pos.Z))
assert(getDodgeGoal(Vector3.new(20, 0, 8)) == nil, "lateral side outside margin is safe")
assert(getDodgeGoal(Vector3.new(20, 0, -8)) == nil)
assert(getDodgeGoal(Vector3.new(46, 0, 0)) == nil, "past the far end of the lane is safe")
assert(getDodgeGoal(Vector3.new(-4, 0, 0)) == nil, "before the start of the lane is safe")

assert(pathCrossesCircle(Vector3.new(20, 0, -10), Vector3.new(20, 0, 10)), "crossing a lane must be blocked")
assert(not pathCrossesCircle(Vector3.new(20, 0, 8), Vector3.new(20, 0, 30)), "path outside the lane stays open")
assert(pathCrossesCircle(Vector3.new(10, 0, 0), Vector3.new(30, 0, 0)), "a path along the lane is blocked")
-- a rotated lane (look along +Z, centre (0,20))
local lane2 = newPart({
    Shape = "Block", Size = Vector3.new(6, 0.2, 30),
    CFrame = newCF(Vector3.new(0, 0, 20), 0, 1), Position = Vector3.new(0, 0, 20),
})
folder:add(lane2)
assert(getDodgeGoal(Vector3.new(0, 0, 20)) ~= nil, "rotated lane must dodge")
assert(pathCrossesCircle(Vector3.new(-10, 0, 20), Vector3.new(10, 0, 20)), "rotated lane blocks a crossing path")
assert(not pathCrossesCircle(Vector3.new(-30, 0, 0), Vector3.new(-10, 0, 0)), "path beyond the rotated lane end is open")
assert(pathCrossesCircle(Vector3.new(-10, 0, 20), Vector3.new(10, 0, 20)), "rotated lane blocks a path through its middle")
assert(pathCrossesCircle(Vector3.new(-10, 0, 4), Vector3.new(10, 0, 4)), "path inside the rotated lane end margin is blocked")
folder:remove(lane2)

-- hidden lane becomes a ghost that still blocks for the short cooldown, then expires
local ghostsBefore = #Dodge.rectGhosts
now = 5
lane:set("Transparency", 1)
assert(#Dodge.rectGhosts == ghostsBefore + 1, "hidden lane must be kept as a ghost")
now = 5.5
assert(pathCrossesCircle(Vector3.new(20, 0, -10), Vector3.new(20, 0, 10)), "lane ghost blocks before cooldown ends")
now = 5.8
getDodgeGoal(Vector3.new(20, 0, 30))
assert(#Dodge.rectGhosts == 0, "lane ghost expires after the latency cooldown")
assert(not pathCrossesCircle(Vector3.new(20, 0, -10), Vector3.new(20, 0, 10)), "expired lane ghost no longer blocks")
folder:remove(lane)

-- ===== homing circle =====
local rootPos = Vector3.new(0, 0, 0)
LocalPlayer = {
    Character = {
        FindFirstChild = function(_, name)
            if name == "HumanoidRootPart" then return { Position = rootPos } end
            return nil
        end,
    },
}
local disc = newPart({ Shape = "Cylinder", Size = Vector3.new(0.2, 12, 12), Position = Vector3.new(0, 0, 0) })
folder:add(disc)
assert(getDodgeGoal(rootPos) ~= nil, "fresh circle on my position is dodged")
rootPos = Vector3.new(0, 0, -3)
disc:set("Position", Vector3.new(0, 0, -3))
assert(circleActive[disc] and circleActive[disc].homing == true, "a disc that moves with my root must be flagged homing")
rootPos = Vector3.new(0, 0, -6)
disc:set("Position", Vector3.new(0, 0, -6))
assert(getDodgeGoal(rootPos) == nil, "a homing circle on me must not drive the dodge")
assert(not pathCrossesCircle(Vector3.new(0, 0, -20), Vector3.new(0, 0, 20)), "a homing circle on me must not block paths")
now = 10
disc:set("Transparency", 1)
assert(#circleGhosts == 0, "homing circle leaves no ghost")

-- a static circle stays dodgeable while the bot stands near it
local static = newPart({ Shape = "Cylinder", Size = Vector3.new(0.2, 12, 12), Position = Vector3.new(40, 0, 0) })
folder:add(static)
rootPos = Vector3.new(38, 0, 0)
assert(getDodgeGoal(rootPos) ~= nil, "static circle near me still dodges")
static:set("Position", Vector3.new(40, 0, 0)) -- centre event but not on my root -> no homing flag
assert(not (circleActive[static] and circleActive[static].homing), "a moving centre away from my root is not homing")
assert(getDodgeGoal(rootPos) ~= nil, "static-moving circle still dodges")
print("Lane telegraph dodge and homing circle detection passed")
'''

with tempfile.TemporaryDirectory() as directory:
    test = Path(directory) / "lane-dodge-test.luau"
    test.write_text(prelude + logic + checks, encoding="utf-8")
    subprocess.run(["luau", str(test)], check=True)
