#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cat > "$work/nginx.spec" <<'SPEC'
%define base_release 1%{?dist}.ngx
%define BASE_CONFIGURE_ARGS $(echo "--with-http_ssl_module")
Name: nginx
Version: 1.30.8
Release: %{base_release}
Source0: https://nginx.org/download/nginx-%{version}.tar.gz
License: 2-clause BSD-like license
%description
Fixture
%prep
%autosetup -p1
%build
./configure %{BASE_CONFIGURE_ARGS} \
    --with-debug
make %{?_smp_mflags}
./configure %{BASE_CONFIGURE_ARGS} \
    --with-cc-opt="%{WITH_CC_OPT}"
make %{?_smp_mflags}
%install
make install
%files
%{_sbindir}/nginx
SPEC
cp "$work/nginx.spec" "$work/original"
bash -n build.sh
bash build.sh --help >/dev/null
bash build.sh --patch-spec "$work/nginx.spec"
grep -Fx 'Release: %{base_release}.ech2' "$work/nginx.spec"
grep -Fx '%global ech_openssl_version 4.1.0' "$work/nginx.spec"
grep -Fx 'touch -r objs/Makefile openssl-%{ech_openssl_version}/.openssl/include/openssl/ssl.h' "$work/nginx.spec"
grep -Fx 'Provides: bundled(openssl) = %{ech_openssl_version}' "$work/nginx.spec"
grep -Fx '%license openssl-%{ech_openssl_version}/LICENSE.txt' "$work/nginx.spec"
[[ $(grep -Fc -- '--with-openssl=openssl-%{ech_openssl_version} --with-openssl-opt=no-tests' "$work/nginx.spec") == 2 ]]
# Reject double patch and unexpected spec layout without modifying input.
cp "$work/nginx.spec" "$work/patched"
if bash build.sh --patch-spec "$work/nginx.spec" 2>/dev/null; then exit 1; fi
cmp "$work/patched" "$work/nginx.spec"
sed '/^\.\/configure /d' "$work/original" > "$work/bad.spec"
cp "$work/bad.spec" "$work/bad.original"
if bash build.sh --patch-spec "$work/bad.spec" 2>/dev/null; then exit 1; fi
cmp "$work/bad.spec" "$work/bad.original"
cp "$work/original" "$work/override.spec"
OPENSSL_VERSION=4.1.1 BUILD_REVISION=3 bash build.sh --patch-spec "$work/override.spec"
grep -Fx 'Release: %{base_release}.ech3' "$work/override.spec"
grep -Fx '%global ech_openssl_version 4.1.1' "$work/override.spec"
printf 'All spec patch tests passed.\n'
