from pathlib import Path
import subprocess, tempfile

s = Path('wip.lua').read_text(encoding='utf-8')

# 1) Selection: skip a denied server or one whose instance job id already failed.
a = s.index('                            local data, selected, denied = nil, nil, false')
b = s.index('                            coordination.routeJob = target', a)
selection = s[a:b]
selection_pre = r'''
local function run(opts)
 local LocalPlayer = { UserId = opts.isLeader and 1 or 2 }; local remoteLeader = 1
 local leaderSettingsReady, allowPublic = true, false
 local leader = { debug = {} }; local testing = opts.testing
 local state = { presence = opts.deniedId and { a = { debug = { deniedServer = opts.deniedId } } } or {} }
 local coordination = { deadJobs = opts.deadJobs }
 local received = { [1] = 0, [2] = 1 }; local publicFallbackJob = nil
 local function teamRequest()
  return { complete = true, servers = opts.servers }
 end
 local function saveSettings() end
 local request, http_request, syn
 local HttpService = { JSONDecode = function() return { data = {} } end }
'''
selection_post = r'''
 return target, targetPrivate, coordination
end
local clock = os.clock()

-- dead instance is skipped in favour of the next shared server with a live job
local t, p, c = run({ isLeader = true, servers = {
    { id = '1', name = 's1', job_id = 'dead-job' },
    { id = '2', name = 's2', job_id = 'live-job' } }, deadJobs = { ['dead-job'] = clock } })
assert(t == 'live-job' and p == '2' and c.routeStatus == 'Preferred private server: s2')

-- only dead instance, testing leader -> browser relaunch, not the dead job id
t, p, c = run({ isLeader = true, testing = true, servers = {
    { id = '1', name = 's1', job_id = 'dead-job' } }, deadJobs = { ['dead-job'] = clock } })
assert(t == nil and c.launchPrivate == '1'
    and c.routeStatus == 'Private instance ended; asking leader browser to restart it')

-- only dead instance, not testing -> wait, do not retry the dead job id
t, p, c = run({ isLeader = true, testing = false, servers = {
    { id = '1', name = 's1', job_id = 'dead-job' } }, deadJobs = { ['dead-job'] = clock } })
assert(t == nil and c.launchPrivate == nil
    and c.routeStatus == 'Private server instance ended; waiting for a new one')

-- denied server is skipped when another shared server exists
t, p, c = run({ isLeader = true, deniedId = '1', servers = {
    { id = '1', name = 's1', job_id = 'job1' },
    { id = '2', name = 's2', job_id = 'job2' } } })
assert(t == 'job2' and p == '2' and c.launchPrivate == nil)

-- every server denied: testing leader still asks the browser to launch the preferred one
t, p, c = run({ isLeader = true, testing = true, deniedId = '1', servers = {
    { id = '1', name = 's1', job_id = 'job1' } } })
assert(t == nil and c.launchPrivate == '1'
    and c.routeStatus == 'Direct private join failed; trying leader browser')
t, p, c = run({ isLeader = true, testing = false, deniedId = '1', servers = {
    { id = '1', name = 's1', job_id = 'job1' } } })
assert(t == nil and c.launchPrivate == nil
    and c.routeStatus == 'Direct private join rejected; check server access')

-- dead job memory expires so a restarted server can reuse the decision after 10 min
t, p, c = run({ isLeader = true, servers = {
    { id = '1', name = 's1', job_id = 'old-job' } }, deadJobs = { ['old-job'] = clock - 601 } })
assert(t == 'old-job' and p == '1' and c.deadJobs['old-job'] == nil)

print('Private selector skips dead instances and denied servers')
'''

# 2) TeleportInitFailed handling: 771 marks the job dead; permission marks the server denied.
a = s.index('local function reportTeleportFailure(result, message)')
b = s.index('local function startCoordination()', a)
handler = s[a:b]
handler_pre = r'''
local LocalPlayer = { UserId = 1 }
local teamLeader = 1
local publicFallbackJob = 'old-public'
local publicDeniedServer = nil
local coordination = {}
local saved = 0
local function saveSettings() saved += 1 end
local warns = {}
local function warn(...) warns[#warns + 1] = table.concat({ ... }, ' ') end
'''
handler_post = r'''
-- 771 "Server is no longer available" on a private server: remember the dead job id
coordination = { attemptedPrivate = '42', attemptedJob = 'job-1' }
reportTeleportFailure('GameNotFound', 'Server is no longer available')
assert(coordination.deadJobs['job-1'] ~= nil)
assert(coordination.failedPublicJobs == nil)
assert(coordination.joinStatus:find('Join failed', 1, true) ~= nil)
assert(#warns == 1)

-- the same failure on a public job: the leader drops its cached public selection
coordination = { attemptedPrivate = nil, attemptedJob = 'pub-1', publicJob = 'pub-1' }
reportTeleportFailure('GameClosed', 'Game is closed')
assert(coordination.failedPublicJobs['pub-1'] ~= nil and coordination.publicJob == nil)
assert(coordination.deadJobs == nil)
assert(publicFallbackJob == nil and saved == 1)
coordination = { attemptedPrivate = nil, attemptedJob = 'pub-2', publicJob = 'pub-2' }
publicFallbackJob = 'pub-2'
reportTeleportFailure('GameClosed', 'Server is no longer available')
assert(coordination.publicJob == nil and publicFallbackJob == nil and saved == 2)
-- a follower never clears the leader's public selection
LocalPlayer.UserId = 2
coordination = { attemptedPrivate = nil, attemptedJob = 'pub-3', publicJob = 'pub-3' }
reportTeleportFailure('GameClosed', 'Server is no longer available')
assert(coordination.publicJob == 'pub-3' and coordination.failedPublicJobs['pub-3'] ~= nil)
LocalPlayer.UserId = 1

-- permission failure still marks the private server as denied
coordination = { attemptedPrivate = '42', attemptedJob = 'job-2' }
reportTeleportFailure('Unauthorized', 'not authorized')
assert(coordination.deniedServer == '42' and publicDeniedServer == '42')
assert(coordination.deadJobs == nil and coordination.failedPublicJobs == nil)

-- a full public server is remembered too, so the leader can pick another one
-- (saved == 3 here: the permission failure above also saved its denied server)
coordination = { attemptedPrivate = '42', attemptedJob = 'job-3', deadJobs = {}, publicJob = 'pub-4' }
reportTeleportFailure('GameFull', 'Server is full')
assert(coordination.deadJobs['job-3'] == nil and coordination.publicJob == 'pub-4' and saved == 3)
coordination = { attemptedPrivate = nil, attemptedJob = 'pub-4', publicJob = 'pub-4' }
publicFallbackJob = 'pub-4'
reportTeleportFailure('GameFull', 'Server is full')
assert(coordination.failedPublicJobs['pub-4'] ~= nil and coordination.publicJob == nil
    and publicFallbackJob == nil and saved == 4)

print('Join failure 771 marks the job dead; public failures drop the cached public job')
'''

with tempfile.TemporaryDirectory() as d:
    for name, pre, body, post in [
        ('dead-selection.luau', selection_pre, selection, selection_post),
        ('dead-handler.luau', handler_pre, handler, handler_post),
    ]:
        p = Path(d) / name
        p.write_text(pre + body + post, encoding='utf-8')
        subprocess.run(['luau', str(p)], check=True)
