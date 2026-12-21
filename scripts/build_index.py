#!/usr/bin/env python3
"""Writes the Cydia index files and web pages for the packages in <repo>/debs.

Usage: scripts/build_index.py docs

Each published package needs its artwork, <Tweak>/icon.png, from scripts/make-icon.sh.
<Tweak>/page.json adds to its page. Every key is optional:

  {"tagline": "One short line. The control file's Description if left out.",
   "how_to": ["Steps, in order."],
   "features": ["What it does."],
   "settings": "Settings \u203a MyTweak",
   "changes": [{"version": "0.1.0", "date": "2026-12-21", "notes": ["First release."]}]}
"""

import bz2
import gzip
import hashlib
import html
import io
import json
import re
import shutil
import struct
import sys
import tarfile
import zlib
from pathlib import Path

# http, because iOS 6 doesn't trust GitHub's certificates.
URL = "http://andrewcolumbus.me/tweaks/"
ADD = f"cydia://url/https://cydia.saurik.com/api/share#?source={URL}"
SOURCE_CODE = "https://github.com/andrewcolumbus/tweaks"
ICON_SIZE = 114
PAGE_KEYS = {"tagline", "how_to", "features", "settings", "changes"}
DEPENDS_NAMES = {"mobilesubstrate": "Cydia Substrate", "preferenceloader": "PreferenceLoader"}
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


def check_icon(path):
    """Raises ValueError unless path is artwork that make-icon.sh finished."""
    fix = "Draw icon.svg, then run scripts/make-icon.sh on it."
    if not path.is_file():
        raise ValueError(f"no artwork: {path} is missing. {fix}")
    data = path.read_bytes()
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        raise ValueError(f"{path} is not a PNG. {fix}")
    width, height, depth, color = struct.unpack(">IIBB", data[16:26])
    if (width, height) != (ICON_SIZE, ICON_SIZE):
        raise ValueError(f"{path} is {width}x{height}, not {ICON_SIZE}x{ICON_SIZE}. {fix}")
    pos, pixels = 8, b""
    while pos < len(data):
        size, kind = struct.unpack(">I4s", data[pos : pos + 8])
        if kind == b"IDAT":
            pixels += data[pos + 8 : pos + 8 + size]
        pos += size + 12
    # Byte 0 is the row's filter, then red, green, blue and alpha of the top left pixel.
    if (depth, color) != (8, 6) or zlib.decompress(pixels)[4] != 0:
        raise ValueError(f"{path} doesn't have rounded corners. {fix}")


def find_tweaks(root):
    """Maps each package name to the folder of the tweak that builds it."""
    return {fields(c.read_text()).get("Package"): c.parent for c in sorted(root.glob("*/control"))}


def read_details(folder):
    path = folder / "page.json"
    if not path.exists():
        return {}
    try:
        details = json.loads(path.read_text())
    except ValueError as error:
        raise ValueError(f"{path}: {error}") from error
    unknown = set(details) - PAGE_KEYS
    if unknown:
        raise ValueError(f"{path}: unknown {sorted(unknown)}, expected {sorted(PAGE_KEYS)}")
    return details


def build(repo, tweaks=None):
    """Builds repo from its debs and from the tweak folders in tweaks, by default repo's parent."""
    repo = Path(repo)
    folders = find_tweaks(Path(tweaks) if tweaks else repo.resolve().parent)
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
        name = info["Package"]
        links = {"Icon": f"assets/icons/{name}.png", "Depiction": f"pkg/{name}/depiction.html"}
        entries.append(
            f"{control}\n"
            + "".join(f"{key}: {URL}{link}\n" for key, link in links.items() if key not in info)
            + f"Filename: debs/{path.name}\n"
            f"Size: {len(deb)}\n"
            f"MD5sum: {hashlib.md5(deb).hexdigest()}\n"
            f"SHA1: {hashlib.sha1(deb).hexdigest()}\n"
            f"SHA256: {hashlib.sha256(deb).hexdigest()}\n"
        )
        packages.append((info, len(deb)))

    latest = {}
    for info, size in packages:
        seen = latest.get(info["Package"])
        if not seen or version_key(info["Version"]) > version_key(seen[0]["Version"]):
            latest[info["Package"]] = (info, size)
    shown = []
    for name, (info, size) in latest.items():
        if name not in folders:
            raise SystemExit(f"{name}: no tweak folder has this package in its control file")
        try:
            check_icon(folders[name] / "icon.png")
            details = read_details(folders[name])
        except ValueError as error:
            raise SystemExit(f"{name}: {error}") from error
        shown.append((info, size, details))
    shown.sort(key=lambda p: title(p[0]).lower())

    text = "\n".join(entries).encode()
    (repo / "Packages").write_bytes(text)
    (repo / "Packages.gz").write_bytes(gzip.compress(text, mtime=0))
    (repo / "Packages.bz2").write_bytes(bz2.compress(text))
    (repo / "Release").write_text(RELEASE)

    icons = repo / "assets" / "icons"
    for made in (icons, repo / "pkg"):
        shutil.rmtree(made, ignore_errors=True)
        made.mkdir(parents=True)
    css = repo / "assets" / "site.css"
    stamp = hashlib.md5(css.read_bytes()).hexdigest()[:8] if css.exists() else ""
    (repo / "index.html").write_text(home_page(shown, stamp))
    for info, size, details in shown:
        name = info["Package"]
        shutil.copyfile(folders[name] / "icon.png", icons / f"{name}.png")
        (repo / "pkg" / name).mkdir()
        for file, in_cydia in (("index.html", False), ("depiction.html", True)):
            (repo / "pkg" / name / file).write_text(package_page(info, size, details, stamp, in_cydia))
    return packages


