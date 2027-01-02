#!/usr/bin/env bats

# The first deploy of the host script contract (#35) on a host set up by the
# versions before it (see helpers/host.bash): the units the old ./update and
# firewall/configure installed, the links and the records of the commit they
# applied. registry-update.timer runs the old ./update, which pulls the
# contract commit and re-runs the new ./update; that is the run tested here.

load helpers/host

setup() {
    MAIN_LAYOUT=1 setup_host

    ln -s "${CHECKOUT}/update" "${UPDATE_LINK}"
    ln -s "${CHECKOUT}/firewall/sync" "${SYNC_LINK}"
    for NAME in ${UNITS}; do
        printf '# old %s\n[Install]\nWantedBy=timers.target\n' "${NAME}" > "${SYSTEMD_DIR}/${NAME}"
    done
    for NAME in ${TIMERS}; do
        systemctl enable --now "${NAME}"
    done
    for NAME in ${BOOT_SERVICES}; do
        systemctl enable "${NAME}"
    done
    mkdir -p "${STATE_DIR}"
    printf '%s\n' "${MAIN_HEAD}" > "${STATE_DIR}/update-applied-head"
    printf '%s\n' "${MAIN_HEAD}" > "${STATE_DIR}/firewall-applied-head"
    for NAME in ${VOLUMES}; do
        docker volume create "${NAME}"
    done
    : > "${STUB_STATE}/stack-up"
    clear_calls
}

# Runs the new ./update as the old ./update re-runs it after its pull, under
# the old registry-update.service.
run_first_timer_update() {
    run env STUB_UID=0 REGISTRY_UPDATE_LOCKED=1 REGISTRY_UPDATE_TRIGGER=timer \
        REGISTRY_UPDATE_PULLED=1 REGISTRY_UPDATE_CHANGED=1 \
        flock -w 120 -E 75 "${LOCK_FILE}" "${UPDATE_LINK}"
}

# Fails unless the host is on the contract: every unit from systemd/, the
# firewall applied and the contract commit recorded.
assert_deployed() {
    assert_units_installed
    assert_host_config_applied
    assert_file_is "$(checkout_head)" "${STATE_DIR}/update-applied-head"
    [ -f "${STUB_STATE}/stack-up" ]
}

@test "the first timer update after main's commit runs install and applies everything" {
    run_first_timer_update

    [ "${status}" -eq 0 ]
    [[ "${output}" == *"Running ./install --no-update"* ]]
    assert_deployed
    [ "$(grep -c REGISTRY_UPDATE_TRIGGER "${SYSTEMD_DIR}/registry-update.service")" -eq 0 ]

    # Nothing is left to apply.
    clear_calls
    run_timer_update
    [ "${status}" -eq 0 ]
    refute_calls '^systemctl '
    [[ "${output}" == *"Update complete (no new commits)"* ]]
}

@test "the first timer update with no applied-commit record runs install and applies everything" {
    rm "${STATE_DIR}/update-applied-head"

    run_first_timer_update

    [ "${status}" -eq 0 ]
    [[ "${output}" == *"No usable record of an applied commit"* ]]
    assert_deployed
}

@test "the contract commit pulled by the firewall sync first is deployed by the next timer update" {
    git -C "${CHECKOUT}" reset --quiet --hard "${MAIN_HEAD}"
    rm "${STATE_DIR}/firewall-applied-head"

    run_timer_firewall_sync
    [ "${status}" -eq 0 ]
    [ "$(checkout_head)" = "$(upstream_head)" ]
    run_timer_update

    [ "${status}" -eq 0 ]
    assert_deployed
}
