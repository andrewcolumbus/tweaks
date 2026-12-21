"""Runs DeezNotifications' widget and settings page on this Mac, through Apple's UIKit for Mac."""

import os
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).parent.parent
TWEAK = ROOT / "DeezNotifications"
HEADERS = Path(os.environ.get("THEOS", Path.home() / "theos")) / "vendor/include"
SDK = Path(subprocess.run(["xcrun", "--sdk", "macosx", "--show-sdk-path"],
                          capture_output=True, text=True).stdout.strip())
UIKIT = SDK / "System/iOSSupport"


@unittest.skipUnless(UIKIT.is_dir() and HEADERS.is_dir(), "needs UIKit for Mac and Theos")
class DeezNotificationsUITest(unittest.TestCase):
    def test_widget_and_settings(self):
        with tempfile.TemporaryDirectory() as tmp:
            binary = Path(tmp) / "ui"
            # DNSystem.m is left out: the test supplies a fake device in its place.
            sources = [TWEAK / name for name in (
                "DeezNotificationsController.m", "DNTileView.m", "DNCore.m", "DNGlyphs.m", "DNIcons.m",
                "Prefs/DeezNotificationsPrefsController.m")]
            subprocess.run(
                ["xcrun", "--sdk", "macosx", "clang", "-target", f"{os.uname().machine}-apple-ios15.0-macabi",
                 "-isystem", UIKIT / "usr/include", "-iframework", UIKIT / "System/Library/Frameworks",
                 "-fobjc-arc", "-w", f'-DDN_PREFERENCES_PATH=@"{tmp}/preferences.plist"',
                 f'-DDN_SYSTEM_ROOT=@"{tmp}/system"',
                 "-I", TWEAK, "-I", HEADERS, *sources, ROOT / "tests/deeznotifications_ui_test.m",
                 "-framework", "UIKit", "-framework", "Foundation", "-framework", "CoreGraphics",
                 "-framework", "QuartzCore", "-o", binary],
                check=True,
            )
            result = subprocess.run([binary], capture_output=True, text=True, timeout=60)
            self.assertEqual(result.returncode, 0, result.stderr)


if __name__ == "__main__":
    unittest.main()
