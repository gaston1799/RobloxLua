"""Full Luau compile check (register allocation included) for wip.lua and the installer.

The raw-paste loader compiles wip.lua as a single chunk; Luau caps a function at 200
locals ("Out of local registers ... exceeded limit 200"), which --only-parse does not
catch. This runs the real compiler so the limit is enforced before publishing.
"""
from pathlib import Path
import subprocess

root = Path(__file__).resolve().parent.parent
for name in ("wip.lua", "tools/install-wip-teleport.lua"):
    path = root / name
    result = subprocess.run(
        ["luau-compile", str(path)],
        capture_output=True, text=True, encoding="utf-8", errors="replace",
    )
    stderr = result.stderr or ""
    assert result.returncode == 0 and "CompilerError" not in stderr and "exceeded limit" not in stderr, (
        f"{name} failed full luau-compile:\n{stderr[:2000]}"
    )
print("wip.lua and installer pass full luau-compile (200-local register limit included)")
