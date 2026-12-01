#!/usr/bin/env bash
# Build nginx.org EL9/EL10 RPMs with a private, statically linked OpenSSL 4.x.
set -Eeuo pipefail
umask 022
trap 'printf "ERROR: line %s (exit %s)\n" "$LINENO" "$?" >&2' ERR

OUTPUT_DIR=${OUTPUT_DIR:-"$PWD/dist"}
INSTALL_DEPS=0
SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
source "$SCRIPT_DIR/lib/versions.sh"

usage() {
    cat <<'EOF'
Usage: bash build.sh [--install-deps] [--help]
Environment overrides: NGINX_VERSION, OPENSSL_VERSION, UPSTREAM_RELEASE,
BUILD_REVISION, OUTPUT_DIR, OPENSSL_SHA256 (optional independently verified hash),
OPENSSL_SOURCE_FILE (local release archive), OPENSSL_SOURCE_URL (HTTPS override).
Default: nginx 1.30.8, OpenSSL 4.1.0, EL9/EL10, release suffix .ech2.
Build only; never installs nginx, restarts services or changes TLS configuration.
EOF
}
die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
log() { printf '\n==> %s\n' "$*"; }

# Deliberately fail closed if the upstream spec layout changes.
patch_spec() {
    python3 - "$1" "$2" "$3" <<'PY'
import pathlib, re, sys
path = pathlib.Path(sys.argv[1])
version, revision = sys.argv[2:]
s = path.read_text()
assert re.fullmatch(r'4\.\d+\.\d+', version), 'Invalid OpenSSL version'
assert re.fullmatch(r'[1-9]\d*', revision), 'Invalid build revision'
def replace(pattern, replacement, expected=1):
    global s
    s2, n = re.subn(pattern, replacement, s, flags=re.M)
    if n != expected:
        raise SystemExit(f'Unexpected upstream spec layout: {pattern}: {n} matches (expected {expected})')
    s = s2
if re.search(r'^\s*Source100\s*:', s, re.M | re.I) or '--with-openssl=' in s or 'bundled(openssl)' in s:
    raise SystemExit('Source100 or bundled OpenSSL already present')
# Modify the Release tag rather than the upstream release macro, preserving Epoch.
replace(r'^(Release:[ \t]*[^\n]+)$', lambda m: m[1] + '.ech' + revision)
replace(r'^(Source0:[^\n]+)$', lambda m: m[1] + '\nSource100: https://github.com/openssl/openssl/releases/download/openssl-%{ech_openssl_version}/openssl-%{ech_openssl_version}.tar.gz')
# Upstream license terminology is retained; append the bundled library license.
replace(r'^(License:[^\n]+)$', lambda m: m[1] + ' AND Apache-2.0\nBuildRequires: perl-core\nBuildRequires: perl\nProvides: bundled(openssl) = %{ech_openssl_version}')
s = '%global ech_openssl_version ' + version + '\n' + s
# Extract inside the source tree immediately before %build, after upstream %prep.
replace(r'^%build[ \t]*$', lambda m: 'tar -xzf %{SOURCE100}\n\n' + m[0])
# Both the regular and debug binaries must use the same OpenSSL source.
replace(r'^(\s*\./configure[ \t]+%\{BASE_CONFIGURE_ARGS\})(?=[ \t\\]|$)', lambda m: m[1] + ' --with-openssl=openssl-%{ech_openssl_version} --with-openssl-opt=no-tests', 2)
# nginx uses the installed ssl.h as its OpenSSL build stamp. OpenSSL 4.1
# preserves the header's source mtime, which can predate objs/Makefile.
# Mark the completed build before make install starts passing RPM's DESTDIR.
replace(r'^%install[ \t]*$', lambda m: 'touch -r objs/Makefile openssl-%{ech_openssl_version}/.openssl/include/openssl/ssl.h\n\n' + m[0])
# RPM copies the relative license file out of the build directory.
replace(r'^%files[ \t]*$', lambda m: m[0] + '\n%license openssl-%{ech_openssl_version}/LICENSE.txt')
path.write_text(s)
PY
}

