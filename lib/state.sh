# shellcheck shell=sh
# Host paths the scripts keep state, programs and data in, shared with
# firewall/ (configure, sync and egress).

# REGISTRY_UPDATE_ROOT, unset on a host, puts every host path the scripts use
# (in lib/ and firewall/) under another directory; only the tests under test/
# set it.

# The state directory: the applied-commit records and the egress settings.
# Keep in sync with STATE_DIR in firewall/egress.
# shellcheck disable=SC2034 # used by the scripts that source this file
STATE_DIR="${REGISTRY_UPDATE_ROOT:-}/var/lib/credfeto-docker-registry"

# The commit the last successful ./update applied, written by root at the end
# of the run.
# shellcheck disable=SC2034 # used by the scripts that source this file
APPLIED_HEAD_FILE="${STATE_DIR}/update-applied-head"

# The ranges firewall/egress reads (keep in sync with RANGES_DIR there), the
# rendered ingress table and the egress program firewall/configure installs.
# shellcheck disable=SC2034 # used by the scripts that source this file
SHARE_DIR="${REGISTRY_UPDATE_ROOT:-}/usr/local/share/credfeto-docker-registry"
# shellcheck disable=SC2034 # used by the scripts that source this file
CONFIG_DIR="${REGISTRY_UPDATE_ROOT:-}/etc/credfeto-docker-registry"
# shellcheck disable=SC2034 # used by the scripts that source this file
EGRESS_BIN="${REGISTRY_UPDATE_ROOT:-}/usr/local/bin/registry-egress"
# What firewall/egress replaced in older versions.
# shellcheck disable=SC2034 # used by the scripts that source this file
LEGACY_EGRESS_REFRESH_BIN="${REGISTRY_UPDATE_ROOT:-}/usr/local/bin/registry-refresh-egress-ipsets"

# The stack's data, as "volume-name:directory" pairs: external volumes
# bind-backed to the folders. ./install creates them; ./uninstall keeps them
# unless --purge.
# shellcheck disable=SC2034 # used by the scripts that source this file
DATA_VOLUMES="registry-data:${REGISTRY_UPDATE_ROOT:-}/data/registry registry-cache-data:${REGISTRY_UPDATE_ROOT:-}/data/cache"
# zot runs as the image's nonroot user, which must own the cache folder.
# shellcheck disable=SC2034 # used by the scripts that source this file
ZOT_UID=65532
# shellcheck disable=SC2034 # used by the scripts that source this file
ZOT_CACHE_DIR="${REGISTRY_UPDATE_ROOT:-}/data/cache"

# What ./install renders into the units and timers it installs: when a commit
# changes any of these, ./update runs ./install before it applies the commit.
# shellcheck disable=SC2034 # used by the scripts that source this file
INSTALL_PATHS="install lib/units.sh systemd"

# Prints the state file $1 (a name in STATE_DIR); nothing when it does not
# exist.
read_state() {
    cat "${STATE_DIR}/$1" 2> /dev/null || true
}
