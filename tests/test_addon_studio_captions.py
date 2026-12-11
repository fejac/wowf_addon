"""Readable per-recording captions must survive disabled/missing word highlighting."""
from pathlib import Path
import unittest

try:
    from lupa.lua51 import LuaRuntime
except ImportError:
    LuaRuntime = None

ROOT = Path(__file__).resolve().parents[1] / "WowfCZ"


@unittest.skipIf(LuaRuntime is None, "Requires lupa")
class StudioCaptionTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute('''
            WowfCZ_VoiceCaptions = { ["f-42-accept"] = "Forsaken potřebují pomoc." }
            V = { TextFor = function() return "Původní překlad" end }
            Voice = V
            info = { clip="f-42-accept", text="Forsejkn potřebují pomoc.", questID=42, part="accept" }
        ''')

    def test_dialogue_and_subtitle_players_choose_exact_variant_caption(self):
        source = (ROOT / "DialoguePlayer.lua").read_text(encoding="utf-8")
        self.assertIsNotNone(self.lua.eval("loadstring")(source))
        body = source.split("local function TextOf(info)", 1)[1].split("local function Current()", 1)[0]
        self.lua.execute("function TextOf(info)" + body)
        self.assertEqual(self.lua.eval("(TextOf(info))"), "Forsaken potřebují pomoc.")
        self.lua.execute('info.clip="m-42-accept"')
        self.assertEqual(self.lua.eval("(TextOf(info))"), "Forsejkn potřebují pomoc.")
        self.lua.execute('info.text=nil')
        self.assertEqual(self.lua.eval("(TextOf(info))"), "Původní překlad")

    def test_classic_player_uses_caption_without_word_timings(self):
        source = (ROOT / "VoicePlayer.lua").read_text(encoding="utf-8")
        self.assertIsNotNone(self.lua.eval("loadstring")(source))
        body = source.split("    local caption=clip and WowfCZ_VoiceCaptions", 1)[1].split("    P.timed=false", 1)[0]
        self.lua.execute('f={subsText={SetText=function(_,value) shown=value end}}; source=info; clip=info.clip')
        self.lua.execute("local caption=clip and WowfCZ_VoiceCaptions" + body)
        self.assertEqual(self.lua.globals().shown, "Forsaken potřebují pomoc.")


    def test_quest_text_that_is_one_narrator_note_has_subtitles(self):
        # Maps and Runes: celý popis je poznámka v <…>, čte ho vypravěč; export titulků z ní nechá prázdný řetězec
        core = (ROOT / "Core.lua").read_text(encoding="utf-8")
        start = core.index("local function Trim(s)")
        self.lua.execute("ns = {}")
        self.lua.execute(core[start:core.index("local function ExpandVariables", start)] + "\nSubtitle = ns.SubtitleText")
        subtitle = self.lua.globals().Subtitle
        self.assertEqual(subtitle("<Rychle vyndáš přívěsek z bedny.>"), "Rychle vyndáš přívěsek z bedny.")
        self.assertEqual(subtitle("<Thrall se zachmuří.> Tak.\n\n<Odejde.>"), "Tak.")

        self.lua.execute('''
            WowfCZ_VoiceCaptions["478-accept"] = ""
            V.TextFor = function() return "Rychle vyndáš přívěsek z bedny." end
            info = { clip="478-accept", questID=478, part="accept" }
        ''')
        source = (ROOT / "DialoguePlayer.lua").read_text(encoding="utf-8")
        body = source.split("local function TextOf(info)", 1)[1].split("local function Current()", 1)[0]
        self.lua.execute("function TextOf(info)" + body)
        self.assertEqual(self.lua.eval("(TextOf(info))"), "Rychle vyndáš přívěsek z bedny.")
        source = (ROOT / "VoicePlayer.lua").read_text(encoding="utf-8")
        body = source.split("    local caption=clip and WowfCZ_VoiceCaptions", 1)[1].split("    P.timed=false", 1)[0]
        self.lua.execute('f={subsText={SetText=function(_,value) shown=value end}}; source=info; clip=info.clip')
        self.lua.execute("local caption=clip and WowfCZ_VoiceCaptions" + body)
        self.assertEqual(self.lua.globals().shown, "Rychle vyndáš přívěsek z bedny.")

if __name__ == "__main__":
    unittest.main()
