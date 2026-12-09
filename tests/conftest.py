"""Testy addonu se navzájem importují jménem (import test_addon_…), proto je jejich složka na sys.path."""
import sys
from pathlib import Path

HERE = str(Path(__file__).resolve().parent)
if HERE not in sys.path:
    sys.path.insert(0, HERE)
