#!/usr/bin/env bats

# ./update run by registry-update.timer and by hand, after ./install (see
# helpers/host.bash).

load helpers/host

setup() {
    setup_host
    fresh_install
    clear_calls
}

@test "a timer run with nothing new touches no units" {
    BEFORE="$(host_state)"

    run_timer_update

    [ "${status}" -eq 0 ]
    refute_calls '^systemctl '
    refute_calls '^install '
    refute_calls '^firewall-cmd '
    [ "$(host_state)" = "${BEFORE}" ]
    assert_call '^docker compose pull'
    assert_call '^docker compose up -d --remove-orphans'
    [[ "${output}" == *"Update complete (no new commits)"* ]]
}

@test "a manual update with nothing new does no set-up" {
    BEFORE="$(host_state)"

    run "${CHECKOUT}/update"

    [ "${status}" -eq 0 ]
    refute_calls '^systemctl '
    refute_calls '^install '
    refute_calls '^firewall-cmd '
    [ "$(host_state)" = "${BEFORE}" ]
    assert_call '^docker compose pull'
    [[ "${output}" == *"Update complete (no new commits)"* ]]
}

@test "a unit-only commit the firewall sync pulled is applied by the next timer update" {
    push_change systemd/registry-firewall-sync.timer
    NEW_TIMER="$(cat "${UPSTREAM}/systemd/registry-firewall-sync.timer")"

    run_timer_firewall_sync
    [ "${status}" -eq 0 ]
    [ "$(checkout_head)" = "$(upstream_head)" ]
    [ "$(cat "${SYSTEMD_DIR}/registry-firewall-sync.timer")" != "${NEW_TIMER}" ]
    clear_calls

    run_timer_update

    [ "${status}" -eq 0 ]
    [ "$(cat "${SYSTEMD_DIR}/registry-firewall-sync.timer")" = "${NEW_TIMER}" ]
    assert_call '^systemctl daemon-reload'
    assert_call '^systemctl restart .*registry-firewall-sync.timer'
    assert_file_is "$(upstream_head)" "${STATE_DIR}/update-applied-head"
}

@test "a firewall commit is applied by the firewall sync, and its units are left to update" {
    push_change firewall/github-egress-ranges

    run_timer_firewall_sync

    [ "${status}" -eq 0 ]
    cmp -s "${CHECKOUT}/firewall/github-egress-ranges" "${SHARE_DIR}/github-egress-ranges"
    assert_file_is "$(upstream_head)" "${STATE_DIR}/firewall-applied-head"
    refute_calls '^systemctl (daemon-reload|enable|restart .*\.timer)'
    refute_calls '^install .*/etc/systemd/system/'
}

@test "a failed run leaves the state file, and the next run applies the commit" {
    APPLIED="$(checkout_head)"
    push_change docker-compose.yml

    STUB_DOCKER_FAIL="compose up" run "${CHECKOUT}/update"

    [ "${status}" -ne 0 ]
    [ "$(checkout_head)" = "$(upstream_head)" ]
    assert_file_is "${APPLIED}" "${STATE_DIR}/update-applied-head"

    clear_calls
    run "${CHECKOUT}/update"

    [ "${status}" -eq 0 ]
    assert_call '^sudo .*/firewall/configure'
    assert_call '^registry-egress'
    refute_calls '^systemctl (daemon-reload|enable|restart .*\.timer)'
    assert_file_is "$(upstream_head)" "${STATE_DIR}/update-applied-head"
}
