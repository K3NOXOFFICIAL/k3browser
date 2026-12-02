#!/usr/bin/env bash
# repack.sh — build a personal, side-by-side Vivaldi APK from the official one.
#   ./repack.sh            decode, patch, rebuild, align, sign, verify
#   ./repack.sh install    install out/k3browser.apk on the connected phone (asks first)
# Personal use only. Do not redistribute the output.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"

# ---- config (override in config.env) ----
OLD_PKG="com.vivaldi.browser"
NEW_PKG="com.k3nox.k3browser"
APP_LABEL="k3browser"
PATCH_RENAME=1       # new package id, so it installs next to stock Vivaldi
PATCH_DEBUGGABLE=1   # android:debuggable="true"
PATCH_LABEL=1        # launcher name
PATCH_RES_OVERLAY=1  # copy patches/res/* over the decoded res/ (icons, colours)
PAGE_KB=16           # the official APK aligns .so files to 16 KB
# shellcheck source=/dev/null
[ -f config.env ] && . ./config.env

SRC_DIR="work/repack"
FW_DIR="work/apktool-fw"
UNSIGNED="out/unsigned.apk"
ALIGNED="out/aligned.apk"
FINAL="out/k3browser.apk"
KS="keys/k3vivaldi.keystore"
KS_PASS_FILE="keys/ks.pass"
STEP="start"

fail() { echo "FAIL: $*"; exit 1; }
trap 'echo "FAIL: $STEP"' ERR

preflight() {
  STEP="preflight"
  [ -f tools/env.sh ] || fail "tools/env.sh missing (run ./setup.sh)"
  # shellcheck source=/dev/null
  . tools/env.sh
  local t
  for t in apktool zipalign apksigner aapt2 keytool openssl; do
    command -v "$t" >/dev/null || fail "tool missing: $t"
  done
  APK="$(find apk -maxdepth 1 -name 'Vivaldi*_arm64-v8a.apk' | sort | tail -1)"
  [ -n "$APK" ] || fail "no Vivaldi APK in apk/ (run ./setup.sh)"
  [ -f tools/framework/android.jar ] || fail "tools/framework/android.jar missing (run ./setup.sh)"
  local free_gb
  free_gb="$(df -BG --output=avail . | tail -1 | tr -dc '0-9')"
  [ "$free_gb" -ge 5 ] || fail "less than 5 GB free"
  mkdir -p work out keys
  chmod 700 keys
}

check_origin() {
  STEP="check origin"
  apksigner verify --print-certs "$APK" 2>/dev/null | grep -q 'O=Vivaldi Technologies AS' \
    || fail "input APK is not signed by Vivaldi Technologies AS"
}

decode() {
  STEP="decode"
  # -s keeps the dex files as they are: faster, and nothing in the code is changed.
  rm -rf "$SRC_DIR"
  # The newest platform jar is the framework, so new manifest attributes resolve.
  if [ ! -d "$FW_DIR" ]; then
    apktool if -p "$FW_DIR" tools/framework/android.jar >work/repack-fw.log 2>&1 || fail "framework install"
  fi
  apktool d -s -f -p "$FW_DIR" -o "$SRC_DIR" "$APK" >work/repack-decode.log 2>&1
  MANIFEST="$SRC_DIR/AndroidManifest.xml"
  [ -f "$MANIFEST" ] || fail "decode produced no manifest"
  # apktool writes the android namespace with a generated prefix (for example n0).
  NS="$(grep -oE 'xmlns:[A-Za-z0-9]+="http://schemas.android.com/apk/res/android"' "$MANIFEST" \
        | head -1 | sed -E 's/xmlns:([A-Za-z0-9]+)=.*/\1/')"
  [ -n "$NS" ] || fail "android namespace prefix not found"
}

patch_rename() {
  STEP="patch rename"
  local old_re="${OLD_PKG//./\\.}"
  # Only identifiers that must be unique per install are renamed. Component class
  # names (for example the IconAlt aliases) keep the old prefix on purpose.
  sed -i -E \
    -e "s/(<manifest[^>]* package=\")${old_re}\"/\1${NEW_PKG}\"/" \
    -e "s/(${NS}:(permission|readPermission|writePermission|taskAffinity)=\")${old_re}/\1${NEW_PKG}/g" \
    -e "s/(${NS}:name=\")${old_re}(\.permission\.|\.TOS_ACKED\")/\1${NEW_PKG}\2/g" \
    -e "s/(${NS}:authorities=\")androidx\.car\.app\.connection\"/\1${NEW_PKG}.androidx.car.app.connection\"/" \
    "$MANIFEST"
  # authorities can hold several names separated by ';'
  python3 - "$MANIFEST" "$NS" "$OLD_PKG" "$NEW_PKG" <<'PY'
import re, sys
path, ns, old, new = sys.argv[1:5]
text = open(path, encoding="utf-8").read()
text = re.sub(ns + r':authorities="([^"]*)"',
              lambda m: ns + ':authorities="' + m.group(1).replace(old, new) + '"', text)
open(path, "w", encoding="utf-8").write(text)
PY
  grep -q "package=\"${NEW_PKG}\"" "$MANIFEST" || fail "package attribute not renamed"
  if grep -qE "${NS}:authorities=\"[^\"]*${old_re}" "$MANIFEST"; then fail "an authority still uses the old package"; fi
}

