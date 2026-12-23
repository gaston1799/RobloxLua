from pathlib import Path
import subprocess,tempfile
s=Path('wip.lua').read_text(encoding='utf-8')
a=s.index('                                if allowPublic then')
b=s.index('                                elseif not data or not data.complete then',a)
body=s[a:b].replace('if allowPublic then','if fallback then',1)+'                            end\n'
pre=r'''
local function run(opts)
 local fallback=true
 local LocalPlayer={UserId=opts.isLeader and 1 or 2}; local remoteLeader=1
 local coordination={publicJob=opts.existing}; local publicFallbackJob=nil
 local received={[1]=0,[2]=1}; local leader={debug={publicJob=opts.leaderPublic}}
 local game={PlaceId=5712833750, JobId=opts.jobId or "current-job"}
 local publicCalls=0; local saved
 local function request(_) publicCalls+=1 return {StatusCode=opts.publicStatus or 200, Body="result"} end
 local http_request, syn
 local HttpService={JSONDecode=function() return {data={{id="public-job",playing=1,maxPlayers=25}}} end}
 local function teamRequest() return opts.privateList or {complete=false, servers={}} end
 local function saveSettings() saved=publicFallbackJob end
 local target
'''
post=r'''
 return target, saved, publicCalls, coordination
end
-- leader in a shared private server picks a public server and saves it
local target,saved,calls,coord=run({isLeader=true, jobId="private-job", privateList={complete=true, servers={{id="42", name="s", job_id="private-job"}}}})
assert(target=="public-job" and saved=="public-job" and calls==1)
-- an already selected public job is reused without a new list request
target,saved,calls=run({isLeader=true, existing="public-job", jobId="private-job"})
assert(target=="public-job" and saved=="public-job" and calls==0)
-- a leader in a public server stays there (no teleport, no list request)
target,saved,calls=run({isLeader=true, jobId="current-job"})
assert(target=="current-job" and saved=="current-job" and calls==0)
-- a leader in a private server whose only public candidate failed picks nothing
target,saved,calls,coord=run({isLeader=true, jobId="private-job", privateList={complete=true, servers={{id="42", name="s", job_id="private-job"}}}, publicStatus=429})
assert(target==nil and calls==1 and coord.routeStatus=="Public server list rate limited; retrying")
-- follower follows the leader's advertised public job
target,saved,calls=run({isLeader=false, leaderPublic="leader-job"})
assert(target=="leader-job" and calls==0)
print("Public routing keeps the leader's server and saves chosen public jobs")
'''
with tempfile.TemporaryDirectory() as d:
 p=Path(d)/'public-route.luau';p.write_text(pre+body+post,encoding='utf-8');subprocess.run(['luau',str(p)],check=True)
