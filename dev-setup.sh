#!/usr/bin/env bash
# dev-setup.sh — developer setup for Vivaldi on a phone, over adb. No patching.
#   ./dev-setup.sh status
#   ./dev-setup.sh flags set --flag-a --flag-b=1   replace the flag list
#   ./dev-setup.sh flags off                        remove flags and the debug-app setting
#   ./dev-setup.sh devtools                         forward DevTools to localhost:9222
#   ./dev-setup.sh inject FILE.js [--once]          run a script in every page (stays attached)
#   ./dev-setup.sh proxy on HOST:PORT [--global]    browser-only proxy (or whole phone)
#   ./dev-setup.sh proxy off
# Target app: K3V_PKG (default com.vivaldi.browser; the repack is com.k3nox.k3browser).
# Add -y as the last argument to skip the confirmation.
# Use the proxy and inject features only on your own device and on targets you may test.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"
PKG="${K3V_PKG:-com.vivaldi.browser}"
CMD_FILE="/data/local/tmp/chrome-command-line"
STATE="work/flags.state.${PKG}"
PORT="${K3V_PORT:-9222}"
ASSUME_YES=0
STEP="start"

fail() { echo "FAIL: $*"; exit 1; }
trap 'echo "FAIL: $STEP"' ERR

args=("$@")
if [ "${#args[@]}" -gt 0 ] && [ "${args[-1]}" = "-y" ]; then
  ASSUME_YES=1
  unset 'args[-1]'
fi
set -- "${args[@]}"

preflight() {
  STEP="preflight"
  [ -f tools/env.sh ] || fail "tools/env.sh missing (run ./setup.sh)"
  # shellcheck source=/dev/null
  . tools/env.sh
  command -v adb >/dev/null || fail "adb missing"
  adb get-state >/dev/null 2>&1 || fail "no phone on adb (USB debugging on, cable in, prompt allowed)"
  adb shell pm list packages --user 0 "$PKG" 2>/dev/null | tr -d "\r" | grep -qx "package:${PKG}" || fail "$PKG is not installed on the phone"
  mkdir -p work
  touch "$STATE"
}

confirm() { # confirm <text shown to the user>
  echo "This changes the phone:"
  printf '  %s\n' "$@"
  [ "$ASSUME_YES" = 1 ] && return 0
  read -r -p "Continue? [y/N] " answer
  [ "$answer" = "y" ] || { echo "stopped"; exit 1; }
}

push_flags() {
  STEP="push flags"
  local line
  line="$(tr '\n' ' ' <"$STATE" | sed 's/ *$//')"
  if [ -z "$line" ]; then
    adb shell rm -f "$CMD_FILE"
    adb shell am clear-debug-app
  else
    # The first word is a placeholder for the program name; Chromium ignores it.
    printf '_ %s\n' "$line" | adb shell "cat > $CMD_FILE"
    adb shell chmod 644 "$CMD_FILE"
    adb shell am set-debug-app --persistent "$PKG"
  fi
  adb shell am force-stop "$PKG"
  echo "flags now: ${line:-<none>} (open the browser again to apply)"
}

cmd_flags() {
  case "${1:-}" in
    set)
      shift
      [ "$#" -gt 0 ] || fail "give at least one flag"
      local f
      for f in "$@"; do
        case "$f" in --*) ;; *) fail "not a flag: $f" ;; esac
        case "$f" in *"'"*|*$'\n'*) fail "quote or newline in flag: $f" ;; esac
      done
      confirm "write $CMD_FILE" "am set-debug-app --persistent $PKG" "am force-stop $PKG"
      # keep a proxy flag that 'proxy on' set earlier
      { grep -E '^--proxy-server=' "$STATE" || true; printf '%s\n' "$@"; } >"$STATE.new"
      mv "$STATE.new" "$STATE"
      push_flags
      ;;
    off)
      confirm "rm $CMD_FILE" "am clear-debug-app" "am force-stop $PKG"
      : >"$STATE"
      push_flags
      ;;
    *) fail "usage: flags set <--flag ...> | flags off" ;;
  esac
}

