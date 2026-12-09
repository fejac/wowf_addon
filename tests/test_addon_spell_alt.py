"""Alt must restore spell text already rendered, then translate it again."""
import unittest

import test_addon_items as fixture


@unittest.skipIf(fixture.LuaRuntime is None, "Requires lupa")
class SpellAltTests(unittest.TestCase):
    def setUp(self):
        harness = fixture.AddonItemTests()
        harness.setUp()
        self.lua = harness.lua
        self.lua.execute('''
            ns.TrackTooltipFont=function() end
            WowfCZ_DB.spellNames=true;WowfCZ_DB.spellDesc=true
            WowfCZ_SpellData[133]={e='Fireball',n='Ohnivá koule',
                en='Deals $s1 Fire damage.',d='Způsobí $s1 poškození ohněm.'}
            GameTooltip=Tooltip('GameTooltip',133,{'Fireball','Rank 1','Deals 25 Fire damage.'})
            function GameTooltip:GetSpell() return 'Spell',self.id end
            function GameTooltip:GetItem() end
            function CreateFrame()
                return {RegisterEvent=function() end,SetScript=function(_,_,fn) modifier=fn end}
            end
            ns.loginHooks[1][2]()
            function Draw() GameTooltip.scripts.OnShow(GameTooltip) end
        ''')

    def test_alt_updates_open_tooltip_and_releasing_restores_translation(self):
        self.lua.execute('''
            Draw();Draw()
            assert(GameTooltipTextLeft1.text=='Ohnivá koule |cff9d9d9d(Fireball)|r')
            assert(GameTooltipTextLeft2.text=='Stupeň 1')
            assert(GameTooltipTextLeft3.text=='Způsobí 25 poškození ohněm.')
            alt=true;modifier()
            assert(GameTooltipTextLeft1.text=='Fireball' and GameTooltipTextLeft1.font=='original.ttf')
            assert(GameTooltipTextLeft2.text=='Rank 1' and GameTooltipTextLeft3.text=='Deals 25 Fire damage.')
            alt=false;modifier()
            assert(GameTooltipTextLeft3.text=='Způsobí 25 poškození ohněm.')
            assert(GameTooltipTextLeft2.text=='Stupeň 1')
        ''')

    def test_description_only_also_restores_and_master_off_restores(self):
        self.lua.execute('''
            WowfCZ_DB.spellNames=false;Draw()
            assert(GameTooltipTextLeft1.text=='Fireball')
            alt=true;modifier();assert(GameTooltipTextLeft3.text=='Deals 25 Fire damage.')
            assert(GameTooltipTextLeft1.text:find('Ohnivá koule',1,true))
            alt=false;modifier();assert(GameTooltipTextLeft3.text=='Způsobí 25 poškození ohněm.')
            enabled=false;Draw();assert(GameTooltipTextLeft3.text=='Deals 25 Fire damage.')
        ''')

    def test_english_default_alt_translates_and_release_returns_english(self):
        self.lua.execute('''
            WowfCZ_DB.spellNames=false;WowfCZ_DB.spellDesc=false
            Draw();assert(GameTooltipTextLeft3.text=='Deals 25 Fire damage.')
            alt=true;modifier()
            assert(GameTooltipTextLeft1.text:find('Ohnivá koule',1,true))
            assert(GameTooltipTextLeft3.text=='Způsobí 25 poškození ohněm.')
            alt=false;modifier()
            assert(GameTooltipTextLeft1.text=='Fireball')
            assert(GameTooltipTextLeft3.text=='Deals 25 Fire damage.')
            WowfCZ_DB.spellAltOriginal=false;alt=true;modifier()
            assert(GameTooltipTextLeft3.text=='Deals 25 Fire damage.')
            WowfCZ_DB.spellAltOriginal=true;enabled=false;modifier()
            assert(GameTooltipTextLeft3.text=='Deals 25 Fire damage.')
        ''')

    def test_option_disables_alt_override_and_alt_before_first_hover(self):
        self.lua.execute('''
            alt=true;Draw();assert(GameTooltipTextLeft1.text=='Fireball')
            WowfCZ_DB.spellAltOriginal=false;modifier()
            assert(GameTooltipTextLeft3.text=='Způsobí 25 poškození ohněm.')
            assert(GameTooltipTextLeft1.text:find('Ohnivá koule',1,true))
        ''')

    def test_clear_and_new_native_values_do_not_restore_stale_description(self):
        self.lua.execute('''
            Draw()
            GameTooltipTextLeft1:SetText('Fireball')
            GameTooltipTextLeft3:SetText('Deals 40 Fire damage.')
            Draw();alt=true;modifier()
            assert(GameTooltipTextLeft3.text=='Deals 40 Fire damage.')
            GameTooltip.scripts.OnTooltipCleared(GameTooltip)
            assert(GameTooltip.__wowfSpell==nil)
            GameTooltip.id=999;GameTooltipTextLeft1:SetText('Unknown')
            GameTooltipTextLeft3:SetText('Unknown description')
            alt=false;Draw();assert(GameTooltipTextLeft3.text=='Unknown description')
        ''')

    def test_item_with_same_name_is_not_treated_as_spell(self):
        self.lua.execute('''
            Draw()
            function GameTooltip:GetSpell() end
            function GameTooltip:GetItem() return 'Fireball','item:25' end
            GameTooltipTextLeft1:SetText('Fireball')
            GameTooltipTextLeft3:SetText('Item description')
            Draw();assert(GameTooltipTextLeft1.text=='Fireball')
            assert(GameTooltipTextLeft3.text=='Item description')
        ''')