esc = html.escape


def title(info):
    return info.get("Name", info["Package"])


def tagline(info, details):
    return details.get("tagline") or info.get("Description", "").split("\n")[0]


def group(body, heading=""):
    return (f"<h2>{esc(heading)}</h2>\n" if heading else "") + f'<div class="group">\n{body}</div>\n'


def link(href, label, small="", icon=""):
    classes = "row go" + (" two" if small else "") + (" art" if icon else "")
    small = f"<small>{esc(small)}</small>" if small else ""
    icon = f'<img src="{esc(icon)}" alt="">' if icon else ""
    return f'<a class="{classes}" href="{esc(href)}">{esc(label)}{small}{icon}</a>\n'


def value(label, text):
    return f'<div class="row"><b>{esc(text)}</b>{esc(label)}</div>\n'


def items(tag, lines):
    return f"<{tag}>" + "".join(f"<li>{esc(line)}</li>" for line in lines) + f"</{tag}>"


def card(body):
    return f'<div class="card">{body}</div>\n'


def brand(icon, name, text):
    return group(card(f'<div class="brand"><img src="{esc(icon)}" alt="">{esc(name)}</div><p>{esc(text)}</p>'))


def supported(info):
    """Reads the iOS versions from the firmware lines in Depends."""
    limits = dict(re.findall(r"firmware \((>=|<<) ([\d.]+)\)", info.get("Depends", "")))
    low = limits.get(">=", "6.0")
    if "<<" not in limits:
        return f"{low} or later"
    return f"{low} \u2013 6.1.6" if limits["<<"].startswith("7") else f"{low} to before {limits['<<']}"


def depends(info):
    """Names what else must be installed. Firmware is a version of iOS, shown separately."""
    names = [d.split("(")[0].strip() for d in info.get("Depends", "").split(",")]
    return [DEPENDS_NAMES.get(n, n) for n in names if n and n != "firmware"]


def home_page(shown, stamp):
    rows = "".join(
        link(f"pkg/{info['Package']}/index.html", title(info), tagline(info, details),
             f"assets/icons/{info['Package']}.png")
        for info, _, details in shown
    )
    body = (
        brand("assets/repo.png", "Tweaks", "Homemade tweaks for jailbroken iOS 6 devices, by Andrew Columbus.")
        + group(
            link(ADD, "Add to Cydia", icon="assets/cydia.png")
            + f'<div class="row two">Source<small>{esc(URL)}</small></div>\n'
        )
        + '<p class="note">Or type the source into Cydia: go to Sources, tap Edit, then Add.</p>\n'
        + group(rows, "Packages")
        + group(link("http://andrewcolumbus.me/", "Andrew Columbus") + link(SOURCE_CODE, "Source code"), "More")
        + group(
            link("https://mbucc9000.github.io/slopkit/", "slopkit", "This site's layout follows theirs.")
            + link("http://lululab.net/", "lululab", "The look that slopkit follows."),
            "Credits",
        )
    )
    return page("Tweaks for iOS 6", '<div class="bar"><h1>Tweaks</h1></div>\n', body, "", stamp)


def package_page(info, size, details, stamp, in_cydia):
    """Returns a package's page. Cydia shows its own bar and install button, so its copy has neither."""
    name, changes = title(info), details.get("changes", [])
    body = brand(f"../../assets/icons/{info['Package']}.png", name, tagline(info, details))
    if not in_cydia:
        body += group(
            link(f"cydia://package/{info['Package']}", "Open in Cydia", icon="../../assets/cydia.png")
            + link(ADD, "Add this source to Cydia"),
            "Install",
        )
    if details.get("how_to"):
        body += group(card(items("ol", details["how_to"])), "How to use")
    if details.get("features"):
        body += group(card(items("ul", details["features"])), "What it does")
    if details.get("settings"):
        body += group(f'<div class="row">{esc(details["settings"])}</div>\n', "Settings")
    body += group(value("iOS", supported(info)) + value("Processor", "32-bit (armv7)"), "Compatibility")
    facts = value("Version", info["Version"])
    if changes:
        facts += value("Updated", changes[0]["date"])
    facts += value("Size", f"{max(1, round(size / 1024))} KB")
    if info.get("Section"):
        facts += value("Section", info["Section"])
    body += group(facts, "Package") + f'<p class="note">{esc(info["Package"])}</p>\n'
    if depends(info):
        body += group("".join(f'<div class="row">{esc(d)}</div>\n' for d in depends(info)), "Needs")
    notes = "".join(
        group(card(f'<p class="version">{esc(c["version"])} <span>\u2014 {esc(c["date"])}</span></p>' + items("ul", c["notes"])))
        for c in changes
    )
    body += f"<h2>Release notes</h2>\n{notes}" if notes else ""
    bar = "" if in_cydia else (
        f'<div class="bar"><a class="back" href="../../index.html"><span>Tweaks</span></a><h1>{esc(name)}</h1></div>\n'
    )
    return page(f"{name} for iOS 6", bar, body, "../../", stamp)


def page(name, bar, body, root, stamp):
    # The empty ontouchstart is what makes :active rows turn blue in iOS Safari.
    return f"""<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{esc(name)}</title>
<link rel="icon" type="image/png" href="{root}assets/repo.png">
<link rel="apple-touch-icon-precomposed" href="{root}CydiaIcon.png">
<link rel="stylesheet" href="{root}assets/site.css?{stamp}">
</head>
<body ontouchstart="">
{bar}<div class="page">
{body}</div>
</body>
</html>
"""


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    for info, _ in build(sys.argv[1]):
        print(f"  {info['Package']} {info['Version']}")
