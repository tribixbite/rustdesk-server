#!/data/data/com.termux/files/usr/bin/bash
# Re-sign a CI-built RustDesk APK with the local key, keeping its package name
# (com.carriez.flutter_hbb), so it REPLACES the official app instead of
# installing beside it as clone.sh does. Android refuses to update an app
# signed with a different key, so the official app must be uninstalled first,
# which deletes its settings, ID and login.
#
# usage: client-patch/resign.sh <ci apk> [out name]   -> client-patch/build/<out name>
set -euo pipefail
cd "$(dirname "$0")"
IN=$(realpath "${1:?usage: resign.sh <ci apk> [out name]}")
OUT="build/${2:-$(basename "${IN%.apk}")-replace.apk}"
test -f build/local.keystore || { echo "run build.sh once first: it creates the signing key" >&2; exit 1; }

W=$(mktemp -d build/resign.XXXXXX)
trap 'rm -rf "$W"' EXIT
# The CI APK is signed with Flutter's debug key; apksigner replaces every
# signature scheme, and zipalign must run before signing (v2+ covers the layout).
zipalign -p -f 4 "$IN" "$W/aligned.apk"
apksigner sign --ks build/local.keystore --ks-pass file:build/key-password --ks-key-alias local \
    --out "$OUT" "$W/aligned.apk"
apksigner verify "$OUT" >/dev/null
zipalign -c -p 4 "$OUT"
echo "$OUT"
