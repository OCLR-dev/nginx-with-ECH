#!/usr/bin/env bash
set -Eeuo pipefail
ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
for f in lib/openssl-source.sh lib/build-platform.sh build.sh build-openssl.sh; do bash -n "$ROOT/$f"; done
source "$ROOT/lib/openssl-source.sh"
die() { echo "$*" >&2; exit 1; }
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
source "$ROOT/lib/build-platform.sh"
cat > "$tmp/os-release" <<'OS'
ID=rocky
VERSION_ID=9.7
VERSION="9.7 (Blue Onyx)"
OS
VERSION=4.0.3
SSL_VERSION=4.0.3
[[ $(el_major_version "$tmp/os-release") == 9 ]]
printf 'ID=rocky\nVERSION_ID=10.1\n' > "$tmp/os-release"
[[ $(el_major_version "$tmp/os-release") == 10 ]]
printf 'ID=rocky\nVERSION_ID=8.10\n' > "$tmp/os-release"
if (el_major_version "$tmp/os-release"); then exit 1; fi
[[ $VERSION == 4.0.3 && $SSL_VERSION == 4.0.3 ]]
printf 'fixture release archive' > "$tmp/source"
export OPENSSL_SHA256
OPENSSL_SHA256=$(sha256sum "$tmp/source" | cut -d ' ' -f1)
fetch() {
    printf '%s\n' "$1" >> "$tmp/urls"
    if [[ $1 == https://github.com/* ]]; then return 22; fi
    cp "$tmp/source" "$2"
}
unset OPENSSL_SOURCE_FILE OPENSSL_SOURCE_URL
download_openssl_source 4.0.3 "$tmp/out"
cmp "$tmp/source" "$tmp/out"
grep -q '^https://downloads.sourceforge.net/' "$tmp/urls"
export OPENSSL_SOURCE_FILE="$tmp/source"
download_openssl_source 4.0.3 "$tmp/local"
cmp "$tmp/source" "$tmp/local"
printf 'bad' > "$tmp/source"
if (download_openssl_source 4.0.3 "$tmp/bad"); then
    echo 'Unexpected checksum acceptance' >&2; exit 1
fi
if (download_openssl_source '9.7 (Blue Onyx)' "$tmp/invalid"); then
    echo 'Unexpected acceptance of OS version' >&2; exit 1
fi
echo 'Platform isolation, source fallback and local checksum fixture tests passed.'