patch_debuggable() {
  STEP="patch debuggable"
  grep -q "${NS}:debuggable=" "$MANIFEST" \
    || sed -i -E "0,/<application /s//<application ${NS}:debuggable=\"true\" /" "$MANIFEST"
  grep -q "${NS}:debuggable=\"true\"" "$MANIFEST" || fail "debuggable not set"
}

patch_label() {
  STEP="patch label"
  # Change the label on the <application> tag only.
  python3 - "$MANIFEST" "$NS" "$APP_LABEL" <<'PY'
import re, sys
path, ns, label = sys.argv[1:4]
text = open(path, encoding="utf-8").read()
m = re.search(r"<application [^>]*>", text)
tag = re.sub(ns + r':label="[^"]*"', ns + ':label="' + label + '"', m.group(0), count=1)
open(path, "w", encoding="utf-8").write(text[:m.start()] + tag + text[m.end():])
PY
}

patch_res_overlay() {
  STEP="patch res overlay"
  if [ -d patches/res ] && [ -n "$(find patches/res -type f | head -1)" ]; then
    cp -r patches/res/. "$SRC_DIR/res/"
    echo "overlay: $(find patches/res -type f | wc -l) file(s)"
  else
    echo "skip: res overlay (patches/res is empty)"
  fi
}

build() {
  STEP="build"
  rm -f "$UNSIGNED" "$ALIGNED" "$FINAL"
  apktool b -p "$FW_DIR" -o "$UNSIGNED" "$SRC_DIR" >work/repack-build.log 2>&1 || fail "apktool build (see work/repack-build.log)"
  STEP="zipalign"
  zipalign -f -P "$PAGE_KB" 4 "$UNSIGNED" "$ALIGNED"
}

sign() {
  STEP="sign"
  if [ ! -f "$KS" ]; then
    ( umask 077; openssl rand -hex 24 >"$KS_PASS_FILE" )
    keytool -genkeypair -keystore "$KS" -storetype PKCS12 -alias k3vivaldi \
      -keyalg RSA -keysize 4096 -validity 10000 -dname "CN=k3vivaldi personal build" \
      -storepass:file "$KS_PASS_FILE" >/dev/null 2>&1
    chmod 600 "$KS" "$KS_PASS_FILE"
    echo "created signing key: $KS"
  else
    echo "skip: signing key exists"
  fi
  apksigner sign --ks "$KS" --ks-key-alias k3vivaldi --ks-pass "file:$KS_PASS_FILE" \
    --out "$FINAL" "$ALIGNED" 2>/dev/null
  rm -f "$UNSIGNED" "$ALIGNED" "$FINAL.idsig"
}

verify() {
  STEP="verify"
  apksigner verify "$FINAL" 2>/dev/null || fail "signature does not verify"
  zipalign -c -P "$PAGE_KB" 4 "$FINAL" >/dev/null || fail "alignment check"
  local badging want_pkg="$OLD_PKG"
  [ "$PATCH_RENAME" = 1 ] && want_pkg="$NEW_PKG"
  badging="$(aapt2 dump badging "$FINAL" 2>/dev/null)"
  grep -q "^package: name='${want_pkg}'" <<<"$badging" || fail "package name is not ${want_pkg}"
  if [ "$PATCH_DEBUGGABLE" = 1 ]; then
    grep -q '^application-debuggable' <<<"$badging" || fail "APK is not debuggable"
  fi
  # libchrome.so must stay stored (not compressed), because extractNativeLibs is false.
  unzip -v "$FINAL" 'lib/arm64-v8a/libchrome.so' | grep -q 'Stored' || fail "libchrome.so is compressed"
  echo "built: $FINAL ($(du -h "$FINAL" | cut -f1)), package ${want_pkg}"
}

install_apk() {
  STEP="install"
  [ -f "$FINAL" ] || fail "no $FINAL (run ./repack.sh first)"
  adb get-state >/dev/null 2>&1 || fail "no phone on adb (USB debugging on, cable in, prompt allowed)"
  echo "This runs on the phone: adb install -r $FINAL"
  read -r -p "Continue? [y/N] " answer
  [ "$answer" = "y" ] || { echo "stopped"; exit 1; }
  adb install -r "$FINAL"
}

preflight
if [ "${1:-}" = "install" ]; then
  install_apk
  echo "OK"
  exit 0
fi
check_origin
decode
if [ "$PATCH_RENAME" = 1 ]; then patch_rename; fi
if [ "$PATCH_DEBUGGABLE" = 1 ]; then patch_debuggable; fi
if [ "$PATCH_LABEL" = 1 ]; then patch_label; fi
if [ "$PATCH_RES_OVERLAY" = 1 ]; then patch_res_overlay; fi
build
sign
verify
echo "OK"
