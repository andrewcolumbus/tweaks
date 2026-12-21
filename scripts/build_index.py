#!/usr/bin/env python3
"""Writes the Cydia index files and web page for the packages in <repo>/debs.

Usage: scripts/build_index.py docs
"""

import bz2
import gzip
import hashlib
import html
import io
import sys
import tarfile
from pathlib import Path

URL = "http://andrewcolumbus.me/tweaks/"
RELEASE = """\
Origin: Andrew Columbus
Label: Andrew Columbus
Suite: stable
Version: 1.0
Codename: ios
Architectures: iphoneos-arm
Components: main
Description: Tweaks for iOS 6
"""


def ar_members(data):
    """Yields (name, contents) for each file in an ar archive, which is what a .deb is."""
    if data[:8] != b"!<arch>\n":
        raise ValueError("not a .deb file")
    pos = 8
    while pos + 60 <= len(data):
        header = data[pos : pos + 60]
        name = header[:16].decode().strip().rstrip("/")
        size = int(header[48:58])
        yield name, data[pos + 60 : pos + 60 + size]
        pos += 60 + size + size % 2


def read_control(deb):
    """Returns the package's control text."""
    members = dict(ar_members(deb))
    # iOS 6's dpkg can't unpack xz or zstd, so refuse to publish them.
    if "control.tar.gz" not in members or "data.tar.gz" not in members:
        raise ValueError(f"must be packed with gzip, found {sorted(members)}")
    with tarfile.open(fileobj=io.BytesIO(members["control.tar.gz"])) as tar:
        for member in tar:
            if member.name.lstrip("./") == "control":
                return tar.extractfile(member).read().decode().strip()
    raise ValueError("no control file")


def fields(control):
    """Parses control text. Continuation lines are joined to the field above."""
    out, key = {}, None
    for line in control.splitlines():
        if line[:1] in " \t" and key:
            out[key] += "\n" + line.strip()
        elif ":" in line:
            key, value = line.split(":", 1)
            out[key] = value.strip()
    return out


def version_key(version):
    """Orders plain dotted versions such as 1.10.0 above 1.9.0."""
    return [int(p) if p.isdigit() else -1 for p in version.replace("-", ".").split(".")]


def build(repo):
    repo = Path(repo)
    entries, packages = [], []
    for path in sorted((repo / "debs").glob("*.deb")):
        deb = path.read_bytes()
        try:
            control = read_control(deb)
        except ValueError as error:
            raise SystemExit(f"{path.name}: {error}") from error
        info = fields(control)
        for required in ("Package", "Version", "Architecture"):
            if not info.get(required):
                raise SystemExit(f"{path.name}: control has no {required}")
        entries.append(
            f"{control}\n"
            f"Filename: debs/{path.name}\n"
            f"Size: {len(deb)}\n"
            f"MD5sum: {hashlib.md5(deb).hexdigest()}\n"
            f"SHA1: {hashlib.sha1(deb).hexdigest()}\n"
            f"SHA256: {hashlib.sha256(deb).hexdigest()}\n"
        )
        packages.append((info, path.name))

    text = "\n".join(entries).encode()
    (repo / "Packages").write_bytes(text)
    (repo / "Packages.gz").write_bytes(gzip.compress(text, mtime=0))
    (repo / "Packages.bz2").write_bytes(bz2.compress(text))
    (repo / "Release").write_text(RELEASE)
    (repo / "index.html").write_text(page(packages))
    return packages


def page(packages):
    latest = {}
    for info, name in packages:
        seen = latest.get(info["Package"])
        if not seen or version_key(info["Version"]) > version_key(seen[0]["Version"]):
            latest[info["Package"]] = (info, name)
    rows = "".join(
        f'<li><a href="debs/{html.escape(name)}">'
        f"<b>{html.escape(info.get('Name', info['Package']))}</b>"
        f"<i>{html.escape(info['Version'])}</i>"
        f"<span>{html.escape(info.get('Description', ''))}</span></a></li>\n"
        for info, name in sorted(latest.values(), key=lambda p: p[0].get("Name", p[0]["Package"]).lower())
    )
    return PAGE.replace("{{url}}", html.escape(URL)).replace("{{rows}}", rows)


# Plain enough for Safari on iOS 6: no flexbox, variables or scripts.
PAGE = """\
<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Andrew Columbus: tweaks for iOS 6</title>
<style>
body { margin: 0; background: #c5ccd4; color: #222; font: 16px/1.4 Helvetica, Arial, sans-serif;
  background-image: -webkit-linear-gradient(left, #cbd2d8 5px, #c5ccd4 5px);
  background-image: linear-gradient(90deg, #cbd2d8 5px, #c5ccd4 5px); background-size: 7px 7px; }
main { display: block; max-width: 480px; margin: 0 auto; padding: 20px 10px 40px; }
h1 { margin: 0 10px 4px; font-size: 22px; color: #35404f; text-shadow: 0 1px 0 #fff; }
h2 { margin: 26px 10px 8px; font-size: 17px; color: #46525f; text-shadow: 0 1px 0 #fff; }
p { margin: 0 10px; color: #46525f; text-shadow: 0 1px 0 #fff; }
ul, ol { margin: 0; padding: 0; list-style: none; background: #fff; border: 1px solid #a5abb2;
  border-radius: 10px; overflow: hidden; }
li { border-top: 1px solid #d5d8dc; padding: 11px 12px; }
li:first-child { border-top: 0; }
ul li { padding: 0; }
a { display: block; padding: 11px 12px; color: #222; text-decoration: none; }
a:active, a:focus { background: #2a6fdb; color: #fff; }
i { float: right; font-style: normal; color: #385487; }
span { display: block; font-size: 14px; color: #666; }
a:active i, a:active span, a:focus i, a:focus span { color: #fff; }
code { font: bold 14px Menlo, Courier, monospace; word-wrap: break-word; }
</style>
</head>
<body>
<main>
<h1>Tweaks for iOS 6</h1>
<p>By Andrew Columbus. For jailbroken devices.</p>
<h2>Add to Cydia</h2>
<ol>
<li>Open Cydia and go to Sources.</li>
<li>Tap Edit, then Add.</li>
<li>Enter <code>{{url}}</code></li>
</ol>
<h2>Packages</h2>
<ul>
{{rows}}</ul>
</main>
</body>
</html>
"""


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    for info, _ in build(sys.argv[1]):
        print(f"  {info['Package']} {info['Version']}")
