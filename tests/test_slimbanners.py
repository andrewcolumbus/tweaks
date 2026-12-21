"""Runs SlimBanners on this Mac, and checks its settings pane and what it uses from iOS 6."""

import os
import plistlib
import re
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).parent.parent
TWEAK = ROOT / "SlimBanners"
THEOS = Path(os.environ.get("THEOS", Path.home() / "theos"))
LOGOS = THEOS / "vendor/logos/bin/logos.pl"
PRIVATE = THEOS / "sdks/iPhoneOS6.0.sdk/System/Library/PrivateFrameworks"
SDK = Path(subprocess.run(["xcrun", "--sdk", "macosx", "--show-sdk-path"],
                          capture_output=True, text=True).stdout.strip())
UIKIT = SDK / "System/iOSSupport"


def symbols(framework):
    binary = PRIVATE / f"{framework}.framework/{framework}"
    return subprocess.run(["nm", "-arch", "armv7", binary], capture_output=True, text=True, check=True).stdout


class SlimBannersTest(unittest.TestCase):
    @unittest.skipUnless(UIKIT.is_dir() and LOGOS.is_file(), "needs UIKit for Mac and Theos")
    def test_banners_follow_the_settings_and_the_test_buttons(self):
        with tempfile.TemporaryDirectory() as tmp:
            source, program = Path(tmp) / "Tweak.m", Path(tmp) / "slimbanners"
            # The internal generator hooks without Substrate, which this Mac doesn't have.
            source.write_text(subprocess.run([LOGOS, "-c", "generator=internal", TWEAK / "Tweak.x"],
                                             check=True, capture_output=True, text=True).stdout)
            subprocess.run(
                ["xcrun", "--sdk", "macosx", "clang", "-target", f"{os.uname().machine}-apple-ios15.0-macabi",
                 "-fobjc-arc", "-Wall", "-Werror", "-Wno-deprecated-declarations", "-Wno-objc-method-access",
                 "-Wno-objc-designated-initializers", f'-DSLIM_SETTINGS_PATH=@"{tmp}/settings.plist"',
                 "-I", TWEAK, "-isystem", UIKIT / "usr/include", "-iframework", UIKIT / "System/Library/Frameworks",
                 "-framework", "UIKit", "-framework", "Foundation", "-framework", "QuartzCore",
                 "-framework", "CoreGraphics", source, TWEAK / "TestBanner.m", ROOT / "tests/slimbanners_test.m",
                 "-o", program],
                check=True,
            )
            result = subprocess.run([program], capture_output=True, text=True, timeout=120)
            self.assertEqual(result.returncode, 0, result.stderr)

    @unittest.skipUnless(PRIVATE.is_dir(), "needs the iOS 6.0 SDK")
    def test_ios_6_has_what_the_test_banner_uses(self):
        bulletin_board = symbols("BulletinBoard")
        self.assertIn("_OBJC_CLASS_$_BBBulletinRequest", bulletin_board)
        self.assertIn("+[BBAction actionWithLaunchBundleID:callblock:]", bulletin_board)
        for name in ("BulletinID", "SectionID", "Title", "Message", "DefaultAction"):
            self.assertIn(f"-[BBBulletin set{name}:]", bulletin_board)


class SlimBannersPaneTest(unittest.TestCase):
    def setUp(self):
        self.items = plistlib.loads((TWEAK / "prefs/Resources/Root.plist").read_bytes())["items"]

    def test_pane_and_tweak_use_the_same_settings(self):
        code = (TWEAK / "Settings.h").read_text() + (TWEAK / "TestBanner.m").read_text()
        self.assertEqual({item["key"] for item in self.items if "key" in item},
                         set(re.findall(r'saved\[@"(\w+)"\]', code)))

    def test_text_sizes_are_ones_the_tweak_accepts(self):
        sizes = next(item for item in self.items if item.get("key") == "textSize")
        self.assertEqual(len(sizes["validValues"]), len(sizes["validTitles"]))
        self.assertIn(sizes["default"], sizes["validValues"])
        self.assertTrue(all(10 <= size <= 14 for size in sizes["validValues"]))

    def test_sample_text_in_the_pane_is_what_gets_sent(self):
        code = (TWEAK / "TestBanner.m").read_text()
        for item in self.items:
            if "placeholder" in item:
                self.assertIn(f'saved[@"{item["key"]}"], @"{item["placeholder"]}"', code)

    def test_buttons_and_entry_point_exist(self):
        pane = (TWEAK / "prefs/SlimBannersPane.m").read_text()
        actions = [item["action"] for item in self.items if "action" in item]
        self.assertEqual(len(actions), 2)
        for action in actions:
            self.assertIn(f"- (void){action} {{", pane)
        entry = plistlib.loads((TWEAK / "layout/Library/PreferenceLoader/Preferences/SlimBanners.plist").read_bytes())["entry"]
        self.assertIn(f"@implementation {entry['detail']}\n", pane)
        self.assertIn(f"BUNDLE_NAME = {entry['bundle']}\n", (TWEAK / "prefs/Makefile").read_text())


if __name__ == "__main__":
    unittest.main()
