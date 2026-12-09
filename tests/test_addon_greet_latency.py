"""Real timer ordering for greetings selected outside interaction range."""
import unittest
import test_addon_greet_clicks as fixture


@unittest.skipIf(fixture.LuaRuntime is None, "Requires lupa")
class GreetLatencyTests(unittest.TestCase):
    def setUp(self):
        setup=fixture.GreetClickTests(); setup.setUp(); self.lua=setup.lua
        self.lua.execute('''
            timers={}; times={}; dist=40; speed=7; modelLoads=0
            units.target=guard; units.mouseover=guard; guard.model=10
            WowfCZ_VoiceData['n123-greeting']={3,'','test/'}
            WowfCZ_GreetData.models={[10]={set=1,voices={1}}}
            function V.UnitDistance(unit) return dist end
            function GetUnitSpeed() return speed end
            C_Timer.After=function(delay,fn) timers[#timers+1]={due=clock+delay,fn=fn} end
            function Advance(seconds)
                local target=clock+seconds
                for i=1,1000 do
                    local nextTimer
                    for _,t in ipairs(timers) do
                        if not t.done and t.due<=target and (not nextTimer or t.due<nextTimer.due) then nextTimer=t end
                    end
                    if not nextTimer then clock=target; return end
                    clock=nextTimer.due; nextTimer.done=true; nextTimer.fn()
                end
                error('unbounded timers')
            end
            function CreateFrame()
                local f={}
                function f:SetSize() end
                function f:SetAlpha() end
                function f:ClearModel() end
                function f:SetUnit(unit) self.unit=unit; modelLoads=modelLoads+1 end
                function f:GetModelFileID()
                    local u=units[self.unit]
                    if u and (not u.readyAt or clock>=u.readyAt) then return u.model end
                end
                return f
            end
            V.Play=function(clip) played[#played+1]=clip; times[#times+1]=clock; return true end
        ''')

    def test_far_npc_greets_promptly_even_while_player_moves(self):
        self.lua.execute('''
            local clicked=clock; V.Clicked('target')
            Advance(.04); assert(#played==0)
            Advance(.02); assert(#played==1 and times[1]-clicked<.1)
            Advance(6); assert(#played==1)
        ''')

    def test_unknown_distance_has_short_bounded_wait_even_in_motion(self):
        self.lua.execute('''
            dist=nil; local clicked=clock; V.Clicked('target')
            Advance(.41); assert(#played==1 and times[1]-clicked<=.41)
            Advance(6); assert(#played==1)
        ''')

    def test_opening_nearby_dialogue_cancels_pending_greeting(self):
        self.lua.execute('''
            dist=3; V.Clicked('target'); Advance(.1)
            units.npc=guard; V.Greet('greet',nil,true)
            Advance(1); assert(#played==0)
        ''')

    def test_slow_quest_window_of_npc_without_dialogue_cancels_greeting(self):
        self.lua.execute('''
            WowfCZ_VoiceData['n123-greeting']=nil
            dist=3; V.Clicked('target'); Advance(.2)
            assert(#played==0, 'greeted before the quest window arrived')
            units.npc=guard; V.Greet('greet',nil,true)
            Advance(1); assert(#played==0)
        ''')

    def test_hover_prewarms_model_before_click(self):
        self.lua.execute('''
            guard.readyAt=clock+.1
            Fire('UPDATE_MOUSEOVER_UNIT'); assert(modelLoads==1)
            Advance(.2); local clicked=clock; V.Clicked('target'); Advance(.06)
            assert(#played==1 and times[1]-clicked<.1 and modelLoads==1)
        ''')

    def test_new_click_invalidates_model_retry_of_old_click(self):
        self.lua.execute('''
            guard.readyAt=clock+.4
            V.Clicked('target'); Advance(.21); V.Clicked('target')
            Advance(.6); assert(#played==1, 'old request also greeted for the new click')
        ''')

    def test_changing_target_cancels_delayed_greeting(self):
        self.lua.execute('''
            guard.readyAt=clock+.4
            V.Clicked('target'); Advance(.1)
            units.target={guid='Creature-0-0-0-0-123-2',sex=2,model=10}
            V.Clicked('target'); Advance(.8)
            assert(#played==1)
        ''')

    def test_models_of_recent_spawns_are_reused(self):
        self.lua.execute('''
            assert(V.GetNpcModelFileID('target')==10)
            units.target={guid='Creature-0-0-0-0-123-2',sex=2,model=10}
            assert(V.GetNpcModelFileID('target')==10)
            units.target=guard
            assert(V.GetNpcModelFileID('target')==10 and modelLoads==2)
        ''')
