"""Builds and runs logic.c, which checks the tweaks' layout and gesture decisions."""

import subprocess
import tempfile
import unittest
from pathlib import Path


class LogicTest(unittest.TestCase):
    def test_layout_and_gesture_decisions(self):
        with tempfile.TemporaryDirectory() as tmp:
            program = Path(tmp) / "logic"
            source = Path(__file__).parent / "logic.c"
            subprocess.run(
                ["clang", "-x", "objective-c", "-Wall", "-Werror", "-framework", "CoreGraphics", source, "-o", program],
                check=True,
            )
            result = subprocess.run([program], capture_output=True, text=True)
            self.assertEqual(result.returncode, 0, result.stdout)


if __name__ == "__main__":
    unittest.main()
