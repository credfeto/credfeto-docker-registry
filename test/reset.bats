#!/usr/bin/env bats

# ./reset (see helpers/host.bash).

load helpers/host

setup() {
    setup_host
}

@test "reset ends in the same state as a fresh install" {
    fresh_install
    printf 'blob\n' > "${DATA_ROOT}/cache/blob"
    FRESH="$(host_state)"
    # Drift: a unit edited by hand, a timer disabled, the link, the egress
    # table and the applied-commit record gone.
    printf '# edited by hand\n' >> "${SYSTEMD_DIR}/registry-firewall-sync.timer"
    grep -vxF "${ZONE_RULE}" "${FIREWALL}/permanent/rich-rules" > "${FIREWALL}/rules" || true
    mv "${FIREWALL}/rules" "${FIREWALL}/permanent/rich-rules"
    systemctl disable --now registry-egress-refresh.timer
    rm -f "${UPDATE_LINK}" "${STATE_DIR}/update-applied-head" "${STUB_STATE}/nft-reg_egress"
    clear_calls

    run "${CHECKOUT}/reset"

    [ "${status}" -eq 0 ]
    [ "$(host_state)" = "${FRESH}" ]
    [ "$(call_line '^docker compose down')" -lt "$(call_line '^systemctl daemon-reload')" ]
    [[ "${output}" == *"Uninstalled"*"Host set up"*"Update complete"* ]]
}
