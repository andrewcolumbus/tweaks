"""Runs 6Switch's tray on this Mac, through Apple's UIKit for Mac.

To save pictures of it, set SIXSWITCH_PICTURES to a folder. For the real symbols in them, set
SIXSWITCH_SYSTEM to the root of an unpacked iOS 6 system.
"""

import os
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).parent.parent
TWEAK = ROOT / "6Switch"
SDK = Path(subprocess.run(["xcrun", "--sdk", "macosx", "--show-sdk-path"],
                          capture_output=True, text=True).stdout.strip())
UIKIT = SDK / "System/iOSSupport"


@unittest.skipUnless(UIKIT.is_dir(), "needs UIKit for Mac")
class SixSwitchUITest(unittest.TestCase):
    def test_tray(self):
        with tempfile.TemporaryDirectory() as tmp:
            binary = Path(tmp) / "ui"
            # SXSystem.m is left out: the test supplies a fake SpringBoard in its place.
            sources = [TWEAK / name for name in ("SXTray.m", "SXCard.m", "SXPages.m", "SXGlyphs.m", "SXMaterials.m", "SXShots.m", "SXLayout.c")]
            subprocess.run(
                ["xcrun", "--sdk", "macosx", "clang", "-target", f"{os.uname().machine}-apple-ios15.0-macabi",
                 "-isystem", UIKIT / "usr/include", "-iframework", UIKIT / "System/Library/Frameworks",
                 "-fobjc-arc", "-w", f'-DSX_SHOTS_FOLDER=@"{tmp}/shots"',
                 f'-DSX_SYSTEM_ROOT=@"{os.environ.get("SIXSWITCH_SYSTEM", f"{tmp}/system")}"', "-I", TWEAK, *sources, ROOT / "tests/6switch_ui_test.m",
                 "-framework", "UIKit", "-framework", "Foundation", "-framework", "CoreGraphics",
                 "-framework", "QuartzCore", "-o", binary],
                check=True,
            )
            pictures = os.environ.get("SIXSWITCH_PICTURES")
            result = subprocess.run([binary, *([pictures] if pictures else [])],
                                    capture_output=True, text=True, timeout=60)
            self.assertEqual(result.returncode, 0, result.stderr)


if __name__ == "__main__":
    unittest.main()
