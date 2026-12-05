"""Exercise the production update selector with the Luau interpreter."""
from pathlib import Path
import subprocess
import tempfile

source = Path(__file__).resolve().parent.parent.joinpath("wip.lua").read_text(encoding="utf-8")
start = source.index("local function selectUpdate(")
end = source.index("-- END AUTO UPDATE SELECTOR", start)
selector = source[start:end]
checks = r'''
local marker = "-- Toy Dinos helper\n"
local same = marker .. "return 4\n"
local result, why = selectUpdate(same, same:gsub("\n", "\r\n"))
assert(result == nil and why == "unchanged", "line endings must not trigger an update")
result, why = selectUpdate("404: Not Found", same)
assert(result == nil and why == "invalid WIP source", "invalid downloads must be rejected")
result, why = selectUpdate(marker .. "local =", same)
assert(result == nil and why:find("compile failed", 1, true), "syntax errors must be rejected")
result, why = selectUpdate(marker .. "return 5", nil)
assert(result == nil and why == "installed copy unavailable", "missing rollback copy must be rejected")
result, why = selectUpdate(marker .. "return 5", same)
assert(type(result) == "function" and result() == 5, "valid changed source should compile")
print("WIP update selector passed unchanged, invalid, syntax, rollback, and changed cases")
'''
with tempfile.TemporaryDirectory() as directory:
    test = Path(directory) / "update-test.luau"
    test.write_text(selector + checks, encoding="utf-8")
    subprocess.run(["luau", str(test)], check=True)
