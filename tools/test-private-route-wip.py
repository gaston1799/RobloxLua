from pathlib import Path
import subprocess,tempfile
s=Path('wip.lua').read_text(encoding='utf-8')
a=s.index('                            local leaderSettingsReady =')
b=s.index('                            coordination.routeJob = target',a)
branch=s[a:b]
pre=r'''
local function run(isLeader, usePublic, leaderPublic, testMode, denied, privateAvailable, publicStatus, jobId, failedJobs)
 local LocalPlayer={UserId=isLeader and 1 or 2}; local remoteLeader=1
 local leader={debug={allowPublic=leaderPublic,publicJob="leader-public"}}
 local coordination={failedPublicJobs=failedJobs}; local testing=testMode
 local state={presence=denied and {a={debug={deniedServer="42"}}} or {}}
 local received={[1]=0,[2]=1}; local publicFallbackJob=nil
 local game={PlaceId=5712833750, JobId=jobId or "current-job"}
 local privateCalls=0; local publicCalls=0
 local function teamRequest()
  privateCalls+=1
  return privateAvailable and {complete=true,servers={{id="42",name="server",job_id="private-job"}}} or {complete=false}
 end
 local function request(_) publicCalls+=1 return {StatusCode=publicStatus or 200,Body="ok"} end
 local http_request,syn
 local HttpService={JSONDecode=function() return {data={{id="public-job",playing=1,maxPlayers=25}}} end}
 local function saveSettings() end
 local usePublicEnabled=usePublic
'''
post=r'''
 return target,targetPrivate,coordination,privateCalls,publicCalls
end
-- leader in a public server keeps the team there instead of teleporting elsewhere
local target,private,coord,calls,pub=run(true,true,true,false,false,false)
assert(target=="current-job" and private==nil and coord.usingPublic and calls==1 and pub==0)
-- follower follows the leader's public server
target,private,coord,calls,pub=run(false,false,true,false,false,false)
assert(target=="leader-public" and private==nil and coord.usingPublic and calls==0 and pub==0)
-- private mode still routes to the shared private instance
target,private,coord,calls,pub=run(true,false,false,false,false,true)
assert(target=="private-job" and private=="42" and not coord.usingPublic and calls==1 and pub==0)
-- public + testing + denied: leader stays in its current public server and never launches
target,private,coord,calls,pub=run(true,true,true,true,true,true)
assert(target=="current-job" and coord.launchPrivate==nil and calls==1 and pub==0)
-- private mode with a denied only server still asks the leader browser to launch it
target,private,coord,calls,pub=run(true,false,false,true,true,true)
assert(coord.launchPrivate=="42" and calls==1 and target==nil)
-- use public while in a shared private server: pick a roomy public server
target,private,coord,calls,pub=run(true,true,true,false,false,true,nil,"private-job")
assert(target=="public-job" and private==nil and calls==1 and pub==1)
-- rate limited public list while in a shared private server
target,private,coord,calls,pub=run(true,true,true,false,false,true,429,"private-job")
assert(target==nil and private==nil and calls==1 and pub==1 and coord.routeStatus=="Public server list rate limited; retrying")
-- a public server that just failed a teleport is skipped
target,private,coord,calls,pub=run(true,true,true,false,false,true,200,"private-job",{["public-job"]=os.clock()})
assert(target==nil and calls==1 and pub==1 and coord.publicListStatus=="No public server with enough room; retrying")
print("Public mode keeps the leader's server and private mode retains private routing")
'''
with tempfile.TemporaryDirectory() as d:
 p=Path(d)/'server-route.luau';p.write_text(pre+branch+post,encoding='utf-8');subprocess.run(['luau',str(p)],check=True)