# Test helper: exercises the very same patch code without downloading/building.
if [[ ${1:-} == --patch-spec ]]; then
    [[ $# == 2 ]] || die 'Usage: --patch-spec PATH'
    patch_spec "$2" "$OPENSSL_VERSION" "$BUILD_REVISION"
    exit
fi
while (($#)); do
    case "$1" in
        --install-deps) INSTALL_DEPS=1;;
        --help|-h) usage; exit 0;;
        *) die "Unknown argument: $1";;
    esac
    shift
done
[[ $NGINX_VERSION =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die 'Invalid NGINX_VERSION'
[[ $OPENSSL_VERSION =~ ^4\.[0-9]+\.[0-9]+$ ]] || die 'OPENSSL_VERSION must be 4.x.y'
[[ $UPSTREAM_RELEASE =~ ^[0-9]+$ && $BUILD_REVISION =~ ^[1-9][0-9]*$ ]] || die 'Invalid release number'
[[ $(uname -m) == x86_64 || $(uname -m) == aarch64 ]] || die 'Only x86_64 and aarch64 are targeted'
# shellcheck disable=SC1091
source "$SCRIPT_DIR/lib/build-platform.sh"
EL_MAJOR=$(el_major_version)
if (( EUID == 0 )); then
    printf 'WARNING: building as root; a disposable EL build VM/container or non-root user is recommended.\n' >&2
    SUDO=()
else
    SUDO=(sudo)
fi
if ((INSTALL_DEPS)); then
    log 'Installing build tools (does not install nginx)'
    "${SUDO[@]}" dnf install -y rpm-build dnf-plugins-core python3 curl cpio binutils gcc make perl-core
fi
for cmd in rpm rpmkeys rpmbuild rpm2cpio python3 curl cpio readelf sha256sum tar; do
    command -v "$cmd" >/dev/null || die "Missing $cmd; use --install-deps"
done
mkdir -p "$OUTPUT_DIR"
OUTPUT_DIR=$(cd "$OUTPUT_DIR" && pwd -P)
# Every run has isolated RPM build directories. Keep them for debugging.
TOPDIR=$(mktemp -d "$OUTPUT_DIR/.rpmbuild.XXXXXXXX")
mkdir -p "$TOPDIR"/{BUILD,BUILDROOT,RPMS,SOURCES,SPECS,SRPMS}
log "Build workspace: $TOPDIR"
log "Nginx release: $NGINX_VERSION; OpenSSL release: $OPENSSL_VERSION"
fetch() { curl --proto '=https' --proto-redir '=https' --http1.1 --fail --show-error --location --connect-timeout 30 --retry 2 --retry-connrefused -o "$2.part" "$1" && mv "$2.part" "$2"; }

SRPM_NAME="nginx-${NGINX_VERSION}-${UPSTREAM_RELEASE}.el${EL_MAJOR}.ngx.src.rpm"
SRPM="$TOPDIR/$SRPM_NAME"
log 'Downloading and verifying official nginx SRPM'
fetch "https://nginx.org/packages/rhel/$EL_MAJOR/SRPMS/$SRPM_NAME" "$SRPM"
# A digest-only RPM check is insufficient. Require a valid signature from a key
# already trusted in the local RPM database; never silently import a remote key.
SIG=$(LC_ALL=C rpmkeys --checksig --verbose "$SRPM") || die 'SRPM signature verification failed; import the verified nginx.org signing key first'
printf '%s\n' "$SIG"
grep -Eiq 'signature.*: OK[[:space:]]*$' <<<"$SIG" || die 'No valid RPM signature found'
rpm -ivh --define "_topdir $TOPDIR" "$SRPM"
SPEC="$TOPDIR/SPECS/nginx.spec"
[[ -f $SPEC ]] || die 'Missing upstream nginx.spec'
cp "$SPEC" "$TOPDIR/nginx.spec.upstream"

source "$SCRIPT_DIR/lib/openssl-source.sh"
log 'Downloading OpenSSL and validating SHA-256'
download_openssl_source "$OPENSSL_VERSION" "$TOPDIR/SOURCES/openssl-$OPENSSL_VERSION.tar.gz"

log 'Patching official RPM spec'
patch_spec "$SPEC" "$OPENSSL_VERSION" "$BUILD_REVISION"
if ((INSTALL_DEPS)); then
    log 'Installing upstream spec build dependencies'
    "${SUDO[@]}" dnf builddep -y "$SPEC"
fi
log 'Building binary and source RPMs'
rpmbuild --define "_topdir $TOPDIR" --define "dist .el$EL_MAJOR" -ba "$SPEC" 2>&1 | tee "$TOPDIR/build.log"

log 'Verifying packaged nginx and nginx-debug binaries'
mapfile -t packages < <(find "$TOPDIR/RPMS" -type f -name "nginx-${NGINX_VERSION}-*.rpm")
[[ ${#packages[@]} == 1 ]] || die 'Expected exactly one main nginx binary RPM'
PACKAGE=${packages[0]}
mkdir "$TOPDIR/verify"
(cd "$TOPDIR/verify" && rpm2cpio "$PACKAGE" | cpio -idm --quiet)
for name in nginx nginx-debug; do
    binary="$TOPDIR/verify/usr/sbin/$name"
    [[ -x $binary ]] || die "Missing $name binary"
    info=$("$binary" -V 2>&1)
    printf '%s\n' "$info"
    grep -Fq "built with OpenSSL $OPENSSL_VERSION " <<<"$info" || die "$name OpenSSL version mismatch"
    deps=$(readelf -d "$binary")
    if grep -Eq 'NEEDED.*\[lib(ssl|crypto)\.so' <<<"$deps"; then
        die "$name dynamically links OpenSSL"
    fi
    # Check that the ECH configuration directive is present in the binary.
    # This is not a network/handshake test.
    LC_ALL=C grep -aq 'ssl_ech_file' "$binary" || die "$name missing ECH directive"
done
rpm -qp --provides "$PACKAGE" | grep -F "bundled(openssl) = $OPENSSL_VERSION"
DEST="$OUTPUT_DIR/nginx-${NGINX_VERSION}-openssl-${OPENSSL_VERSION}-ech${BUILD_REVISION}-el${EL_MAJOR}-$(uname -m)"
[[ ! -e $DEST ]] || die "Output already exists: $DEST (increment BUILD_REVISION or change OUTPUT_DIR)"
mkdir "$DEST"
find "$TOPDIR/RPMS" "$TOPDIR/SRPMS" -type f -name '*.rpm' -exec cp -t "$DEST" -- {} +
cp "$SPEC" "$TOPDIR/build.log" "$DEST/"
(cd "$DEST" && sha256sum -- ./*.rpm > SHA256SUMS)
log "Build and binary checks passed. Artifacts: $DEST"
printf 'No RPM installed; no running service modified. End-to-end ECH handshake still needs testing.\n'
