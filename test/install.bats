#!/usr/bin/env bats

# ./install on a fresh host and when run again (see helpers/host.bash).

load helpers/host

setup() {
    setup_host
}

@test "a fresh install sets up the units and timers, then runs update" {
    run "${CHECKOUT}/install"

    [ "${status}" -eq 0 ]
    assert_units_installed
    for NAME in ${DATA_DIRS}; do
        [ -d "${DATA_ROOT}/${NAME}" ]
    done
    for NAME in ${VOLUMES}; do
        [ -f "${STUB_STATE}/volumes/${NAME}" ]
    done
    assert_host_set_up
    assert_call '^chown -h 65532:65532 '

    # Then ./update: the stack, the host config and the record of the applied
    # commit.
    [ "$(call_line '^systemctl daemon-reload')" -lt "$(call_line '^docker compose up -d --remove-orphans')" ]
    [ -f "${STUB_STATE}/stack-up" ]
    assert_host_config_applied
    assert_file_is "$(checkout_head)" "${STATE_DIR}/update-applied-head"
    [[ "${output}" == *"Host set up"*"Update complete"* ]]
}

@test "install twice is a no-op" {
    fresh_install
    BEFORE="$(host_state)"
    clear_calls

    run "${CHECKOUT}/install"

    [ "${status}" -eq 0 ]
    [ "$(host_state)" = "${BEFORE}" ]
    refute_calls '^install .*/etc/systemd/system/'
    refute_calls '^systemctl (daemon-reload|enable|disable|start|stop)'
    refute_calls '^systemctl restart .*\.timer'
    refute_calls '^docker volume create'
    refute_calls '^firewall-cmd .*--(add|remove)-|^firewall-cmd .*--reload'
}

@test "install --no-update sets up the host without running update" {
    run "${CHECKOUT}/install" --no-update

    [ "${status}" -eq 0 ]
    assert_units_installed
    refute_calls '^docker compose'
    refute_calls '^registry-egress'
    [ ! -e "${STATE_DIR}/update-applied-head" ]
}

@test "install changes nothing with an invalid update minute" {
    printf 'UPDATE_MINUTE=*/15\n' >> "${CHECKOUT}/.env"

    run "${CHECKOUT}/install"

    [ "${status}" -eq 1 ]
    [[ "${output}" == *"not a single minute 0-59"* ]]
    [ -z "$(find "${SYSTEMD_DIR}" -type f)" ]
    refute_calls '^(systemctl|docker) |^firewall-cmd .*--add-'
}

@test "install changes nothing when firewalld is not running" {
    rm "${FIREWALL}/running"

    run "${CHECKOUT}/install"

    [ "${status}" -eq 1 ]
    [[ "${output}" == *"firewalld is not running"* ]]
    [ -z "$(find "${SYSTEMD_DIR}" -type f)" ]
    refute_calls '^(systemctl|docker) '
}
