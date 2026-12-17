# k3browser

A personal, developer-oriented build of the Vivaldi browser for Android.
k3browser is the official Vivaldi APK, repacked: new package id, debuggable, own signing key.
It installs next to the stock Vivaldi app.

## Source and credit
k3browser is not an original browser. All browser code belongs to its authors:

- **Vivaldi** — Vivaldi Technologies AS, <https://vivaldi.com>.
  - Input APK: the official `Vivaldi.<version>_arm64-v8a.apk` from <https://downloads.vivaldi.com> (linked on <https://vivaldi.com/android/>).
  - Published source: <https://vivaldi.com/source/> (`vivaldi-source_<version>.tar.xz`).
    That source holds Vivaldi's changes to Chromium. It does not hold Vivaldi's Android UI code, so k3browser cannot be built from source.
- **Chromium** — The Chromium Authors, <https://www.chromium.org>, BSD-style licence.

Vivaldi's own UI code is proprietary. Therefore:

- This repository holds only scripts and notes. It holds no Vivaldi code and no APK (`apk/`, `out/`, `src/`, `work/` are gitignored).
- The built APK is for personal use on your own devices. Do not redistribute it.
- k3browser is not affiliated with or endorsed by Vivaldi Technologies. "Vivaldi" is their trademark.

## Use
| Script | Job |
|---|---|
| `./setup.sh` | Install the tools into `tools/` and download the official APK. `--check` only verifies. |
| `./repack.sh` | Build `out/k3browser.apk` (package `com.k3nox.k3browser`). `install` puts it on the phone. |
| `./dev-setup.sh` | Over adb: command-line flags, DevTools forward, script injection, proxy. See the file header. |

`dev-setup.sh` targets stock Vivaldi by default. For k3browser: `K3V_PKG=com.k3nox.k3browser ./dev-setup.sh status`.

Use the proxy and injection features only on your own device and on targets you are allowed to test.

## Limits
- No extensions: Chromium turns them off for Android, and a repack cannot add them.
- No auto-update: run `./setup.sh` (after removing the old APK) and `./repack.sh` for each new release.
- Sync, Google sign-in and push can fail, because the package id and signature differ.

## Requirements
- Linux or macOS, `java`, `adb` (for the phone)
- A phone with USB debugging on, for `repack.sh install` and `dev-setup.sh`
- The signing keystore in `keys/` (gitignored - never committed)

## Layout
| Path | What |
|---|---|
| `setup.sh`, `repack.sh`, `dev-setup.sh` | the three workflows above |
| `inject.py` | run a JS file in every page over the DevTools protocol |
| `patches/` | smali patches applied during the repack |
| `keys/` | signing material (gitignored) |
| `tools/`, `work/`, `out/`, `apk/`, `src/` | toolchain and build output (gitignored) |

## More
- `STATE.md` - current status and open TODOs.
- `FACTS.md` - facts read from the APK.
- `PLAN.md` - the original plan.
