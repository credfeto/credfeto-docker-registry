# shellcheck shell=sh
# Git in the checkout (BASEDIR). Needs log.sh and root.sh.

# Runs git in the checkout. As root, git runs as the checkout's owner, so a
# scheduled pull neither trips git's safe.directory ownership check nor leaves
# root-owned files in .git that a later pull by that user could not replace.
repo_git() {
    repo_owner="$(stat -c %U "${BASEDIR}/.git")" || die "Could not find the owner of ${BASEDIR}/.git"
    if is_root && [ "${repo_owner}" != "root" ]; then
        command -v runuser >/dev/null 2>&1 || die "runuser is required to run git as ${repo_owner}"
        owner_home="$(getent passwd "${repo_owner}" | cut -d: -f6)"
        [ -n "${owner_home}" ] || die "Could not find the home directory of ${repo_owner}"
        runuser -u "${repo_owner}" -- env HOME="${owner_home}" git -C "${BASEDIR}" "$@"
    else
        git -C "${BASEDIR}" "$@"
    fi
}
