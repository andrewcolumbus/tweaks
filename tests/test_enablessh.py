"""Runs EnableSSH's install script against a stand-in for launchctl, and checks how its package is published."""

import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
THEOS = Path(os.environ.get("THEOS", Path.home() / "theos"))
PLIST = "Library/LaunchDaemons/com.openssh.sshd.plist"

# Like launchctl, "load" ignores a job that was marked as disabled, unless it gets -w.
LAUNCHCTL = """\
#!/bin/sh
echo "$@" >> {root}/calls
case "$1 $2" in
    "load -w") [ -e {root}/broken ] || touch {root}/loaded ;;
    "list ") [ ! -e {root}/loaded ] || echo "-	0	com.openssh.sshd" ;;
esac
"""


class PostinstTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        launchctl = self.root / "launchctl"
        launchctl.write_text(LAUNCHCTL.format(root=self.root))
        launchctl.chmod(0o755)

    def install(self, *plists):
        """Runs the script with these plists on the phone. Returns what it prints and the launchctl calls."""
        for plist in plists:
            path = self.root / plist
            path.parent.mkdir(parents=True)
            path.touch()
        script = (ROOT / "EnableSSH/layout/DEBIAN/postinst").read_text()
        script = script.replace("/bin/launchctl", f"{self.root}/launchctl")
        script = script.replace("/System/Library/", f"{self.root}/System/Library/")
        script = script.replace(" /Library/", f" {self.root}/Library/")
        result = subprocess.run(["sh", "-c", script], capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        return result.stdout, (self.root / "calls").read_text().splitlines()

    def test_clears_the_disabled_mark_on_both_copies(self):
        out, calls = self.install(f"System/{PLIST}", PLIST)
        self.assertEqual(calls[:2], [f"load -w {self.root}/System/{PLIST}", f"load -w {self.root}/{PLIST}"])
        self.assertIn("SSH is on", out)

    def test_works_without_the_copy_that_skeuse_adds(self):
        out, calls = self.install(PLIST)
        self.assertEqual(calls[0], f"load -w {self.root}/{PLIST}")
        self.assertIn("SSH is on", out)

    def test_warns_about_the_default_password(self):
        self.assertIn("passwd", self.install(PLIST)[0])

    def test_says_so_when_ssh_stays_off(self):
        (self.root / "broken").touch()
        out, _ = self.install(PLIST)
        self.assertIn("still off", out)
        self.assertNotIn("SSH is on", out)


class PublishTest(unittest.TestCase):
    @unittest.skipUnless(shutil.which("gmake") and THEOS.is_dir(), "needs Theos")
    def test_build_repo_accepts_a_package_without_a_binary(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            shutil.copy(ROOT / "ios6.mk", root)
            shutil.copytree(ROOT / "scripts", root / "scripts")
            shutil.copytree(ROOT / "EnableSSH", root / "EnableSSH", ignore=shutil.ignore_patterns(".theos", "packages"))
            result = subprocess.run([root / "scripts/build-repo.sh", "EnableSSH"], capture_output=True, text=True)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertIn("Package: com.andrewcolumbus.enablessh\n", (root / "docs/Packages").read_text())


if __name__ == "__main__":
    unittest.main()
