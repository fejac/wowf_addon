"""Both quest renderers keep original and translation separate and opt-in."""
import unittest
import test_addon_capture as fixture


@unittest.skipIf(fixture.LuaRuntime is None, "Requires lupa")
class BilingualQuestTests(unittest.TestCase):
    def setUp(self):
        setup = fixture.AddonCaptureTests()
        setup.setUp()
        self.lua = setup.lua
        self.lua.execute('''
            function Widget()
                local f = {scripts={}, shown=true, width=320, height=480, level=1, scroll=0}
                function f:SetSize(w,h) self.width=w; self.height=h end
                function f:SetWidth(w) self.width=w end
                function f:SetHeight(h) self.height=h end
                function f:GetWidth() return self.width end
                function f:GetHeight() return self.height end
                function f:GetRight() return self.right or 400 end
                function f:GetEffectiveScale() return self.scale or 1 end
                function f:SetScale(n) self.scale=n end
                function f:GetFrameStrata() return self.strata or 'MEDIUM' end
                function f:SetFrameStrata(v) self.strata=v end
                function f:GetFrameLevel() return self.level end
                function f:SetFrameLevel(n) self.level=n end
                function f:SetPoint(...) self.point={...} end
                function f:ClearAllPoints() end
                function f:SetClampedToScreen() end
                function f:SetBackdrop(value) self.backdrop=value end
                function f:SetBackdropColor(...) self.backdropColor={...} end
                function f:SetBackdropBorderColor() end
                function f:SetText(text) self.text=text end
                function f:GetText() return self.text end
                function f:SetFont() end
                function f:GetFont() return 'test.ttf',14,'' end
                function f:SetTextColor() end
                function f:SetJustifyH() end
                function f:SetWordWrap() end
                function f:GetStringHeight() return math.max(16, #(self.text or '') / 3) end
                function f:CreateFontString() return Widget() end
                function f:CreateTexture() return Widget() end
                function f:SetColorTexture() end
                function f:SetTexture(value) self.texture=value end
                function f:SetTexCoord(...) self.texCoord={...} end
                function f:SetAlpha(value) self.alpha=value end
                function f:SetScript(k,fn) self.scripts[k]=fn end
                function f:HookScript(k,fn) self.scripts[k]=fn end
                function f:Hide() self.shown=false end
                function f:Show() self.shown=true end
                function f:IsShown() return self.shown end
                function f:IsVisible() return self.shown end
                function f:SetScrollChild(child) self.child=child end
                function f:EnableMouseWheel() end
                function f:SetVerticalScroll(n) self.scroll=n end
                function f:GetVerticalScroll() return self.scroll end
                function f:GetVerticalScrollRange() return math.max(0, (self.child and self.child.height or 0)-200) end
                return f
            end
            function CreateFrame(_,name,parent)
                local f=Widget(); f.parent=parent
                if name then _G[name]=f end
                return f
            end
            UIParent=Widget(); UIParent:SetSize(1400,900)
            QuestFrame=Widget()
            QuestFrameDetailPanel=Widget()
            QuestFrameProgressPanel=Widget(); QuestFrameProgressPanel:Hide()
            QuestFrameRewardPanel=Widget(); QuestFrameRewardPanel:Hide()
            QuestInfoTitleHeader=Widget(); QuestInfoDescriptionText=Widget(); QuestInfoObjectivesText=Widget()
            QuestProgressText=Widget(); QuestProgressTitleText=Widget(); QuestInfoRewardText=Widget()
            WowfCZ_DB.captureEnabled=false
            WowfCZ_QuestData[25]={Title='Český úkol', Description='Ahoj, $N.', Objective='Najdi knihu.',
                Progress='Ještě ne.', Reward='Děkuji!'}
            function Event(name)
                for _,f in ipairs(frames) do
                    if f.events[name] then f.scripts.OnEvent(f,name) end
                end
            end
            GameTooltip={IsOwned=function() return false end}
        ''')
        setup.load('BilingualQuests.lua')

    def test_default_keeps_existing_single_language_view(self):
        self.lua.execute('''
            Event('QUEST_DETAIL')
            assert(not ns.BilingualQuests.Enabled())
            assert(QuestInfoDescriptionText.text=='Ahoj, Thrall.')
            assert(next(ns.BilingualQuests.panels)==nil)
        ''')

    def test_forever_bilingual_panel_stays_outside_the_native_window(self):
        # Like Spoken_Places' map panel: on UIParent, only anchored to the window, so the
        # controller's navigation never sees it. Nothing is written to SmartNavigation.
        from pathlib import Path
        root = Path(__file__).resolve().parents[1] / 'WowfCZ'
        self.lua.execute('''
            function GetBuildInfo() return '1.60.1','','',16001 end
            Enum={InputDeviceInterfaceType={Gamepad=1}}
            C_InputInterfaceStyle={GetCurrentStyle=function() return 1 end}
            function SmartNavigation_MarkFrameIgnored() error('navigation written') end
            local create=CreateFrame
            function CreateFrame(kind,name,parent,template)
                local frame=create(kind,name,parent,template)
                frame.createdParent=parent
                function frame:SetParent(value) self.parent=value end
                return frame
            end
            QuestFrame.scale=1.25; QuestFrame.strata='HIGH'
        ''')
        for name in ('Gamepad.lua', 'BilingualQuests.lua'):
            self.lua.execute((root / name).read_text(encoding='utf-8'), 'WowfCZ', self.lua.globals().ns)
        self.lua.execute('''
            WowfCZ_DB.questBilingual=true; Event('QUEST_DETAIL')
            local panel=ns.BilingualQuests.panels[QuestFrame]
            assert(panel:IsShown() and panel.parent==UIParent and panel.createdParent==UIParent)
            assert(panel.scale==1.25 and panel.strata=='HIGH', 'looks like a child of the window')
            assert(panel.scroll.parent==panel and panel.content.parent==panel.scroll)
            assert(panel.title.text=='Český úkol')
            QuestFrame.scripts.OnHide(); assert(not panel:IsShown(), 'closes with the window')
        ''')

    def test_paper_covers_entire_panel_with_opaque_background(self):
        self.lua.execute('''
            WowfCZ_DB.questBilingual=true; Event('QUEST_DETAIL')
            local panel=ns.BilingualQuests.panels[QuestFrame]
            assert(panel.backdrop.bgFile=='Interface\\\\Buttons\\\\WHITE8X8')
            assert(panel.backdropColor[4]==1)
            assert(panel.backdrop.insets.left==4 and panel.backdrop.insets.bottom==4)
        ''')

    def test_npc_quest_keeps_english_and_shows_expanded_czech(self):
        self.lua.execute('''
            WowfCZ_DB.questBilingual=true; Event('QUEST_DETAIL')
            local panel=ns.BilingualQuests.panels[QuestFrame]
            assert(QuestInfoTitleHeader.text=='A Quest')
            assert(QuestInfoDescriptionText.text=='Description.')
            assert(panel.shown and panel.title.text=='Český úkol')
            assert(panel.rows[1].text.text=='Najdi knihu.')
            assert(panel.rows[2].text.text=='Ahoj, Thrall.')
            assert(panel.point[1]=='TOPLEFT', 'should open to right')
            QuestFrame.right=1300; Event('QUEST_DETAIL')
            assert(panel.point[1]=='TOPRIGHT', 'must move left near right edge')
        ''')

    def test_progress_and_completion_replace_description(self):
        self.lua.execute('''
            WowfCZ_DB.questBilingual=true
            QuestFrameDetailPanel:Hide(); QuestFrameProgressPanel:Show()
            Event('QUEST_PROGRESS')
            local panel=ns.BilingualQuests.panels[QuestFrame]
            assert(QuestProgressText.text=='Not yet.')
            assert(panel.rows[1].text.text=='Ještě ne.' and not panel.rows[2].used)
            QuestFrameProgressPanel:Hide(); QuestFrameRewardPanel:Show()
            Event('QUEST_COMPLETE')
            assert(QuestInfoRewardText.text=='Thank you!')
            assert(panel.rows[1].text.text=='Děkuji!' and not panel.rows[2].used)
        ''')

    def test_legacy_log_preserves_original_and_hides_untranslated_quest(self):
        self.lua.execute('''
            WowfCZ_DB.questBilingual=true; selectedID=25
            QuestLogFrame=Widget()
            QuestLogQuestTitle=Widget(); QuestLogQuestDescription=Widget(); QuestLogObjectivesText=Widget()
            function GetQuestLogSelection() return 1 end
            function GetQuestLogTitle() return 'English log quest',1,nil,false,nil,nil,nil,selectedID end
            function GetQuestLogQuestText() return 'Original log description.', 'Original objective.' end
            Event('QUEST_LOG_UPDATE')
            local panel=ns.BilingualQuests.panels[QuestLogFrame]
            assert(QuestLogQuestTitle.text=='English log quest')
            assert(QuestLogQuestDescription.text=='Original log description.')
            assert(panel.shown and panel.title.text=='Český úkol')
            WOWF_ToggleButtonLog.scripts.OnClick()
            assert(QuestLogQuestDescription.text=='Ahoj, Thrall.')
            assert(panel.label.text=='English · originál')
            assert(panel.rows[2].text.text=='Original log description.')
            selectedID=999; Event('QUEST_LOG_UPDATE'); assert(not panel.shown)
        ''')

    def test_disable_restores_normal_translation(self):
        self.lua.execute('''
            WowfCZ_DB.questBilingual=true; Event('QUEST_DETAIL')
            local panel=ns.BilingualQuests.panels[QuestFrame]
            WowfCZ_DB.questBilingual=false; Event('QUEST_DETAIL')
            assert(not panel.shown and QuestInfoDescriptionText.text=='Ahoj, Thrall.')
        ''')

    def test_hidden_map_ancestor_cannot_leave_or_reopen_an_overlay(self):
        self.lua.execute('''
            WowfCZ_DB.questBilingual=true
            QuestFrame.visible=true
            function QuestFrame:IsVisible() return self.visible end
            Event('QUEST_DETAIL')
            local panel=ns.BilingualQuests.panels[QuestFrame]
            assert(panel:IsShown())
            QuestFrame.visible=false
            assert(QuestFrame:IsShown(), 'ancestor is hidden, own shown flag remains set')
            panel.scripts.OnUpdate(panel)
            assert(not panel:IsShown())
            Event('QUEST_DETAIL')
            assert(not panel:IsShown(), 'background quest event must not reopen it')
            QuestFrame.visible=true; Event('QUEST_DETAIL')
            assert(panel:IsShown())
            WowfCZ_DB.questBilingual=false; panel.scripts.OnUpdate(panel)
            assert(not panel:IsShown())
        ''')

    def test_era_log_controls_share_one_toolbar_and_show_switch_destination(self):
        self.lua.execute('''
            WOW_PROJECT_CLASSIC=1; WOW_PROJECT_ID=1
            GetBuildInfo=function() return '1.15.8','','',11509 end
            QuestLogFrame=Widget(); QuestLogDetailScrollFrame=Widget()
            QuestLogQuestTitle=Widget(); QuestLogQuestDescription=Widget(); QuestLogObjectivesText=Widget()
            GetQuestLogSelection=function() return 1 end
            GetQuestLogTitle=function() return 'English quest',1,nil,false,nil,nil,nil,25 end
            GetQuestLogQuestText=function() return 'Description.','Objective.' end
            WowfCZVoice={Enabled=function() return true end,FirstClip=function() return '25-accept' end}
            Event('QUEST_LOG_UPDATE')
            local toggle,play=WOWF_ToggleButtonLog,WOWF_VoiceButtonLog
            assert(toggle.point[1]=='BOTTOMLEFT' and toggle.point[2]==QuestLogDetailScrollFrame)
            assert(play.point[1]=='LEFT' and play.point[2]==toggle and play.point[3]=='RIGHT')
            assert(toggle.width==44 and play.width==78 and toggle.text=='EN')
            toggle.scripts.OnClick(); assert(toggle.text=='CZ')
        ''')

    def test_modern_log_and_language_swap(self):
        self.lua.execute('''
            WowfCZ_DB.questBilingual=true; selectedID=25
            QuestMapFrame=Widget(); QuestMapFrame.DetailsFrame=Widget()
            C_QuestLog={GetSelectedQuest=function() return selectedID end,
                GetLogIndexForQuestID=function() return 1 end,
                GetTitleForQuestID=function() return 'English map quest' end}
            function GetQuestLogSelection() return 1 end
            function GetQuestLogTitle() return 'English map quest',1,nil,false,nil,nil,nil,selectedID end
            function GetQuestLogQuestText() return 'Original map description.', 'Original map objective.' end
            Event('QUEST_LOG_UPDATE')
            local p=ns.BilingualQuests.panels[QuestMapFrame]
            assert(p.shown and p.title.text=='Český úkol')
            assert(QuestInfoDescriptionText.text=='Original map description.')
            WOWF_ToggleButtonLog.scripts.OnClick()
            assert(QuestInfoDescriptionText.text=='Ahoj, Thrall.')
            assert(p.rows[2].text.text=='Original map description.')
            WOWF_ToggleButtonLog.scripts.OnClick()
            assert(QuestInfoDescriptionText.text=='Original map description.')
            selectedID=999; Event('QUEST_LOG_UPDATE'); assert(not p.shown)
        ''')

    def test_master_switch_hides_additional_panel(self):
        self.lua.execute('''
            WowfCZ_DB.questBilingual=true; Event('QUEST_DETAIL')
            local p=ns.BilingualQuests.panels[QuestFrame]
            WowfCZ_DB.enabled=false; Event('QUEST_DETAIL')
            assert(not p.shown)
        ''')

    def test_partial_translation_does_not_relabel_english_as_czech(self):
        self.lua.execute('''
            local text, available=ns.BilingualQuests.Text({Description='Překlad'},
                {objective='English objective'},'detail',false)
            assert(available and #text.sections==1 and text.sections[1].text=='Překlad')
            text=ns.BilingualQuests.Text({Description='Překlad'}, {},'detail',true)
            assert(#text.sections==0)
        ''')

    def test_repeated_updates_preserve_scroll_but_new_quest_resets_it(self):
        self.lua.execute('''
            WowfCZ_DB.questBilingual=true
            WowfCZ_QuestData[25].Description=string.rep('Text. ',1000)
            Event('QUEST_DETAIL'); local p=ns.BilingualQuests.panels[QuestFrame]
            p.scroll:SetVerticalScroll(120); Event('QUEST_DETAIL')
            assert(p.scroll.scroll==120)
            ns.BilingualQuests.Show(QuestFrame,WowfCZ_QuestData[25],{},'detail',26,false)
            assert(p.scroll.scroll==0)
        ''')
