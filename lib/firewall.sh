# shellcheck shell=sh
# The firewalld zone rules for the registry ports (8008, 8080 and 8081), which
# ./install adds and ./uninstall removes. They do not filter the published
# container port (Docker translates it before firewalld's rules run); the
# ingress table firewall/configure loads does. Needs log.sh and root.sh.

# One rule per line.
ZONE_RULES='rule family="ipv4" source address="10.0.0.0/8" port protocol="tcp" port="8008" accept
rule family="ipv4" source address="192.168.0.0/16" port protocol="tcp" port="8080" accept
rule family="ipv4" source address="172.16.0.0/12" port protocol="tcp" port="8080" accept
rule family="ipv4" source address="10.0.0.0/8" port protocol="tcp" port="8081" accept
rule family="ipv4" source address="192.168.0.0/16" port protocol="tcp" port="8081" accept
rule family="ipv4" source address="172.16.0.0/12" port protocol="tcp" port="8081" accept'

# Adds ($1 = add) or removes ($1 = remove) every rule in ZONE_RULES that is
# missing or present in the permanent config, then reloads firewalld when
# anything changed.
change_zone_rules() {
    zone_changed=false
    # One rule per word: split ZONE_RULES on newlines only, without globbing.
    old_ifs="${IFS}"
    IFS='
'
    set -f
    for rule in ${ZONE_RULES}; do
        if as_root firewall-cmd --permanent --query-rich-rule="${rule}" > /dev/null 2>&1; then
            [ "$1" = "remove" ] || continue
        else
            [ "$1" = "add" ] || continue
        fi
        as_root firewall-cmd --quiet --permanent "--$1-rich-rule=${rule}" || die "Failed to $1 the firewalld rule: ${rule}"
        zone_changed=true
    done
    set +f
    IFS="${old_ifs}"
    if [ "${zone_changed}" = "true" ]; then
        as_root firewall-cmd --quiet --reload || die "Failed to reload firewalld"
    fi
}
