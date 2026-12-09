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


if __name__ == "__main__":
    unittest.main()
