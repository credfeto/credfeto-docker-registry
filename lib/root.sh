# shellcheck shell=sh
# Running commands as root: the timer runs the scripts as root, a person runs
# them as a user with sudo.

is_root() {
    [ "$(id -u)" -eq 0 ]
}

# Root runs commands directly; anyone else goes through sudo.
as_root() {
    if is_root; then
        "$@"
    else
        sudo "$@"
    fi
}
