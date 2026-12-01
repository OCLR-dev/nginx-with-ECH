#!/usr/bin/env bash
# Read OS metadata in a subshell: os-release defines VERSION and other
# generic names that must never overwrite release/build variables.
el_major_version() {
    (
        source "${1:-/etc/os-release}" || exit 1
        [[ ${VERSION_ID:-} =~ ^(9|10)(\.|$) &&
           ${ID:-} =~ ^(rocky|rhel|almalinux|centos|ol)$ ]] || exit 1
        echo "${VERSION_ID%%.*}"
    ) || die 'Build on an Enterprise Linux 9 or 10 host/container'
}
