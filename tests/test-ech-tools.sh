#!/usr/bin/env bash
set -Eeuo pipefail
ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
for f in build-openssl.sh generate-ech.sh rotate-ech.sh verify-ech.sh lib/ech-common.sh; do bash -n "$ROOT/$f"; done
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
cat > "$tmp/mock-openssl" <<'MOCK'
#!/usr/bin/env bash
set -eu
case "$1" in
    version) echo 'OpenSSL 4.0.3 mock';;
    ech)
        while (($#)); do
            if [[ $1 == -out ]]; then
                cat > "$2" <<'PEM'
-----BEGIN PRIVATE KEY-----
mock-private-material
-----END PRIVATE KEY-----
-----BEGIN ECHCONFIG-----
AAE=
-----END ECHCONFIG-----
PEM
                exit 0
            fi
            shift
        done
        exit 1;;
    *) exit 1;;
esac
MOCK
chmod +x "$tmp/mock-openssl"
export OPENSSL_BIN="$tmp/mock-openssl"
[[ $("$ROOT/generate-ech.sh" ech.example "$tmp/old.pem") == AAE= ]]
[[ $(stat -c %a "$tmp/old.pem") == 600 ]]
if "$ROOT/generate-ech.sh" ech.example "$tmp/old.pem"; then exit 1; fi
if "$ROOT/generate-ech.sh" 'bad;name.example' "$tmp/bad.pem"; then exit 1; fi
[[ $("$ROOT/rotate-ech.sh" ech.example "$tmp/old.pem" "$tmp/new.pem") == AAE= ]]
[[ -f $tmp/old.pem && -f $tmp/new.pem ]]
echo 'ECH helper fixture tests passed (mock CLI; no actual handshake).'
