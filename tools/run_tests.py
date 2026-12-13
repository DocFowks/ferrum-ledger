"""Run the pure-Lua test suite on a real Lua 5.2 runtime (Factorio uses Lua 5.2.1).

Usage: python -I tools/run_tests.py [filter]
Requires the project venv: python -m venv .dev/venv && .dev/venv/Scripts/python -m pip install lupa
"""
from __future__ import annotations

import os
import sys
from pathlib import Path

try:
    import lupa.lua52 as lua52
except ImportError:
    sys.exit("[run_tests] lupa missing: .dev/venv/Scripts/python -m pip install lupa")

sys.path.insert(0, str(Path(__file__).resolve().parent))
from project import MOD_SRC as MOD, ROOT, TESTS  # noqa: E402


def main() -> int:
    # Paths relative to the project root: Lua's fopen on Windows takes ANSI bytes, lupa hands it UTF-8, so an
    # absolute path with a non-ASCII character (this folder: "réseau") cannot be opened.
    os.chdir(ROOT)
    rt = lua52.LuaRuntime(unpack_returned_tuples=True)
    lua_path = ";".join((p.relative_to(ROOT) / "?.lua").as_posix() for p in (MOD, TESTS))
    rt.execute(f'package.path = "{lua_path}"')
    if rt.eval("_VERSION") != "Lua 5.2":
        print("[run_tests] unexpected Lua version", rt.eval("_VERSION"))
        return 2
    rt.globals().TEST_FILTER = sys.argv[1] if len(sys.argv) > 1 else None
    run_all = (TESTS / "run_all.lua").relative_to(ROOT).as_posix()
    passed, failed, failures = rt.execute(f'return dofile("{run_all}")')
    if failures:
        print(failures)
    print(f"\n{passed} passed, {failed} failed")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
