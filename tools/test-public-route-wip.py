from pathlib import Path
import subprocess,tempfile
s=Path('wip.lua').read_text(encoding='utf-8')
a=s.index('                                if allowPublic then')
b=s.index('                                elseif not data or not data.complete then',a)
body=s[a:b].replace('if allowPublic then','if fallback then',1)+'                            end\n'
pre=r'''
local function run(existing)
 local fallback=true
 local LocalPlayer={UserId=1}; local remoteLeader=1
 local coordination={publicJob=existing}; local publicFallbackJob=nil
 local received={[1]=0,[2]=1}; local leader={debug={}}
 local requestCalls=0; local saved
 local function request(_) requestCalls+=1 return {StatusCode=200, Body="result"} end
 local http_request, syn
 local HttpService={JSONDecode=function() return {data={{id="public-job",playing=1,maxPlayers=25}}} end}
 local function saveSettings() saved=publicFallbackJob end
 local target
'''
post=r'''
 return target, saved, requestCalls
end
local target, saved, calls=run(nil)
assert(target=="public-job" and saved=="public-job" and calls==1)
target,saved,calls=run("public-job")
assert(target=="public-job" and saved=="public-job" and calls==0)
print("Public fallback destination is saved and reused")
'''
with tempfile.TemporaryDirectory() as d:
 p=Path(d)/'public-route.luau';p.write_text(pre+body+post,encoding='utf-8');subprocess.run(['luau',str(p)],check=True)
