"""Every addon Lua file compiles in Lua 5.1, as the game loads it.

Catches errors that tests running only slices of a file miss, such as
"main function has more than 200 local variables", which stops the whole addon from loading.
"""
import unittest
from pathlib import Path

try:
    from lupa.lua51 import LuaRuntime
except ImportError:
    LuaRuntime = None

ADDONS = Path(__file__).resolve().parents[1]


@unittest.skipIf(LuaRuntime is None, "Requires lupa")
class AddonLuaCompilesTests(unittest.TestCase):
    def test_all_addon_lua_files_compile(self):
        check = LuaRuntime().eval('function(s, n) local _, e = loadstring(s, n); return e end')
        files = sorted(ADDONS.rglob('*.lua'))
        self.assertTrue(files)
        for path in files:
            with self.subTest(path=str(path.relative_to(ADDONS))):
                self.assertIsNone(check(path.read_text(encoding='utf-8'), path.name))


if __name__ == '__main__':
    unittest.main()
