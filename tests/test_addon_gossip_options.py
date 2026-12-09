"""Matching gossip texts and options against the shown English text (addon/WowfCZ/Core.lua MatchPair)."""
import unittest
from pathlib import Path

from test_addon_quest_objectives import LuaRuntime

ROOT = Path(__file__).resolve().parents[1]


@unittest.skipIf(LuaRuntime is None, "Requires lupa")
class GossipOptionMatchTests(unittest.TestCase):
    def setUp(self):
        source = (ROOT / 'WowfCZ/Core.lua').read_text(encoding='utf-8')
        start = source.index('local function NormText(s)')
        end = source.index('ns.MatchPair = MatchPair', start)
        self.lua = LuaRuntime()
        self.lua.execute('''
            ns={}; playerClass='Warrior'
            function Trim(s) return (s:gsub('^%s+', ''):gsub('%s+$', '')) end
            function ExpandVariables(s) return (s:gsub('%$C', playerClass)) end
        ''')
        self.lua.execute(source[start:end] + '\nns.MatchPair = MatchPair')

    def match(self, shown):
        item = self.lua.eval('''function(shown)
            local list = {
                {en='$C', cz='$C'}, {en='Hunter', cz='Lovec'}, {en='Warrior', cz='Válečník'},
                {en='Greetings, $N.', cz='Zdravím, $N.'},
            }
            local item = ns.MatchPair(list, shown)
            return item and item.cz
        end''')(shown)
        return item

    def test_class_trainer_list_does_not_turn_other_classes_into_players_class(self):
        # #204: Thunder Bluff guard, opt23 "$C" (captured by a druid) made "Druid" read as the player's class
        self.assertIsNone(self.match('Druid'))
        self.assertEqual(self.match('Hunter'), 'Lovec')
        self.assertEqual(self.match('Warrior'), '$C')  # exact match after expanding the player's class

    def test_templates_with_text_still_match_any_variable_value(self):
        self.assertEqual(self.match('Greetings, Alpik.'), 'Zdravím, $N.')


if __name__ == '__main__':
    unittest.main()
