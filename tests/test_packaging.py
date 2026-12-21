"""Checks what ios6.mk adds to a package, and which versions build-repo.sh accepts."""

import io
import os
import shutil
import subprocess
import sys
import tarfile
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "scripts"))
import build_index  # noqa: E402

THEOS = Path(os.environ.get("THEOS", Path.home() / "theos"))


class PackagingTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        shutil.copy(ROOT / "ios6.mk", self.root)
        shutil.copytree(ROOT / "HelloSix", self.root / "HelloSix", ignore=shutil.ignore_patterns(".theos", "packages"))

    def package(self):
        """Builds the copy of HelloSix. Returns its control fields and its files."""
        subprocess.run(["gmake", "package", "FINALPACKAGE=1"], cwd=self.root / "HelloSix", check=True, capture_output=True)
        deb = next((self.root / "HelloSix" / "packages").glob("*.deb")).read_bytes()
        with tarfile.open(fileobj=io.BytesIO(dict(build_index.ar_members(deb))["data.tar.gz"])) as tar:
            files = {m.name.lstrip("./"): tar.extractfile(m).read() for m in tar if m.isfile()}
        return build_index.fields(build_index.read_control(deb)), files

    @unittest.skipUnless(shutil.which("gmake") and THEOS.is_dir(), "needs Theos")
    def test_package_carries_its_icon_for_cydia(self):
        control, files = self.package()
        self.assertEqual(control["Icon"], "file:///Library/Application%20Support/HelloSix/icon.png")
        icon = files["Library/Application Support/HelloSix/icon.png"]
        self.assertEqual(icon, (ROOT / "HelloSix" / "icon.png").read_bytes())

    @unittest.skipUnless(shutil.which("gmake") and THEOS.is_dir(), "needs Theos")
    def test_package_without_artwork_has_no_icon_line(self):
        (self.root / "HelloSix" / "icon.png").unlink()
        control, files = self.package()
        self.assertNotIn("Icon", control)
        self.assertFalse([f for f in files if f.endswith("icon.png")])

    def test_build_repo_refuses_versions_below_1(self):
        shutil.copytree(ROOT / "scripts", self.root / "scripts")
        control = self.root / "HelloSix" / "control"
        control.write_text(control.read_text().replace("Version: 1.0", "Version: 0.9"))
        result = subprocess.run([self.root / "scripts" / "build-repo.sh", "HelloSix"], capture_output=True, text=True)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("start at 1.0", result.stderr)


if __name__ == "__main__":
    unittest.main()
