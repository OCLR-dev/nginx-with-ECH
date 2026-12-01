#!/usr/bin/env bash
# Shared source acquisition. Call with VERSION and destination archive.
# Requires fetch() and die() from the calling build script.
download_openssl_source() {
    local version=$1 dest=$2 hash=${OPENSSL_SHA256:-}
    [[ $version =~ ^4\.[0-9]+\.[0-9]+$ ]] || die "Invalid OpenSSL source version: $version"
    local name="openssl-$version.tar.gz" url mirror candidate checksum
    url="https://github.com/openssl/openssl/releases/download/openssl-$version/$name"
    mirror="https://downloads.sourceforge.net/project/openssl-project.mirror/openssl-$version/$name"
    if [[ -z $hash ]]; then
        if [[ $version == 4.1.0 ]]; then
            hash=50c17baf54cb008f6ce42d50deb4b28050a1aad711636cabd4b241c7e90cc2fd
        elif [[ $version == 4.0.3 ]]; then
            hash=325b5c806167c13b40b1ffeadfe0248197c00eccc4cf123ec1e28d2d2fd216d9
        else
            # Never trust an alternate mirror's own checksum as the reference.
            checksum="$dest.upstream.sha256"
            fetch "$url.sha256" "$checksum" ||
                die "Cannot obtain upstream SHA-256 for OpenSSL $version; supply independently verified OPENSSL_SHA256"
            hash=$(grep -Eo '[[:xdigit:]]{64}' "$checksum") ||
                die 'Invalid upstream checksum'
        fi
    fi
    [[ $hash =~ ^[[:xdigit:]]{64}$ ]] || die 'Invalid OpenSSL SHA-256'
    if [[ -n ${OPENSSL_SOURCE_FILE:-} ]]; then
        [[ -f $OPENSSL_SOURCE_FILE && -r $OPENSSL_SOURCE_FILE ]] ||
            die "Cannot read OPENSSL_SOURCE_FILE: $OPENSSL_SOURCE_FILE"
        cp -- "$OPENSSL_SOURCE_FILE" "$dest" || die 'Failed to copy source archive'
        printf '%s  %s\n' "$hash" "$dest" | sha256sum -c - ||
            die 'Local OpenSSL archive checksum mismatch'
        return 0
    fi
    local -a urls
    if [[ -n ${OPENSSL_SOURCE_URL:-} ]]; then
        urls=("$OPENSSL_SOURCE_URL")
    else
        urls=("$url" "$mirror")
    fi
    for candidate in "${urls[@]}"; do
        [[ $candidate == https://* ]] || die 'OpenSSL source URL must use HTTPS'
        printf 'Downloading OpenSSL from %s\n' "$candidate" >&2
        if fetch "$candidate" "$dest"; then
            if printf '%s  %s\n' "$hash" "$dest" | sha256sum -c -; then
                return 0
            fi
            printf 'Checksum mismatch; rejecting archive.\n' >&2
        fi
        rm -f -- "$dest" "$dest.part"
    done
    die 'OpenSSL download failed; use OPENSSL_SOURCE_FILE with a verified release archive'
}
