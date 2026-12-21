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

Run `check-ios6.sh` before installing. A clean build does not prove that a binary loads on iOS 6.

## Connecting a device

The device needs OpenSSH and Cydia Substrate (`mobilesubstrate`) from Cydia.

1. In another terminal: `iproxy 2222:22` (USB). For Wi-Fi, edit `ssh_config`.
2. Change the default root password (`alpine`): `ssh -F ssh_config ios6 passwd`
3. Optional, to stop typing it. The key must be RSA, because iOS 6 has no ed25519:
   `ssh-keygen -t rsa -b 2048 -f ~/.ssh/id_rsa_ios6`, then
   `ssh -F ssh_config ios6 'mkdir -p ~/.ssh && cat >> ~/.ssh/authorized_keys' < ~/.ssh/id_rsa_ios6.pub`

## Publishing to the Cydia repo

The repo is `docs/`, served by GitHub Pages at **http://andrewcolumbus.me/tweaks/**.

1. Raise `Version` in the tweak's `control` file. A published version is never rebuilt.
2. Run `scripts/build-repo.sh`. It builds and checks new versions, then rewrites the index.
3. Commit and push. Tag the release, for example `HelloSix-v0.0.1`.

- Never edit `Packages*`, `Release` or `index.html` by hand. `scripts/build_index.py` writes them.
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
