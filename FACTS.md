# FACTS — Vivaldi Android APK (read from the APK on 2026-12-02)

Source: `apk/Vivaldi.8.3.4192.96_arm64-v8a.apk` from `downloads.vivaldi.com`, decoded with apktool 3.0.3 into `work/apk`.
Class names are obfuscated, so smali file names below change per release.

## 1. Package
- Package `com.vivaldi.browser`, versionName `8.3.4192.96`, versionCode `541920096`.
- minSdk 29, targetSdk 37, ABI `arm64-v8a` only.
- Single APK (344 MB), no splits needed. Application class: `org.chromium.chrome.browser.base.SplitChromeApplication`.

## 2. Chromium version
- `156.0.8078.104` (string found 20 times in smali).

## 3. Signing
- Signer: `CN=Vivaldi browser, O=Vivaldi Technologies AS, L=Oslo, C=NO`.
- Certificate SHA-256: `e8a78544655ba8c09817f732768f5689b1662ec4b2bc5a0bc0ec138d33ca3d1e` (APK signature scheme v2 signer).
- Not yet compared with the copy installed on the phone (no device connected).

## 4. Command-line flags file
- File: `/data/local/tmp/chrome-command-line` (the Chromium default name; Vivaldi did not rename it).
- Found in `smali/txc.smali` next to the strings `adb_enabled`, `debug_app` and `/data/local`.
  This matches Chromium's `CommandLineInitUtil`: a release build reads the file when USB debugging is on
  and the app is the selected debug app (`am set-debug-app`), or when the app is debuggable.
- Not found in Java code: the string `enable-command-line-on-non-rooted-devices` (it may live in `libchrome.so`). Treat the `chrome://flags` fallback as untested.
- The app logs `COMMAND-LINE FLAGS: ...` at start, which gives a second way to verify.

## 5. Rename blockers
- Provider authorities (10): 9 start with `com.vivaldi.browser` and must be renamed; `androidx.car.app.connection` is a fixed name and can clash with another app that declares it.
- Custom permissions (5): `com.vivaldi.browser.permission.CHILD_SERVICE`, `...permission.READ_WRITE_BOOKMARK_FOLDERS`, `com.vivaldi.browser.TOS_ACKED`, `...permission.C2D_MESSAGE`, `...permission.DEBUG`. All must be renamed, or the install fails with a duplicate-permission error.
- `com.vivaldi.browser` appears 94 times in the manifest.
- No `<uses-static-library>`, no `sharedUserId`. `<uses-library>` entries are all optional (`android.car`, `androidx.window.extensions`, `android.ext.adservices`, `androidx.window.sidecar`).
- 32 smali files call `getPackageInfo` or use signing-certificate flags. Not yet reviewed one by one; a start-up test of the re-signed build is the real check.
- `C2D_MESSAGE` means push (FCM) is tied to the package and signature; expect push and Google sign-in to fail in a renamed build.

## 6. Network security and native libs
- `networkSecurityConfig` is set and already trusts user CAs:
  `<base-config cleartextTrafficPermitted="true">` with `<certificates src="user" />` and `<certificates src="system" />`.
  The `netsec` patch is not needed.
- `android:debuggable` is not set (release build).
- `extractNativeLibs="false"`: `lib/arm64-v8a/libchrome.so` (208 MB) is loaded from inside the APK, so the rebuilt APK must keep it uncompressed and page-aligned (`zipalign -p 4`, or 16 KB alignment if the original uses it).

## 7. DevTools socket
- Pattern `%s_devtools_remote` in `libchrome.so`. The real name is read at run time with
  `adb shell cat /proc/net/unix | grep devtools_remote`.
