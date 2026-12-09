"""Opening an NPC (greeting, farewell, dialogue text, quest window, the NPC's own line) never cuts the chronicle."""
import unittest
import test_addon_voice_priority as fixture


@unittest.skipIf(fixture.LuaRuntime is None, 'Requires lupa')
class ChronicleInterruptTests(unittest.TestCase):
    def setUp(self):
        setup = fixture.VoicePriorityTests()
        setup.setUp()
        self.lua = setup.lua
        self.lua.execute('''
            npcGuid = nil
            function UnitGUID(unit) if unit == 'npc' then return npcGuid end end
            function UnitExists(unit) return unit == 'npc' and npcGuid ~= nil end
            function strsplit(_, guid) return guid:match('(%w+)-(%d+)-(%d+)-(%d+)-(%d+)-(%d+)-(%w+)') end
            function OpenNpc(id) npcGuid = 'Creature-0-0-0-0-' .. id .. '-1' end
            function CloseNpc() npcGuid = nil end
            WowfCZ_VoiceData['c26-outro'] = { 1, 'Vypravěč', 'test/' }
            WowfCZ_VoiceData['n123-gossip'] = { 1, 'NPC', 'test/' }
            -- vypravěč čte: zvuk jeho nahrávky se nesmí zastavit
            function NarratorCut()
                for _, handle in ipairs(stops) do
                    if plays[handle] and plays[handle]:find('summary') then return true end
                end
                return false
            end
        ''')

    def test_automatic_dialogue_text_skips_instead_of_cutting_chronicle(self):
        self.lua.execute('''
            V.QueueNarration('1-summary'); Advance(10); assert(V.current == '1-summary')
            OpenNpc(123)
            -- GOSSIP_SHOW i QUEST_GREETING (NPC s questy) pouští text rozhovoru přes OnNpcDialog
            V.OnNpcDialog(123, 'greeting', 'Hello', true)
            assert(V.current == '1-summary' and not V.scene and not V.npcSpeech, 'rozhovor utnul kroniku')
            assert(not NarratorCut() and #plays == 1)
            V.OnNpcDialog(123, 'gossip', 'More', false)
            assert(V.current == '1-summary' and not V.scene and not V.npcSpeech)
            -- přeskočený text se nepočítá jako vyslechnutý: příště, bez vypravěče, NPC promluví
            assert(not V.DialogHeard('123:greeting') and not V.DialogHeard('123:gossip'))
            V.OnQuestEvent('QUEST_DETAIL', 2) -- okno questu dabing zařadí za kroniku
            assert(V.current == '1-summary' and V.QueuePos('2-accept') and not NarratorCut())
            V.OnQuestAccepted(2); V.OnQuestClosed(); V.OnNpcDialogClosed(); CloseNpc(); Advance(.5)
            assert(V.current == '1-summary' and not NarratorCut())
            Advance(.8); Advance(1.5); assert(V.current == '2-accept')
        ''')

    def test_explicit_dialogue_play_still_yields_and_chronicle_resumes(self):
        self.lua.execute('''
            V.QueueNarration('1-summary'); Advance(10)
            OpenNpc(123)
            WowfCZ_DB.voiceGossip = 'off' -- text se sám nepustí, jen tlačítkem
            V.OnNpcDialog(123, 'gossip', 'Hello', false)
            assert(V.current == '1-summary' and not V.npcSpeech)
            V.ToggleDialog() -- výslovné Přehrát: vypravěč ustoupí a pak pokračuje
            assert(V.npcSpeech and V.scene and V.scene.kind == 'talk' and V.queue[1] == '1-summary')
            assert(V.resumeFirst == '1-summary' and #V.queue == 1)
            Advance(1.3); Advance(2.5); assert(V.current == '1-summary' and not V.scene)
        ''')

    def test_greeting_and_farewell_in_gap_between_chronicle_parts_do_not_break_it(self):
        self.lua.execute('''
            V.QueueNarration('1-summary'); V.QueueNarration('c26-outro'); Advance(10)
            assert(V.current == '1-summary' and V.queue[1] == 'c26-outro')
            Advance(1.3); assert(not V.current and V.queue[1] == 'c26-outro') -- mezera mezi částmi
            assert(V.MainBusy() and V.ChronicleYields())
            -- pozdrav, rozhovor ani hláška okolo mezeru nevyužijí a vypravěče neodloží o deset sekund
            assert(not V.Play('g1-1-greet1') and not V.npcSpeech)
            OpenNpc(123); V.OnNpcDialog(123, 'gossip', 'Hello', false)
            assert(not V.npcSpeech and not V.scene and not V.DialogHeard('123:gossip'))
            assert(not V.Say(456, 1, 'Other NPC') and not V.npcSpeech)
            Advance(1.5); assert(V.current == 'c26-outro' and #V.queue == 0)
            Advance(1.3); assert(not V.current and not V.MainBusy()) -- po kronice zase zdraví
            assert(V.Play('g1-1-greet1') and V.npcSpeech)
        ''')

    def test_gap_does_not_hold_back_npc_after_chronicle_or_before_other_content(self):
        self.lua.execute('''
            V.QueueNarration('1-summary'); V.Enqueue('b5-page1'); Advance(10)
            assert(V.current == 'b5-page1') -- kniha má přednost před vypravěčem
            Advance(1.3); assert(not V.current and V.queue[1] == '1-summary')
            assert(not V.ChronicleYields()) -- po knize vypravěč ještě nečte, platí obvyklé čekání
            V.Stop(); V.Play('1-summary'); V.Enqueue('b5-page1'); Advance(1.3)
            assert(not V.current and V.queue[1] == 'b5-page1' and not V.ChronicleYields())
        ''')

    def test_explicit_dialogue_in_gap_keeps_chronicle_order_and_queue(self):
        self.lua.execute('''
            V.QueueNarration('1-summary'); V.QueueNarration('c26-outro'); Advance(10); Advance(1.3)
            assert(not V.current and V.queue[1] == 'c26-outro')
            OpenNpc(123); WowfCZ_DB.voiceGossip = 'off'
            V.OnNpcDialog(123, 'gossip', 'Hello', false)
            V.ToggleDialog() -- výslovné Přehrát v mezeře frontu nesmaže
            assert(V.npcSpeech and V.scene and V.queue[1] == 'c26-outro' and V.resumeFirst == 'c26-outro')
            Advance(1.5); assert(not V.current) -- mezera skončila, NPC mluví
            Advance(2.6); assert(V.current == 'c26-outro' and not V.scene)
        ''')

    def test_line_from_npc_with_open_window_does_not_start_scene_over_chronicle(self):
        self.lua.execute('''
            V.QueueNarration('1-summary'); Advance(10)
            OpenNpc(123) -- NPC s questem v deníku při otevření okna promluví
            assert(not V.Say(123, 1, 'NPC', 'npc', nil, npcGuid, npcGuid, 'quest'))
            assert(V.current == '1-summary' and not V.scene and not V.npcSpeech and not NarratorCut())
            -- jiné NPC se scénkou k příběhu (eskorta) vypravěče dál přeruší, jak popisuje README
            assert(V.Say(456, 1, 'Other NPC', nil, nil, nil, 'Creature-0-0-0-0-456-1', 'quest'))
            assert(V.scene and not V.current and V.queue[1] == '1-summary')
        ''')

    def test_line_from_open_npc_still_starts_scene_over_quest_reading(self):
        self.lua.execute('''
            V.Play('1-accept'); OpenNpc(123)
            assert(V.Say(123, 1, 'NPC', 'npc', nil, npcGuid, npcGuid, 'quest'))
            assert(V.scene and not V.current and V.queue[1] == '1-accept')
        ''')


if __name__ == '__main__':
    unittest.main()
