#!/usr/bin/env bash
#
# Fails when a process of vscode can influence what an s6 script in IMAGE does as root.
#
# usage: check-s6-root.sh IMAGE [docker run option...]
#
# It starts the image the way a workspace with user-writable tool directories does: the container's
# PATH begins with a directory of vscode that holds a copy of every command (test/s6-root/plant.sh),
# and BASH_ENV, PYTHONPATH, PERL5OPT and NODE_OPTIONS name files of vscode. Then vscode
#
# - restarts every service, through the sudo rules of the base image;
# - replaces every directory whose parent it can write with a link to a directory of root, and
#   restarts every service again.
#
# After that the container restarts. The check fails when an account other than vscode ran a planted
# command or loaded planted code, or when the directory of root changed.
#
# A race cannot be tested this way, so the check also rejects the commands known to have one.

set -euo pipefail

image="${1:?usage: check-s6-root.sh IMAGE [docker run option...]}"
shift
repo_root="$(cd "$(dirname "$0")/.." && pwd)"
name="check-s6-root-${RANDOM}-$$"
planted_image="${name}:planted"
planted=/opt/planted

cleanup() {
    docker rm --force --volumes "${name}" >/dev/null 2>&1 || true
    docker image rm --force "${planted_image}" >/dev/null 2>&1 || true
}
trap cleanup EXIT

fail() {
    echo "FAIL: ${image}: $1" >&2
    [ -z "${2:-}" ] || printf '%s\n' "$2" >&2
    exit 1
}

# Runs a script in the container with a clean environment.
as() {
    docker exec --user "$1" "${name}" /usr/bin/env -i HOME=/tmp \
        PATH=/command:/usr/sbin:/usr/bin:/sbin:/bin /bin/bash -c "$2"
}

# s6-overlay runs the image's command once it has tried to start every service.
wait_for_boot() {
    local _
    for _ in $(seq 1 180); do
        if as root 'pgrep -x s6-pause' >/dev/null 2>&1; then
            sleep 3
            return 0
        fi
        sleep 1
    done
    docker logs --tail 40 "${name}" >&2
    fail "the container did not finish starting."
}

# Fails when a service does not start again.
restart_services() {
    # shellcheck disable=SC2016
    as vscode '
        status=0
        sudo -n /command/s6-rc -d change user
        sudo -n /command/s6-rc -t 120000 -u change user legacy-services || status=1
        for service in /run/service/*; do
            case "${service##*/}" in
                s6rc-*|s6-linux-init-*) ;;
                *) sudo -n /command/s6-svc -r "${service}" ;;
            esac
        done
        sleep 3
        exit "${status}"
    ' >/dev/null
}

canary_state() {
    as root "find /srv/canary -exec stat -c '%n %u:%g %a' {} +"
}

racy="$(docker run --rm --user root --entrypoint /bin/sh "${image}" -c '
    grep -rnIE -e "-exec (/[a-z/]*)?ch(own|grp|mod) |^[^#]*ch(own|grp|mod) +(-[a-zA-Z]* +)*(-[a-zA-Z]*R|--recursive)" \
        /etc/s6-overlay /etc/services.d /etc/cont-init.d 2>/dev/null || true')"
[ -z "${racy}" ] || fail "vscode can replace a path while root changes owners or modes below it:" "${racy}"

docker build --quiet --build-arg "IMAGE=${image}" --tag "${planted_image}" "${repo_root}/test/s6-root" >/dev/null
image_path="$(docker image inspect --format '{{range .Config.Env}}{{println .}}{{end}}' "${image}" | sed -n 's/^PATH=//p')"
docker run --detach --name "${name}" "$@" \
    --env "PATH=${planted}/bin:${image_path}" \
    --env "BASH_ENV=${planted}/lib/bash-env" \
    --env "PYTHONPATH=${planted}/lib" \
    --env "PERL5LIB=${planted}/lib" --env PERL5OPT=-MPlanted \
    --env "NODE_OPTIONS=--require=${planted}/lib/node.cjs" \
    "${planted_image}" >/dev/null
wait_for_boot
as root 's6-rc --no-lock -a list | grep -qx legacy-services' || fail "a service did not start."
canary="$(canary_state)"
[ "$(wc -l <<<"${canary}")" -eq 3 ] || fail "the check could not read its own files."

# Docker's health check runs as root in the container's environment.
docker exec "${name}" /usr/local/bin/check-s6-health >/dev/null 2>&1 || true
restart_services || fail "vscode could not restart the services."

# shellcheck disable=SC2016
swapped="$(as vscode '
    find / -xdev \( -path /proc -o -path /sys -o -path /dev -o -path /opt/planted \) -prune \
        -o -type d -user vscode -print 2>/dev/null | while IFS= read -r dir; do
        if [ -d "${dir}" ] && [ ! -L "${dir}" ] && [ -w "${dir%/*}" ] \
            && mv "${dir}" "${dir}.moved" 2>/dev/null; then
            ln -s /srv/canary "${dir}"
            echo "${dir}"
        fi
    done')"
# A service that needs one of the replaced directories may fail now.
restart_services || true
docker restart "${name}" >/dev/null
wait_for_boot

[ "$(canary_state)" = "${canary}" ] \
    || fail "root followed a link that vscode put in place of one of these directories: ${swapped//$'\n'/ }" "$(canary_state)"
ran="$(as root 'sort /var/log/planted.log | uniq -c | sort -rn | head -n 30')"
[ -z "${ran}" ] || fail "another account ran what vscode planted:" "${ran}"
as vscode "PATH=${planted}/bin sh -c 'exit 0'" || fail "the planted commands do not run."
echo "vscode cannot influence what the s6 scripts in ${image} do as root."
