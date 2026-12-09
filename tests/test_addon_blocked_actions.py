"""Blocked protected actions blamed on WowfCZ are recorded once with context; /wowf taint toggles the log."""
import unittest
from pathlib import Path

try:
    from lupa.lua51 import LuaRuntime
except ImportError:
    LuaRuntime = None

SOURCE = Path(__file__).resolve().parents[1] / 'WowfCZ/BlockedActions.lua'


@unittest.skipIf(LuaRuntime is None, "Requires lupa")
class BlockedActionsTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime()
        self.lua.execute('''
            WowfCZ_DB = {}; recorded = {}; printed = {}; cvars = {}
            ns = { slash = {}, IsEnabled = function() return true end,
                RecordError = function(where, err) recorded[#recorded + 1] = { where, err } end,
                Print = function(msg) printed[#printed + 1] = msg end }
            function InCombatLockdown() return true end
            C_AddOns = { IsAddOnLoaded = function(name) return name == 'Questie' end }
            SetCVar = function(k, v) cvars[k] = v end
            GetCVar = function(k) return cvars[k] end
            function CreateFrame()
                return { RegisterEvent = function() end, SetScript = function(self, _, fn) handler = fn end }
            end
        ''')
        self.lua.execute(SOURCE.read_text(encoding='utf-8'), 'WowfCZ', self.lua.globals().ns)

    def test_records_own_blocked_action_once_with_context(self):
        self.lua.execute('''
            handler(nil, 'ADDON_ACTION_BLOCKED', 'Questie', 'UseAction()')
            assert(#recorded == 0)
            handler(nil, 'ADDON_ACTION_BLOCKED', 'WowfCZ', 'UNKNOWN()')
            handler(nil, 'ADDON_ACTION_BLOCKED', 'WowfCZ', 'UNKNOWN()')
            assert(#recorded == 1 and recorded[1][1] == 'zablokovaná akce')
            local err = recorded[1][2]
            assert(err:find('UNKNOWN()', 1, true) and err:find('v boji: ano', 1, true))
            assert(err:find('přehledu úkolů: zapnutý', 1, true) and err:find('Questie', 1, true))
            handler(nil, 'ADDON_ACTION_FORBIDDEN', 'WowfCZ', 'UNKNOWN()')
            assert(#recorded == 2 and recorded[2][2]:find('zakázala'))
        ''')

    def test_taint_command_toggles_cvar(self):
        self.lua.execute('''
            ns.slash.taint('on'); assert(cvars.taintLog == '1' and printed[1]:find('taint.log', 1, true))
            ns.slash.taint(''); assert(printed[2]:find('zapnutý'))
            ns.slash.taint('off'); assert(cvars.taintLog == '0')
            ns.slash.taint(''); assert(printed[4]:find('vypnutý'))
        ''')

    def test_blocked_context_identifies_client_addon_and_input_mode(self):
        self.lua.execute('''
            function GetBuildInfo() return '1.60.1', '70707', '', 16001 end
            C_AddOns.GetAddOnMetadata=function(addon,key)
                assert(addon=='WowfCZ' and key=='Version'); return 'test-release'
            end
            ns.Gamepad={IsActive=function() return true end}
            handler(nil,'ADDON_ACTION_BLOCKED','WowfCZ','UseAction()')
            local err=recorded[1][2]
            assert(err:find('1.60.1 / 70707 / 16001',1,true))
            assert(err:find('addon: test-release',1,true))
            assert(err:find('gamepad: aktivní',1,true))
        ''')

    def test_blocked_action_saves_real_error_without_entering_chat(self):
        core = SOURCE.with_name('Core.lua').read_text(encoding='utf-8')
        start = core.index('local reportedErrors = {}')
        end = core.index('local function ErrorHandler', start)
        self.lua.execute('''
            function date() return '2026-11-09 15:00:37' end
            function GetBuildInfo() return '1.60.1', '70707', '', 16001 end
            chatCalls=0
            function print() chatCalls=chatCalls+1; error('blocked-action handler entered chat') end
        ''')
        self.lua.execute(core[start:end] + '\nns.RecordError = RecordError')
        self.lua.execute('''
            handler(nil, 'ADDON_ACTION_FORBIDDEN', 'WowfCZ', 'SetPreferredGamepadInteractTarget()')
            assert(#WowfCZ_DB.errors == 1)
            assert(chatCalls==0)
            assert(WowfCZ_DB.errors[1].err:find('SetPreferredGamepadInteractTarget()', 1, true))
            -- A silent record must not suppress a later ordinary error notice.
            notices=0; print=function() notices=notices+1 end
            ns.RecordError('zablokovaná akce', 'ordinary error')
            assert(notices==1)
        ''')

    def test_main_settings_calls_the_game_only_outside_combat(self):
        core = SOURCE.with_name('Core.lua').read_text(encoding='utf-8')
        start = core.index('local function OpenOptions()')
        end = core.index('ns.OpenOptions = OpenOptions', start) + len('ns.OpenOptions = OpenOptions')
        self.lua.execute('''
            fighting = true; opened = 0; notice = nil
            InCombatLockdown = function() return fighting end
            Print = function(msg) notice = msg end
            optionsCategory = { GetID = function() return 7 end }
            Settings = { OpenToCategory = function(id)
                assert(not fighting and id == 7)
                opened = opened + 1
            end }
        ''')
        self.lua.execute(core[start:end])
        self.lua.execute('''
            ns.OpenOptions()
            assert(opened == 0 and notice:find('po skončení boje', 1, true))
            fighting = false
            ns.OpenOptions()
            assert(opened == 1)
        ''')


if __name__ == '__main__':
    unittest.main()
