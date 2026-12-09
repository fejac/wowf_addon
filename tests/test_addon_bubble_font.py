"""Native bubbles can reset fonts after translation or contain Czech player speech."""
import unittest
from pathlib import Path
from test_addon_quest_objectives import LuaRuntime


@unittest.skipIf(LuaRuntime is None,'Requires lupa')
class BubbleFontTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime()
        self.lua.execute('''
            enabled=true; WowfCZ_DB={}; timers={}; frames={}; writes=0; restores=0
            clock=1
            function GetTime() return clock end
            function wipe(t) for k in pairs(t) do t[k]=nil end end
            ns={loginHooks={},IsEnabled=function() return enabled end,
                Capture={MAX=100,Enabled=function() return false end},
                Safe=function(_,fn) return fn end,UiFontPath=function() return 'Czech.ttf' end,
                UseCzechFont=function(fs) fs.path='Czech.ttf'; writes=writes+1 end,
                RestoreFont=function(fs) fs.path='native.ttf'; restores=restores+1 end,
                ExpandVariables=function(text) return text end,
                MatchPair=function(list,msg) for _,item in ipairs(list) do if item.en==msg then return item end end end}
            WowfCZ_GreetingData={[1]={Name='Boar',Says={{en='English speech',cz='Připrav se!'}}}}
            function CreateFrame()
                local f={scripts={},shown=false}
                function f:RegisterEvent() end
                function f:SetScript(event,fn) self.scripts[event]=fn end
                for _,method in ipairs({'SetPoint','SetFrameStrata','EnableMouse','SetBackdrop',
                    'SetBackdropColor','SetBackdropBorderColor','SetSize'}) do f[method]=function() end end
                function f:Show() self.shown=true end
                function f:Hide() self.shown=false end
                function f:IsShown() return self.shown end
                function f:SetAlpha(v) self.alpha=v end
                function f:CreateFontString()
                    local text=FS('')
                    text.SetPoint=function() end; text.SetWidth=function() end
                    text.SetJustifyH=function() end; text.GetStringHeight=function() return 15 end
                    return text
                end
                frames[#frames+1]=f; return f
            end
            UIParent={GetWidth=function() return 1200 end}
            function FS(text)
                return {text=text,path='native.ttf',color='blue',GetObjectType=function() return 'FontString' end,
                    GetText=function(s) return s.text end,SetText=function(s,t) s.text=t end,
                    GetFont=function(s) return s.path,14,'' end}
            end
            function Bubble(regions,children)
                return {GetRegions=function() return unpack(regions or {}) end,
                    GetChildren=function() return unpack(children or {}) end}
            end
            text=FS('Oživujete'); bubble=Bubble({}, {Bubble({}, {Bubble({text})})})
            bubbles={bubble}
            C_ChatBubbles={GetAllChatBubbles=function() return bubbles end}
            C_Timer={After=function(_,fn) timers[#timers+1]=fn end}
            function Tick()
                local pending=timers; timers={}
                for _,fn in ipairs(pending) do fn() end
            end
            filters={}
            function ChatFrame_AddMessageEventFilter(event, fn) filters[event]=fn end
            function issecretvalue(v) return v=='SECRET' end
        ''')
        source = Path(__file__).resolve().parents[1] / 'WowfCZ/NpcSpeech.lua'
        self.lua.execute(source.read_text(encoding='utf-8'),'WowfCZ',self.lua.globals().ns)
        self.lua.execute('''
            function Refresh() frames[2].scripts.OnUpdate() end
            frames[1].scripts.OnEvent(nil,'CHAT_MSG_SAY')
        ''')

    def test_czech_bubble_font_is_repaired_after_native_reset_without_changing_text_or_color(self):
        self.lua.execute('''
            Refresh(); assert(text.path=='Czech.ttf' and writes==1)
            Refresh(); assert(writes==1)
            text.path='native.ttf'; Refresh()
            assert(text.path=='Czech.ttf' and writes==2 and text.text=='Oživujete' and text.color=='blue')
        ''')

    def test_only_czech_text_is_changed_and_recycled_english_bubble_is_restored(self):
        self.lua.execute('''
            text.text='English speech'; Refresh(); assert(writes==0)
            text.text='ä'; Refresh(); assert(writes==0)
            text.text='ě'; Refresh(); assert(writes==1)
            text.text='Another English line'; Refresh()
            assert(text.path=='native.ttf' and restores==1)
        ''')

    def test_player_bubble_font_works_with_npc_translation_disabled_but_obeys_master(self):
        self.lua.execute('''
            WowfCZ_DB.npcSay='en'; Refresh(); assert(text.path=='Czech.ttf')
            enabled=false; Refresh(); assert(text.path=='native.ttf')
        ''')

    def test_disappeared_bubble_is_restored_and_forbidden_or_secret_content_is_skipped(self):
        self.lua.execute('''
            Refresh(); bubbles={}; Refresh(); assert(text.path=='native.ttf')
            bubbles={{IsForbidden=function() return true end},
                {GetRegions=function() error('bad self') end},Bubble({FS('SECRET')})}
            Refresh(); assert(writes==1)
            C_ChatBubbles=nil; Refresh()
        ''')

    def test_npc_translation_still_replaces_english_and_font_monitor_keeps_it_readable(self):
        self.lua.execute('''
            function IsInInstance() return true,'party' end
            text.text='English speech'
            frames[2].scripts.OnEvent(nil,'CHAT_MSG_MONSTER_SAY','English speech','Boar')
            assert(text.text=='Připrav se!' and text.path=='Czech.ttf')
            text.path='native.ttf'; Refresh(); assert(text.path=='Czech.ttf' and text.text=='Připrav se!')
            assert(#timers==0 and #frames==2)
        ''')

    def test_instance_shows_czech_caption_if_native_bubble_is_protected(self):
        self.lua.execute('''
            function IsInInstance() return true,'party' end
            bubbles={{IsForbidden=function() return true end,GetRegions=function() error('locked') end}}
            frames[2].scripts.OnEvent(nil,'CHAT_MSG_MONSTER_SAY','English speech','Boar')
            for i=1,5 do Tick() end
            local caption=assert(frames[3])
            assert(caption:IsShown() and caption.text.text=='Připrav se!' and caption.name.text=='Boar')
            clock=4.35; Refresh()
            assert(caption:IsShown() and caption.alpha>0 and caption.alpha<1)
            clock=5; Refresh()
            assert(not caption:IsShown())
            frames[2].scripts.OnEvent(nil,'CHAT_MSG_MONSTER_SAY','English speech','Boar')
            for i=1,5 do Tick() end
            assert(caption:IsShown() and caption.alpha==1)
            WowfCZ_DB.npcInstanceCaptions=false; Refresh()
            assert(not caption:IsShown())
            frames[2].scripts.OnEvent(nil,'CHAT_MSG_MONSTER_SAY','English speech','Boar')
            for i=1,5 do Tick() end
            assert(not caption:IsShown())
            WowfCZ_DB.npcInstanceCaptions=true
            frames[2].scripts.OnEvent(nil,'CHAT_MSG_MONSTER_SAY','English speech','Boar')
            frames[2].scripts.OnEvent(nil,'PLAYER_ENTERING_WORLD')
            for i=1,5 do Tick() end
            assert(not caption:IsShown())
        ''')

    def test_chat_falls_back_to_unique_npc_name_for_alternate_id_without_bleeding_to_other_sender(self):
        self.lua.execute('''
            ns.loginHooks[1][2]()
            local event='CHAT_MSG_MONSTER_YELL'
            local filter=filters[event]
            local guid='Creature-0-1-2-3-999-1'
            local _, translated=filter(nil,event,'English speech','Boar',
                'Universal',nil,nil,nil,nil,nil,nil,nil,guid)
            assert(translated=='Připrav se!')
            local _, other=filter(nil,event,'English speech','Other Boar',
                'Universal',nil,nil,nil,nil,nil,nil,nil,guid)
            assert(other==nil)
        ''')
