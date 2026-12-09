"""Quest details in the map quest log are written after the game shows the details frame (#131)."""
import unittest
from pathlib import Path
from test_addon_quest_objectives import LuaRuntime

SOURCE = (Path(__file__).resolve().parents[1] / 'WowfCZ/Core.lua').read_text(encoding='utf-8')


@unittest.skipIf(LuaRuntime is None, 'Requires lupa')
class QuestMapDetailsTests(unittest.TestCase):
    def test_details_are_translated_after_show_quest_details(self):
        lua = LuaRuntime()
        lua.execute('''
            function Safe(_, fn) return fn end
            function hooksecurefunc(name, fn)
                local old = _G[name]; _G[name] = function(...) old(...); fn(...) end
            end
            shown, written = false, 0
            -- jako ns.QuestInfoOwnedByLog: do skrytého detailu se nezapisuje
            function ApplyLogDetails() if shown then written = written + 1 end end
            function OnQuestInfoDisplay() ApplyLogDetails() end
            function LocalizeQuestUI() end
            function QuestInfo_Display() end
            -- Blizzard: QuestInfo_Display ještě před DetailsFrame:Show()
            function QuestMapFrame_ShowQuestDetails() QuestInfo_Display(); shown = true end
        ''')
        start = SOURCE.index('Safe("háčky okna questu", function()')
        end = SOURCE.index('Safe("háčky seznamu deníku"', start)
        lua.execute(SOURCE[start:end])
        lua.execute('QuestMapFrame_ShowQuestDetails(1013)')
        self.assertEqual(lua.eval('written'), 1)


if __name__ == '__main__':
    unittest.main()
