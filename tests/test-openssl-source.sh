#!/usr/bin/env bash
set -Eeuo pipefail
ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
for f in lib/openssl-source.sh build.sh build-openssl.sh; do bash -n "$ROOT/$f"; done
source "$ROOT/lib/openssl-source.sh"
die() { echo "$*" >&2; exit 1; }
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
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
echo 'Source fallback and local checksum fixture tests passed.'
