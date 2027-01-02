# shellcheck shell=bash
# A throwaway docker cache host for the host script tests (test/*.bats), in
# BATS_TEST_TMPDIR: a bare origin, an upstream clone to commit to, and the
# host's checkout of it (CHECKOUT), holding the real install, update,
# uninstall, reset, lib/, systemd/ and firewall/configure and sync. Every host
# path the scripts use is under REGISTRY_UPDATE_ROOT, and the stubs in
# helpers/stubs (first on PATH) stand in for sudo, systemctl, docker,
# firewall-cmd, nft and the rest: each records its call in STUB_LOG and keeps
# its state in STUB_STATE. In the checkout, firewall/egress is the
# registry-egress stub.

bats_require_minimum_version 1.5.0

REPO_ROOT="$(cd "${BATS_TEST_DIRNAME}/.." && pwd)"

# shellcheck disable=SC2034 # used by the tests that load this file
UNITS="registry-update.service registry-update.timer registry-firewall-sync.service registry-firewall-sync.timer registry-egress-refresh.service registry-egress-refresh.timer registry-ingress-firewall.service"
# shellcheck disable=SC2034 # used by the tests that load this file
TIMERS="registry-update.timer registry-firewall-sync.timer registry-egress-refresh.timer"
# shellcheck disable=SC2034 # used by the tests that load this file
BOOT_SERVICES="registry-ingress-firewall.service"
# shellcheck disable=SC2034 # used by the tests that load this file
VOLUMES="registry-data registry-cache-data"
# shellcheck disable=SC2034 # used by the tests that load this file
DATA_DIRS="registry cache"
# The units that lived in firewall/ before the host script contract (#35)
# moved them to systemd/.
# shellcheck disable=SC2034 # used by the tests that load this file
FIREWALL_UNITS="registry-egress-refresh.service registry-egress-refresh.timer registry-firewall-sync.service registry-firewall-sync.timer registry-ingress-firewall.service"
# A zone rule the host has of its own, which ./uninstall must leave alone.
# shellcheck disable=SC2034 # used by the tests that load this file
UNRELATED_RULE='rule family="ipv4" source address="192.168.86.0/24" port protocol="tcp" port="22" accept'
# One of the zone rules ./install adds.
# shellcheck disable=SC2034 # used by the tests that load this file
ZONE_RULE='rule family="ipv4" source address="192.168.0.0/16" port protocol="tcp" port="8081" accept'

# shellcheck disable=SC2034 # used by the tests that load this file
setup_host() {
    # A commit hook runs the suite with git's variables for the repo under
    # test set; the sandbox's git must not see them.
    unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES GIT_PREFIX
    unset REGISTRY_UPDATE_LOCKED REGISTRY_UPDATE_PULLED REGISTRY_UPDATE_FULL REGISTRY_UPDATE_INSTALLED_HEAD
    unset REGISTRY_UPDATE_CHANGED REGISTRY_UPDATE_TRIGGER
    unset STUB_UID STUB_DOCKER_FAIL
    export GIT_CONFIG_GLOBAL=/dev/null
    export GIT_CONFIG_NOSYSTEM=1
    export GIT_AUTHOR_NAME=Test GIT_AUTHOR_EMAIL=test@example.invalid
    export GIT_COMMITTER_NAME=Test GIT_COMMITTER_EMAIL=test@example.invalid

    export REGISTRY_UPDATE_ROOT="${BATS_TEST_TMPDIR}/root"
    export STUB_BIN="${BATS_TEST_DIRNAME}/helpers/stubs"
    export STUB_STATE="${BATS_TEST_TMPDIR}/stub"
    export STUB_LOG="${STUB_STATE}/calls"
    export PATH="${STUB_BIN}:${PATH}"

    ORIGIN="${BATS_TEST_TMPDIR}/origin.git"
    UPSTREAM="${BATS_TEST_TMPDIR}/upstream"
    CHECKOUT="${BATS_TEST_TMPDIR}/credfeto-docker-registry"
    SYSTEMD_DIR="${REGISTRY_UPDATE_ROOT}/etc/systemd/system"
    UPDATE_LINK="${REGISTRY_UPDATE_ROOT}/usr/local/sbin/registry-update"
    SYNC_LINK="${REGISTRY_UPDATE_ROOT}/usr/local/sbin/registry-firewall-sync"
    EGRESS_BIN="${REGISTRY_UPDATE_ROOT}/usr/local/bin/registry-egress"
    FIREWALL="${STUB_STATE}/firewall"
    LOCK_FILE="${REGISTRY_UPDATE_ROOT}/run/registry-update.lock"
    STATE_DIR="${REGISTRY_UPDATE_ROOT}/var/lib/credfeto-docker-registry"
    SHARE_DIR="${REGISTRY_UPDATE_ROOT}/usr/local/share/credfeto-docker-registry"
    CONFIG_DIR="${REGISTRY_UPDATE_ROOT}/etc/credfeto-docker-registry"
    DATA_ROOT="${REGISTRY_UPDATE_ROOT}/data"

    mkdir -p "${REGISTRY_UPDATE_ROOT}/run/lock" "${SYSTEMD_DIR}" "${REGISTRY_UPDATE_ROOT}/usr/local/bin" \
        "${REGISTRY_UPDATE_ROOT}/usr/local/sbin" "${REGISTRY_UPDATE_ROOT}/usr/local/share" \
        "${REGISTRY_UPDATE_ROOT}/var/lib" "${DATA_ROOT}" "${STUB_STATE}" \
        "${FIREWALL}/permanent" "${FIREWALL}/runtime"
    : > "${STUB_LOG}"
    : > "${FIREWALL}/running"

    make_upstream
    git clone --quiet "${ORIGIN}" "${CHECKOUT}"
    printf '%s\n' UPDATE_MINUTE=17 > "${CHECKOUT}/.env"
    # Where a person runs the scripts, so none can reach the repo under test.
    cd "${CHECKOUT}" || return 1
}

