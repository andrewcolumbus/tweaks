"""Checks that DeezNotifications shows up after installing: 1.0 was installed but stayed invisible."""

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
BULLETIN_BOARD = THEOS / "sdks/iPhoneOS6.0.sdk/System/Library/PrivateFrameworks/BulletinBoard.framework/BulletinBoard"


class DeezNotificationsPackageTest(unittest.TestCase):
    @unittest.skipUnless(shutil.which("gmake") and THEOS.is_dir(), "needs Theos")
    def test_package_turns_the_widget_on_and_restarts_springboard(self):
        with tempfile.TemporaryDirectory() as tmp:
            tmp = Path(tmp)
            shutil.copy(ROOT / "ios6.mk", tmp)
            shutil.copytree(ROOT / "DeezNotifications", tmp / "DeezNotifications",
                            ignore=shutil.ignore_patterns(".theos", "packages"))
            subprocess.run(["gmake", "package", "FINALPACKAGE=1"], cwd=tmp / "DeezNotifications",
                           check=True, capture_output=True)
            deb = next((tmp / "DeezNotifications/packages").glob("*.deb")).read_bytes()
            members = dict(build_index.ar_members(deb))
            with tarfile.open(fileobj=io.BytesIO(members["data.tar.gz"])) as tar:
                files = {m.name.lstrip("./") for m in tar if m.isfile()}
            hooks = "Library/MobileSubstrate/DynamicLibraries/DeezNotificationsLoader"
            self.assertLessEqual({f"{hooks}.dylib", f"{hooks}.plist"}, files)
            # Glyphs load from iOS while it runs. Apple's images must never end up in the package.
            self.assertEqual({Path(f).name for f in files if f.endswith((".png", ".artwork"))}, {"icon.png", "icon@2x.png"})
            self.assertIn("mobilesubstrate", build_index.fields(build_index.read_control(deb))["Depends"])

            with tarfile.open(fileobj=io.BytesIO(members["control.tar.gz"])) as tar:
                script = next(m for m in tar if m.name.lstrip("./") == "postinst")
                self.assertTrue(script.mode & 0o100, "postinst must be executable")
                (tmp / "postinst").write_bytes(tar.extractfile(script).read())
            # Cydia passes a file descriptor and a version. Without Cydia, the script does nothing.
            run = ["sh", tmp / "postinst", "configure"]
            asked = subprocess.run(run, env={"CYDIA": "1 1"}, capture_output=True, text=True, check=True)
            self.assertEqual(asked.stdout, "finish:restart\n")
            self.assertEqual(subprocess.run(run, env={}, capture_output=True, text=True, check=True).stdout, "")

    @unittest.skipUnless(BULLETIN_BOARD.exists(), "needs the iOS 6.0 SDK")
    def test_ios_6_has_what_the_loader_uses(self):
        symbols = subprocess.run(["nm", "-arch", "armv7", BULLETIN_BOARD], capture_output=True, text=True).stdout
        for name in ("-[BBServer _loadAllWeeAppSections]", "-[BBServer _writeSectionInfo]",
                     "_OBJC_IVAR_$_BBServer._sectionInfoByID", "-[BBSectionInfo setEnabled:]"):
            self.assertIn(name, symbols)


if __name__ == "__main__":
    unittest.main()