devtools_socket() {
  # A release build opens the socket only while the browser runs and remote debugging is possible.
  adb shell cat /proc/net/unix 2>/dev/null | tr -d '\r' | grep -oE '@[A-Za-z0-9_.]*devtools_remote[A-Za-z0-9_]*' \
    | sed 's/^@//' | sort -u
}

cmd_devtools() {
  STEP="devtools"
  local sockets sock pid
  sockets="$(devtools_socket || true)"
  [ -n "$sockets" ] || fail "no DevTools socket (open the browser on the phone first)"
  # With several Chromium apps open, pick the socket that belongs to the target app.
  pid="$(adb shell pidof "$PKG" | tr -d '\r' | awk '{print $1}')"
  sock="$(grep -E "_${pid}\$" <<<"$sockets" | head -1 || true)"
  [ -n "$sock" ] || sock="$(head -1 <<<"$sockets")"
  adb forward "tcp:${PORT}" "localabstract:${sock}" >/dev/null
  echo "forwarded localhost:${PORT} -> ${sock}"
  echo "open chrome://inspect/#devices in a desktop Chromium browser, or http://localhost:${PORT}/json"
}

cmd_inject() {
  STEP="inject"
  local file="${1:-}"
  [ -f "$file" ] || fail "usage: inject FILE.js [--once]"
  command -v uv >/dev/null || fail "uv missing (needed to run inject.py with the websockets package)"
  cmd_devtools >/dev/null
  shift
  uv run --quiet --with websockets python3 inject.py --port "$PORT" "$file" "$@"
}

cmd_proxy() {
  case "${1:-}" in
    on)
      local hp="${2:-}"
      [[ "$hp" =~ ^[A-Za-z0-9.-]+:[0-9]{1,5}$ ]] || fail "usage: proxy on HOST:PORT [--global]"
      if [ "${3:-}" = "--global" ]; then
        confirm "settings put global http_proxy $hp  (all apps on the phone)"
        adb shell settings put global http_proxy "$hp"
        echo "global proxy: $hp  (run 'proxy off' before you unplug the PC)"
      else
        confirm "add --proxy-server=$hp to $CMD_FILE" "am force-stop $PKG"
        { grep -vE '^--proxy-server=' "$STATE" || true; echo "--proxy-server=$hp"; } >"$STATE.new"
        mv "$STATE.new" "$STATE"
        push_flags
      fi
      ;;
    off)
      confirm "remove the proxy flag" "settings put global http_proxy :0"
      { grep -vE '^--proxy-server=' "$STATE" || true; } >"$STATE.new"
      mv "$STATE.new" "$STATE"
      push_flags
      adb shell settings put global http_proxy :0
      ;;
    *) fail "usage: proxy on HOST:PORT [--global] | proxy off" ;;
  esac
}

cmd_status() {
  STEP="status"
  echo "package:      $PKG ($(adb shell dumpsys package "$PKG" | tr -d '\r' | grep -m1 -oE 'versionName=[^ ]+' || echo '?'))"
  echo "debug app:    $(adb shell settings get global debug_app | tr -d '\r')"
  echo "flags file:   $(adb shell "cat $CMD_FILE 2>/dev/null" | tr -d '\r' || true)"
  echo "global proxy: $(adb shell settings get global http_proxy | tr -d '\r')"
  echo "devtools:     $(devtools_socket | tr '\n' ' ' || true)"
  echo "forwards:     $(adb forward --list | tr '\n' ' ')"
}

[ "$#" -gt 0 ] || fail "usage: status | flags | devtools | inject | proxy  (see the header of this file)"
preflight
sub="$1"; shift
case "$sub" in
  status)   cmd_status ;;
  flags)    cmd_flags "$@" ;;
  devtools) cmd_devtools ;;
  inject)   cmd_inject "$@" ;;
  proxy)    cmd_proxy "$@" ;;
  *) fail "unknown command: $sub" ;;
esac
echo "OK"
