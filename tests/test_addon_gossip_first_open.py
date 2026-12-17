"""First-open native layout races, using actual Core.lua and timed callbacks."""
import unittest
import test_addon_capture as fixture


@unittest.skipIf(fixture.LuaRuntime is None, 'Requires lupa')
class GossipFirstOpenTests(unittest.TestCase):
    def setUp(self):
        setup = fixture.AddonCaptureTests()
        setup.setUp()
        setup.setup_gossip_layout()
        self.lua = setup.lua
        self.lua.execute('''
            clock=0; timers={}; spoken=0
            C_Timer.After=function(delay,callback)
                timers[#timers+1]={at=clock+delay,callback=callback}
            end
            function Advance(delta)
                local target=clock+delta
                while true do
                    table.sort(timers,function(a,b) return a.at<b.at end)
                    if timers[1] and timers[1].at<=clock then
                        local timer=table.remove(timers,1); timer.callback()
                    elseif clock<target then
                        local nextFrame=math.min(clock+1/60,target)
                        if timers[1] then nextFrame=math.min(nextFrame,timers[1].at) end
                        local dt=nextFrame-clock; clock=nextFrame
                        for _,frame in ipairs(frames) do
                            if frame.scripts.OnUpdate then frame.scripts.OnUpdate(frame,dt) end
                        end
                    else break end
                end
                clock=target
            end
            function gossipGreeting:GetText() return self.text end
            frameShown=true
            function GossipFrame:IsShown() return frameShown end
            WowfCZVoice={OnNpcDialog=function() spoken=spoken+1 end}
            function Open() coreFrame.scripts.OnEvent(nil,'GOSSIP_SHOW') end
            function Close() coreFrame.scripts.OnEvent(nil,'GOSSIP_CLOSED') end
        ''')

    def test_hidden_npc_requires_exact_dialogue_and_uses_matching_voice(self):
        self.lua.execute('''
            npcGUID=nil
            english="You came just in time!  Caitlin must be worried sick."
            WowfCZ_GreetingData[262681]={Gossip={
                {en="You came just in time!$B$BCaitlin must be worried sick.", cz=czech, field="gossip"},
                {cz="Starý pozdrav bez předlohy."}
            }}
            WowfCZVoice.OnNpcDialog=function(id,field) speaker=id; selected=field end
            Open(); Advance(.1)
            assert(gossipGreeting.text==czech and speaker==262681 and selected=="gossip")
            Close(); english=english.." Different."; Open()
            assert(not speaker and not selected)
            Close(); npcGUID="Creature-0-1-2-3-123-1"
            english="You came just in time!  Caitlin must be worried sick."; Open()
            assert(speaker==123 and not selected)
        ''')

    def test_rackmore_object_only_translates_matching_page(self):
        self.lua.execute('''
            npcGUID="GameObject-0-1-2-3-177787-1"
            english="I am Ulysses Rackmore, captain of the Gallant.  And this is the log of the last few days of my doomed ship."
                .."\\n\\nWe were sailing to Feathermoon Stronghold with a shipment of supplies when naga stormed the sides of the Gallant.  "
                .."We drove them back but we knew they'd return.  Fearing the loss of my most precious belongings, I steered the Gallant "
                .."to an island off the coast of Desolace, one with old, night elf ruins.  And there I left my treasure chest."
            Open(); Advance(.1)
            assert(gossipGreeting.text:find("Jsem Ulysses Rackmore",1,true))
            Close(); english="I am Ulysses Rackmore, captain of the Gallant."
            gossipGreeting.text=english; Open(); Advance(.1)
            assert(gossipGreeting.text==english)
        ''')

    def test_first_success_overwritten_by_lazy_native_initialization_is_repaired(self):
        self.lua.execute('''
            Open(); Advance(.01)
            assert(gossipGreeting.text==czech and spoken==1)
            gossipProvider[1].text=english
            scrollBox:SetDataProvider(gossipProvider,true)
            Advance(.1)
            assert(gossipGreeting.text==czech and gossipOption.text=='Uč mě.')
            assert(gossipOption.top>gossipGreeting:GetHeight() and spoken==1)
            local updates=scrollBox.updates
            Advance(2)
            assert(#timers==0 and scrollBox.updates==updates and spoken==1)
        ''')

    def test_options_rendered_after_first_frame_are_translated_without_setup_hook(self):
        # Volby se vykreslí až po prvním snímku a háček Setup u nich neběží (tlačítka starší než háček)
        self.lua.execute('''
            local enumerate=scrollBox.EnumerateFrames
            local greetingOnly=select(2, enumerate(scrollBox))[1]
            function scrollBox:EnumerateFrames() return ipairs({greetingOnly}) end
            Open(); Advance(.02)
            assert(gossipGreeting.text==czech and gossipOption.text=='Train me.')
            scrollBox.EnumerateFrames=enumerate
            Advance(.05)
            assert(gossipOption.text=='Uč mě.', 'late option row is translated by the retry')
        ''')

    def test_gamepad_translates_visible_greeting_without_rebuilding_native_rows(self):
        self.lua.execute('''
            ns.Gamepad={IsActive=function() return true end}
            function gossipGreeting:GetStringHeight() return 15 end
            local updates=scrollBox.updates
            Open(); Advance(.05)
            assert(gossipGreeting.text==czech and gossipOption.text=='Uč mě.')
            local toggle=assert(FindUpvalue(coreFrame.scripts.OnEvent,'ToggleGossipTranslation'))
            toggle(); Advance(.05)
            assert(gossipGreeting.text==english and gossipOption.text=='Train me.')
            toggle(); Advance(.05)
            assert(gossipGreeting.text==czech and gossipOption.text=='Uč mě.')
            assert(scrollBox.updates==updates and gossipProvider[1].text==english)
        ''')

    def test_gamepad_keeps_native_layout_when_translation_needs_more_height(self):
        self.lua.execute('''
            ns.Gamepad={IsActive=function() return true end}
            function gossipGreeting:GetStringHeight()
                return self.text==czech and 40 or 15
            end
            local updates=scrollBox.updates
            Open(); Advance(.05)
            assert(gossipGreeting.text==english and gossipProvider[1].text==english)
            assert(scrollBox.updates==updates and gossipOption.top==originalTop)
            assert(gossipOption.text=='Uč mě.' and spoken==1)
        ''')

    def test_gamepad_waits_for_native_greeting_row_without_rebuilding_provider(self):
        self.lua.execute('''
            ns.Gamepad={IsActive=function() return true end}
            local enumerate=scrollBox.EnumerateFrames
            function scrollBox:EnumerateFrames() return ipairs({gossipOption}) end
            local updates=scrollBox.updates
            Open(); Advance(.05)
            assert(scrollBox.updates==updates and gossipProvider[1].text==english)
            scrollBox.EnumerateFrames=enumerate
            function gossipGreeting:GetStringHeight() return 15 end
            Advance(.05)
            assert(gossipGreeting.text==czech and gossipOption.text=='Uč mě.')
            assert(scrollBox.updates==updates and gossipProvider[1].text==english)
        ''')

    def test_provider_created_after_previous_retry_deadline_is_translated(self):
        self.lua.execute('''
            scrollBox.provider=nil; Open(); Advance(.2)
            scrollBox:SetDataProvider(gossipProvider,true)
            Advance(.11)
            assert(gossipGreeting.text==czech and gossipOption.text=='Uč mě.')
        ''')

    def test_native_overwrite_is_repaired_on_next_frame_not_after_retry_delay(self):
        self.lua.execute('''
            Open(); Advance(.05)
            local observers={}
            for _,frame in ipairs(frames) do
                if frame.scripts.OnUpdate then observers[#observers+1]=frame end
            end
            gossipProvider[1].text=english; scrollBox:SetDataProvider(gossipProvider,true)
            Advance(1/60)
            assert(gossipGreeting.text==czech and gossipOption.text=='Uč mě.' and spoken==1)
            local updates=scrollBox.updates
            Advance(.5)
            assert(scrollBox.updates==updates)
            Advance(1)
            -- The short-lived greeting repair ends; the separate quest-title
            -- observer remains to handle rows recycled by scrolling.
            local remaining=0
            for _,frame in ipairs(observers) do
                if frame.scripts.OnUpdate then remaining=remaining+1 end
            end
            assert(remaining==#observers-1)
        ''')

    def test_visible_english_is_repaired_even_when_provider_already_contains_czech(self):
        self.lua.execute('''
            Open(); Advance(.11)
            assert(gossipProvider[1].text==czech)
            gossipGreeting:SetText(english)
            Advance(.2)
            assert(gossipGreeting.text==czech and gossipProvider[1].text==czech)
        ''')

    def test_close_and_reopen_same_npc_cancels_old_retry_batch(self):
        self.lua.execute('''
            Open(); Advance(.01); Close(); Open()
            local active=ns.Gossip.refresh
            local toggle=assert(FindUpvalue(coreFrame.scripts.OnEvent,'ToggleGossipTranslation'))
            toggle()
            assert(ns.Gossip.refresh~=active and gossipGreeting.text==english)
            Advance(2)
            assert(gossipGreeting.text==english and #timers==0)
        ''')

    def test_hidden_window_or_changed_npc_cannot_receive_old_translation(self):
        self.lua.execute('''
            Open(); Advance(.01)
            frameShown=false; gossipGreeting:SetText('Hidden')
            Advance(.4); assert(gossipGreeting.text=='Hidden')
            frameShown=true; npcGUID='Creature-0-1-2-3-99-1'
            gossipGreeting:SetText('Another NPC')
            Advance(2); assert(gossipGreeting.text=='Another NPC')
        ''')

    def test_disabled_translation_and_unknown_text_are_preserved(self):
        self.lua.execute('''
            Open(); Advance(.01)
            WowfCZ_DB.enabled=false
            gossipProvider[1].text=english; scrollBox:SetDataProvider(gossipProvider,true)
            Advance(2); assert(gossipGreeting.text==english)
            WowfCZ_DB.enabled=true
            english='Untranslated new dialogue'
            gossipProvider[1].text=english; scrollBox:SetDataProvider(gossipProvider,true)
            Open(); Advance(2)
            assert(gossipGreeting.text==english)
        ''')
