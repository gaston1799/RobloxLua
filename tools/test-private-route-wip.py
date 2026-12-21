from pathlib import Path
import subprocess, tempfile
source=Path('wip.lua').read_text(encoding='utf-8')
start=source.index('                            if not data or not data.complete then')
end=source.index('                            coordination.routeJob = target',start)
branch=source[start:end]
code='''
local function route(denied, testing, isLeader)
  local data={complete=true}; local selected={id="42",name="server",job_id="running"}
  local LocalPlayer={UserId=isLeader and 1 or 2}; local remoteLeader=1
  local coordination={}; local allowPublic=false; local fallback=false
  local target, targetPrivate
'''+branch+'''
  return coordination.launchPrivate, coordination.routeStatus
end
local launch, status=route(true,true,true)
assert(launch=="42" and status=="Direct private join failed; trying leader browser")
launch,status=route(true,true,false)
assert(launch==nil and status=="Direct private join rejected; check server access")
launch,status=route(false,true,true)
assert(launch==nil and status=="Preferred private server: server")
print("Private test routes rejected leader client joins through the browser")
'''
with tempfile.TemporaryDirectory() as d:
 path=Path(d)/'private-route.luau';path.write_text(code,encoding='utf-8');subprocess.run(['luau',str(path)],check=True)
