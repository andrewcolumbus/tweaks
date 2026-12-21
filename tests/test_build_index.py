"""Run with: python3 -m unittest discover tests"""

import bz2
import gzip
import hashlib
import io
import json
import struct
import subprocess
import sys
import tarfile
import tempfile
import unittest
import zlib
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


def make_png(size=114, corner_alpha=0):
    """A one-color image whose first pixel has the given alpha."""
    rows = b"".join(b"\0" + bytes([9, 9, 9, corner_alpha if y == 0 else 255]) + b"\t\t\t\xff" * (size - 1) for y in range(size))
    out = b"\x89PNG\r\n\x1a\n"
    for kind, data in (
        (b"IHDR", struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0)),
        (b"IDAT", zlib.compress(rows)),
        (b"IEND", b""),
    ):
        out += struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
    return out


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
        self.repo = Path(tmp.name) / "docs"
        self.tweak = Path(tmp.name) / "Example"
        (self.repo / "debs").mkdir(parents=True)
        self.tweak.mkdir()
        (self.tweak / "control").write_text("Package: com.example.a\n")
        (self.tweak / "icon.png").write_bytes(make_png())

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
        page = (self.repo / "pkg" / "com.example.a" / "index.html").read_text()
        self.assertIn("1.10.0", page)
        self.assertNotIn("1.9.0", page)

    def assert_refused(self, reason):
        with self.assertRaises(SystemExit) as caught:
            build_index.build(self.repo)
        self.assertIn(reason, str(caught.exception))

    def test_refuses_a_package_without_artwork(self):
        self.add("a.deb")
        (self.tweak / "icon.png").unlink()
        self.assert_refused("no artwork")
        self.assertFalse((self.repo / "Packages").exists())

    def test_refuses_artwork_that_make_icon_did_not_finish(self):
        self.add("a.deb")
        (self.tweak / "icon.png").write_bytes(make_png(size=57))
        self.assert_refused("57x57")
        (self.tweak / "icon.png").write_bytes(make_png(corner_alpha=255))
        self.assert_refused("rounded corners")

    def test_artwork_is_on_the_site_and_in_the_index(self):
        self.add("a.deb")
        build_index.build(self.repo)
        icon = "assets/icons/com.example.a.png"
        self.assertEqual((self.repo / icon).read_bytes(), make_png())
        self.assertIn(icon, (self.repo / "index.html").read_text())
        entry = build_index.fields((self.repo / "Packages").read_text())
        self.assertEqual(entry["Icon"], build_index.URL + icon)

    def test_package_page_shows_details(self):
        self.add("a.deb", version="1.2.0")
        change = {"version": "1.2.0", "date": "2026-01-02", "notes": ["Fixes <b>."]}
        (self.tweak / "page.json").write_text(json.dumps({"how_to": ["Swipe."], "changes": [change]}))
        build_index.build(self.repo)
        folder = self.repo / "pkg" / "com.example.a"
        for name in ("index.html", "depiction.html"):
            page = (folder / name).read_text()
            for text in ("Example", "<li>Swipe.</li>", "1.2.0", "2026-01-02", "Fixes &lt;b&gt;."):
                self.assertIn(text, page)
        # Cydia draws its own bar and install button.
        self.assertIn("cydia://package/com.example.a", (folder / "index.html").read_text())
        self.assertNotIn("cydia://", (folder / "depiction.html").read_text())

    def test_refuses_unknown_page_details(self):
        self.add("a.deb")
        (self.tweak / "page.json").write_text('{"howto": []}')
        self.assert_refused("howto")

    def test_reads_ios_versions_and_other_needs_from_depends(self):
        info = {"Depends": "mobilesubstrate, firmware (>= 6.0), firmware (<< 7.0)"}
        self.assertEqual(build_index.supported(info), "6.0 \u2013 6.1.6")
        self.assertEqual(build_index.depends(info), ["Cydia Substrate"])
        self.assertEqual(build_index.supported({"Depends": "firmware (>= 6.0)"}), "6.0 or later")

    def test_page_escapes_descriptions(self):
        self.add("a.deb")
        build_index.build(self.repo)
        self.assertIn("Does &lt;things&gt;.", (self.repo / "index.html").read_text())

    def test_refuses_packages_ios_6_cannot_unpack(self):
        self.add("a.deb", data_name="data.tar.xz")
        with self.assertRaises(SystemExit) as caught:
            build_index.build(self.repo)
        self.assertIn("gzip", str(caught.exception))

    def test_every_published_tweak_has_finished_artwork(self):
        root = Path(__file__).parent.parent
        folders = build_index.find_tweaks(root)
        for deb in (root / "docs" / "debs").glob("*.deb"):
            package = build_index.fields(build_index.read_control(deb.read_bytes()))["Package"]
            with self.subTest(package):
                build_index.check_icon(folders[package] / "icon.png")


CHROME = Path("/Applications/Google Chrome.app/Contents/MacOS/Google Chrome")


@unittest.skipUnless(CHROME.exists(), "make-icon.sh draws with Google Chrome")
class MakeIconTest(unittest.TestCase):
    def test_square_artwork_becomes_a_finished_icon(self):
        with tempfile.TemporaryDirectory() as tmp:
            svg = Path(tmp) / "icon.svg"
            svg.write_text('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 114 114"><rect width="114" height="114" fill="#06c"/></svg>')
            script = Path(__file__).parent.parent / "scripts" / "make-icon.sh"
            subprocess.run([script, svg], check=True, capture_output=True)
            build_index.check_icon(Path(tmp) / "icon.png")


if __name__ == "__main__":
    unittest.main()
