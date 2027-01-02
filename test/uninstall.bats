#!/usr/bin/env bats

# ./uninstall [--purge] after ./install (see helpers/host.bash).

load helpers/host

setup() {
    setup_host
    fresh_install
    # What the host has of its own: a unit and the stack's data.
    printf '[Service]\nExecStart=/bin/true\n' > "${SYSTEMD_DIR}/other.service"
    printf 'blob\n' > "${DATA_ROOT}/cache/blob"
    printf '%s\n' "${UNRELATED_RULE}" >> "${FIREWALL}/permanent/rich-rules"
    printf '%s\n' "${UNRELATED_RULE}" >> "${FIREWALL}/runtime/rich-rules"
    clear_calls
}

# Fails if anything ./install or ./update set up is left.
assert_nothing_left() {
    local unit
    for unit in ${UNITS}; do
        [ -z "$(find "${SYSTEMD_DIR}" -name "${unit}")" ]
        [ ! -e "${STUB_STATE}/systemd/enabled/${unit}" ]
        [ ! -e "${STUB_STATE}/systemd/active/${unit}" ]
    done
    [ ! -e "${UPDATE_LINK}" ] && [ ! -L "${UPDATE_LINK}" ]
    [ ! -e "${SYNC_LINK}" ] && [ ! -L "${SYNC_LINK}" ]
    [ ! -e "${EGRESS_BIN}" ]
    [ "$(cat "${FIREWALL}/permanent/rich-rules")" = "${UNRELATED_RULE}" ]
    [ "$(cat "${FIREWALL}/runtime/rich-rules")" = "${UNRELATED_RULE}" ]
    [ ! -e "${STATE_DIR}" ]
    [ ! -e "${SHARE_DIR}" ]
    [ ! -e "${CONFIG_DIR}" ]
    [ ! -e "${STUB_STATE}/nft-reg_egress" ]
    [ ! -e "${STUB_STATE}/nft-reg_ingress" ]
    [ ! -e "${STUB_STATE}/stack-up" ]
    assert_call '^docker compose down'
    [ -f "${SYSTEMD_DIR}/other.service" ]
}

@test "uninstall removes everything the repo set up and keeps the data and .env" {
    run "${CHECKOUT}/uninstall"

    [ "${status}" -eq 0 ]
    assert_nothing_left
    [ "$(cat "${DATA_ROOT}/cache/blob")" = "blob" ]
    for NAME in ${VOLUMES}; do
        [ -f "${STUB_STATE}/volumes/${NAME}" ]
    done
    [ -f "${CHECKOUT}/.env" ]
}

@test "uninstall --purge removes the data and .env too" {
    run "${CHECKOUT}/uninstall" --purge

    [ "${status}" -eq 0 ]
    assert_nothing_left
    for NAME in ${DATA_DIRS}; do
        [ ! -e "${DATA_ROOT}/${NAME}" ]
    done
    [ -z "$(ls -A "${STUB_STATE}/volumes")" ]
    [ ! -e "${CHECKOUT}/.env" ]
}

@test "uninstall on a host with nothing installed succeeds" {
    run "${CHECKOUT}/uninstall"
    [ "${status}" -eq 0 ]
    clear_calls

    run "${CHECKOUT}/uninstall"

    [ "${status}" -eq 0 ]
    assert_nothing_left
}

@test "uninstall changes nothing when firewalld is not running" {
    rm "${FIREWALL}/running"
    BEFORE="$(host_state)"

    run "${CHECKOUT}/uninstall"

    [ "${status}" -eq 1 ]
    [[ "${output}" == *"firewalld is not running"* ]]
    [ "$(host_state)" = "${BEFORE}" ]
    refute_calls '^docker '
}
