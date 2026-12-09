import unittest
import test_addon_voice_priority as fixture


@unittest.skipIf(fixture.LuaRuntime is None,'Requires lupa')
class AddonNpcBodyTests(unittest.TestCase):
    def setUp(self):
        setup = fixture.VoicePriorityTests()
        setup.setUp()
        self.lua = setup.lua
        self.lua.execute('''
            npcGUID='Creature-0-1-2-3-68-1'; modelFile=1000764; playerSex=2
            function UnitGUID() return npcGUID end
            function UnitExists() return true end
            function UnitIsPlayer() return false end
            function UnitSex(unit) return unit=='player' and playerSex or 2 end
            function strsplit(sep,s)
                local out={}; for part in s:gmatch('[^'..sep..']+') do out[#out+1]=part end
                return unpack(out)
            end
            function CreateFrame()
                return {SetSize=function() end,SetAlpha=function() end,ClearModel=function() end,
                    SetUnit=function() loads=(loads or 0)+1 end,
                    GetModelFileID=function() return modelFile end}
            end
            WowfCZ_VoiceBodies={npcs={[68]=true},models={[1000764]='human-female',[1011653]='human-male'}}
            for _,name in ipairs({'n68-gossip','s68-human-female-n68-gossip',
                'f-s68-human-female-n68-gossip','s68-human-female-1-accept',
                'n68-say1','s68-human-female-n68-say1'}) do
                WowfCZ_VoiceData[name]={1,'Guard','test/'}
            end
        ''')

    def test_model_selects_female_speaker_despite_male_unit_sex(self):
        self.lua.execute('''
            assert(V.DialogClip(68,'gossip')=='s68-human-female-n68-gossip')
            playerSex=3
            assert(V.DialogClip(68,'gossip')=='f-s68-human-female-n68-gossip')
            assert(loads==1) -- one load per actual instance, not every lookup
        ''')

    def test_next_male_spawn_with_same_id_uses_original_recording(self):
        self.lua.execute('''
            assert(V.DialogClip(68,'gossip')=='s68-human-female-n68-gossip')
            npcGUID='Creature-0-1-2-3-68-2'; modelFile=1011653
            assert(V.DialogClip(68,'gossip')=='n68-gossip')
            assert(loads==2)
        ''')

    def test_quest_and_world_speech_remain_correctly_classified(self):
        self.lua.execute('''
            assert(V.ClipForPart(1,'accept')=='s68-human-female-1-accept')
            local id,part,player=V.Parse('f-s68-human-female-1-accept')
            assert(id==1 and part=='accept' and player=='f')
            assert(V.IsQuestClip('s68-human-female-1-accept'))
            assert(V.IsNpcClip('s68-human-female-n68-gossip'))
            assert(V.SayClip(68,1,'target')=='s68-human-female-n68-say1')
            assert(V.Info('s68-human-female-n68-say1').part=='say')
        ''')

    def test_missing_variant_and_old_pack_use_existing_line(self):
        self.lua.execute('''
            WowfCZ_VoiceData['s68-human-female-n68-gossip']=nil
            assert(V.DialogClip(68,'gossip')=='n68-gossip')
            WowfCZ_VoiceBodies=nil
            assert(V.DialogClip(68,'gossip')=='n68-gossip')
        ''')

    def test_world_line_uses_exact_spawn_even_after_target_changes(self):
        self.lua.execute('''
            local femaleGUID=npcGUID
            assert(V.SayClip(68,1,'target',femaleGUID)=='s68-human-female-n68-say1')
            npcGUID='Creature-0-1-2-3-68-2'; modelFile=1011653
            assert(V.SayClip(68,1,'target',npcGUID)=='n68-say1')
            assert(V.SayClip(68,1,'target',femaleGUID)=='s68-human-female-n68-say1')
            assert(V.SayClip(68,1)==nil)
        ''')

    def test_world_line_does_not_use_default_voice_when_model_load_times_out(self):
        self.lua.execute('''
            modelFile=0
            V.Say(68,1,'Guard','target',nil,npcGUID,npcGUID)
            Advance(1)
            assert(not V.npcSpeech and #plays==0)
        ''')

    def test_loading_delays_dialog_and_closed_window_cancels_request(self):
        self.lua.execute('''
            modelFile=0
            V.OnNpcDialog(68,'gossip','Hello',false)
            assert(not V.npcSpeech)
            modelFile=1000764; Advance(.15)
            assert(V.npcSpeech.info.clip=='s68-human-female-n68-gossip')
            V.Stop(); npcGUID='Creature-0-1-2-3-68-2'; modelFile=0
            V.OnNpcDialog(68,'gossip','Hello',false)
            V.OnNpcDialogClosed(); modelFile=1000764; Advance(1)
            assert(not V.npcSpeech)
        ''')

    def test_female_dialog_stays_outside_player_and_history(self):
        self.lua.execute('''
            V.OnNpcDialog(68,'gossip','Hello',false)
            assert(V.npcSpeech.info.clip=='s68-human-female-n68-gossip')
            assert(not V.current and #V.queue==0 and #V.History()==0)
        ''')

    def test_auto_accept_during_model_load_keeps_quest_and_narrator(self):
        self.lua.execute('''
            WowfCZ_VoiceData['1-summary'][1]=30
            WowfCZ_VoiceData['1-accept'][1]=5
            V.QueueNarration('1-summary'); Advance(10)
            modelFile=0
            V.OnQuestEvent('QUEST_DETAIL',1)
            V.OnQuestClosed(); V.OnNpcDialogClosed(); V.OnQuestAccepted(1)
            npcGUID=nil; Advance(.7)
            -- vypravěč dočte, přijatý quest na něj počká ve frontě
            assert(V.current=='1-summary' and #plays==1 and V.queue[1]=='1-accept')
            Advance(31.2); assert(V.current=='1-accept' and #plays==2)
        ''')

    def test_accept_while_model_loads_does_not_later_play_body_variant(self):
        self.lua.execute('''
            modelFile=0
            V.OnQuestEvent('QUEST_DETAIL',1); V.OnQuestAccepted(1); Advance(0)
            modelFile=1000764; Advance(.2)
            assert(V.current=='1-accept' and #plays==1 and #V.queue==0)
        ''')
