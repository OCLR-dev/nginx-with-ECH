#!/usr/bin/env bash
# Shared helpers. Source from the other scripts.
die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
OPENSSL_BIN=${OPENSSL_BIN:-/usr/bin/openssl-ech}
check_domain() {
    local d=$1 label
    [[ ${#d} -le 253 && $d == *.* && $d != *. ]] || die "Invalid DNS name: $d"
    local -a labels
    IFS=. read -ra labels <<<"$d"
    for label in "${labels[@]}"; do
        [[ ${#label} -le 63 && $label =~ ^[a-zA-Z0-9]([a-zA-Z0-9-]*[a-zA-Z0-9])?$ ]] || die "Invalid DNS name: $d"
    done
}
check_cli() {
    command -v "$OPENSSL_BIN" >/dev/null || die "Missing OpenSSL ECH CLI: $OPENSSL_BIN"
    local info
    info=$("$OPENSSL_BIN" version)
    [[ $info == OpenSSL\ 4.* ]] || die "OpenSSL 4.x required: $info"
}
check_config() {
    [[ $1 =~ ^[A-Za-z0-9+/]+={0,2}$ ]] || die 'Invalid public ECH base64'
    printf '%s' "$1" | base64 -d >/dev/null || die 'Invalid public ECH base64'
}
extract_config() {
    local value
    value=$(awk '
        /^-----BEGIN ECHCONFIG-----\r?$/ { if (seen++) exit 1; p=1; next }
        /^-----END ECHCONFIG-----\r?$/ { if (!p) exit 1; p=0; ended=1; next }
        p { sub(/\r$/, ""); printf "%s", $0 }
        END { if (p || !ended) exit 1 }
    ' "$1") || die 'Missing or invalid ECHCONFIG PEM block'
    check_config "$value"
    printf '%s\n' "$value"
}
