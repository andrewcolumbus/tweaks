"""Runs LiveClock's drawing code, and then the whole tweak, on this Mac."""

import os
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).parent.parent
TWEAK = ROOT / "LiveClock"
LOGOS = Path(os.environ.get("THEOS", Path.home() / "theos")) / "vendor/logos/bin/logos.pl"
SDK = Path(subprocess.run(["xcrun", "--sdk", "macosx", "--show-sdk-path"],
                          capture_output=True, text=True).stdout.strip())
UIKIT = SDK / "System/iOSSupport"
CLANG = ["xcrun", "--sdk", "macosx", "clang", "-fobjc-arc", "-Wall", "-Werror", "-I", TWEAK,
         "-framework", "Foundation", "-framework", "CoreGraphics"]


class LiveClockTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.tmp = Path(tmp.name)

    def run_test(self, *command):
        result = subprocess.run(command, capture_output=True, text=True, timeout=120)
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
        subprocess.run([*CLANG, "-target", f"{os.uname().machine}-apple-ios15.0-macabi", "-Wno-deprecated-declarations",
                        "-Wno-objc-method-access", "-Wno-objc-designated-initializers", "-isystem", UIKIT / "usr/include",
                        "-iframework", UIKIT / "System/Library/Frameworks", "-framework", "UIKit",
                        source, TWEAK / "Clock.c", ROOT / "tests/liveclock_tweak_test.m", "-o", program], check=True)
        self.run_test(program)
        self.run_test(program, "themed")


if __name__ == "__main__":
    unittest.main()
