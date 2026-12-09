"""Hlášku NPC v jazyce, který postava neumí (zakódovanou), addon nezachytí."""
import unittest

from test_addon_bubble_font import BubbleFontTests
from test_addon_quest_objectives import LuaRuntime


@unittest.skipIf(LuaRuntime is None, 'Requires lupa')
class NpcLanguageTests(unittest.TestCase):
    setUp = BubbleFontTests.setUp

    def test_stormwind_crier_does_not_get_quest_scene_priority(self):
        self.lua.execute('''
            local onEvent = frames[2].scripts.OnEvent
            onEvent(nil, 'QUEST_ACCEPTED')
            local yell = 'CHAT_MSG_MONSTER_YELL'
            assert(ns.SayImportance(yell, 269863, 'Hear me! I bring news from beyond our borders!') == nil)
            assert(ns.SayImportance(yell, 1, 'Follow me!') == 'recent')
        ''')

    def test_optional_trace_distinguishes_secret_text_unknown_npc_and_missing_line(self):
        self.lua.execute('''
            function print() end
            function UnitExists() return false end
            local function speak(text, name)
                frames[2].scripts.OnEvent(nil,'CHAT_MSG_MONSTER_YELL',text,name,'Universal')
            end
            speak('Unknown line','Unknown boss')
            assert(WowfCZ_DB.npcSpeechLog==nil, 'diagnostics are opt-in')
            ns.slash.npclog('on')
            speak('SECRET','Boar')
            speak('Unknown line','Unknown boss')
            speak('Unknown line','Boar')
            local log=WowfCZ_DB.npcSpeechLog
            assert(log[1].result=='chráněný text' and log[1].text=='<chráněno hrou>')
            assert(log[2].result=='nerozpoznané NPC')
            assert(log[3].result=='nenalezena shoda textu' and log[3].npc==1)
            for i=1,30 do speak('Unknown line','Boar') end
            assert(#log==20)
            ns.slash.npclog('off'); speak('Unknown line','Boar')
            assert(#log==20)
            ns.slash.npclog('')
        ''')

    def test_trace_reports_voice_rejection_after_a_successful_translation(self):
        self.lua.execute('''
            function print() end
            function UnitExists() return false end
            ns.slash.npclog('on')
            WowfCZ_GreetingData[1].Says[1].n=1
            WowfCZVoice={Say=function() WowfCZVoice.sayRefusal='hraje quest 1-accept'; return false end}
            frames[2].scripts.OnEvent(nil,'CHAT_MSG_MONSTER_YELL','English speech','Boar','Universal')
            -- důvod z Voice.Say a poznámka, že hra GUID mluvčího neprozradila
            assert(WowfCZ_DB.npcSpeechLog[1].result=='dabing odmítnut: hraje quest 1-accept; GUID mluvčího hra tají')
            WowfCZVoice.Say=function() return true end
            frames[2].scripts.OnEvent(nil,'CHAT_MSG_MONSTER_YELL','English speech','Boar','Universal')
            assert(WowfCZ_DB.npcSpeechLog[2].result=='dabing přijat')
        ''')

    def test_boss_fight_hides_text_so_only_unambiguous_boss_line_is_guessed_once(self):
        self.lua.execute('''
            function print() end
            function UnitExists() return false end
            function IsInInstance() return true,'party' end
            said={}
            WowfCZVoice={Say=function(id,n,who) said[#said+1]={id=id,n=n,who=who}; return true end}
            WowfCZ_GreetingData[2]={Name='Lord Cobrahn',Says={
                {en='You will never wake the dreamer!',cz='Snícího nikdy neprobudíš!',n=1},
                {en='%s hisses.',cz='%s zasyčí.',n=2}}}
            WowfCZ_GreetingData[3]={Name='Lord Serpentis',Says={
                {en='I am the serpent king!',cz='Já jsem hadí král!',n=1},
                {en='Intruders!',cz='Vetřelci!',n=2}}}
            ns.slash.npclog('on')
            local on=frames[2].scripts.OnEvent
            local function secret(event) on(nil,event or 'CHAT_MSG_MONSTER_YELL','SECRET','SECRET','SECRET') end
            secret()
            local log=WowfCZ_DB.npcSpeechLog
            assert(#said==0 and log[1].result=='chráněný text', 'mimo souboj se nehádá')
            on(nil,'ENCOUNTER_START',586,'Lord Cobrahn',1,5)
            secret('CHAT_MSG_MONSTER_EMOTE'); assert(#said==0)
            secret()
            assert(#said==1 and said[1].id==2 and said[1].n==1 and said[1].who=='Lord Cobrahn')
            local caption=assert(frames[3])
            assert(caption:IsShown() and caption.text.text=='Snícího nikdy neprobudíš!')
            assert(log[#log].result=='souboj: odhad, dabing přijat' and log[#log].npc==2 and log[#log].n==1)
            secret(); assert(#said==1 and log[#log].result=='souboj: hláška bosse už zazněla')
            on(nil,'ENCOUNTER_END',586,'Lord Cobrahn',1,5,1)
            secret(); assert(#said==1)
            on(nil,'ENCOUNTER_START',590,'Lord Serpentis',1,5)
            secret(); assert(#said==1 and log[#log].result=='souboj: hláška bosse není jednoznačná')
            on(nil,'ENCOUNTER_START',592,'Mutanus the Devourer',1,5)
            secret(); assert(#said==1 and log[#log].result=='souboj: neznámý boss')
            -- data s druhem hlášky: řečená se na zakřičenou nepoužije
            WowfCZ_SayTypes=true
            WowfCZ_GreetingData[2].Says[2].type='emote'
            on(nil,'ENCOUNTER_START',586,'Lord Cobrahn',1,5)
            secret(); assert(#said==1)
            WowfCZ_GreetingData[2].Says[1].type='yell'
            secret('CHAT_MSG_MONSTER_SAY'); assert(#said==1)
            secret(); assert(#said==2)
            on(nil,'ENCOUNTER_START',586,'Lord Cobrahn',1,5)
            on(nil,'PLAYER_ENTERING_WORLD')
            secret(); assert(#said==2, 'nová zóna souboj ukončí')
        ''')

    def test_unknown_language_is_garbled(self):
        self.lua.execute('''
            local known = {'Common', 'Darnassian'}
            function GetNumLanguages() return #known end
            function GetLanguageByIndex(i) return known[i], i end
            local G = ns.GarbledLanguage
            assert(G('Orcish') == true and G('Gutterspeak') == true)
            assert(G('Common') == false and G('Darnassian') == false)
            assert(G('') == false and G(nil) == false and G('Universal') == false and G('SECRET') == false)
        ''')

    def test_unknown_language_npc_say_is_not_captured(self):
        self.lua.execute('''
            local known = {'Common'}
            function GetNumLanguages() return #known end
            function GetLanguageByIndex(i) return known[i], i end
            captured = {}
            ns.Capture.Enabled = function() return true end
            local db = {npcs = {}}
            ns.Capture.DB = function() return db end
            ns.Capture.Char = function() return 'Hrac' end
            ns.Capture.Zone = function() return 1, 'Elwynn' end
            ns.Capture.Key = function(t, who) return t .. who end
            ns.Capture.Speaker = function() end
            function GetBuildInfo() return '1.60.1' end
            function UnitExists() return false end
            function UnitGUID() return nil end
            local guid = 'Creature-0-0-0-0-3143-0'
            local function say(msg, lang)
                -- arg3 = jazyk, arg12 = GUID mluvčího
                for _, f in ipairs(frames) do
                    if f.scripts.OnEvent then
                        f.scripts.OnEvent(nil, 'CHAT_MSG_MONSTER_SAY', msg, 'Gornek', lang,
                            nil, nil, nil, nil, nil, nil, nil, nil, guid)
                    end
                end
            end
            say('Kek mog zug!', 'Orcish')
            say('Welcome, friend.', 'Common')
            say('Hello.', '')
            local says = db.npcs[3143] and db.npcs[3143].says or {}
            assert(#says == 2, 'captured ' .. #says)
            assert(says[1].t == 'Welcome, friend.' and says[2].t == 'Hello.')
        ''')


if __name__ == '__main__':
    unittest.main()
