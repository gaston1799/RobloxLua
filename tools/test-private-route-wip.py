from pathlib import Path
import subprocess,tempfile
s=Path('wip.lua').read_text(encoding='utf-8')
a=s.index('                            local leaderSettingsReady =')
b=s.index('                            coordination.routeJob = target',a)
branch=s[a:b]
pre=r'''
local function run(isLeader, usePublic, leaderPublic, testMode, denied, privateAvailable, publicStatus)
 local LocalPlayer={UserId=isLeader and 1 or 2}; local remoteLeader=1
 local leader={debug={allowPublic=leaderPublic,publicJob="leader-public"}}
 local coordination={}; local testing=testMode
 local state={presence=denied and {a={debug={deniedServer="42"}}} or {}}
 local received={[1]=0,[2]=1}; local publicFallbackJob=nil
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
local target,private,coord,calls,pub=run(true,true,true,false,false,false)
assert(target=="public-job" and private==nil and coord.usingPublic and calls==0 and pub==1)
target,private,coord,calls,pub=run(false,false,true,false,false,false)
assert(target=="leader-public" and private==nil and coord.usingPublic and calls==0 and pub==0)
target,private,coord,calls,pub=run(true,false,false,false,false,true)
assert(target=="private-job" and private=="42" and not coord.usingPublic and calls==1 and pub==0)
target,private,coord,calls,pub=run(true,true,true,true,true,true)
assert(target=="public-job" and coord.launchPrivate==nil and calls==0)
target,private,coord,calls,pub=run(true,false,false,true,true,true)
assert(coord.launchPrivate=="42" and calls==1 and target==nil)
target,private,coord,calls,pub=run(true,true,true,false,false,true,429)
assert(target==nil and private==nil and calls==0 and coord.routeStatus=="Public server list rate limited; retrying")
print("Public mode ignores private reports and private mode retains private routing")
'''
with tempfile.TemporaryDirectory() as d:
 p=Path(d)/'server-route.luau';p.write_text(pre+branch+post,encoding='utf-8');subprocess.run(['luau',str(p)],check=True)
