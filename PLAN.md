# K3VIVALDI — customised Vivaldi for Android (personal use)

## Context
Keno wants a power-user Vivaldi on his phone (S25 Ultra, arm64): dev options, debugging,
theming, flags, script injection, and traffic inspection of his own device for authorised
security work. He chose a mix of all three routes. They run cheapest first; each is useful alone.

- Host: kenos-pc (Fedora, 24 cores, 31 GB RAM mostly in use, `/home` 377 GB free, `/mnt/fast` 93 % full).
- Missing tools: adb, apktool, apksigner, zipalign, jadx, gn. Java 25 and ninja exist.
- Project folder: `~/k3vivaldi` (new git repo, work on branch `feat/initial`, not on main).
- Newest release found: Vivaldi 8.3 (source tarball `vivaldi-source_8.3.4191.tar.xz`, 2026-10-28, about 2.4 GB).
- Licence: Vivaldi UI code is proprietary. The output is for Keno's own devices. No redistribution, no patched binaries in a public repo.

Web research answered only part of the questions. Phase 0 reads the open facts from the real APK, which is the better source.

## What each want maps to
| Want | Where |
|---|---|
| Dev options, flags | Phase A `flags`, Phase B `debuggable` + `defaults` |
| Debugging, dev work | Phase A `devtools` (full desktop DevTools on the phone's tabs) |
| Injecting scripts | Phase A `inject` (tethered, needs USB or wireless adb). Untethered userscripts need Phase C |
| OSINT / white-hat traffic work | Phase A `proxy` + user CA (own device, authorised targets) |
| Theming, customisation | Phase B `theme` (icon, colours, name). Deep UI changes need Phase C |
| New functionality | Phase C only |

## Non-goals
- No extension support by repack (not possible).
- No change to the stock Vivaldi install or its data. The patched build installs side by side.
- No root, no bootloader unlock.

## Phase 0 — toolchain and fact check (`setup.sh`)
User-local installs into `~/k3vivaldi/tools`, no root. Approval of this plan covers these downloads:
- `dl.google.com`: `platform-tools-latest-linux.zip` (adb) and `commandlinetools-linux` → `sdkmanager "build-tools;<latest>"` (apksigner, zipalign, aapt2).
- `github.com/iBotPeaches/Apktool` release jar and `github.com/skylot/jadx` release zip, checksums checked.
- Vivaldi arm64 APK from the link on `vivaldi.com/download` (Vivaldi's own host). If there is no direct APK, pull the installed one: `adb shell pm path` + `adb pull`.

Then write `FACTS.md` from the APK itself:
- Package name, version, Chromium version, single APK or splits (`aapt2 dump badging`).
- Signing certificate digest (`apksigner verify --print-certs`).
- Name of the command-line file and when it is read (jadx: `CommandLineInitUtil`, `COMMAND_LINE_FILE`).
- Rename blockers: provider authorities, custom `<permission>` names, `<uses-static-library>` (Trichrome-style, pinned to the certificate), signature or integrity checks.

## Phase A — option 2: stock Vivaldi dev setup (`dev-setup.sh`)
No patching. Works on the installed app. Every subcommand is reversible:
- `flags on|off` — write/remove the command-line file in `/data/local/tmp/` (Chromium default `chrome-command-line`; real name from FACTS.md). `on` runs `am set-debug-app --persistent <pkg>`; `off` runs `am clear-debug-app`. Fallback: the `chrome://flags` switch "Enable command line on non-rooted devices". Force-stop the app after each change.
- `devtools` — find the socket with `adb shell cat /proc/net/unix | grep devtools_remote`, then `adb forward tcp:9222 localabstract:<socket>`.
- `inject FILE.js` — over the forwarded socket, register the script with CDP `Page.addScriptToEvaluateOnNewDocument` for open tabs. Small Python script, standard library + `websockets`.
- `proxy on|off HOST:PORT` — default: add `--proxy-server=` to the flags file (browser only). `--global` opt-in uses `settings put global http_proxy`; `off` writes `:0` so the phone does not stay offline.
- `status` — show the state of all of the above.
The script prints the adb commands and asks once per run, because they change the phone.
CA step (manual, Keno): install the proxy's CA as a user certificate in Android settings.

## Phase B — option 1: repacked build (`repack.sh` + `patches/`)
Pipeline: verify APK → `apktool d` → patches → `apktool b` → zipalign → sign → `adb install`.
Each patch is one small idempotent script with an on/off switch in `config.env`:
1. `debuggable` — `android:debuggable="true"`.
2. `rename` — package id `com.k3nox.vivaldi`, label "K3 Vivaldi"; rename provider authorities and custom permissions found in FACTS.md.
3. `netsec` — `network_security_config.xml` that trusts user CAs. Skip it if gate G4 already passes on stock.
4. `theme` — launcher icon, accent colours, splash from `res/`.
5. `defaults` — command-line flags baked in (list in `config.env`).

Split APKs: if FACTS.md shows splits, patch the base, re-sign every split with the same key, and install with `adb install-multiple`.
Static library: if the APK needs a certificate-pinned shared library, the repack cannot load it. Then Phase B stops with a report and the work moves to Phase C.
Signing: a local keystore made with `keytool`, for this build only. Its password goes to Bitwarden as `k3vivaldi-signing-k3nox`. Approval of this plan covers creating that key.
Loop limit: three failed rounds on the same error end the phase with a report.
README states the limits: no auto-update, rerun `repack.sh` per release, sync / Google sign-in / push can fail under a new signature.

## Phase C — option 3: source build (spike first)
Spike, read-only, about 1 hour:
- Download the 2.4 GB tarball from `vivaldi.com/source` and list it without a full unpack. Confirm the Android target (`chrome/android`, Vivaldi Android UI, gn args) and whether it needs extra SDK/NDK fetches by hooks.
- Plan the build in an Ubuntu container (podman), because Chromium's Android build deps target Debian/Ubuntu, not Fedora.
- Compare needs with the host: about 150 GB on `/home`, and free RAM. The local LLM now holds the RAM, so a build needs Keno to free it.
Decision gate: report the findings and wait for Keno's yes before the multi-hour fetch and build.
If yes: `build.sh` unpacks to `~/k3vivaldi/src`, applies `patches/src/*.patch`, builds the arm64 APK in the container, signs it with the Phase B key.

## Execution
Orchestrator mode: one `delegate:builder` per script (`setup.sh`, `dev-setup.sh`, `repack.sh`), each brief small and with its gates; one `delegate:reviewer` pass on the scripts; I rerun every gate myself.

## Verification (gates)
- G0 tools — CHECK: `./setup.sh --check` — EXPECT: `OK`
- G1 APK is genuine — CHECK: `apksigner verify --print-certs` on the download and on the APK pulled from the phone — EXPECT: same digest. If the phone copy is Play-signed and differs, compare with the digest Vivaldi publishes and note it.
- G2 flags file is read — CHECK: `flags on` with `--user-agent=K3TEST`, then `curl -s localhost:9222/json/version` — EXPECT: `K3TEST`
- G3 inject works — CHECK: `inject test.js` (sets `document.title`), reload, read the title over CDP — EXPECT: the test title
- G4 traffic inspection — CHECK: with the CA installed and `proxy on`, load an HTTPS page — EXPECT: the flow appears in the proxy and the page loads
- G5 repack installs and starts — CHECK: `adb shell pidof com.k3nox.vivaldi` after launch — EXPECT: a pid
- G6 repack is debuggable — CHECK: `adb shell run-as com.k3nox.vivaldi id` — EXPECT: a uid line
- G7 stock app untouched — CHECK: `adb shell pm list packages com.vivaldi` — EXPECT: stock package still listed
- G8 scripts are clean — CHECK: `shellcheck *.sh patches/*.sh` — EXPECT: no errors
- Manual: browse three sites, open settings, check that the theme shows.

## Needs Keno
- Phone on USB with USB debugging allowed, and consent for the adb commands above.
- Install the proxy CA on the phone (manual).
- Yes/no at the Phase C decision gate.

## Wrap-up
`STATE.md` in `~/k3vivaldi`, one mem0 summary, one fleet-memory entry.
