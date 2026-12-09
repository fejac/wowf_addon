"""#208: quest s více zadavateli - nahrávka "p<NPC ID>" hraje jen při rozhovoru s tímto NPC."""
import unittest
import test_addon_voice_priority as fixture


@unittest.skipIf(fixture.LuaRuntime is None, 'Requires lupa')
class AddonQuestOtherSpeakerTests(unittest.TestCase):
    def setUp(self):
        setup = fixture.VoicePriorityTests()
        setup.setUp()
        self.lua = setup.lua
        self.lua.execute('''
            npcGUID = 'Creature-0-1-2-3-5516-1'; playerSex = 2
            function UnitGUID(unit) return unit == 'npc' and npcGUID or nil end
            function UnitExists() return true end
            function UnitIsPlayer() return false end
            function UnitSex(unit) return unit == 'player' and playerSex or 2 end
            function strsplit(sep, s)
                local out = {}; for part in s:gmatch('[^' .. sep .. ']+') do out[#out + 1] = part end
                return unpack(out)
            end
            for _, name in ipairs({'m-8151-accept', 'f-8151-accept', 'm-p5516-8151-accept', 'f-p5516-8151-accept',
                'p3039-8151-complete', 'n5516-say1'}) do
                WowfCZ_VoiceData[name] = {1, 'Ulfir Ironbeard', 'test/'}
            end
        ''')

    def test_other_speaker_recording_only_for_that_npc(self):
        self.lua.execute('''
            assert(V.ClipForPart(8151, 'accept') == 'm-p5516-8151-accept')
            playerSex = 3
            assert(V.ClipForPart(8151, 'accept') == 'f-p5516-8151-accept')
            npcGUID = 'Creature-0-1-2-3-3038-1' -- hlavní mluvčí (Kary)
            assert(V.ClipForPart(8151, 'accept') == 'f-8151-accept')
            npcGUID = nil -- deník / přehrávač bez NPC
            assert(V.ClipForPart(8151, 'accept') == 'f-8151-accept')
            npcGUID = 'Creature-0-1-2-3-5516-1'
            assert(V.ClipForPart(8151, 'accept', true) == 'f-8151-accept') -- jen originál
        ''')

    def test_variant_without_player_prefix_and_parsing(self):
        self.lua.execute('''
            npcGUID = 'Creature-0-1-2-3-3039-1'
            assert(V.ClipForPart(8151, 'complete') == 'p3039-8151-complete')
            local id, part, player = V.Parse('m-p5516-8151-accept')
            assert(id == 8151 and part == 'accept' and player == 'm')
            assert(V.BaseClip('m-p5516-8151-accept') == '8151-accept')
            assert(V.IsQuestClip('p3039-8151-complete'))
            assert(not WowfCZ_VoiceBodies) -- hlášky Ulfira ve světě se nemění
            assert(V.SayClip(5516, 1, 'target') == 'n5516-say1')
        ''')
