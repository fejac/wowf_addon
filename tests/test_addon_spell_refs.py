"""Spell templates that embed other spells ($@spelldesc) or conditions ($?…[…][…]) render fully in Czech."""
import unittest

import test_addon_items as fixture


@unittest.skipIf(fixture.LuaRuntime is None, "Requires lupa")
class SpellReferenceTests(unittest.TestCase):
    def setUp(self):
        harness = fixture.AddonItemTests()
        harness.setUp()
        self.lua = harness.lua
        self.lua.execute('''
            ITEM_SPELL_TRIGGER_ONUSE='Use:'
            WowfCZ_SpellData[433]={e='Food',n='Jídlo',
                en='Restores $o1 health over $d.  Must remain seated while eating.',
                d='Obnovuje $o1 zdraví během $d. Během jídla musí zůstat sedět.'}
            WowfCZ_SpellData[1243969]={e='Well Fed XP Boost',
                en='$?pc142418[Additionally, experience gained from kills is increased by $s1%.][]',
                d='$?pc142418[Navíc se zkušenosti získané zabíjením zvyšují o $s1%.][]'}
            WowfCZ_SpellData[1248380]={e='Nutritious Food',
                en='$@spelldesc433 If you spend at least 10 sec eating, you will become well fed and gain $s2 Strength for $1248422d. $@spelldesc1243969',
                d='$@spelldesc433 Když budeš jíst alespoň 10 sekund, budeš dobře najedený a získáš $s2 k síle na $1248422d. $@spelldesc1243969'}
            WowfCZ_SpellData[50]={en='Deals $s1 damage.$?s100[ Stuns for $d.][ Slows for $d.]',
                d='Způsobí $s1 poškození.$?s100[ Omráčí na $d.][ Zpomalí na $d.]'}
            WowfCZ_ItemData[3173]={e='Roasted Boar Meat',fx={{0,1248380}}}
            T=function(id,text) return ns.Spells.TranslateLine(WowfCZ_SpellData[id],text,false) end
        ''')

    def test_nested_descriptions_are_translated(self):
        cz = self.lua.eval('''T(1248380,'Restores 58 health over 18 sec.  Must remain seated while eating. '
            ..'If you spend at least 10 sec eating, you will become well fed and gain 1 Strength for 15 min. '
            ..'Additionally, experience gained from kills is increased by 5%.')''')
        self.assertEqual(cz, 'Obnovuje 58 zdraví během 18 s. Během jídla musí zůstat sedět. '
                             'Když budeš jíst alespoň 10 sekund, budeš dobře najedený a získáš 1 k síle na 15 min. '
                             'Navíc se zkušenosti získané zabíjením zvyšují o 5%.')

    def test_empty_nested_description_still_matches(self):
        cz = self.lua.eval('''T(1248380,'Restores 58 health over 18 sec.  Must remain seated while eating. '
            ..'If you spend at least 10 sec eating, you will become well fed and gain 1 Strength for 15 min.')''')
        self.assertEqual(cz, 'Obnovuje 58 zdraví během 18 s. Během jídla musí zůstat sedět. '
                             'Když budeš jíst alespoň 10 sekund, budeš dobře najedený a získáš 1 k síle na 15 min.')

    def test_condition_branches_pair_english_and_czech(self):
        self.assertEqual(self.lua.eval("T(50,'Deals 10 damage. Stuns for 2 sec.')"),
                         'Způsobí 10 poškození. Omráčí na 2 s.')
        self.assertEqual(self.lua.eval("T(50,'Deals 10 damage. Slows for 2 sec.')"),
                         'Způsobí 10 poškození. Zpomalí na 2 s.')

    def test_item_cooldown_is_split_before_trailing_reference(self):
        cz = self.lua.eval('''I.Line(WowfCZ_ItemData[3173],'Use: Restores 58 health over 18 sec.  Must remain seated while eating. '
            ..'If you spend at least 10 sec eating, you will become well fed and gain 1 Strength for 15 min. '
            ..'Additionally, experience gained from kills is increased by 5%. (1 Sec Cooldown)')''')
        self.assertTrue(cz.startswith('Použití: Obnovuje 58 zdraví'), cz)
        self.assertTrue(cz.endswith('zvyšují o 5%. (1 s obnovení)'), cz)
        self.assertNotIn('Additionally', cz)


    def test_longest_rank_template_wins(self):
        # #100: buff Mark of the Wild - šablona 1. ranku by spolkla zbytek popisu vyššího ranku
        self.lua.execute('''
            WowfCZ_SpellData[1126]={e='Mark of the Wild',ea='Increases armor by $s1.',a='Zvyšuje zbroj o $s1.'}
            WowfCZ_SpellData[5232]={e='Mark of the Wild',ea='Increases armor by $s1 and all attributes by $s2.',
                a='Zvyšuje zbroj o $s1 a všechny vlastnosti o $s2.'}
        ''')
        for order in ("1126,5232", "5232,1126"):
            cz = self.lua.eval(f"ns.Spells.TranslateBest({{WowfCZ_SpellData[{order.split(',')[0]}],"
                               f"WowfCZ_SpellData[{order.split(',')[1]}]}},'Increases armor by 88 and all attributes by 3.',false)")
            self.assertEqual(cz, 'Zvyšuje zbroj o 88 a všechny vlastnosti o 3.')
        self.assertEqual(self.lua.eval("ns.Spells.TranslateBest({WowfCZ_SpellData[1126],WowfCZ_SpellData[5232]},"
                                       "'Increases armor by 25.',false)"), 'Zvyšuje zbroj o 25.')


if __name__ == '__main__':
    unittest.main()
