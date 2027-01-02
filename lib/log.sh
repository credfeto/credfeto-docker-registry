# shellcheck shell=sh
# Messages for the host scripts (install, update, uninstall, reset and
# firewall/configure and sync).

die() {
    printf '\n\033[31m✗\033[0m %s\n' "$*" >&2
    exit 1
}

info() {
    printf '\n\033[32m→\033[0m %s\n' "$*"
}

warn() {
    printf '\nWarning: %s\n' "$*" >&2
}

success() {
    printf '\n\033[32m✓\033[0m %s\n' "$*"
}
