"""Forever controller rules taken from Spoken; Lua mocks cannot prove WoW taint security."""
import unittest
from pathlib import Path

from test_addon_quest_objectives import LuaRuntime

ROOT = Path(__file__).resolve().parents[1]


@unittest.skipIf(LuaRuntime is None, "Requires lupa")
class GamepadTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime()
        self.lua.execute('''
            ns={}; frames={}; timers={}; interface=16001; style=1; combat=false; cvar=nil
            function GetCVar(name) assert(name=='InputDeviceInterfaceStyle'); return cvar end
            Enum={InputDeviceInterfaceType={Mkb=0,Gamepad=1}}
            C_InputInterfaceStyle={GetCurrentStyle=function() return style end}
            function GetBuildInfo() return '1.60.1','','',interface end
            function InCombatLockdown() return combat end
            C_Timer={After=function(_,fn) timers[#timers+1]=fn end}
            local methods={}
            function methods:RegisterEvent(e) self.events[e]=true end
            function methods:SetScript(e,fn) self.scripts[e]=fn end
            function methods:SetParent(p) self.parent=p end
            function methods:GetParent() return self.parent end
            function methods:Hide() self.hidden=true end
            function methods:GetFrameLevel() return self.level or 0 end
            function methods:SetFrameLevel(v) self.level=v end
            function methods:GetEffectiveScale() return self.scale or 1 end
            function methods:SetScale(v) self.scale=v end
            function methods:GetFrameStrata() return self.strata or 'MEDIUM' end
            function methods:SetFrameStrata(v) self.strata=v end
            function methods:Show() self.hidden=false end
            function methods:HookScript(e,fn)
                self.hooks=self.hooks or {}; self.hooks[e]=self.hooks[e] or {}
                table.insert(self.hooks[e],fn)
            end
            function Fire(f,e) for _,fn in ipairs(f.hooks and f.hooks[e] or {}) do fn(f) end end
            function CreateFrame(kind,name,parent,template)
                local f=setmetatable({kind=kind,name=name,parent=parent,createdParent=parent,
                    template=template,events={},scripts={}}, {__index=methods})
                frames[#frames+1]=f
                return f
            end
            UIParent=CreateFrame('Frame'); native=CreateFrame('Frame'); native.level=12
            -- Spoken never writes to the controller's navigation; neither do we.
            function SmartNavigation_MarkFrameIgnored() error('navigation written') end
            function SmartNavigation_ClearIgnoreStatus() error('navigation written') end
            function Flush()
                local pending=timers; timers={}
                for _,fn in ipairs(pending) do fn() end
            end
        ''')
        self.lua.execute((ROOT / 'WowfCZ/Gamepad.lua').read_text(encoding='utf-8'),
                         'WowfCZ', self.lua.globals().ns)

    def test_children_of_native_windows_are_created_without_a_parent(self):
        # SmartNavigation hooks CreateFrame; SetParent is not hooked (Spoken_Quests Utils).
        self.lua.execute('''
            for _,v in ipairs({{16001,1},{16001,0},{11509,1},{20505,0}}) do
                interface,style=v[1],v[2]
                local f=ns.Gamepad.CreateNativeControl('Button','test',native,'UIPanelButtonTemplate')
                assert(f.createdParent==nil and f.parent==native and f.level==13)
                assert(f.template=='UIPanelButtonTemplate' and f.name=='test' and not f.hidden)
                local n=ns.Gamepad.CreateNavigableChild('Button',native,10)
                assert(n.createdParent==nil and n.parent==native and n.level==22)
            end
        ''')

    def test_quest_and_gossip_controls_are_overlays_outside_the_window(self):
        # Spoken_Quests/UI/DialogPlayButton.lua: on UIParent, anchored to the window.
        self.lua.execute('''
            QuestFrame=native; native.scale=1.5; native.strata='HIGH'
            local b=ns.Gamepad.CreateNativeControl('Button','WOWF_X',QuestFrame,'UIPanelButtonTemplate')
            assert(b.createdParent==UIParent and b.parent==UIParent)
            assert(b.scale==1.5 and b.level==native.level+20)
            b:Show(); Fire(native,'OnHide'); assert(b.hidden, 'hides with the window')
            native.scale=2; Fire(native,'OnShow'); assert(b.scale==2, 'follows the window scale')
        ''')

    def test_quest_and_gossip_controls_draw_above_the_window_title_bar(self):
        # #69: in Forever QuestFrame.TitleContainer is level 510, so window strata + 20 hid the
        # buttons under it. Like Spoken (DialogPlayButton.lua) they sit in DIALOG, never lower.
        self.lua.execute('''
            QuestFrame=native; native.strata='HIGH'
            local b=ns.Gamepad.CreateNativeControl('Button','WOWF_X',QuestFrame,'UIPanelButtonTemplate')
            assert(b.strata=='DIALOG', b.strata)
            native.strata='MEDIUM'; Fire(native,'OnShow'); assert(b.strata=='DIALOG', 'stays above')
            native.strata='FULLSCREEN'; Fire(native,'OnShow'); assert(b.strata=='FULLSCREEN', 'never below')
            -- the bilingual quest panel beside the window keeps the window's own strata
            native.strata='HIGH'
            local panel=ns.Gamepad.CreateOverlay('Frame',nil,native,nil,5)
            assert(panel.strata=='HIGH' and panel.level==native.level+5)
        ''')

    def test_mode_change_writes_nothing_and_tells_once_about_reload(self):
        self.lua.execute('''
            style=0; notices=0
            ns.Print=function(text) notices=notices+1; assert(text:find('/reload',1,true)) end
            ns.Gamepad.WatchModeChanges()
            local b=ns.Gamepad.CreateNativeControl('Button',nil,native)
            local events=frames[3]
            assert(events.events.INPUT_DEVICE_INTERFACE_TRANSITION)
            events.scripts.OnEvent(nil,'CVAR_UPDATE'); Flush(); assert(notices==0)
            style=1; events.scripts.OnEvent(nil,'INPUT_DEVICE_INTERFACE_TRANSITION'); Flush()
            assert(notices==1 and b.parent==native)
            style=0; events.scripts.OnEvent(nil,'INPUT_DEVICE_INTERFACE_TRANSITION')
            style=1; events.scripts.OnEvent(nil,'INPUT_DEVICE_INTERFACE_TRANSITION'); Flush()
            assert(notices==1 and b.parent==native)
        ''')

    def test_active_mode_is_not_just_a_connected_controller(self):
        self.lua.execute('''
            assert(ns.Gamepad.IsActive())
            style=0; assert(not ns.Gamepad.IsActive())
            C_InputInterfaceStyle.GetCurrentStyle=function() error('not available') end
            assert(not ns.Gamepad.IsActive())
            C_InputInterfaceStyle=nil; assert(not ns.Gamepad.IsActive())
            -- Spoken's check: the interface style CVar alone is enough.
            cvar='1'; assert(ns.Gamepad.IsActive())
            cvar='0'; assert(not ns.Gamepad.IsActive())
            cvar='1'; interface=11509; assert(not ns.Gamepad.IsActive(), 'no gamepad UI in Era')
            GetBuildInfo=nil; assert(not ns.Gamepad.IsForever())
        ''')

    def test_say_instead_only_replaces_popups_in_gamepad_mode(self):
        self.lua.execute('''
            said={}; ns.Print=function(t) said[#said+1]=t end
            assert(ns.Gamepad.SayInstead('a') and said[1]=='a')
            style=0; assert(not ns.Gamepad.SayInstead('b') and #said==1)
        ''')

    def test_quest_and_gossip_header_buttons_from_core(self):
        source = (ROOT / 'WowfCZ/Core.lua').read_text(encoding='utf-8')
        start = source.index('local function CreateToggleButtons()')
        end = source.index('-- Deník questů', start)
        self.lua.execute('''
            QuestFrame=native; GossipFrame=CreateFrame('Frame')
            function StyleQuestHeaderButton() end
            function LayoutQuestHeaderButtons() end
            ns.CompactHeader={Place=function() return nil end}
            function ToggleQuestTranslation() end
            function ToggleGossipTranslation() end
            local methods=getmetatable(native).__index
            function methods:SetSize() end
            function methods:SetPoint() end
            function methods:GetFontString() end
        ''')
        self.lua.execute(source[start:end] + '\nCreateToggleButtons()')
        self.lua.execute('''
            local count=0
            for _,f in ipairs(frames) do
                if f.name and f.name:find('WOWF_',1,true) then
                    count=count+1
                    assert(f.createdParent==UIParent and f.parent==UIParent, f.name)
                    assert(type(f.scripts.OnClick)=='function')
                end
            end
            assert(count==3 and not QuestFrame.hidden and not GossipFrame.hidden)
        ''')

    def test_book_controls_stay_visible_children_of_the_book(self):
        self.lua.execute('''
            ItemTextFrame=native
            ns.Safe=function(_,fn) return fn end
            function Toggle() end
            function ToggleVoice() end
            local methods=getmetatable(native).__index
            function methods:SetSize() end
            function methods:SetPoint() end
            function methods:GetFontString() end
        ''')
        source=(ROOT / 'WowfCZ/Books.lua').read_text(encoding='utf-8')
        start=source.index('local function CreateButtons()')
        end=source.index('-- Přehrávač:',start)
        self.lua.execute(source[start:end] + '\nCreateButtons()')
        self.lua.execute('''
            local count=0
            for _,f in ipairs(frames) do
                if f.name and f.name:find('Book',1,true) then
                    count=count+1
                    assert(f.createdParent==nil and f.parent==native)
                    assert(type(f.scripts.OnClick)=='function')
                end
            end
            assert(count==2 and not native.hidden)
        ''')

    def _load_voice_buttons(self):
        self.lua.execute('''
            ns.Safe=function(_,fn) return fn end
            WowfCZVoice={Listen=function() end,QuestState=function() end,PlayQuestNow=function(id) played=id end}
            local methods=getmetatable(native).__index
            local noop=function() end
            for _,name in ipairs({'RegisterForClicks','SetAllPoints','SetTexture','SetSize','SetPoint',
                'SetLooping','SetFromAlpha','SetToAlpha','SetDuration','SetDesaturated',
                'SetVertexColor','Stop','SetAlpha'}) do methods[name]=noop end
            function methods:CreateTexture() return setmetatable({}, {__index=methods}) end
            methods.CreateAnimationGroup=methods.CreateTexture
            methods.CreateAnimation=methods.CreateTexture
            function methods:IsMouseOver() return false end
            function methods:Show() self.hidden=false end
            GameTooltip={IsOwned=function() return false end}
            -- herní okno: native > scroll > row (řádek deníku / blok trackeru)
            scroll=CreateFrame('ScrollFrame',nil,native)
            row=CreateFrame('Button',nil,scroll); row.level=30
            -- háček navigace na CreateFrame (SmartNavigation:SetupFrameHooks): rodič uvnitř okna
            -- by z addonu přepočítal jeho navigaci
            local create=CreateFrame
            function CreateFrame(kind,name,parent,template)
                local p=parent
                while p do assert(p~=native, 'CreateFrame parent inside the native panel'); p=p.parent end
                return create(kind,name,parent,template)
            end
        ''')
        self.lua.execute((ROOT / 'WowfCZ/QuestVoiceButton.lua').read_text(encoding='utf-8'),
                         'WowfCZ', self.lua.globals().ns)

    def test_voice_row_buttons_are_navigable_children_without_native_createframe_parent(self):
        self._load_voice_buttons()
        self.lua.execute('''
            for _,mode in ipairs({1,0}) do -- ovladač i myš ve Forever
                style=mode
                local r=CreateFrame('Button',nil,UIParent); r:SetParent(scroll); r.level=30
                local b=ns.QuestVoiceButton.For(r)
                assert(b.createdParent==nil and b.parent==r, 'icon must end up under the row')
                assert(b.level==r.level+10)
                assert(not b.ignored, 'controller navigation must be able to focus the icon')
                ns.QuestVoiceButton.Show(b,12)
                assert(not b.hidden and not b.parent.hidden)
            end
            assert(not native.hidden and not scroll.hidden, 'native frames untouched')
        ''')

    def test_voice_row_button_is_created_in_combat_and_pressed_like_a_mouse_click(self):
        self._load_voice_buttons()
        self.lua.execute('''
            combat=true
            local b=ns.QuestVoiceButton.For(row)
            assert(b and b.parent==row, 'unprotected tracker rows get icons during combat too')
            ns.QuestVoiceButton.Show(b,12)
            -- SmartNavigation:Click -> MouseDown/MouseUp -> OnClick(LeftButton)
            b.scripts.OnClick(b,'LeftButton')
            assert(played==12)
            events=frames[3]
            combat=false; style=0
            events.scripts.OnEvent(nil,'INPUT_DEVICE_INTERFACE_TRANSITION'); Flush()
            assert(b.parent==row, 'mode switch leaves icons alone')
        ''')

    def test_voice_row_buttons_are_children_of_the_row_in_era_and_tbc(self):
        self._load_voice_buttons()
        self.lua.execute('''
            interface=11509
            local r=CreateFrame('Button')
            local c=ns.QuestVoiceButton.For(r)
            assert(c.parent==r)
        ''')

    def test_forever_gossip_does_not_hook_setup_and_refreshes_recycled_options(self):
        self.lua.execute('''
            hooks={}; refreshes=0
            function hooksecurefunc(object,method,fn) hooks[#hooks+1]={object,method,fn} end
            function Safe(_,fn) return fn end
            original=function() end
            GossipOptionButtonMixin={Setup=original}
            GossipFrame={IsShown=function() return shown end}; shown=true
            function TranslateGossipOptions() refreshes=refreshes+1 end
        ''')
        source = (ROOT / 'WowfCZ/Core.lua').read_text(encoding='utf-8')
        section = source[source.index('local function HookGossipOptions()'):
                         source.index('-- Pro okno přehrávače:', source.index('local function HookGossipOptions()'))]
        self.lua.execute(section + '\nInstallGossip=HookGossipOptions')
        self.lua.execute('''
            InstallGossip()
            assert(#hooks==0 and GossipOptionButtonMixin.Setup==original)
            local f=frames[#frames]
            f.scripts.OnUpdate(nil,.1); assert(refreshes==0)
            f.scripts.OnUpdate(nil,.06); assert(refreshes==1)
            shown=false; f.scripts.OnUpdate(nil,.2); assert(refreshes==1)
            shown=true; f.scripts.OnUpdate(nil,.2); assert(refreshes==2)
            -- The gamepad polling stops completely outside its active mode.
            style=0; f.scripts.OnUpdate(nil,.001); assert(refreshes==2)
            f.scripts.OnUpdate(nil,10); assert(refreshes==2)
            assert(#hooks==0 and GossipOptionButtonMixin.Setup==original)
            style=1; f.scripts.OnUpdate(nil,.01); assert(refreshes==2)
            f.scripts.OnUpdate(nil,.15); assert(refreshes==3)
            -- Time with a closed window is not counted toward the next scan.
            shown=false; f.scripts.OnUpdate(nil,10)
            shown=true; f.scripts.OnUpdate(nil,.01); assert(refreshes==3)
            interface=11509; InstallGossip()
            assert(#hooks==1 and hooks[1][1]==GossipOptionButtonMixin and hooks[1][2]=='Setup')
        ''')

    def test_mouse_forever_uses_original_setup_hook_without_gamepad_polling(self):
        self.lua.execute('''
            style=0; hooks={}; translations=0
            function hooksecurefunc(object,method,fn) hooks[#hooks+1]={object,method,fn} end
            function Safe(_,fn) return fn end
            function TranslateOptionButton(button,info)
                assert(button=='button' and info.name=='Bank'); translations=translations+1
            end
            GossipOptionButtonMixin={Setup=function() end}
            before=#frames
        ''')
        source = (ROOT / 'WowfCZ/Core.lua').read_text(encoding='utf-8')
        start = source.index('local function HookGossipOptions()')
        end = source.index('-- Pro okno přehrávače:', start)
        self.lua.execute(source[start:end] + '\nHookGossipOptions()')
        self.lua.execute('''
            -- One generic quest-title observer; no gamepad option observer.
            assert(#frames==before+1 and #hooks==1)
            hooks[1][3]('button',{name='Bank'}); assert(translations==1)
            style=1
            hooks[1][3]('button',{name='Bank'}); assert(translations==1)
        ''')

    def test_recycled_gamepad_option_only_updates_the_visible_label(self):
        source = (ROOT / 'WowfCZ/Core.lua').read_text(encoding='utf-8')
        replace = source[source.index('local function ReplacePlain('):
                         source.index('local function TranslateQuestButton(')]
        row_text = source[source.index('local rejectedGossipText ='):
                          source.index('SetGossipText = function(')]
        section = source[source.index('local TranslateOptionButton\n'):
                         source.index('local function ForEachOptionButton(')]
        self.lua.execute('''
            function GossipWantCz(v) return v end
            cz=true
            function NpcOptionsCz() return cz end
            function GetNpcID() return 1 end
            function OptionTranslation(_,en) return en=='Bank' and 'Banka' or 'Obchod' end
            function ExpandVariables(v) return v end
            function UseCzechFont(fs) fs.czech=true end
            function RestoreFont(fs) fs.czech=false end
            font={text='[Quest] Bank',writes=0}
            function font:GetText() return self.text end
            function font:SetText(v) self.text=v; self.writes=self.writes+1 end
            function font:GetStringHeight() return self.text=='Obchod' and 32 or 14 end
            button={}
            function button:GetHeight() return 16 end
            function button:GetFontString() return font end
            function button:SetText() error('native button written') end
            function button:Resize() error('native button resized') end
        ''')
        self.lua.execute(replace + row_text + section + '''
            TranslateOptionButton(button,{name='Bank'})
            assert(font.text=='[Quest] Banka' and font.writes==1 and font.czech)
            TranslateOptionButton(button,{name='Bank'})
            assert(font.writes==1)
            cz=false; TranslateOptionButton(button,{name='Bank'})
            assert(font.text=='[Quest] Bank' and not font.czech)
            cz=true; TranslateOptionButton(button,{name='Bank'})
            font.text='Shop' -- native Setup recycled this button for a different option
            TranslateOptionButton(button,{name='Shop'})
            assert(font.text=='Shop' and not font.czech)
            local writes=font.writes
            TranslateOptionButton(button,{name='Shop'})
            assert(font.text=='Shop' and font.writes==writes)
        ''')
