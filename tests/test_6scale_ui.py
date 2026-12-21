"""Runs 6Scale's Settings screens on this Mac, through Apple's UIKit for Mac.

To save pictures of them, set SIXSCALE_PICTURES to a folder.
"""

import os
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).parent.parent
TWEAK = ROOT / "6Scale"
THEOS = Path(os.environ.get("THEOS", Path.home() / "theos"))
SDK = Path(subprocess.run(["xcrun", "--sdk", "macosx", "--show-sdk-path"], capture_output=True, text=True).stdout.strip())
UIKIT = SDK / "System/iOSSupport"


@unittest.skipUnless(UIKIT.is_dir() and THEOS.is_dir(), "needs UIKit for Mac, and Theos")
class SixScaleUITest(unittest.TestCase):
    def test_settings_screens(self):
        with tempfile.TemporaryDirectory() as tmp:
            binary = Path(tmp) / "ui"
            sources = [TWEAK / "prefs" / f"{name}Controller.m" for name in ("Root", "Login", "Machines")]
            build = subprocess.run(
                ["xcrun", "--sdk", "macosx", "clang", "-target", f"{os.uname().machine}-apple-ios15.0-macabi",
                 "-isystem", UIKIT / "usr/include", "-iframework", UIKIT / "System/Library/Frameworks",
                 "-isystem", THEOS / "vendor/include", "-fobjc-arc", "-w", "-fsanitize=address,undefined",
                 "-include", ROOT / "tests/6scale_ui_shim.h", *sources, TWEAK / "vendor/qrcodegen/qrcodegen.c",
                 ROOT / "tests/6scale_ui_test.m", "-framework", "UIKit", "-framework", "Foundation",
                 "-framework", "CoreGraphics", "-framework", "CoreImage", "-framework", "QuartzCore", "-o", binary],
                capture_output=True, text=True,
            )
            self.assertEqual(build.returncode, 0, build.stderr)
            pictures = os.environ.get("SIXSCALE_PICTURES")
            result = subprocess.run([binary, TWEAK / "prefs/Resources/Root.plist", *([pictures] if pictures else [])],
                                    capture_output=True, text=True, timeout=60)
            self.assertEqual(result.returncode, 0, result.stderr)


if __name__ == "__main__":
    unittest.main()
