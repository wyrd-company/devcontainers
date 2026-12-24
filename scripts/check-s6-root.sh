#!/usr/bin/env bash
#
# Fails when a process of vscode can influence what an s6 script in IMAGE does as root.
#
# usage: check-s6-root.sh IMAGE [docker run option...]
#
# HEALTH_SECONDS limits the wait for healthy services (120).
#
# It starts the image the way a workspace with user-writable tool directories does: the container's
# PATH begins with a directory of vscode that holds a copy of every command (test/s6-root/plant.sh),
# and BASH_ENV, PYTHONPATH, PERL5OPT and NODE_OPTIONS name files of vscode. Then vscode
#
# - restarts every healthy service, through the sudo rules of the base image;
# - replaces every directory whose parent it can write with a link to a directory of root, and
#   restarts every service again.
#
# After that the container restarts. The check fails when an account other than vscode ran a planted
# command or loaded planted code, or when the directory of root changed. It also fails when a service
# is not healthy at first, because the code after the point where it stopped would go untested, and
# when a service of vscode does not get the container's PATH, or one of root gets any of these variables.
#
# Some routes cannot be tested this way, so the check also rejects commands known to have a race, and
# an up or down file that does not name its program by an absolute path.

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

relative="$(docker run --rm --user root --entrypoint /bin/sh "${image}" -c '
    for file in /etc/s6-overlay/s6-rc.d/*/up /etc/s6-overlay/s6-rc.d/*/down; do
        [ ! -f "${file}" ] || grep -vE "^[[:space:]]*(#|$)" "${file}" | head -n 1 | grep -vH --label="${file}" "^/" || true
    done')"
[ -z "${relative}" ] || fail "root looks up the first command of a oneshot on the container's PATH:" "${relative}"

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
canary="$(canary_state)"
[ "$(wc -l <<<"${canary}")" -eq 3 ] || fail "the check could not read its own files."

# Docker's health check runs as root in the container's environment. It passes when every service is
# up and ready and every health probe of a service passes.
for _ in $(seq 1 "${HEALTH_SECONDS:-120}"); do
    if health="$(docker exec "${name}" /usr/local/bin/check-s6-health 2>&1)"; then
        health=""
        break
    fi
    sleep 1
done
if [ -n "${health}" ]; then
    docker logs --tail 40 "${name}" >&2
    fail "a service is not healthy, so the check cannot test all of it: ${health}"
fi

# shellcheck disable=SC2016
without_path="$(as vscode '
    for service in /run/service/*; do
        pid="$(sudo -n /command/s6-svstat -o pid "${service}")"
        [ "$(stat -c %U "/proc/${pid}" 2>/dev/null)" = vscode ] || continue
        tr "\0" "\n" <"/proc/${pid}/environ" | grep -q "^PATH=.*/opt/planted/bin" || echo "${service##*/}"
    done')"
[ -z "${without_path}" ] || fail "these services of vscode do not get the container's PATH: ${without_path//$'\n'/ }"
# shellcheck disable=SC2016
with_environment="$(as root '
    for service in /run/service/*; do
        case "${service##*/}" in s6rc-*|s6-linux-init-*) continue ;; esac
        pid="$(s6-svstat -o pid "${service}")"
        [ "$(stat -c %u "/proc/${pid}" 2>/dev/null)" = 0 ] || continue
        ! grep -aq /opt/planted "/proc/${pid}/environ" || echo "${service##*/}"
    done')"
[ -z "${with_environment}" ] || fail "these root services get the container's environment: ${with_environment//$'\n'/ }"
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
as nobody "${planted}/bin/true; exit"
as root "grep -q ' ran true ' /var/log/planted.log" || fail "the planted commands do not record who runs them."
echo "vscode cannot influence what the s6 scripts in ${image} do as root."
