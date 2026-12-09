"""Real Lua item rendering: IDs, numeric templates, links and reversible UI."""
import unittest
from pathlib import Path

try:
    from lupa.lua51 import LuaRuntime
except ImportError:
    LuaRuntime = None


@unittest.skipIf(LuaRuntime is None, "Requires lupa")
class AddonItemTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute('''
            WowfCZ_DB = {itemNames=true,itemDesc=true}; alt=false; enabled=true
            ns={loginHooks={},optionPanels={},slash={},Safe=function(_,fn) return fn end,
                IsEnabled=function() return enabled end,Print=function() end,
                UseCzechFont=function(fs)
                    fs.originalFont=fs.originalFont or fs.font
                    fs:SetFont('czech.ttf',12,'')
                end,
                RestoreFont=function(fs)
                    if fs.originalFont then fs:SetFont(fs.originalFont,12,''); fs.originalFont=nil end
                end}
            function IsAltKeyDown() return alt end
            function UnitSex() return 2 end
            function InCombatLockdown() return combat end
            pending={}
            C_Timer={After=function(_,fn) pending[#pending+1]=fn end}
            function Flush() local p=pending;pending={};for _,fn in ipairs(p) do fn() end end
            function FontString(text)
                return {text=text,font='original.ttf',GetText=function(s) return s.text end,
                    SetText=function(s,v) s.text=v end, GetFont=function(s) return s.font,12,'' end,
                    SetFont=function(s,font) s.font=font end,
                    GetObjectType=function() return 'FontString' end}
            end
            function Tooltip(name,id,lines)
                local t={id=id,name=name,lines=lines,scripts={},shown=true}
                function t:GetItem() return 'Item',self.link or ('item:'..self.id..':0:0:0') end
                function t:GetName() return self.name end
                function t:NumLines() return #self.lines end
                function t:Show() if self.scripts.OnShow then self.scripts.OnShow(self) end end
                function t:IsShown() return self.shown end
                function t:HasScript() return true end
                function t:HookScript(event,fn) self.scripts[event]=fn end
                for i,text in ipairs(lines) do _G[name..'TextLeft'..i]=FontString(text) end
                return t
            end
            function Window(label)
                return {GetRegions=function() return label end,GetChildren=function() end,
                    IsShown=function() return true end,HookScript=function() end}
            end
            hooks={}; events={}; filters={}
            function hooksecurefunc(...) hooks[#hooks+1]={...} end
            function CreateFrame()
                return {RegisterEvent=function(_,e) events[e]=true end,SetScript=function() end}
            end
            function ChatFrame_AddMessageEventFilter(e,fn) filters[e]=fn end
            ITEM_MIN_LEVEL='Requires Level %d'; ARMOR_TEMPLATE='%s Armor';
            ITEM_MOD_STRENGTH_SHORT='Strength'; ITEM_REQ_SKILL='Requires %s (%d)'
            INVTYPE_WEAPON='One-Hand'; ITEM_SOULBOUND='Soulbound'
            WowfCZ_ItemData={ [25]={e='Worn Shortsword',n='Opotřebovaný krátký meč',
                en='An old blade.',d='Stará čepel.',fx={{1,7597}}},
                [26]={e='Mystery',n='Záhada'},[27]={e='Mystery',n='Tajemství'} }
            WowfCZ_SpellData={ [7597]={en='Improves critical strike by $s1%.',d='Zvyšuje kritický zásah o $s1%.'} }
        ''')
        root = Path(__file__).resolve().parents[1] / 'WowfCZ'
        for name in ('Spells.lua', 'UIText.lua', 'Items.lua'):
            self.lua.execute((root/name).read_text(encoding='utf-8'), 'WowfCZ', self.lua.globals().ns)
        self.lua.execute('I=ns.Items')

    def test_tooltip_flavor_stats_effects_and_colors_preserve_values(self):
        self.lua.execute('''
            tip=Tooltip('TestTip',25,{'Worn Shortsword','Soulbound','+5 Strength','26 Armor',
                'Requires Level 10','Requires Blacksmithing (100)','"An old blade."',
                'Equip: Improves critical strike by 2%.','Unknown set bonus'})
            TestTipTextRight4=FontString('One-Hand')
            I.Tooltip(tip)
            assert(TestTipTextLeft1.text:find('Opotřebovaný krátký meč',1,true))
            assert(TestTipTextLeft2.text=='Vázáno na duši')
            assert(TestTipTextLeft3.text=='+5 Síla')
            assert(TestTipTextLeft4.text=='Zbroj: 26' and TestTipTextRight4.text=='Jednoruční')
            assert(TestTipTextLeft5.text=='Vyžaduje úroveň 10')
            assert(TestTipTextLeft6.text=='Vyžaduje Kovářství (100)')
            assert(TestTipTextLeft7.text=='"Stará čepel."')
            assert(TestTipTextLeft8.text=='Při nasazení: Zvyšuje kritický zásah o 2%.')
            assert(TestTipTextLeft9.text=='Unknown set bonus')
            assert(I.Line({},'|cffff0000Requires Level 10|r')=='|cffff0000Vyžaduje úroveň 10|r')
            assert(I.Line(WowfCZ_ItemData[25],'Equip: Improves critical strike by 2%. (2 Min Cooldown)')
                =='Při nasazení: Zvyšuje kritický zásah o 2%. (2 min obnovení)')
        ''')

    def test_equipped_comparison_uses_item_data_and_respects_alt(self):
        self.lua.execute('''
            Enum={TooltipDataType={Item=0}}
            local post
            TooltipDataProcessor={AddTooltipPostCall=function(_,fn) post=fn end}
            EQUIPPED='Equipped'
            ITEM_MOD_AGILITY_SHORT='Agility'
            ITEM_MOD_SPIRIT_SHORT='Spirit'
            ShoppingTooltip1=Tooltip('ShoppingTooltip1',25,{'Worn Shortsword','+1 Agility','+2 Spirit'})
            local tip=ShoppingTooltip1
            tip.GetItem=function() end
            local data={type=0,id=25}
            tip.GetTooltipData=function() return data end
            local header=FontString('Equipped')
            tip.CompareHeader={Label=header}
            for _,hook in ipairs(ns.loginHooks) do if hook[1]=='předměty' then hook[2]() end end
            post(tip,data)
            assert(header.text=='Nasazeno')
            assert(ShoppingTooltip1TextLeft2.text=='+1 Obratnost')
            assert(ShoppingTooltip1TextLeft3.text=='+2 Duch')
            alt=true; I.Refresh()
            assert(header.text=='Equipped' and header.font=='original.ttf')
            assert(ShoppingTooltip1TextLeft2.text=='+1 Agility')
            alt=false; I.Refresh()
            assert(ShoppingTooltip1TextLeft3.text=='+2 Duch')
        ''')

    def test_alt_and_disabled_restore_existing_tooltip_and_fonts(self):
        self.lua.execute('''
            tip=Tooltip('TestTip',25,{'Worn Shortsword','An old blade.'})
            I.Tooltip(tip);I.Tooltip(tip)
            assert(TestTipTextLeft1.text=='Opotřebovaný krátký meč |cff9d9d9d(Worn Shortsword)|r')
            alt=true;I.Tooltip(tip)
            assert(TestTipTextLeft1.text=='Worn Shortsword' and TestTipTextLeft1.font=='original.ttf')
            assert(TestTipTextLeft2.text=='An old blade.')
            alt=false;I.Tooltip(tip);enabled=false;I.Tooltip(tip)
            assert(TestTipTextLeft1.text=='Worn Shortsword' and TestTipTextLeft2.text=='An old blade.')
        ''')

    def test_options_independent_and_mismatched_effect_left_english(self):
        self.lua.execute('''
            WowfCZ_DB.itemNames=false
            tip=Tooltip('TestTip',25,{'Worn Shortsword','Equip: Completely different effect.'})
            I.Tooltip(tip)
            assert(TestTipTextLeft1.text=='Worn Shortsword')
            assert(TestTipTextLeft2.text=='Equip: Completely different effect.')
            WowfCZ_DB.itemNames=true;WowfCZ_DB.itemDesc=false;WowfCZ_DB.itemOriginalName=false
            I.Tooltip(tip)
            assert(TestTipTextLeft1.text=='Opotřebovaný krátký meč')
        ''')

    def test_english_default_alt_temporarily_translates_without_changing_settings(self):
        self.lua.execute('''
            WowfCZ_DB.itemNames=false;WowfCZ_DB.itemDesc=false
            tip=Tooltip('TestTip',25,{'Worn Shortsword','An old blade.'})
            I.Tooltip(tip);assert(TestTipTextLeft2.text=='An old blade.')
            alt=true;I.Tooltip(tip)
            assert(TestTipTextLeft1.text:find('Opotřebovaný krátký meč',1,true))
            assert(TestTipTextLeft2.text=='Stará čepel.')
            assert(WowfCZ_DB.itemNames==false and WowfCZ_DB.itemDesc==false)
            alt=false;I.Tooltip(tip)
            assert(TestTipTextLeft1.text=='Worn Shortsword' and TestTipTextLeft2.text=='An old blade.')
            assert(TestTipTextLeft2.font=='original.ttf')
            WowfCZ_DB.itemAltOriginal=false;alt=true;I.Tooltip(tip)
            assert(TestTipTextLeft2.text=='An old blade.')
            WowfCZ_DB.itemAltOriginal=true;enabled=false;I.Tooltip(tip)
            assert(TestTipTextLeft2.text=='An old blade.')
        ''')

    def test_mixed_languages_invert_each_item_component(self):
        self.lua.execute('''
            WowfCZ_DB.itemNames=false;WowfCZ_DB.itemDesc=true
            tip=Tooltip('TestTip',25,{'Worn Shortsword','An old blade.'})
            I.Tooltip(tip)
            assert(TestTipTextLeft1.text=='Worn Shortsword' and TestTipTextLeft2.text=='Stará čepel.')
            alt=true;I.Tooltip(tip)
            assert(TestTipTextLeft1.text:find('Opotřebovaný krátký meč',1,true))
            assert(TestTipTextLeft2.text=='An old blade.')
            alt=false;I.Tooltip(tip)
            assert(TestTipTextLeft1.text=='Worn Shortsword' and TestTipTextLeft2.text=='Stará čepel.')
        ''')

    def test_stats_and_descriptions_toggle_independently_in_existing_tooltip(self):
        self.lua.execute('''
            tip=Tooltip('TestTip',25,{'Worn Shortsword','+5 Strength','An old blade.',
                'Equip: Improves critical strike by 2%.'})
            I.Tooltip(tip)
            assert(TestTipTextLeft2.text=='+5 Síla' and TestTipTextLeft3.text=='Stará čepel.')
            ns.slash.item('desc')
            I.Tooltip(tip)
            assert(TestTipTextLeft2.text=='+5 Síla' and TestTipTextLeft3.text=='An old blade.')
            assert(TestTipTextLeft4.text=='Equip: Improves critical strike by 2%.')
            alt=true; I.Tooltip(tip)
            assert(TestTipTextLeft2.text=='+5 Strength' and TestTipTextLeft2.font=='original.ttf')
            assert(TestTipTextLeft3.text=='Stará čepel.')
            assert(TestTipTextLeft4.text=='Při nasazení: Zvyšuje kritický zásah o 2%.')
            alt=false; ns.slash.item('stats'); I.Tooltip(tip)
            assert(TestTipTextLeft2.text=='+5 Strength' and TestTipTextLeft3.text=='An old blade.')
            assert(TestTipTextLeft1.text:find('Opotřebovaný krátký meč',1,true))
            ns.slash.item('on'); I.Tooltip(tip)
            assert(TestTipTextLeft2.text=='+5 Síla' and TestTipTextLeft3.text=='Stará čepel.')
            ns.slash.item('off'); I.Tooltip(tip)
            assert(TestTipTextLeft1.text=='Worn Shortsword' and TestTipTextLeft2.text=='+5 Strength')
        ''')

    def test_hearthstone_from_old_item_export_uses_live_spell_id(self):
        self.lua.execute('''
            WowfCZ_ItemData[6948]={e='Hearthstone',n='Kámen návratu'}
            WowfCZ_SpellData[8690]={
                en="Returns you to $z.  Speak to an Innkeeper in a different place to change your home location.",
                d="Vrátí vás do $z. Promluvte si s hostinským na jiném místě a změňte své domovské místo."}
            local original="Use: Returns you to Northshire Valley. Speak to an Innkeeper in a different place to change your home location. (1 Hr Cooldown)"
            tip=Tooltip('TestTip',6948,{'Hearthstone',original})
            I.Tooltip(tip);assert(TestTipTextLeft2.text==original)
            function GetItemSpell(link)
                assert(link=='item:6948:0:0:0')
                return 'Hearthstone',8690
            end
            I.Tooltip(tip)
            assert(TestTipTextLeft2.text=="Použití: Vrátí vás do Northshire Valley. Promluvte si s hostinským na jiném místě a změňte své domovské místo. (1 h obnovení)")
            assert(WowfCZ_ItemData[6948].fx==nil)
        ''')

    def test_modern_item_spell_api_and_missing_translation_are_safe(self):
        self.lua.execute('''
            C_Item={GetItemSpell=function() return 'Missing',999 end}
            assert(I.Line({},'Use: Unknown effect.','item:25')==nil)
            C_Item.GetItemSpell=function() return 'Critical Strike',7597 end
            assert(I.Line({},'Use: Improves critical strike by 2%.','item:25')
                =='Použití: Zvyšuje kritický zásah o 2%.')
            assert(I.Line({},'Equip: Improves critical strike by 2%.','item:25')==nil)
            C_Item.GetItemSpell=function() error('uncached') end
            assert(I.Line({},'Use: Unknown effect.','item:25')==nil)
        ''')

    def test_links_keep_complete_id_suffix_and_unknown_labels(self):
        self.lua.execute('''
            local link='|cff1eff00|Hitem:25:100:2:3:4:5:6:7|h[Worn Shortsword]|h|r'
            assert(I.Links(link)=='|cff1eff00|Hitem:25:100:2:3:4:5:6:7|h[Opotřebovaný krátký meč]|h|r')
            assert(I.Links('|Hitem:999:0|h[Unknown]|h')=='|Hitem:999:0|h[Unknown]|h')
            assert(I.Links('|Hspell:25|h[Worn Shortsword]|h')=='|Hspell:25|h[Worn Shortsword]|h')
            assert(I.Links('|Hitem:25|h[Different suffix]|h')=='|Hitem:25|h[Different suffix]|h')
        ''')

    def test_item_windows_translate_restore_and_avoid_ambiguous_names(self):
        self.lua.execute('''
            label=FontString('Worn Shortsword'); MerchantFrame=Window(label)
            other=FontString('Mystery'); AuctionFrame=Window(other)
            I.Refresh()
            assert(label.text=='Opotřebovaný krátký meč' and other.text=='Mystery')
            other.GetParent=function() return {itemID=27} end
            I.Refresh();assert(other.text=='Tajemství') -- ID resolves duplicate names
            WowfCZ_DB.itemWindows=false;I.Refresh()
            assert(label.text=='Worn Shortsword' and label.font=='original.ttf')
            WowfCZ_DB.itemWindows=true;I.Refresh(); label:SetText('Native replacement'); I.Refresh()
            assert(label.text=='Native replacement')
        ''')

    def test_protected_labels_wait_for_end_of_combat(self):
        self.lua.execute('''
            label=FontString('Worn Shortsword');MerchantFrame=Window(label)
            function label:IsProtected() return true end
            combat=true;I.Refresh();assert(label.text=='Worn Shortsword')
            combat=false;I.Refresh();assert(label.text=='Opotřebovaný krátký meč')
            combat=true;enabled=false;I.Refresh();assert(label.text=='Opotřebovaný krátký meč')
            combat=false;I.Refresh();assert(label.text=='Worn Shortsword')
        ''')

    def test_bad_native_child_does_not_abort_other_window_labels(self):
        self.lua.execute('''
            local bad={IsShown=function() error("calling 'IsShown' on bad self") end}
            local forbidden={IsForbidden=function() return true end,
                IsShown=function() error('must not inspect forbidden frame') end}
            local inaccessible={IsForbidden=function() error('bad self') end}
            local broken=Window(FontString('Worn Shortsword'))
            broken.GetChildren=function() error('bad native children') end
            local brokenRegions={IsShown=function() return true end,GetRegions=function() error('bad regions') end}
            label=FontString('Worn Shortsword')
            local good=Window(label)
            MerchantFrame=Window(FontString('Merchant'))
            MerchantFrame.GetChildren=function() return bad,forbidden,inaccessible,broken,brokenRegions,good end
            I.Refresh()
            assert(label.text=='Opotřebovaný krátký meč')
            AuctionFrame=bad
            I.Refresh()
            WowfCZ_DB.itemNames=false;I.Refresh()
            assert(label.text=='Worn Shortsword')
        ''')

    def test_same_tooltip_reused_for_different_item_does_not_keep_translation(self):
        self.lua.execute('''
            tip=Tooltip('TestTip',25,{'Worn Shortsword','An old blade.'});I.Tooltip(tip)
            tip.id=26;TestTipTextLeft1:SetText('Mystery');TestTipTextLeft2:SetText('Untranslated')
            I.Tooltip(tip)
            assert(TestTipTextLeft1.text=='Záhada |cff9d9d9d(Mystery)|r')
            assert(TestTipTextLeft2.text=='Untranslated' and TestTipTextLeft2.font=='original.ttf')
        ''')

    def test_hooks_chat_metadata_and_clear_font_restore(self):
        self.lua.execute('''
            GameTooltip=Tooltip('GameTooltip',25,{'Worn Shortsword'})
            for _,hook in ipairs(ns.loginHooks) do if hook[1]=='předměty' then hook[2]() end end
            assert(events.MODIFIER_STATE_CHANGED and events.ADDON_LOADED)
            local filter=filters.CHAT_MSG_LOOT
            local hidden,msg,author,line=filter(nil,nil,'Loot: |Hitem:25|h[Worn Shortsword]|h','Player',123)
            assert(hidden==false and author=='Player' and line==123)
            assert(msg=='Loot: |Hitem:25|h[Opotřebovaný krátký meč]|h')
            I.Tooltip(GameTooltip);GameTooltip.scripts.OnTooltipCleared()
            assert(GameTooltipTextLeft1.font=='original.ttf')
        ''')