# The host scripts of the repo under test (its working tree, so uncommitted
# changes are tested) and the stubs, copied into the directory $1.
copy_host_scripts() {
    mkdir -p "$1/firewall"
    cp -R "${REPO_ROOT}/install" "${REPO_ROOT}/update" "${REPO_ROOT}/uninstall" "${REPO_ROOT}/reset" \
        "${REPO_ROOT}/docker-compose.yml" "${REPO_ROOT}/zot-config.json" "${REPO_ROOT}/lib" "${REPO_ROOT}/systemd" "$1/"
    for FILE in configure sync ingress.nft.template github-egress-ranges cloudflare-egress-ranges; do
        cp "${REPO_ROOT}/firewall/${FILE}" "$1/firewall/"
    done
    cp "${BATS_TEST_DIRNAME}/helpers/registry-egress" "$1/firewall/egress"
    printf '.env\n' > "$1/.gitignore"
}

# The upstream repo (see copy_host_scripts). With MAIN_LAYOUT=1 its first
# commit (MAIN_HEAD) has the layout before the host script contract (no
# install or lib/units.sh, the firewall units in firewall/)
# and a second commit brings the contract in.
make_upstream() {
    copy_host_scripts "${UPSTREAM}"
    git init --quiet --initial-branch=main "${UPSTREAM}"
    if [ "${MAIN_LAYOUT:-}" = "1" ]; then
        local unit
        mkdir -p "${BATS_TEST_TMPDIR}/contract"
        mv "${UPSTREAM}/install" "${UPSTREAM}/lib/units.sh" "${BATS_TEST_TMPDIR}/contract/"
        for unit in ${FIREWALL_UNITS}; do
            mv "${UPSTREAM}/systemd/${unit}" "${UPSTREAM}/firewall/${unit}"
        done
        git -C "${UPSTREAM}" add .
        git -C "${UPSTREAM}" commit --quiet -m "main"
        # shellcheck disable=SC2034 # used by the tests that load this file
        MAIN_HEAD="$(git -C "${UPSTREAM}" rev-parse HEAD)"
        mv "${BATS_TEST_TMPDIR}/contract/install" "${UPSTREAM}/install"
        mv "${BATS_TEST_TMPDIR}/contract/units.sh" "${UPSTREAM}/lib/units.sh"
        for unit in ${FIREWALL_UNITS}; do
            mv "${UPSTREAM}/firewall/${unit}" "${UPSTREAM}/systemd/${unit}"
        done
    fi
    git -C "${UPSTREAM}" add -A .
    git -C "${UPSTREAM}" commit --quiet -m "first"
    git clone --quiet --bare "${UPSTREAM}" "${ORIGIN}"
    git -C "${UPSTREAM}" remote add origin "${ORIGIN}"
}

# Commits a change to $1 (appends a comment line, creating the file and its
# folder if missing) upstream and pushes it.
push_change() {
    mkdir -p "$(dirname "${UPSTREAM}/$1")"
    printf '# change %s\n' "${RANDOM}" >> "${UPSTREAM}/$1"
    git -C "${UPSTREAM}" add "$1"
    git -C "${UPSTREAM}" commit --quiet -m "change $1"
    git -C "${UPSTREAM}" push --quiet origin main
}

checkout_head() {
    git -C "${CHECKOUT}" rev-parse HEAD
}

upstream_head() {
    git -C "${UPSTREAM}" rev-parse HEAD
}

# Runs ./update as registry-update.timer does: registry-update.service
# runs the link as root under the lock, with REGISTRY_UPDATE_LOCKED=1.
run_timer_update() {
    run env STUB_UID=0 REGISTRY_UPDATE_LOCKED=1 flock -w 120 -E 75 "${LOCK_FILE}" "${UPDATE_LINK}"
}

# Runs firewall/sync as registry-firewall-sync.timer does: as root, through
# its link.
run_timer_firewall_sync() {
    run env STUB_UID=0 "${SYNC_LINK}"
}

# Starts the call log again.
clear_calls() {
    : > "${STUB_LOG}"
}

# Fails, printing them, if any recorded calls match the extended regex $1.
refute_calls() {
    if grep -E -- "$1" "${STUB_LOG}"; then
        echo "unexpected calls matching: $1" >&2
        return 1
    fi
}

