"""Exercise the production pad offsets with a deterministic Luau random stub."""
from pathlib import Path
import subprocess
import tempfile

source = Path(__file__).resolve().parent.parent.joinpath("wip.lua").read_text(encoding="utf-8")
start = source.index("local function dungeonPadOffset(")
end = source.index("-- END DUNGEON PAD OFFSET", start)
logic = source[start:end]
stage_start = source.index("local function dungeonStageOffset(")
stage_end = source.index("-- END DUNGEON STAGE OFFSET", stage_start)
stage_logic = source[stage_start:stage_end]
prelude = r'''
local Random = {}
function Random.new(seed)
    return {NextNumber = function(_, a, b)
        seed = (seed * 48271) % 2147483647
        return a + (b-a) * (seed / 2147483647)
    end}
end
'''
checks = r'''
for _, dims in ipairs({{12,12}, {4,18}, {18,4}, {1,1}}) do
    for count = 1, 10 do
        for rank = 1, count do
            local x,z = dungeonPadOffset(count, rank, dims[1], dims[2], 1000 + rank)
            local x2,z2 = dungeonPadOffset(count, rank, dims[1], dims[2], 1000 + rank)
            assert(x == x2 and z == z2, "offset must not jitter on every update")
            assert(math.abs(x) < dims[1]/2 and math.abs(z) < dims[2]/2, "offset must stay inside trigger")
        end
    end
end
local positions = {}
for rank = 1, 3 do
    local x,z = dungeonPadOffset(3, rank, 12, 12, 1000 + rank)
    for _, p in ipairs(positions) do
        assert((x-p[1])^2+(z-p[2])^2 > 4, "three accounts should have separated positions on a roomy pad")
    end
    table.insert(positions, {x,z})
end
print("WIP pad offsets passed stability, bounds, and spacing checks")
local stagePositions = {}
for rank = 1, 3 do
    local x, z = dungeonStageOffset(3, rank, 10, 1234)
    local x2, z2 = dungeonStageOffset(3, rank, 10, 1234)
    assert(x == x2 and z == z2, "waiting slots must remain stable")
    assert(math.abs(math.sqrt(x*x + z*z) - 10) < 0.0001, "waiting slots must remain on staging ring")
    for _, p in ipairs(stagePositions) do
        assert((x-p[1])^2 + (z-p[2])^2 > 100, "three waiting slots should be separate")
    end
    table.insert(stagePositions, {x,z})
end
print("WIP waiting positions passed stability and spacing checks")
'''
with tempfile.TemporaryDirectory() as directory:
    test = Path(directory) / "pad-test.luau"
    test.write_text(prelude + logic + stage_logic + checks, encoding="utf-8")
    subprocess.run(["luau", str(test)], check=True)
