"""Options sliders must not save programmatic value changes as user choices."""
import unittest
from pathlib import Path
from test_addon_quest_objectives import LuaRuntime


@unittest.skipIf(LuaRuntime is None,'Requires lupa')
class VolumeSliderTests(unittest.TestCase):
    def test_programmatic_zero_is_ignored_but_drag_wheel_and_legacy_input_work(self):
        lua = LuaRuntime()
        lua.execute('''
            optionControls={}; SLIDER_BACKDROP={}; changes={}
            function Widget()
                local methods={}
                function methods:SetScript(event,fn) self.scripts[event]=fn end
                function methods:SetValue(value)
                    self.value=value; self.scripts.OnValueChanged(self,value,false)
                end
                function methods:GetValue() return self.value or 0 end
                function methods:IsEnabled() return true end
                return setmetatable({scripts={}}, {__index=function(_,key)
                    if methods[key] then return methods[key] end
                    if key:match('^%u') then return function() end end
                end})
            end
            function CreateFrame() slider=Widget(); return slider end
            function OptionLabel() return Widget() end
        ''')
        source = (Path(__file__).resolve().parents[1] / 'WowfCZ/Core.lua').read_text(encoding='utf-8')
        start = source.index('local function OptionSlider(')
        end = source.index('-- Řada tlačítek.',start)
        lua.execute(source[start:end] + '''
            OptionSlider({},0,'Volume',nil,function() return .8 end,function(v) changes[#changes+1]=v end)
            optionControls[1]()
            slider:SetValue(0)
            assert(#changes==0)
            slider.scripts.OnValueChanged(slider,0,true)
            assert(#changes==1 and changes[1]==0)
            slider.scripts.OnMouseWheel(slider,1)
            assert(#changes==2 and changes[2]==.05)
            slider.scripts.OnValueChanged(slider,.5) -- old clients omit the flag
            assert(#changes==3 and changes[3]==.5)
        ''')
