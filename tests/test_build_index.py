"""Run with: python3 -m unittest discover tests"""

import bz2
import gzip
import hashlib
import io
import sys
import tarfile
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent.parent / "scripts"))
import build_index  # noqa: E402


def tar_gz(name, data):
    out = io.BytesIO()
    with tarfile.open(fileobj=out, mode="w:gz") as tar:
        info = tarfile.TarInfo(name)
        info.size = len(data)
        tar.addfile(info, io.BytesIO(data))
    return out.getvalue()


def make_deb(version="1.0", data_name="data.tar.gz", description="Does <things>."):
    control = (
        f"Package: com.example.a\nName: Example\nVersion: {version}\n"
        f"Architecture: iphoneos-arm\nDescription: {description}\n"
    ).encode()
    deb = b"!<arch>\n"
    for name, data in (
        ("debian-binary", b"2.0\n"),
        ("control.tar.gz", tar_gz("./control", control)),
        (data_name, b"odd"),  # an odd length, so padding is exercised
    ):
        deb += f"{name:<16}{0:<12}{0:<6}{0:<6}{100644:<8}{len(data):<10}`\n".encode() + data
        deb += b"\n" * (len(data) % 2)
    return deb


class BuildIndexTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.repo = Path(tmp.name)
        (self.repo / "debs").mkdir()

    def add(self, name, **kwargs):
        deb = make_deb(**kwargs)
        (self.repo / "debs" / name).write_bytes(deb)
        return deb

    def test_entry_describes_the_package_file(self):
        deb = self.add("a.deb")
        build_index.build(self.repo)
        entry = build_index.fields((self.repo / "Packages").read_text())
        self.assertEqual(entry["Package"], "com.example.a")
        self.assertEqual(entry["Filename"], "debs/a.deb")
        self.assertEqual(entry["Size"], str(len(deb)))
        self.assertEqual(entry["MD5sum"], hashlib.md5(deb).hexdigest())
        self.assertEqual(entry["SHA256"], hashlib.sha256(deb).hexdigest())

    def test_compressed_indexes_match_the_plain_one(self):
        self.add("a.deb")
        build_index.build(self.repo)
        plain = (self.repo / "Packages").read_bytes()
        self.assertEqual(gzip.decompress((self.repo / "Packages.gz").read_bytes()), plain)
        self.assertEqual(bz2.decompress((self.repo / "Packages.bz2").read_bytes()), plain)

    def test_versions_are_separate_entries_but_page_shows_the_newest(self):
        self.add("a9.deb", version="1.9.0")
        self.add("a10.deb", version="1.10.0")
        build_index.build(self.repo)
        entries = (self.repo / "Packages").read_text().strip().split("\n\n")
        self.assertEqual(len(entries), 2)
        page = (self.repo / "index.html").read_text()
        self.assertIn("1.10.0", page)
        self.assertNotIn("1.9.0", page)

    def test_page_escapes_descriptions(self):
        self.add("a.deb")
        build_index.build(self.repo)
        self.assertIn("Does &lt;things&gt;.", (self.repo / "index.html").read_text())

    def test_refuses_packages_ios_6_cannot_unpack(self):
        self.add("a.deb", data_name="data.tar.xz")
        with self.assertRaises(SystemExit) as caught:
            build_index.build(self.repo)
        self.assertIn("gzip", str(caught.exception))


if __name__ == "__main__":
    unittest.main()
