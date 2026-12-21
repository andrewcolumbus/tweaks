"""Compiles DeezNotifications's device-independent code for this Mac and runs its checks."""

import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).parent.parent


class DeezNotificationsCoreTest(unittest.TestCase):
    def test_core(self):
        with tempfile.TemporaryDirectory() as tmp:
            binary = Path(tmp) / "core"
            subprocess.run(
                ["xcrun", "--sdk", "macosx", "clang", "-fobjc-arc", "-Wall", "-Werror",
                 "-I", ROOT / "DeezNotifications", ROOT / "DeezNotifications/DNCore.m",
                 ROOT / "tests/deeznotifications_core_test.m",
                 "-framework", "Foundation", "-framework", "CoreGraphics", "-o", binary],
                check=True,
            )
            result = subprocess.run([binary, tmp], capture_output=True, text=True)
            self.assertEqual(result.returncode, 0, result.stderr)


if __name__ == "__main__":
    unittest.main()
