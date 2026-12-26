from pathlib import Path
import subprocess,tempfile
s=Path('wip.lua').read_text(encoding='utf-8')
a=s.index('local botEnabled = true')
b=s.index('-- ===== HELPERS =====',a)
state=s[a:b]
prelude=r'''
local LocalPlayer={UserId=1}
local CFG={autoStopTheme="Volcano"}
local encoded
local game={GetService=function() return {JSONDecode=function() return {usePublicEnabled=true, publicFallbackJob="public-job", publicDeniedServer="42"} end, JSONEncode=function(_, value) encoded=value return "saved" end} end}
local function readfile() return "saved" end
local function writefile(_, value) assert(value=="saved") end
local function warn() error("unexpected save warning") end
'''
checks=r'''
assert(usePublicEnabled==true and publicFallbackJob=="public-job" and publicDeniedServer=="42")
publicFallbackJob="new-public-job"; publicDeniedServer="44"
saveSettings()
assert(encoded.publicFallbackJob=="new-public-job" and encoded.publicDeniedServer=="44")
print("Public fallback and denied private server survive WIP restart")
'''
with tempfile.TemporaryDirectory() as d:
 p=Path(d)/'settings.luau';p.write_text(prelude+state+checks,encoding='utf-8');subprocess.run(['luau',str(p)],check=True)
