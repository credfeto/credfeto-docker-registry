# shellcheck shell=sh
# Reading settings from the stack's .env (ENV_FILE).

# Prints the last value set for key $1 in .env, without one pair of
# surrounding double or single quotes (as Docker Compose reads it).
env_value() {
    [ -f "${ENV_FILE}" ] || return 0
    sed -n "s/^[[:space:]]*$1[[:space:]]*=[[:space:]]*//p" "${ENV_FILE}" | tail -n 1 |
        sed -e 's/[[:space:]]*$//' -e 's/^"\(.*\)"$/\1/' -e t -e "s/^'\\(.*\\)'\$/\\1/"
}