# Fails unless a recorded call matches the extended regex $1.
assert_call() {
    grep -qE -- "$1" "${STUB_LOG}" || {
        echo "no call matching: $1" >&2
        cat "${STUB_LOG}" >&2
        return 1
    }
}

# The line number of the first call matching the extended regex $1.
call_line() {
    grep -nE -- "$1" "${STUB_LOG}" | head -n 1 | cut -d: -f1
}

# Fails unless the file $2 holds exactly $1.
assert_file_is() {
    [ -f "$2" ] || {
        echo "missing: $2" >&2
        return 1
    }
    [ "$(cat "$2")" = "$1" ] || {
        echo "$2 holds '$(cat "$2")', expected '$1'" >&2
        return 1
    }
}

# Sets up the host the way ./install does on a fresh host.
fresh_install() {
    run "${CHECKOUT}/install"
    [ "${status}" -eq 0 ] || {
        printf '%s\n' "${output}" >&2
        return 1
    }
}

# Fails unless every unit is installed with no placeholder left, the timers
# and boot services are enabled and the timers active.
assert_units_installed() {
    local unit
    for unit in ${UNITS}; do
        [ -f "${SYSTEMD_DIR}/${unit}" ]
        if grep -q '@[A-Z_]*@' "${SYSTEMD_DIR}/${unit}"; then
            echo "placeholder left in ${unit}" >&2
            return 1
        fi
        cmp -s <(sed 's/@UPDATE_MINUTE@/17/' "${CHECKOUT}/systemd/${unit}") "${SYSTEMD_DIR}/${unit}"
    done
    for unit in ${TIMERS}; do
        [ -f "${STUB_STATE}/systemd/enabled/${unit}" ]
        [ -f "${STUB_STATE}/systemd/active/${unit}" ]
        [ -L "${SYSTEMD_DIR}/timers.target.wants/${unit}" ]
    done
    for unit in ${BOOT_SERVICES}; do
        [ -f "${STUB_STATE}/systemd/enabled/${unit}" ]
        [ -L "${SYSTEMD_DIR}/multi-user.target.wants/${unit}" ]
    done
    grep -qx 'OnCalendar=\*-\*-\* \*:17:00' "${SYSTEMD_DIR}/registry-update.timer"
    [ "$(readlink "${UPDATE_LINK}")" = "${CHECKOUT}/update" ]
    [ "$(readlink "${SYNC_LINK}")" = "${CHECKOUT}/firewall/sync" ]
}

# Fails unless the host set-up outside the units is in place: the data
# folders, the volumes and the zone rules, permanent and running.
assert_host_set_up() {
    local name
    for name in ${DATA_DIRS}; do
        [ -d "${DATA_ROOT}/${name}" ]
    done
    for name in ${VOLUMES}; do
        [ -f "${STUB_STATE}/volumes/${name}" ]
    done
    [ "$(grep -c 'port="80[0-9][0-9]"' "${FIREWALL}/permanent/rich-rules")" -eq 6 ]
    grep -qxF "${ZONE_RULE}" "${FIREWALL}/runtime/rich-rules"
}

# Fails unless the host firewall is applied: the programs and files
# firewall/configure installs, the tables and the record of its commit.
assert_host_config_applied() {
    [ -f "${CONFIG_DIR}/ingress.nft" ]
    cmp -s "${CHECKOUT}/firewall/egress" "${EGRESS_BIN}"
    cmp -s "${CHECKOUT}/firewall/github-egress-ranges" "${SHARE_DIR}/github-egress-ranges"
    cmp -s "${CHECKOUT}/firewall/cloudflare-egress-ranges" "${SHARE_DIR}/cloudflare-egress-ranges"
    assert_file_is false "${STATE_DIR}/egress-enforce"
    [ -f "${STUB_STATE}/nft-reg_egress" ]
    [ -f "${STUB_STATE}/nft-reg_ingress" ]
    assert_file_is "$(checkout_head)" "${STATE_DIR}/firewall-applied-head"
}

# Prints everything about the host the scripts can change: each path under
# REGISTRY_UPDATE_ROOT (type, link target, content hash), the enabled and
# active units, the nftables tables, the Docker volumes and whether the stack
# is up.
host_state() {
    (
        cd "${REGISTRY_UPDATE_ROOT}" || exit 1
        find . -print | LC_ALL=C sort | while IFS= read -r path; do
            if [ -L "${path}" ]; then
                printf '%s -> %s\n' "${path}" "$(readlink "${path}")"
            elif [ -f "${path}" ]; then
                printf '%s %s\n' "${path}" "$(sha256sum < "${path}" | cut -d' ' -f1)"
            else
                printf '%s/\n' "${path}"
            fi
        done
    )
    (
        cd "${STUB_STATE}" || exit 1
        find systemd volumes -print 2> /dev/null | LC_ALL=C sort
        find firewall -type f -print 2> /dev/null | LC_ALL=C sort | while IFS= read -r path; do
            printf '%s:\n' "${path}"
            cat "${path}"
        done
        ls nft-reg_egress nft-reg_ingress stack-up 2> /dev/null || true
    )
}
