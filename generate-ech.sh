#!/usr/bin/env bash
# Generate an immutable private ECH PEM; stdout contains public base64 only.
set -Eeuo pipefail
umask 077
DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
source "$DIR/lib/ech-common.sh"
if [[ ${1:-} == --help || ${1:-} == -h ]]; then
    echo 'Usage: generate-ech.sh PUBLIC_NAME NEW_PEM_PATH'
    exit 0
fi
[[ $# == 2 ]] || die 'Usage: generate-ech.sh PUBLIC_NAME NEW_PEM_PATH'
check_domain "$1"
check_cli
target=$2
parent=$(dirname -- "$target")
[[ -d $parent ]] || die 'Create a private destination directory first (mode 0700)'
[[ ! -e $target && ! -L $target ]] || die "Refusing to overwrite $target"
tmp=$(mktemp "$parent/.ech.XXXXXXXX")
trap 'rm -f -- "$tmp"' EXIT
"$OPENSSL_BIN" ech -public_name "$1" -out "$tmp" >&2
grep -q '^-----BEGIN PRIVATE KEY-----' "$tmp" || die 'Missing ECH private key'
config=$(extract_config "$tmp")
chmod 0600 "$tmp"
# Hard-link publishes atomically without replacing an existing file/symlink.
ln -T -- "$tmp" "$target"
if command -v restorecon >/dev/null; then restorecon "$target" >&2; fi
printf '%s\n' "$config"
printf 'Private PEM saved to %s (0600). Keep it private.\n' "$target" >&2
