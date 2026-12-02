# STATE — k3browser (2026-12-02, kenos-pc)

## Set up
- Repo `~/k3browser`, branch `feat/initial` (not merged to `main`). Plan: `PLAN.md`. APK facts: `FACTS.md`.
- `setup.sh` — user-local tools in `tools/` (adb, build-tools r37, apktool 3.0.3, jadx 1.5.7, platform 37.2 `android.jar`) and the official APK `apk/Vivaldi.8.3.4192.96_arm64-v8a.apk`.
- `repack.sh` — builds `out/k3browser.apk`: package `com.k3nox.k3browser`, label "k3browser", debuggable, own signing key. `./repack.sh install` puts it on the phone (asks first).
- `dev-setup.sh` + `inject.py` — flags file, DevTools forward, script injection over CDP, proxy. Target app via `K3V_PKG`.
- Signing key: `keys/k3vivaldi.keystore`, password in `keys/ks.pass` (mode 600, gitignored). Not in Bitwarden: no Bitwarden CLI on this host.
- Source tarball: `src/vivaldi-source_8.3.4191.tar.xz` (2.5 GB). Spike notes: `work/spike-c/spike-c.md`.

## Status quo
Works (checked on the PC):
- `./setup.sh --check` → `OK`; second run skips every step.
- `./repack.sh` → `OK` in about 15 s; signature verifies, 16 KB alignment holds, `libchrome.so` stays uncompressed, badging shows the new package and `application-debuggable`.
- `shellcheck` is clean on all three scripts; `inject.py` compiles.

Works on the phone (S25 Ultra, adb over Wi-Fi 192.168.178.156:5555, 2026-12-02):
- `adb install` → Success; k3browser starts (first-run screen), no crash; stock `com.vivaldi.browser` is still installed.
- `run-as com.k3nox.k3browser id` returns a uid (debuggable).
- `flags set --user-agent=K3TEST` → DevTools `/json/version` reports `K3TEST`; logcat shows the flags line. Because the build is debuggable, no debug-app setting is needed.
- `devtools` forwards `chrome_devtools_remote`; `inject --once` changed the page title.
- `chrome://flags` and `vivaldi://flags` both load the Experiments page.

Not tested:
- The proxy command and traffic inspection with a user CA.
- `dev-setup.sh` against stock Vivaldi (needs the debug-app path).
- Sync, sign-in and push in k3browser.
- adb is not reachable on the Tailscale IP, only on Wi-Fi.

Findings:
- The stock APK already trusts user CAs (`networkSecurityConfig`), so no `netsec` patch exists.
- Flags file is `/data/local/tmp/chrome-command-line`; a release build reads it when the app is the debug app, a debuggable build always.
- Source build of Vivaldi Android: no-go. `chromium/chrome/android/java` imports 102 `org.vivaldi.browser.*` classes, and the tarball ships only 11 `org/vivaldi` Java files. Vivaldi's Android UI code is not published.
- Extensions: `enable_extensions = !is_android`. Extension support on Android exists only as `enable_desktop_android_extensions = is_desktop_android`, an experimental Chromium build mode, not a Vivaldi feature. It cannot be added to the Vivaldi APK.

## Open TODOs
1. Keno: finish the first-run screens in k3browser on the phone (terms are yours to accept).
2. Keno decides how to get extensions: a browser that already has them, or an experimental Chromium desktop-Android build (150–200 GB, hours, not Vivaldi).
3. Theme: put icon and colour files in `patches/res/` (the overlay step copies them); none made yet.
4. Optional: move the keystore password to Bitwarden as `k3vivaldi-signing-k3nox`.
5. The source tarball's checksum could not be verified (the page's checksum link is empty). The tarball can be removed if the source route stays closed (Keno's yes needed).
