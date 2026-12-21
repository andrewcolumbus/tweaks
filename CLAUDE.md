# iOS 6 tweaks

Theos tweaks for jailbroken iOS 6 devices, built on Apple silicon without Xcode.

## Commands

Run these from a tweak's folder, such as `HelloSix/`. Use `gmake`, not the old `make` in macOS.

| Task | Command |
|------|---------|
| Build a package | `gmake package` |
| Release build | `gmake clean package FINALPACKAGE=1` |
| Check it is safe for iOS 6 | `../scripts/check-ios6.sh packages/<file>.deb` |
| Install and restart SpringBoard | `gmake package install` |
| Start a new tweak | `scripts/new-tweak.sh MyTweak [bundle-to-hook]` (from the root) |
| Finish a tweak's artwork | `scripts/make-icon.sh MyTweak/icon.svg` (from the root) |

Run `check-ios6.sh` before installing. A clean build does not prove that a binary loads on iOS 6.

## Artwork (rule, 2026-12-21)

**Every tweak and app needs its own iOS 6 style artwork.** It isn't finished without it, and
`build-repo.sh` won't publish it.

1. Draw `<Tweak>/icon.svg`: a square with `viewBox="0 0 114 114"`, filled to its edges. Use a vertical
   gradient, lighter at the top, and one bold object that shows what the tweak does. Give the object
   its own light gradient and a soft shadow below it.
2. Run `scripts/make-icon.sh <Tweak>/icon.svg`. It writes `icon.png` and adds the rounded corners,
   gloss and bevel, so leave those out of the SVG.
3. Look at the PNG, also at 29 pixels. The object must still be easy to recognize.
4. Commit both files. `HelloSix/icon.svg` is an example.

`ios6.mk` puts `icon.png` in the package and adds the `Icon` line to its control file. Cydia only shows
icons that are files on the phone, so a tweak's icon appears in its lists once it is installed.

- Don't use flat or iOS 7 style art, thin lines, emoji, another tweak's icon or a company's logo.
- For a settings pane or an app, make the other sizes from the same SVG:
  `scripts/make-icon.sh <Tweak>/icon.svg 58 <path>/icon@2x.png`. Settings uses 29 and 58. Apps use 57
  and 114, with `UIPrerenderedIcon` set to true so that iOS doesn't add a second gloss.

## Connecting a device

The device needs OpenSSH and Cydia Substrate (`mobilesubstrate`) from Cydia.

1. In another terminal: `iproxy 2222:22` (USB). For Wi-Fi, edit `ssh_config`.
2. Change the default root password (`alpine`): `ssh -F ssh_config ios6 passwd`
3. Optional, to stop typing it. The key must be RSA, because iOS 6 has no ed25519:
   `ssh-keygen -t rsa -b 2048 -f ~/.ssh/id_rsa_ios6`, then
   `ssh -F ssh_config ios6 'mkdir -p ~/.ssh && cat >> ~/.ssh/authorized_keys' < ~/.ssh/id_rsa_ios6.pub`

## Publishing to the Cydia repo

The repo is `docs/`, served by GitHub Pages at **http://andrewcolumbus.me/tweaks/**.

1. Raise `Version` in the tweak's `control` file. A published version is never rebuilt. **Every tweak and
   app starts at 1.0** (rule, 2026-12-21), and `build-repo.sh` refuses anything lower.
2. Add the release to `changes` in the tweak's `page.json`, newest first. That file also holds the rest
   of its page: `tagline`, `how_to`, `features` and `settings`. See `HelloSix/page.json`.
3. Run `scripts/build-repo.sh <Tweak>`. It builds and checks new versions, then rewrites the index and
   site. Without a name it builds every tweak in the folder, including unfinished ones.
4. Commit and push. Tag the release, for example `HelloSix-v1.0`.

- Never edit `Packages*`, `Release`, `index.html`, `pkg/` or `assets/icons/` by hand.
  `scripts/build_index.py` writes them. The site's look is in `docs/assets/site.css`, and its own icons
  come from `artwork/`.
- Pages must work in Safari on iOS 6: no flexbox, grid, CSS variables or scripts.
- Give out the `http://` address, and leave "Enforce HTTPS" off for this repo and for
  `andrewcolumbus.github.io`, which owns the domain. iOS 6 doesn't trust GitHub's certificates.
- GitHub caches files for 10 minutes, so an update can take that long to appear in Cydia.

Tests: `python3 -m unittest discover tests`. Lint: `shellcheck scripts/*.sh`.

## Why the toolchain is unusual

- **Linker:** Xcode 27 removed `ld-classic`. The new linker makes armv7 binaries that crash on iOS 5
  and 6 (https://theos.dev/docs/32-bit-deployment). `scripts/build-ld64.sh` builds Apple's classic
  ld64 into `~/theos/toolchain`, and `ios6.mk` tells Theos to link with it.
- **SDK:** iOS 6.0, installed by `scripts/install-sdk.sh`. Don't switch to the 9.3 SDK Theos offers.
  It puts classes such as `NSURLRequest` in frameworks where iOS 6 doesn't have them, and it lets
  you call newer APIs that crash on iOS 6. With the 6.0 SDK those are build errors.
- **ARC:** use `<Tweak>_CFLAGS = -fobjc-arc`. Never add it to `LDFLAGS`: the linker would then need
  `libarclite`, which Apple removed.
- **Frameworks:** list every framework a tweak uses in `<Tweak>_FRAMEWORKS`.
- **C++:** `.xm` files and C++ language features work. Standard library headers (`<string>`,
  `<vector>`) don't, because the SDK's copy is incomplete.
- **`libroot` warning:** `.xm` tweaks print "built for newer iOS version (7.0)". It is harmless: that
  code only calls functions iOS 6 has.
- **Packages** use gzip, because the dpkg on iOS 6 can't read xz.

## Rebuilding the setup on another Mac

1. `brew install ldid make cmake libimobiledevice`
2. `git clone --recursive https://github.com/theos/theos.git ~/theos`
3. `scripts/install-sdk.sh`
4. `scripts/build-ld64.sh`

Shared settings belong in `ios6.mk`, not in a tweak's Makefile.
