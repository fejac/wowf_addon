"""Real playback with interchangeable views; previews never play sound."""
import unittest
from pathlib import Path
import test_addon_voice_priority as fixture


@unittest.skipIf(fixture.LuaRuntime is None,'Requires lupa')
class PlayerStyleTests(unittest.TestCase):
    def setUp(self):
        setup=fixture.VoicePriorityTests(); setup.setUp(); self.lua=setup.lua
        self.lua.execute('''
            ns={FontPath=function() return 'font.ttf' end,TrySetFont=function() return true end}
            BackdropTemplateMixin={}; widgets={}
            function Widget()
                local methods={}
                local f={scripts={},width=400,height=100,alpha=1,shown=false,enabled=true,value=0}
                function methods:SetScript(key,fn) self.scripts[key]=fn end
                function methods:HookScript(key,fn) self.scripts[key]=fn end
                function methods:SetSize(w,h) self.width=w; self.height=h end
                function methods:SetWidth(w) self.width=w end
                function methods:SetHeight(h) self.height=h end
                function methods:GetWidth() return self.width end
                function methods:GetHeight() return self.height end
                function methods:GetSize() return self.width,self.height end
                function methods:Show() self.shown=true end
                function methods:Hide() self.shown=false end
                function methods:IsShown() return self.shown end
                function methods:SetShown(v) self.shown=v end
                function methods:SetEnabled(v) self.enabled=v end
                function methods:Enable() self.enabled=true end
                function methods:Disable() self.enabled=false end
                function methods:IsEnabled() return self.enabled end
                function methods:SetAlpha(v) self.alpha=v end
                function methods:GetAlpha() return self.alpha end
                function methods:SetText(text) self.textValue=text end
                function methods:GetText() return self.textValue end
                function methods:SetFont(path,size,flags) self.fontPath=path; self.fontSize=size; self.fontFlags=flags end
                function methods:GetFont() return self.fontPath or 'font.ttf',self.fontSize or 14,self.fontFlags or '' end
                function methods:GetStringWidth() return #(self.textValue or '')*7 end
                function methods:GetStringHeight() return 40 end
                function methods:CreateFontString() return Widget() end
                function methods:CreateTexture() return Widget() end
                function methods:CreateMaskTexture() return Widget() end
                function methods:AddMaskTexture(mask) self.mask=mask end
                function methods:RemoveMaskTexture() self.mask=nil end
                function methods:SetBackdrop(value) self.backdrop=value end
                function methods:SetParent(value) self.parent=value end
                function methods:SetJustifyH(value) self.justify=value end
                function methods:GetFontString() self.font=self.font or Widget(); return self.font end
                function methods:SetValue(value)
                    local changed=self.value~=value; self.value=value
                    if changed and self.scripts.OnValueChanged then self.scripts.OnValueChanged(self,value) end
                end
                function methods:GetValue() return self.value end
                function methods:GetVerticalScrollRange() return 120 end
                function methods:SetVerticalScroll(value) self.scrollValue=value end
                function methods:GetVerticalScroll() return self.scrollValue or 0 end
                function methods:GetPoint() return 'BOTTOM',UIParent,'BOTTOM',0,100 end
                function methods:GetEffectiveScale() return 1 end
                function methods:GetLeft() return 100 end
                function methods:GetTop() return 500 end
                function methods:SetScale(value) self.scale=value end
                function methods:GetScale() return self.scale or 1 end
                function methods:GetFrameLevel() return 1 end
                function methods:SetTexture(value) self.texture=value end
                function methods:SetTextColor(...) self.color={...} end
                function methods:SetShadowColor(...) self.shadowColor={...} end
                function methods:SetShadowOffset(...) self.shadowOffset={...} end
                function methods:SetPoint(...) self.point={...} end
                function methods:SetFrameStrata(value) self.strata=value end
                function methods:IsMouseOver() return self.hovered or false end
                setmetatable(f,{__index=function(_,key)
                    if methods[key] then return methods[key] end
                    if key:match('^Set') or key:match('^Clear') or key:match('^Register') or key:match('^Enable')
                        or key:match('^Stop') or key:match('^Start') or key:match('Highlight$') then return function() end end
                end})
                widgets[#widgets+1]=f; return f
            end
            function CreateFrame(_,name)
                local f=Widget(); if name then _G[name]=f end; return f
            end
            UIParent=Widget(); UIParent:SetSize(1920,1080)
            function SetPortraitTexture() end
            GameTooltip=Widget()
        ''')
        root=Path(__file__).resolve().parents[1]/'WowfCZ'
        for name in ('VoicePlayer.lua','WordCaption.lua','DialoguePlayer.lua'):
            self.lua.execute((root/name).read_text(encoding='utf-8'),'WowfCZ',self.lua.globals().ns)

    def test_default_is_classic_and_unknown_setting_falls_back(self):
        self.lua.execute('''
            assert(V.PlayerStyle()=='classic')
            WowfCZ_DB.voicePlayerStyle='obsolete'; assert(V.PlayerStyle()=='classic')
            assert(not V.SetPlayerStyle('bad'))
        ''')

    def test_animated_portrait_never_overlays_static_head_and_restores_narrator(self):
        self.lua.execute('''
            UnitExists=function(unit) return unit=='npc' end
            V.SetPlayerStyle('dialogue'); V.Play('1-accept')
            V.now.npc=123; V.DialoguePlayer.ReloadCaptions()
            local f=WowfCZ_DialoguePlayer
            assert(f.model:IsShown() and not f.portrait:IsShown())
            V.now.npc=nil; V.DialoguePlayer.ReloadCaptions()
            assert(not f.model:IsShown() and f.portrait:IsShown())
            assert(f.portrait.texture:find('narrator',1,true))
            V.now.npc=123; V.DialoguePlayer.ReloadCaptions()
            assert(f.model:IsShown() and not f.portrait:IsShown())
        ''')

    def test_dialogue_and_subtitles_preserve_current_audio_and_queue(self):
        self.lua.execute('''
            V.SetPlayerStyle('dialogue'); V.Play('1-accept'); V.Enqueue('2-accept',true)
            local count=#plays; local started=V.started
            assert(WowfCZ_DialoguePlayer:IsShown() and WowfCZ_DialoguePlayer.portraitBox:IsShown())
            V.SetPlayerStyle('subtitles')
            assert(WowfCZ_DialoguePlayer.portraitBox:IsShown() and WowfCZ_DialoguePlayer.portraitRing:IsShown())
            assert(#plays==count and V.current=='1-accept' and V.started==started and V.queue[1]=='2-accept')
            assert(not (WowfCZ_VoicePlayer and WowfCZ_VoicePlayer:IsShown()))
        ''')

    def test_preview_does_not_change_settings_audio_or_queue(self):
        self.lua.execute('''
            V.queue={'1-accept'}; local count=#plays
            V.PreviewPlayerStyle('dialogue')
            assert(V.PlayerStyle()=='classic' and #plays==count and V.queue[1]=='1-accept')
            assert(WowfCZ_DialoguePlayer:IsShown() and not WowfCZ_DialoguePlayer.pause:IsEnabled())
            assert(not WowfCZ_DialoguePlayer.lock:IsEnabled())
        ''')

    def test_controls_use_existing_pause_resume_skip_and_volume(self):
        self.lua.execute('''
            V.SetPlayerStyle('dialogue'); V.Play('1-accept'); V.Enqueue('2-accept',true)
            local f=WowfCZ_DialoguePlayer
            f.pause.scripts.OnClick(); assert(V.paused and not V.current)
            f.pause.scripts.OnClick(); assert(not V.paused and V.current=='1-accept')
            f.next.scripts.OnClick(); assert(V.current=='2-accept')
            f.stop.scripts.OnClick(); assert(not V.current and #V.queue==0)
        ''')

    def test_report_button_passes_recording_in_every_player_style(self):
        self.lua.execute('''
            local reports={}
            ns.BugReport={Open=function(clip) reports[#reports+1]=clip end}
            V.Play('1-accept')
            local classic=WowfCZ_VoicePlayer
            classic.report.scripts.OnClick()
            classic.minimize.scripts.OnClick()
            assert(classic.report:IsShown() and classic.expand:IsShown())
            classic.report.scripts.OnClick()
            V.SetPlayerStyle('dialogue')
            local alt=WowfCZ_DialoguePlayer
            assert(alt.report:IsShown()); alt.report.scripts.OnClick()
            V.SetPlayerStyle('subtitles')
            assert(not alt.report:IsShown())
            alt.hovered=true; alt.scripts.OnUpdate(alt,.1)
            assert(alt.report:IsShown()); alt.report.scripts.OnClick()
            V.PreviewPlayerStyle('dialogue')
            assert(not alt.report:IsShown()); alt.report.scripts.OnClick()
            assert(#reports==4)
            for _,clip in ipairs(reports) do assert(clip=='1-accept') end
        ''')

    def test_programmatic_volume_updates_cannot_mute_shared_dialog_channel(self):
        self.lua.execute('''
            writes={}
            GameTooltip.IsOwned=function() return false end
            V.SetChannelVolume=function(cvar,value) writes[#writes+1]=value end
            V.ChannelVolume=function() return .8 end
            V.SetPlayerStyle('dialogue'); V.Play('1-accept')
            local alternate=WowfCZ_DialoguePlayer.volume
            alternate.scripts.OnValueChanged(alternate,0,false)
            assert(#writes==0)
            alternate.scripts.OnValueChanged(alternate,.6,true)
            assert(#writes==1 and writes[1]==.6)
            V.SetPlayerStyle('classic'); V.ShowPlayer()
            local classic=WowfCZ_VoicePlayer.volume
            classic.scripts.OnValueChanged(classic,0,false)
            assert(#writes==1)
            classic.scripts.OnValueChanged(classic,0,true)
            assert(#writes==2 and writes[2]==0) -- deliberate mute is still supported
            -- Native SetValue reports false; wheel is an explicit user action.
            function classic:SetValue(value)
                self.value=value; self.scripts.OnValueChanged(self,value,false)
            end
            classic.value=.5; classic.scripts.OnMouseWheel(classic,1)
            assert(#writes==3 and math.abs(writes[3]-.55)<.0001)
        ''')

    def test_closing_hides_until_next_recording(self):
        self.lua.execute('''
            V.SetPlayerStyle('dialogue'); V.Play('1-accept')
            local f=WowfCZ_DialoguePlayer
            f.close.scripts.OnClick(); assert(not f:IsShown())
            V.Enqueue('2-accept',true); assert(not f:IsShown())
            V.Next(); assert(f:IsShown())
        ''')

    def test_open_queue_list_does_not_keep_finished_subtitles_forever(self):
        # #213: v titulcích je Skrýt přehrávač jen v seznamu fronty; otevřený seznam nesmí samozavírání vypnout
        self.lua.execute('''
            V.SetPlayerStyle('subtitles'); V.Play('1-accept')
            local f=WowfCZ_DialoguePlayer
            assert(f:IsShown())
            f.list:Show()
            V.Stop()
            clock=clock+1; f.scripts.OnUpdate(f,1)
            clock=clock+7; f.scripts.OnUpdate(f,1)
            assert(not f:IsShown() and not f.list:IsShown(), 'hides with the list after six quiet seconds')
            V.Play('2-accept'); assert(f:IsShown() and not f.list:IsShown())
            f.list:Show(); f.list.hovered=true; V.Stop()
            clock=clock+1; f.scripts.OnUpdate(f,1)
            clock=clock+7; f.scripts.OnUpdate(f,1)
            assert(f:IsShown(), 'stays while the mouse is over the queue list')
        ''')

    def test_finished_classic_quest_hides_with_empty_list_after_mouse_leaves(self):
        self.lua.execute('''
            assert(V.PlayQuestNow(1))
            local f=WowfCZ_VoicePlayer
            f.listBtn.scripts.OnClick()
            Advance(2)
            assert(not V.IsPlaying() and f.listEmpty:IsShown())
            f.hovered=true
            Advance(7); f.scripts.OnUpdate(f,1)
            assert(f:IsShown())
            f.hovered=false
            Advance(5); f.scripts.OnUpdate(f,1)
            assert(f:IsShown())
            Advance(2); f.scripts.OnUpdate(f,1)
            assert(not f:IsShown(), 'an open empty list must not pin the player')
        ''')

    def test_classic_preview_does_not_pin_next_quest_but_manual_open_does(self):
        self.lua.execute('''
            V.PreviewPlayerStyle('classic'); V.ClosePlayerPreview()
            local f=WowfCZ_VoicePlayer
            assert(V.PlayQuestNow(1) and f:IsShown())
            Advance(9); f.scripts.OnUpdate(f,1)
            assert(not f:IsShown(), 'preview pin expired with the preview')
            V.TogglePlayer()
            assert(V.PlayQuestNow(2))
            Advance(9); f.scripts.OnUpdate(f,1)
            assert(f:IsShown(), 'manually opened player stays pinned')
        ''')

    def test_style_positions_are_independent_and_reset_only_selected_style(self):
        self.lua.execute('''
            WowfCZ_DB.voicePlayerPos={'CENTER','CENTER',10,20}
            V.SetPlayerStyle('dialogue'); V.ShowPlayer()
            WowfCZ_DialoguePlayer.scripts.OnDragStop(WowfCZ_DialoguePlayer)
            V.SetPlayerStyle('subtitles'); V.ShowPlayer()
            WowfCZ_DialoguePlayer.scripts.OnDragStop(WowfCZ_DialoguePlayer)
            V.ResetPlayerPosition()
            assert(not WowfCZ_DB.voicePlayerAltPos.subtitles and WowfCZ_DB.voicePlayerAltPos.dialogue)
            assert(WowfCZ_DB.voicePlayerPos[3]==10)
        ''')

    def test_switch_back_to_classic_does_not_restart_sound(self):
        self.lua.execute('''
            V.SetPlayerStyle('dialogue'); V.Play('1-accept'); local count=#plays
            V.SetPlayerStyle('classic')
            assert(WowfCZ_VoicePlayer:IsShown() and not WowfCZ_DialoguePlayer:IsShown())
            assert(#plays==count and V.current=='1-accept')
        ''')

    def test_timed_words_follow_audio_and_do_not_highlight_silence(self):
        self.lua.execute('''
            WowfCZ_WordTimings={['1-accept']={{'První',0,.2},{'druhé',.6,1}}}
            V.SetPlayerStyle('dialogue'); V.Play('1-accept')
            local f=WowfCZ_DialoguePlayer
            f.scripts.OnUpdate(f,.1)
            assert(f.timed and f.wordCaption.active==1 and not f.text:IsShown())
            Advance(.4); f.scripts.OnUpdate(f,.1); assert(f.wordCaption.active==nil)
            Advance(.3); f.scripts.OnUpdate(f,.1); assert(f.wordCaption.active==2)
            assert(f.wordCaption.pool[2].textValue=='druhé')
            assert(f.wordCaption.pool[1].fontFlags=='' and f.wordCaption.pool[2].fontFlags=='')
            assert(f.wordCaption.emphasis:IsShown() and f.wordCaption.emphasis.textValue=='druhé')
            V.Pause(); assert(f.wordCaption.active==nil)
            V.Resume(); f.scripts.OnUpdate(f,.1); assert(f.wordCaption.active==1)
        ''')

    def test_untimed_audio_never_pretends_to_highlight_current_word(self):
        self.lua.execute('''
            V.SetPlayerStyle('dialogue'); V.Play('1-accept')
            local f=WowfCZ_DialoguePlayer
            assert(not f.timed and f.text:IsShown())
        ''')

    def test_frameless_subtitles_have_centered_timed_words_and_restore_dialogue(self):
        self.lua.execute('''
            WowfCZ_WordTimings={['1-accept']={{'První',0,.3},{'druhé',.5,.9}}}
            V.SetPlayerStyle('subtitles'); V.Play('1-accept')
            local f=WowfCZ_DialoguePlayer; local count=#plays; local started=V.started
            assert(not f.backdrop and not f.skin:IsShown() and not f.stripe:IsShown())
            assert(f.portraitRing:IsShown() and f.portrait.mask==f.portraitMask and not f.model:IsShown())
            assert(f.text.justify=='CENTER' and f.caption:IsShown()==false)
            assert(f.replay.parent==f.list and f.next.parent==f and f.close.parent==f.list)
            f.scripts.OnUpdate(f,.1)
            assert(f.wordCaption.active==1 and f.wordCaption.pool[1].point[2]>200)
            assert(f.wordCaption.pool[1].shadowColor[4]>0 and f.wordCaption.emphasis:IsShown())
            assert(not f.wordCaption.highlight:IsShown() and f.wordCaption.pool[1].color[1]<.8)
            assert(f.subtitleShade.texture:find('subtitle-panel-v2',1,true))
            f.listToggle.scripts.OnClick(); assert(f.list:IsShown())
            f.pause.scripts.OnClick(); assert(V.paused and f.pause.icon:IsShown())
            f.pause.scripts.OnClick(); assert(V.IsPlaying() and not f.pause.icon:IsShown())
            local resumed=#plays
            V.SetPlayerStyle('dialogue')
            assert(f.portrait.mask==nil and not f.portraitRing:IsShown())
            assert(f.title.fontSize==13 and f.text.justify=='LEFT')
            assert(#plays==resumed and V.current=='1-accept')
        ''')

    def test_centered_word_lines_are_independent_on_each_page(self):
        self.lua.execute('''
            local c=ns.WordCaption.New(UIParent,'font.ttf',18)
            local words={{'one',0,.4},{'two',.5,.9},{'three',1,1.4},{'four',1.5,1.9},{'five',2,2.4}}
            assert(c:Set(words,70,2,{1,1,1},{1,.8,.4},{center=true,shadow=true}))
            assert(#c.pages>1 and c.pages[1][1].x>0 and c.pages[2][1].x>0)
            local first=c.pages[1][1].x
            c:Update(2.1); assert(c.active==5 and c.emphasis:IsShown())
            c:Update(.1); assert(c.active==1 and c.pages[1][1].x==first)
            c:Update(.45); assert(c.active==1 and c.emphasis:IsShown())
        ''')

    def test_short_word_gaps_keep_marker_but_sentence_pause_and_end_clear_it(self):
        self.lua.execute('''
            local c=ns.WordCaption.New(UIParent,'font.ttf',18)
            assert(c:Set({{'one',0,.4},{'two',.48,.8},{'three',1.4,1.8}},
                500,2,{1,1,1},{1,.8,.4}))
            c:Update(.44); assert(c.active==1 and c.highlight:IsShown())
            c:Update(.48); assert(c.active==2)
            c:Update(.9); assert(c.active==nil and not c.highlight:IsShown())
            c:Update(1.6); assert(c.active==3)
            c:Update(1.81); assert(c.active==nil)
            c:Update(.44,true); assert(c.active==nil)
            c:Update(-.1); assert(c.active==nil)
        ''')

    def test_subtitle_queue_count_is_on_hover_button_without_permanent_text(self):
        self.lua.execute('''            V.SetPlayerStyle('subtitles'); V.Play('1-accept')
            local f=WowfCZ_DialoguePlayer
            V.Enqueue('2-accept',true); V.Enqueue('3-accept',true)
            f.scripts.OnUpdate(f,.1)
            assert(not f.queueHint:IsShown() and f.queueHint.textValue=='')
            assert(not f.listToggle:IsShown() and f.queueBadge.textValue=='2')
            f.hovered=true; f.scripts.OnUpdate(f,.1)
            assert(f.listToggle:IsShown() and f.queueBadge:IsShown())
            V.Next(); assert(f.queueBadge.textValue=='1')
            V.Next(); assert(f.queueBadge.textValue=='0')
            V.SetPlayerStyle('dialogue'); assert(not f.queueBadge:IsShown())
        ''')

    def test_queue_list_has_no_history_and_row_clicks_jump_and_remove(self):
        self.lua.execute('''            V.SetPlayerStyle('subtitles'); V.Play('1-accept')
            local f=WowfCZ_DialoguePlayer
            assert(f.listEmpty:IsShown() and not f.rows[1]:IsShown())
            V.Enqueue('2-accept',true); V.Enqueue('3-accept',true)
            assert(f.rows[1].entry.clip=='2-accept' and f.rows[2].entry.clip=='3-accept')
            assert(not f.rows[3]:IsShown())
            f.rows[1].scripts.OnClick(f.rows[1],'RightButton')
            assert(V.current=='1-accept' and #V.queue==1 and f.rows[1].entry.clip=='3-accept')
            f.rows[1].scripts.OnClick(f.rows[1],'LeftButton')
            assert(V.current=='3-accept' and #V.queue==0 and f.listEmpty:IsShown())
        ''')

    def test_queue_pagination_exposes_all_waiting_items(self):
        self.lua.execute('''            V.SetPlayerStyle('subtitles'); V.Play('1-accept')
            for id=10,20 do
                local clip=id..'-accept'; WowfCZ_VoiceData[clip]={1,'NPC','test/'}; V.Enqueue(clip,true)
            end
            local f=WowfCZ_DialoguePlayer
            assert(f.queueBadge.textValue=='11' and f.nextPage:IsShown())
            f.nextPage.scripts.OnClick()
            assert(f.rows[1].entry.clip=='18-accept' and f.rows[3].entry.clip=='20-accept')
            f.rows[1].scripts.OnClick(f.rows[1],'LeftButton')
            assert(V.current=='18-accept' and table.concat(V.queue,',')=='19-accept,20-accept')
        ''')

    def test_classic_queue_is_only_waiting_items_and_wheel_reaches_the_rest(self):
        self.lua.execute('''
            V.Play('1-accept'); local f=WowfCZ_VoicePlayer
            f.listBtn.scripts.OnClick()
            assert(f.listEmpty:IsShown() and not f.listRows[1]:IsShown())
            for id=10,22 do
                local clip=id..'-accept'; WowfCZ_VoiceData[clip]={1,'NPC','test/'}; V.Enqueue(clip,true)
            end
            assert(f.listRows[1].clip=='10-accept' and f.listRange:IsShown())
            f.listBox.scripts.OnMouseWheel(f.listBox,-2)
            assert(f.listRows[1].clip=='12-accept')
            f.listRows[1].scripts.OnClick(f.listRows[1],'LeftButton')
            assert(V.current=='12-accept' and #V.queue==10)
            assert(f.listRows[1].clip=='13-accept')
        ''')

    def test_subtitle_controls_only_show_on_hover_and_other_styles_restore_them(self):
        self.lua.execute('''
            V.SetPlayerStyle('subtitles'); V.Play('1-accept')
            local f=WowfCZ_DialoguePlayer
            assert(f.subtitleShade:IsShown() and f.subtitleRule:IsShown())
            assert(f.who.point[1]=='TOPLEFT' and f.title.point[3]=='BOTTOMLEFT')
            assert(not f.stop:IsShown() and not f.pause:IsShown() and not f.next:IsShown() and not f.listToggle:IsShown())
            assert(not f.resize:IsShown() and not f.time:IsShown())
            f.hovered=true; f.scripts.OnUpdate(f,.1)
            assert(f.stop:IsShown() and f.pause:IsShown() and f.next:IsShown() and f.listToggle:IsShown())
            assert(f.resize:IsShown() and f.time:IsShown())
            V.Enqueue('2-accept',true); f.next.scripts.OnClick()
            assert(V.current=='2-accept' and #V.queue==0)
            f.listToggle.scripts.OnClick(); f.hovered=false; f.list.hovered=true
            f.scripts.OnUpdate(f,.1); assert(f.pause:IsShown())
            f.list.hovered=false; f.scripts.OnUpdate(f,.1)
            assert(not f.pause:IsShown() and not f.listToggle:IsShown() and not f.resize:IsShown())
            V.SetPlayerStyle('dialogue')
            assert(f.stop:IsShown() and f.pause:IsShown() and f.next:IsShown() and f.listToggle:IsShown())
            assert(not f.subtitleShade:IsShown() and not f.subtitleRule:IsShown())
        ''')

    def test_classic_words_follow_audio_pause_and_preference(self):
        self.lua.execute('''
            WowfCZ_DB.voiceSubtitles=true
            WowfCZ_WordTimings={['1-accept']={{'První',0,.2},{'druhé',.6,1}}}
            V.Play('1-accept')
            local f=WowfCZ_VoicePlayer
            f.scripts.OnUpdate(f,.1)
            assert(f.subsBox:IsShown() and not f.subsText:IsShown())
            assert(f.wordCaption.active==1 and f.wordCaption.emphasis.textValue=='První')
            Advance(.4); f.scripts.OnUpdate(f,.1); assert(not f.wordCaption.emphasis:IsShown())
            Advance(.3); f.scripts.OnUpdate(f,.1); assert(f.wordCaption.active==2)
            V.Pause(); assert(not f.wordCaption.emphasis:IsShown())
            V.Resume(); f.scripts.OnUpdate(f,.1); assert(f.wordCaption.active==1)
            WowfCZ_DB.voiceWordHighlight=false; V.ReloadPlayerCaptions()
            assert(f.subsText:IsShown() and not f.wordCaption.emphasis:IsShown())
            WowfCZ_DB.voiceWordHighlight=true; V.ReloadPlayerCaptions()
            f.scripts.OnUpdate(f,.1); assert(not f.subsText:IsShown() and f.wordCaption.active==1)
        ''')

    def test_classic_chronicle_uses_current_parts_timing_without_restarting_audio(self):
        self.lua.execute('''
            WowfCZ_DB.voiceSubtitles=true
            WowfCZ_WordTimings={['1-summary']={{'První',0,.7}},['2-summary']={{'Druhá',0,.7}}}
            V.QueueChronicle({'1-summary','2-summary'},'Kapitola')
            local f=WowfCZ_VoicePlayer; local key=V.current
            f.scripts.OnUpdate(f,.1); assert(f.wordCaption.words[1][1]=='První')
            Advance(1.15); f.scripts.OnUpdate(f,.1)
            assert(f.wordCaption.words[1][1]=='Druhá' and f.wordCaption.active==1)
            assert(V.current==key and #V.History()==1 and #plays==2)
        ''')

    def test_classic_resize_reflows_transcript_and_manual_scroll_stays_put(self):
        self.lua.execute('''
            WowfCZ_DB.voiceSubtitles=true
            local words={}; for i=1,30 do words[i]={'příběh',i-1,i-.1} end
            WowfCZ_WordTimings={['1-accept']=words}; WowfCZ_VoiceData['1-accept'][1]=35
            V.Play('1-accept'); local f=WowfCZ_VoicePlayer
            local height=f.subsChild:GetHeight(); local count=#plays
            GetCursorPosition=function() return 100,100 end
            f.grip.scripts.OnMouseDown(f.grip,'LeftButton')
            GetCursorPosition=function() return 430,100 end
            f.grip.scripts.OnUpdate(); f.grip.scripts.OnMouseUp(f.grip)
            assert(f.subsChild:GetHeight()<height and #plays==count)
            f.subs.scripts.OnMouseWheel(f.subs,-1)
            local scroll=f.subs:GetVerticalScroll()
            Advance(20); f.scripts.OnUpdate(f,.1)
            assert(f.wordCaption.active==21 and f.subs:GetVerticalScroll()==scroll)
        ''')

    def test_chronicle_captions_follow_source_recording_and_clear_emphasis_on_pause(self):
        self.lua.execute('''
            V.TextFor=function(id) return id==1 and 'První část' or 'Druhá část' end
            WowfCZ_WordTimings={['1-summary']={{'První',0,.7}},['2-summary']={{'Druhá',0,.7}}}
            V.SetPlayerStyle('dialogue'); V.QueueChronicle({'1-summary','2-summary'},'Celá kapitola')
            local f=WowfCZ_DialoguePlayer; local key=V.current
            f.scripts.OnUpdate(f,.1)
            assert(f.timed and f.captionClip=='1-summary' and f.wordCaption.emphasis:IsShown())
            Advance(1.15); f.scripts.OnUpdate(f,.1)
            assert(V.current==key and #V.History()==1)
            assert(f.captionClip=='2-summary' and f.wordCaption.words[1][1]=='Druhá')
            assert(f.wordCaption.active==1 and f.wordCaption.emphasis:IsShown())
            assert(V.CaptionElapsed()>.14 and V.CaptionElapsed()<.16)
            V.Pause(); assert(not f.wordCaption.emphasis:IsShown())
        ''')

    def test_chronicle_untimed_part_keeps_its_text_without_hiding_other_parts_timings(self):
        self.lua.execute('''
            V.TextFor=function(id) return id==1 and 'První část' or 'Druhá část' end
            WowfCZ_WordTimings={['1-summary']={{'První',0,.7}}}
            V.SetPlayerStyle('dialogue'); V.QueueChronicle({'1-summary','2-summary'},'Kapitola')
            local f=WowfCZ_DialoguePlayer
            assert(f.timed and f.captionClip=='1-summary')
            Advance(1.1); f.scripts.OnUpdate(f,.1)
            assert(not f.timed and f.text:IsShown() and f.text.textValue=='Druhá část')
            assert(not f.wordCaption.pool[1]:IsShown())
        ''')

    def test_word_pages_preserve_whole_utf8_words_and_reject_bad_timings(self):
        self.lua.execute('''
            local c=ns.WordCaption.New(UIParent,'font.ttf',18)
            local words={}; for i=1,20 do words[i]={'příběh',i-1,i-.2} end
            assert(c:Set(words,60,2,{0,0,0},{1,0,0}))
            c:Update(15.2); assert(c.active==16 and c.page>1 and #c.pool<=2)
            assert(c.pool[1].textValue=='příběh')
            assert(not c:Set({{'bad',-1,2}},60,2,{0,0,0},{1,0,0}))
        ''')

    def test_packed_timing_string_from_export_plays_in_both_players(self):
        try:
            from app import word_timings
        except ImportError:  # veřejný repozitář addonu: export časování je v backendu (hlavní repozitář, PYTHONPATH=backend)
            self.skipTest("potřebuje backend (app.word_timings)")
        packed=word_timings.encode_words([['Žluté',0,.2],['"slovo"\\',.6,1.0]])
        self.lua.execute(f'''
            local packed={packed}
            assert(type(packed)=='string')
            local words=ns.WordCaption.Decode(packed)
            assert(#words==2 and words[1][1]=='Žluté' and words[1][3]==.2 and words[2][1]=='"slovo"\\\\' and words[2][2]==.6)
            WowfCZ_WordTimings={{['1-accept']=packed}}
            V.SetPlayerStyle('dialogue'); V.Play('1-accept')
            local f=WowfCZ_DialoguePlayer
            f.scripts.OnUpdate(f,.1)
            assert(f.timed and f.wordCaption.active==1 and f.wordCaption.pool[1].textValue=='Žluté')
            Advance(.4); f.scripts.OnUpdate(f,.1); Advance(.3); f.scripts.OnUpdate(f,.1)
            assert(f.wordCaption.active==2)
            V.Stop(); V.SetPlayerStyle('classic'); WowfCZ_DB.voiceSubtitles=true; V.Play('1-accept')
            local c=WowfCZ_VoicePlayer
            c.scripts.OnUpdate(c,.1)
            assert(not c.subsText:IsShown() and c.wordCaption.active==1)
        ''')

    def test_old_table_timings_still_decode_unchanged(self):
        self.lua.execute('''
            local t={{'a',0,1}}
            assert(ns.WordCaption.Decode(t)==t and #ns.WordCaption.Decode('')==0)
        ''')

    def test_resize_preserves_audio_and_aspect_and_is_saved_per_style(self):
        self.lua.execute('''
            V.SetPlayerStyle('dialogue'); V.Play('1-accept'); V.Enqueue('2-accept',true)
            local f=WowfCZ_DialoguePlayer; local count=#plays; local started=V.started
            local aspect=f:GetWidth()/f:GetHeight()
            V.DialoguePlayer.SetScale(1.2)
            assert(f:GetScale()==1.2 and WowfCZ_DB.voicePlayerAltScale.dialogue==1.2)
            assert(f:GetWidth()/f:GetHeight()==aspect and #plays==count and V.started==started)
            assert(V.queue[1]=='2-accept')
            V.SetPlayerStyle('subtitles'); assert(f:GetScale()==1)
            V.DialoguePlayer.SetScale(20); assert(f:GetScale()==1.5)
            V.SetPlayerStyle('dialogue'); assert(f:GetScale()==1.2)
            UIParent:SetWidth(700); V.DialoguePlayer.SetScale(1.5)
            assert(f:GetScale()*f:GetWidth()<=676)
        ''')

    def test_preview_cannot_save_size_and_resize_grip_respects_lock(self):
        self.lua.execute('''
            V.PreviewPlayerStyle('dialogue'); V.DialoguePlayer.SetScale(.8)
            local f=WowfCZ_DialoguePlayer
            assert(not WowfCZ_DB.voicePlayerAltScale and not f.resize:IsShown())
            V.ClosePlayerPreview(); V.SetPlayerStyle('dialogue'); V.Play('1-accept')
            WowfCZ_DB.voicePlayerLocked=true
            f.resize.scripts.OnMouseDown(f.resize,'LeftButton')
            assert(not f.resizeStart)
            WowfCZ_DB.voicePlayerLocked=false
            GetCursorPosition=function() return 100,100 end
            IsMouseButtonDown=function() return true end
            f.resize.scripts.OnMouseDown(f.resize,'LeftButton')
            GetCursorPosition=function() return 260,100 end
            f.resize.scripts.OnUpdate(f.resize,.1)
            assert(f:GetScale()==1.2)
            f.resize.scripts.OnMouseUp(f.resize)
            assert(not f.resizeStart)
        ''')
