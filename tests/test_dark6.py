"""Runs Dark6's own code on this Mac, and checks what it hooks against Apple's iOS 6 UIKit."""

import os
import plistlib
import re
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).parent.parent
TWEAK = ROOT / "Dark6"
THEOS = Path(os.environ.get("THEOS", Path.home() / "theos"))
IOS6_FRAMEWORKS = THEOS / "sdks/iPhoneOS6.0.sdk/System/Library/Frameworks"
MAC_SDK = Path(subprocess.run(["xcrun", "--sdk", "macosx", "--show-sdk-path"],
                              capture_output=True, text=True).stdout.strip())
MAC_UIKIT = MAC_SDK / "System/iOSSupport"


def symbols(framework):
    binary = IOS6_FRAMEWORKS / f"{framework}.framework/{framework}"
    return subprocess.run(["nm", "-arch", "armv7", binary], capture_output=True, text=True, check=True).stdout


def hooked_methods(source):
    """Yields (class, "+" or "-", selector) for each method inside a %hook block."""
    source = re.sub(r"//.*", "", source)
    for name, body in re.findall(r"%hook (\w+)(.*?)%end", source, re.S):
        for kind, signature in re.findall(r"^([-+]) \([^)]*\)(.*?)\s*\{", body, re.M):
            parts = re.findall(r"(\w+):", signature)
            yield name, kind, "".join(f"{part}:" for part in parts) or signature.strip()


@unittest.skipUnless(MAC_UIKIT.is_dir(), "needs UIKit for Mac")
class Dark6CodeTest(unittest.TestCase):
    def test_colors_backgrounds_and_alerts(self):
        with tempfile.TemporaryDirectory() as tmp:
            binary = Path(tmp) / "dark6"
            subprocess.run(
                ["xcrun", "--sdk", "macosx", "clang", "-target", f"{os.uname().machine}-apple-ios15.0-macabi",
                 "-isystem", MAC_UIKIT / "usr/include", "-iframework", MAC_UIKIT / "System/Library/Frameworks",
                 "-fobjc-arc", "-w", "-I", TWEAK, TWEAK / "D6Color.c", TWEAK / "D6Theme.m", TWEAK / "D6Surface.m",
                 ROOT / "tests/dark6_test.m", "-framework", "UIKit", "-framework", "Foundation",
                 "-framework", "CoreGraphics", "-framework", "QuartzCore", "-o", binary],
                check=True,
            )
            result = subprocess.run([binary], capture_output=True, text=True, timeout=60)
            self.assertEqual(result.returncode, 0, result.stderr)


@unittest.skipUnless(IOS6_FRAMEWORKS.is_dir(), "needs the iOS 6 SDK")
class Dark6HooksTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.uikit = symbols("UIKit")
        cls.source = (TWEAK / "Tweak.x").read_text()

    def test_every_hooked_method_exists(self):
        # Substrate skips a method that isn't there without a word, so a typo would go unnoticed.
        methods = list(hooked_methods(self.source))
        self.assertGreater(len(methods), 30)
        for name, kind, selector in methods:
            with self.subTest(method=f"{kind}[{name} {selector}]"):
                pattern = rf"{re.escape(kind)}\[{name}(\(\w+\))? {re.escape(selector)}\]$"
                self.assertRegex(self.uikit, re.compile(pattern, re.M))

    def test_every_class_found_by_name_exists(self):
        surface = (TWEAK / "D6Surface.m").read_text() + (TWEAK / "D6Theme.m").read_text()
        names = set(re.findall(r'@"(UI\w+)"', surface)) | set(re.findall(r"%c\((\w+)\)", self.source))
        self.assertGreater(len(names), 15)
        for name in names:
            with self.subTest(name=name):
                self.assertRegex(self.uikit, re.compile(rf"_OBJC_CLASS_\$_{name}$", re.M))

    def test_private_calls_exist(self):
        self.assertIn("-[UIApplication _setDefaultTopNavBarTintColor:]", self.uikit)
        self.assertIn(" T _CGContextGetFillColorAsColor\n", symbols("CoreGraphics"))

    def test_table_colors_ignore_release(self):
        # UITableView keeps a separator color without retaining it. Any other kind of color would crash.
        for method in ("retain", "release"):
            self.assertIn(f"-[UICachedDeviceRGBColor {method}]", self.uikit)
        block = self.source[self.source.index("%hook UIColor"):].split("%end")[0]
        returned = set(re.findall(r"return ([^;]+);", block))
        self.assertLessEqual(returned, {f"D6{n}Color" for n in ("Base", "Group", "Cell", "Separator")} | {"D6NoColor"})


class Dark6SettingsTest(unittest.TestCase):
    def test_pane_and_tweak_use_the_same_settings(self):
        tweak = (TWEAK / "Tweak.x").read_text()
        items = plistlib.loads((TWEAK / "prefs/Resources/Root.plist").read_bytes())["items"]
        keys = [item["key"] for item in items if "key" in item]
        self.assertEqual(sorted(keys), ["alerts", "enabled", "keyboard", "theme"])
        for key in keys:
            self.assertIn(f'@"{key}"', tweak)

    def test_themes_match_the_code(self):
        items = plistlib.loads((TWEAK / "prefs/Resources/Root.plist").read_bytes())["items"]
        theme = next(item for item in items if item.get("key") == "theme")
        self.assertEqual(theme["validValues"], ["dark", "oled", "blue"])
        self.assertEqual(theme["validTitles"], ["Dark", "OLED Black", "Dark Blue"])
        code = (TWEAK / "D6Theme.m").read_text()
        for value in theme["validValues"][1:]:
            self.assertIn(f'@"{value}"', code)


if __name__ == "__main__":
    unittest.main()
