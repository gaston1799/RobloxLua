from pathlib import Path
import subprocess, tempfile

s = Path('wip.lua').read_text(encoding='utf-8')
a = s.index('local stickyTargets = {}')
b = s.index('local function myEnemy()', a)
section = s[a:b]

pre = r'''
local myIndex = 0
local function getMyIndex() return myIndex end
'''

post = r'''
local function key(x) return x.name end
local xa, xb, xc = { name = "A" }, { name = "B" }, { name = "C" }

-- initial pick: sorted [A, B, C], index 0 -> A
local first = pickMine({ xb, xa, xc }, key, "enemy")
assert(first == xa)
-- a new enemy spawns with a name that sorts first: keep the current target
local aa = { name = "AA" }
assert(pickMine({ aa, xa, xb, xc }, key, "enemy") == xa, "new spawn must not switch the target")
-- another bot clears an unrelated goal: keep the current target
assert(pickMine({ aa, xa }, key, "enemy") == xa, "list shrink must not switch the target")
-- the current target dies: pick a new one from the remaining sorted list
assert(pickMine({ aa, xb, xc }, key, "enemy") == aa)
-- a newer spawn must not pull the bot off that new target either
local aaa = { name = "AAA" }
assert(pickMine({ aaa, aa, xb }, key, "enemy") == aa)
-- empty list: nil and the slot clears so the next target is picked normally
assert(pickMine({}, key, "enemy") == nil)
assert(pickMine({ xb }, key, "enemy") == xb)
-- categories are independent (pickups / prompts keep their own sticky target)
assert(pickMine({ xc, xa }, key, "pickup:pickup_weapon") == xa)
assert(pickMine({ aaa, xb }, key, "enemy") == xb)
-- my index selects a different initial split
myIndex = 1
assert(pickMine({ xb, xa }, key, "other") == xb)
-- enemy identity follows the model even though scanEnemies builds fresh wrappers
myIndex = 0
local modelA = { Name = "A" }; local modelB = { Name = "B" }
local function wrap(model) return { model = model } end
local function enemyKey(e) return e.model.Name end
local function enemyId(e) return e.model end
local picked = pickMine({ wrap(modelB), wrap(modelA) }, enemyKey, "enemy2", enemyId)
assert(picked.model == modelA)
local again = pickMine({ wrap(modelA), wrap(modelB) }, enemyKey, "enemy2", enemyId)
assert(again.model == modelA and again ~= picked, "identity must follow the model, not the wrapper table")
print("Sticky targets keep the current enemy/objective until it disappears")
'''

with tempfile.TemporaryDirectory() as d:
    p = Path(d) / 'sticky.luau'
    p.write_text(pre + section + post, encoding='utf-8')
    subprocess.run(['luau', str(p)], check=True)
