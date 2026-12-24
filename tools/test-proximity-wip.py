from pathlib import Path
import subprocess, tempfile

s = Path('wip.lua').read_text(encoding='utf-8')

pick_a = s.index('local stickyTargets = {}')
pick_b = s.index('local function myEnemy()', pick_a)
pick_section = s[pick_a:pick_b]

prompt_a = s.index('local lastProximityActivate = 0')
prompt_b = s.index('local function myPickup(', prompt_a)
prompt_section = s[prompt_a:prompt_b]

pre = r'''
local myIndex = 0
local function getMyIndex() return myIndex end
local CFG = {
    proximityFailTimeout = 2.5,
    proximityMaxAttempts = 2,
    proximityRetryDelay = 12,
    proximityActivateCooldown = 1.0,
}
local fakeNow = 0
local os = { clock = function() return fakeNow end }
local prompts = {}
local function scanProximities()
    local out = {}
    for _, p in ipairs(prompts) do if p.Enabled then out[#out + 1] = p end end
    return out
end
local function instanceKey(inst) return inst.Name end
local function activateProximityAsync(p) p.activations = (p.activations or 0) + 1 end
'''

post = r'''
local function prompt(name, hold)
    return { Name = name, Enabled = true, HoldDuration = hold or 0, MaxActivationDistance = 10, activations = 0 }
end
local A, B = prompt("A"), prompt("B")
prompts = { A, B }
updatePromptFailures()

-- first activation, cooldown blocks an instant second one
assert(tryActivateProximity(A, 1.0) == true and A.activations == 1)
assert(tryActivateProximity(A, 1.5) == false)
-- second try after the cooldown
fakeNow = 2.0
assert(tryActivateProximity(A, 2.0) == true and A.activations == 2)
-- no third try: assume another prompt has to be activated first
assert(tryActivateProximity(A, 3.0) == false and A.activations == 2)
-- still waiting for the settle timeout at 3.0
fakeNow = 3.0; updatePromptFailures()
assert(not failedPrompts[A], "must not fail before the settle timeout")
-- after two attempts and the timeout A is skipped
fakeNow = 4.6; updatePromptFailures()
assert(failedPrompts[A] == true, "two activations without clearing marks the prompt failed")
assert(myProximity() == B, "the bot must switch to the other prompt")

-- the other prompt clearing resets the blocked one (it was the prerequisite)
prompts = { A }
fakeNow = 4.8; updatePromptFailures()
assert(failedPrompts[A] == nil, "clearing another prompt resets the blocked prompt")
assert(myProximity() == A)
-- attempts were reset too, so it gets two fresh tries
fakeNow = 6.0
assert(tryActivateProximity(A, 6.0) == true and A.activations == 3)
fakeNow = 7.0
assert(tryActivateProximity(A, 7.0) == true and A.activations == 4)
fakeNow = 9.6; updatePromptFailures()
assert(failedPrompts[A] == true)
-- every prompt blocked: nothing is selected until the retry delay passes
assert(myProximity() == nil)
fakeNow = 9.6 + 12
assert(myProximity() == A, "a fully blocked prompt set is retried after the delay")
assert(failedPrompts[A] == nil)

-- a hold duration delays the settle timeout past the hold
local C = prompt("C", 2.0)
prompts = { C }
fakeNow = 40.0; updatePromptFailures()
assert(tryActivateProximity(C, 40.0) == true)  -- deadline 42.0
fakeNow = 44.0; updatePromptFailures()
assert(promptActivatedAt[C] ~= nil and not failedPrompts[C], "hold time must be respected")
fakeNow = 44.6; updatePromptFailures()
assert(promptActivatedAt[C] == nil and not failedPrompts[C], "one attempt does not fail the prompt")
assert(tryActivateProximity(C, 45.0) == true)  -- deadline 47.0
fakeNow = 47.6; updatePromptFailures()
assert(not failedPrompts[C], "the hold still delays the second timeout")
fakeNow = 49.6; updatePromptFailures()
assert(failedPrompts[C] == true, "two attempts and the timeout fail the prompt")

print("Proximity prompts fail over to another prompt after two blocked activations")
'''

with tempfile.TemporaryDirectory() as d:
    p = Path(d) / 'proximity.luau'
    p.write_text(pre + pick_section + prompt_section + post, encoding='utf-8')
    subprocess.run(['luau', str(p)], check=True)
