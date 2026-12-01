#!/usr/bin/env bash
# Build an isolated OpenSSL 4.x CLI RPM for EL9/EL10.
set -Eeuo pipefail
umask 022
OUTPUT=${OUTPUT_DIR:-"$PWD/dist"}
SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
source "$SCRIPT_DIR/lib/versions.sh"
SSL_VERSION=$OPENSSL_VERSION
REVISION=$BUILD_REVISION
INSTALL_DEPS=0
die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
while (($#)); do
    case "$1" in
        --install-deps) INSTALL_DEPS=1;;
        --help|-h)
            echo 'Usage: bash build-openssl.sh [--install-deps]'
            echo 'Overrides: OPENSSL_VERSION, BUILD_REVISION, OUTPUT_DIR, OPENSSL_SHA256, OPENSSL_SOURCE_FILE, OPENSSL_SOURCE_URL.'
            echo 'Builds nginx-ech-tools; never installs the resulting package.'
            exit 0;;
        *) die "Unknown argument: $1";;
    esac
    shift
done
[[ $SSL_VERSION =~ ^4\.[0-9]+\.[0-9]+$ && $REVISION =~ ^[1-9][0-9]*$ ]] || die 'Invalid version or revision'
ARCH=$(uname -m)
[[ $ARCH == x86_64 || $ARCH == aarch64 ]] || die 'Unsupported architecture'
source "$SCRIPT_DIR/lib/build-platform.sh"
EL_MAJOR=$(el_major_version)
SUDO=()
if ((EUID != 0)); then SUDO=(sudo); else echo 'Warning: prefer a disposable build host or non-root builder' >&2; fi
if ((INSTALL_DEPS)); then
    "${SUDO[@]}" dnf install -y rpm-build dnf-plugins-core gcc make perl-core redhat-rpm-config curl cpio binutils ca-certificates
fi
for cmd in rpmbuild rpm rpm2cpio cpio readelf curl sha256sum grep; do
    command -v "$cmd" >/dev/null || die "Missing $cmd"
done
mkdir -p "$OUTPUT"
OUTPUT=$(cd "$OUTPUT" && pwd -P)
DEST="$OUTPUT/nginx-ech-tools-$SSL_VERSION-ech$REVISION-el$EL_MAJOR-$ARCH"
[[ ! -e $DEST ]] || die "Output exists: $DEST"
TOP=$(mktemp -d "$OUTPUT/.openssl-rpmbuild.XXXXXXXX")
mkdir -p "$TOP"/{BUILD,BUILDROOT,RPMS,SOURCES,SPECS,SRPMS}
echo "Build workspace: $TOP"
echo "OpenSSL release: $SSL_VERSION"
fetch() { curl --proto '=https' --proto-redir '=https' --http1.1 --fail --show-error --location --connect-timeout 30 --retry 2 --retry-connrefused -o "$2.part" "$1" && mv "$2.part" "$2"; }
source "$SCRIPT_DIR/lib/openssl-source.sh"
download_openssl_source "$SSL_VERSION" "$TOP/SOURCES/openssl-$SSL_VERSION.tar.gz"
SPEC="$TOP/SPECS/nginx-ech-tools.spec"
# Resolve version/revision into the spec so the SRPM is independently rebuildable.
sed -e "s/@VERSION@/$SSL_VERSION/g" -e "s/@REVISION@/$REVISION/g" "$SCRIPT_DIR/rpm/nginx-ech-tools.spec.in" > "$SPEC"
if ((INSTALL_DEPS)); then
    "${SUDO[@]}" dnf builddep -y "$SPEC"
fi
rpmbuild --define "_topdir $TOP" --define "dist .el$EL_MAJOR" -ba "$SPEC" 2>&1 | tee "$TOP/build.log"
mapfile -t packages < <(find "$TOP/RPMS" -type f -name "nginx-ech-tools-$SSL_VERSION-*.rpm")
[[ ${#packages[@]} == 1 ]] || die 'Expected one main binary RPM'
PKG=${packages[0]}
mkdir "$TOP/verify"
(cd "$TOP/verify" && rpm2cpio "$PKG" | cpio -idm --quiet)
BIN="$TOP/verify/usr/bin/openssl-ech"
[[ -x $BIN ]] || die 'Packaged CLI missing'
export OPENSSL_CONF="$TOP/verify/etc/opt/nginx-ech-tools/openssl.cnf"
INFO=$("$BIN" version)
[[ $INFO == "OpenSSL $SSL_VERSION "* ]] || die "Unexpected OpenSSL version: $INFO"
DEPS=$(readelf -d "$BIN")
if grep -Eq 'NEEDED.*\[lib(ssl|crypto)\.so' <<<"$DEPS"; then die 'Unexpected dynamic OpenSSL dependency'; fi
(umask 077; "$BIN" ech -public_name test.example -out "$TOP/verify/test.pem.ech")
grep -q '^-----BEGIN ECHCONFIG-----' "$TOP/verify/test.pem.ech"
rm -f "$TOP/verify/test.pem.ech"
mkdir "$DEST"
find "$TOP/RPMS" "$TOP/SRPMS" -type f -name '*.rpm' -exec cp -t "$DEST" -- {} +
cp "$SPEC" "$TOP/build.log" "$DEST/"
(cd "$DEST" && sha256sum -- ./*.rpm > SHA256SUMS)
echo "Build and packaged CLI smoke test passed: $DEST"
echo 'No RPM installed; system OpenSSL unchanged.'
