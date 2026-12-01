#!/usr/bin/env bash
# Read OS metadata in a subshell: os-release defines VERSION and other
# generic names that must never overwrite release/build variables.
require_el9() {
    (
        source "${1:-/etc/os-release}" || exit 1
        [[ ${VERSION_ID:-} =~ ^9(\.|$) &&
           ${ID:-} =~ ^(rocky|rhel|almalinux|centos|ol)$ ]]
    ) || die 'Build on an Enterprise Linux 9 host/container'
}
