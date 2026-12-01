#!/usr/bin/env bash
# Stage rotation only; no config edits, DNS writes, reloads or deletion.
set -Eeuo pipefail
umask 077
DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
source "$DIR/lib/ech-common.sh"
if [[ ${1:-} == --help || ${1:-} == -h ]]; then
    echo 'Usage: rotate-ech.sh PUBLIC_NAME CURRENT_PEM NEW_PEM'
    exit 0
fi
[[ $# == 3 ]] || die 'Usage: rotate-ech.sh PUBLIC_NAME CURRENT_PEM NEW_PEM'
check_domain "$1"
for path in "$2" "$3"; do
    [[ $path =~ ^/[a-zA-Z0-9_./-]+$ ]] || die 'Use absolute nginx-safe PEM paths'
done
[[ -f $2 && -r $2 ]] || die 'Current PEM missing'
extract_config "$2" >/dev/null
config=$("$DIR/generate-ech.sh" "$1" "$3")
printf 'Staged only. Replace the existing ssl_ech_file directives in their current context with:\n' >&2
printf '    ssl_ech_file %s;\n    ssl_ech_file %s;\n' "$3" "$2" >&2
printf 'Run nginx -t and reload; verify both keys before publishing new DNS.\n' >&2
printf 'Keep the old key until caches and rollback window have expired; never delete automatically.\n' >&2
printf '%s\n' "$config"
