# shellcheck shell=sh
# The update lock: every job that pulls the checkout or changes the host holds
# it (install, update, uninstall, registry-update.service and firewall/sync),
# so no two of them run at once. Needs log.sh and root.sh.

# Keep in sync with systemd/registry-update.service and firewall/sync.
UPDATE_LOCK_FILE="${REGISTRY_UPDATE_ROOT:-}/run/registry-update.lock"

# Runs the script ($1, its arguments after it) again under the lock and exits
# with its status, unless this process already holds the lock
# (REGISTRY_UPDATE_LOCKED=1, set by registry-update.service and the run
# under the lock): then it returns at once. A lock that is held stops the
# script with an error.
hold_update_lock() {
    [ "${REGISTRY_UPDATE_LOCKED:-}" != "1" ] || return 0

    command -v flock >/dev/null 2>&1 || die "flock is required"

    if ! is_root; then
        # Only root can create files in /run; anyone can lock an existing one.
        command -v sudo >/dev/null 2>&1 || die "sudo is required"
        sudo touch "${UPDATE_LOCK_FILE}" || die "Failed to create ${UPDATE_LOCK_FILE}"
    fi

    lock_status=0
    REGISTRY_UPDATE_LOCKED=1 flock -n -E 75 "${UPDATE_LOCK_FILE}" "$@" || lock_status=$?
    [ "${lock_status}" -ne 75 ] || die "Another update is already running (${UPDATE_LOCK_FILE} is locked)"
    exit "${lock_status}"
}
