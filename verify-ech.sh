#!/usr/bin/env bash
# Test using an explicit public ECHConfigList or one unambiguous DNS HTTPS record.
set -Eeuo pipefail
DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
source "$DIR/lib/ech-common.sh"
if [[ ${1:-} == --help || ${1:-} == -h ]]; then
    echo 'Usage: verify-ech.sh INNER_NAME [HOST:PORT] [PUBLIC_BASE64]'
    echo 'Omit PUBLIC_BASE64 to read one HTTPS ServiceMode record via dig.'
    echo 'Overrides: OPENSSL_BIN, CA_FILE, TLS_TIMEOUT (seconds).'
    exit 0
fi
[[ $# -ge 1 && $# -le 3 ]] || die 'Usage: verify-ech.sh INNER_NAME [HOST:PORT] [PUBLIC_BASE64]'
domain=$1
check_domain "$domain"
check_cli
endpoint=${2:-"$domain:443"}
[[ $endpoint =~ ^[a-zA-Z0-9.:-]+:[0-9]+$ || $endpoint =~ ^\[[a-fA-F0-9:]+\]:[0-9]+$ ]] || die 'Invalid HOST:PORT'
config=${3:-}
if [[ -z $config ]]; then
    command -v dig >/dev/null || die 'Install bind-utils or pass public base64 explicitly'
    records=$(dig +time=5 +tries=1 +short HTTPS "$domain")
    mapfile -t values < <(printf '%s\n' "$records" | sed -nE 's/^[1-9][0-9]*[[:space:]].*[[:space:]]ech="?([A-Za-z0-9+/=]+)"?([[:space:]].*)?$/\1/p')
    [[ ${#values[@]} == 1 ]] || die 'Expected exactly one HTTPS record with ECH; pass a config explicitly for aliases or multiple records'
    config=${values[0]}
fi
check_config "$config"
ca=${CA_FILE:-/etc/pki/tls/certs/ca-bundle.crt}
[[ -r $ca ]] || die "Cannot read CA bundle: $ca"
seconds=${TLS_TIMEOUT:-20}
[[ $seconds =~ ^[1-9][0-9]*$ ]] || die 'Invalid TLS_TIMEOUT'
probe="/?ech_probe=$(date +%s)-$$"
echo "Testing $domain at $endpoint; nginx log probe: $probe" >&2
# A verified TLS connection and HTTP response are required; corroborate acceptance
# with ECH=SUCCESS for this probe in the nginx access log (not just an exit code).
result=$(printf 'HEAD %s HTTP/1.1\r\nHost: %s\r\nConnection: close\r\n\r\n' "$probe" "$domain" |
    timeout "$seconds" "$OPENSSL_BIN" s_client -connect "$endpoint" -servername "$domain" \
        -verify_hostname "$domain" -verify_return_error -CAfile "$ca" \
        -tls1_3 -ech_config_list "$config" -quiet -ign_eof -nocommands 2>&1) || {
    printf '%s\n' "$result" >&2
    die 'TLS/HTTP test failed'
}
printf '%s\n' "$result"
grep -Eq '^HTTP/1\.[01] [1-5][0-9]{2}([[:space:]]|$)' <<<"$result" || die 'No HTTP response'
printf 'Verified TLS/HTTP probe completed. Confirm ECH=SUCCESS and correct outer/inner SNI for %s in nginx logs.\n' "$probe" >&2
