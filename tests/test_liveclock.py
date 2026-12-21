"""Runs LiveClock's drawing code, the whole tweak and its page in Settings on this Mac."""

import os
import plistlib
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).parent.parent
TWEAK = ROOT / "LiveClock"
THEOS = Path(os.environ.get("THEOS", Path.home() / "theos"))
LOGOS = THEOS / "vendor/logos/bin/logos.pl"
IOS6 = THEOS / "sdks/iPhoneOS6.0.sdk/System/Library"
SDK = Path(subprocess.run(["xcrun", "--sdk", "macosx", "--show-sdk-path"],
                          capture_output=True, text=True).stdout.strip())
UIKIT = SDK / "System/iOSSupport"
CLANG = ["xcrun", "--sdk", "macosx", "clang", "-fobjc-arc", "-Wall", "-Werror", "-I", TWEAK,
         "-framework", "Foundation", "-framework", "CoreGraphics"]
FOR_UIKIT = ["-target", f"{os.uname().machine}-apple-ios15.0-macabi", "-Wno-deprecated-declarations",
             "-isystem", UIKIT / "usr/include", "-iframework", UIKIT / "System/Library/Frameworks", "-framework", "UIKit"]


class LiveClockTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.tmp = Path(tmp.name)

    def own_settings(self, name):
        """Keeps a test away from the real settings and from tests that run at the same time."""
        return [f'-DLC_ID="livetest.{os.getpid()}.{name}"', f'-DLC_SETTINGS_PATH=@"{self.tmp}/{name}.plist"']

    def run_test(self, *command):
        # The settings file and Apple's icon belong to one run each.
        for old in self.tmp.glob("*.plist"):
            old.unlink()
        result = subprocess.run(command, capture_output=True, text=True, timeout=120,
                                env={**os.environ, "TMPDIR": f"{self.tmp}/"})
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_drawing(self):
        program = self.tmp / "core"
        subprocess.run([*CLANG, TWEAK / "Clock.c", ROOT / "tests/liveclock_core_test.m", "-o", program], check=True)
        self.run_test(program)

    @unittest.skipUnless(UIKIT.is_dir() and LOGOS.is_file(), "needs UIKit for Mac and Theos")
    def test_tweak(self):
        source, program = self.tmp / "Tweak.m", self.tmp / "tweak"
        # The internal generator hooks without Substrate, which this Mac doesn't have.
        source.write_text(subprocess.run([LOGOS, "-c", "generator=internal", TWEAK / "Tweak.x"],
                                         check=True, capture_output=True, text=True).stdout)
        subprocess.run([*CLANG, *FOR_UIKIT, *self.own_settings("tweak"),
                        "-Wno-objc-method-access", "-Wno-objc-designated-initializers", "-Wno-objc-protocol-method-implementation",
                        source, TWEAK / "Clock.c", ROOT / "tests/liveclock_tweak_test.m", "-o", program], check=True)
        self.run_test(program)
        # Cydia had moved the Applications folder, so iOS added gloss, and LiveClock 1.0 stayed at 10:15.
        self.run_test(program, "glossy")
        self.run_test(program, "themed")

    @unittest.skipUnless(UIKIT.is_dir() and (THEOS / "vendor/include/Preferences").is_dir(), "needs UIKit for Mac and Theos")
    def test_settings_page(self):
        program = self.tmp / "pane"
        subprocess.run([*CLANG, *FOR_UIKIT, *self.own_settings("pane"), "-isystem", THEOS / "vendor/include",
                        "-Wno-incomplete-implementation", "-Wno-objc-property-implementation", "-Wno-protocol",
                        TWEAK / "prefs/LCSettingsPane.m", ROOT / "tests/liveclock_pane_test.m", "-o", program], check=True)
        self.run_test(program, TWEAK / "prefs/Resources")

    def test_settings_entry_matches_the_bundle(self):
        entry = plistlib.loads((TWEAK / "layout/Library/PreferenceLoader/Preferences/LiveClock.plist").read_bytes())["entry"]
        info = plistlib.loads((TWEAK / "prefs/Resources/Info.plist").read_bytes())
        self.assertEqual(entry["bundle"], info["CFBundleExecutable"])
        self.assertEqual(entry["detail"], info["NSPrincipalClass"])
        self.assertIn(f"BUNDLE_NAME = {entry['bundle']}\n", (TWEAK / "prefs/Makefile").read_text())
        self.assertIn(f"@implementation {entry['detail']}\n", (TWEAK / "prefs/LCSettingsPane.m").read_text())

    @unittest.skipUnless(IOS6.is_dir(), "needs the iOS 6.0 SDK")
    def test_ios_6_can_redo_the_gloss(self):
        symbols = subprocess.run(["nm", "-arch", "armv7", IOS6 / "Frameworks/UIKit.framework/UIKit"],
                                 capture_output=True, text=True).stdout
        self.assertIn("_applicationIconImageForFormat:precomposed:]", symbols)


if __name__ == "__main__":
    unittest.main()
