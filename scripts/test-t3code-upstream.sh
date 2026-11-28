#!/usr/bin/env bash

# Startup acceptance for the t3code-server Feature against one upstream T3 Code
# release, for when upstream publishes a new one.
#
# Builds a devcontainer from the Feature source with `version` set, starts it the
# way a workspace does (s6-overlay as PID 1), and proves that the service comes
# up: the console serves HTML on its port within the startup window, `t3 serve`
# runs that version's runtime as the service user with the user's environment,
# `t3 --version` agrees, and the same process is still serving ten seconds later.
# scripts/test-t3code-runtime.sh covers updates and restarts against fixed old
# versions; this script answers only "does this release start".
#
# Usage: scripts/test-t3code-upstream.sh [VERSION]
#   VERSION  an exact upstream version, with or without a leading v, or latest [latest]
#
# Set BASE_IMAGE to test against a published base image instead of building one
# from this checkout.

set -euo pipefail

repo_root="$(cd "$(dirname "$0")/.." && pwd)"
requested="${1:-latest}"
requested="${requested#v}"
if [ "${requested}" != latest ] && ! [[ "${requested}" =~ ^[0-9]+\.[0-9]+\.[0-9]+([-+][0-9A-Za-z.-]+)?$ ]]; then
    printf 'Version must be latest or an exact version, not %s.\n' "${requested}" >&2
    exit 2
fi
base_image="${BASE_IMAGE:-$("${repo_root}/scripts/build-base-image.sh" noble)}"
port=3773
image="devcontainers-t3code-upstream:${requested//+/_}"
workspace="$(mktemp -d)"
name=""

# Isolate the Docker config so the build resolves images anonymously and does
# not inherit a host credential helper.
DOCKER_CONFIG="${workspace}/docker"
export DOCKER_CONFIG
mkdir -p "${DOCKER_CONFIG}"
printf '{}' >"${DOCKER_CONFIG}/config.json"

fail() {
    printf '%s\n' "$1" >&2
    exit 1
}

report_container_state() {
    printf '%s\n' 'T3 Code container state:' >&2
    docker inspect --format '{{.State.Status}} exit={{.State.ExitCode}} error={{.State.Error}}' \
        "${name}" >&2 || true
    printf '%s\n' 'T3 Code service processes:' >&2
    docker exec "${name}" ps -ef >&2 || true
    printf '%s\n' 'T3 Code service log:' >&2
    docker exec "${name}" sh -c 'cat /var/log/t3code-server/current 2>/dev/null || true' >&2 || true
    printf '%s\n' 'T3 Code container log:' >&2
    docker logs "${name}" >&2 || true
}

cleanup() {
    if [ -n "${name}" ]; then
        docker stop "${name}" >/dev/null 2>&1 || true
        docker rm "${name}" >/dev/null 2>&1 || true
    fi
    rm -rf "${workspace}"
}
trap cleanup EXIT

project="${workspace}/project"
mkdir -p "${project}/.devcontainer"
cp -a "${repo_root}/src/features/t3code-server" "${project}/.devcontainer/t3code-server"
cat >"${project}/.devcontainer/devcontainer.json" <<EOF
{
    "image": "${base_image}",
    "features": {
        "./t3code-server": {
            "version": "${requested}",
            "host": "127.0.0.1",
            "port": "${port}"
        }
    }
}
EOF
devcontainer build --workspace-folder "${project}" --image-name "${image}" >/dev/null
printf 'Built T3 Code %s image.\n' "${requested}"
"${repo_root}/scripts/check-sudo-no-all.sh" "${image}"

name="t3code-upstream-test-${RANDOM}-$$"
docker run --detach --name "${name}" "${image}" >/dev/null
printf 'Started T3 Code %s container.\n' "${requested}"

installed="$(docker exec "${name}" /usr/local/bin/t3 --version)" \
    || { report_container_state; fail "t3 --version failed in the container."; }
version="${installed#t3 v}"
if [ "${requested}" != latest ] && [ "${version}" != "${requested}" ]; then
    fail "Feature installed '${installed}' but ${requested} was requested."
fi
printf 'Installed %s.\n' "${installed}"

console=""
deadline=$((SECONDS + 120))
while ((SECONDS < deadline)); do
    if console="$(docker exec "${name}" curl --fail --silent --show-error --connect-timeout 2 --max-time 5 \
        "http://127.0.0.1:${port}/" 2>/dev/null)"; then
        break
    fi
    console=""
    sleep 1
done
if [ -z "${console}" ]; then
    report_container_state
    fail "T3 Code ${version} did not serve its console on port ${port} within the 120-second startup window."
fi
# A here-string, not a pipe: grep -q stops reading early, and under pipefail the
# writer's SIGPIPE would fail a large, valid page
grep -qi '<!doctype html' <<<"${console}" || fail "The console root did not return an HTML document."
printf 'T3 Code %s console became ready.\n' "${version}"

# 's6-supervise t3code-server' and the probing shell also mention t3, so match the
# whole command line.
t3_pid="$(docker exec "${name}" pgrep --full --exact -- '.*/t3 serve( .*)?' | head -n 1 || true)"
[ -n "${t3_pid}" ] || { report_container_state; fail "No T3 Code serve process is running."; }
service_user="$(docker exec "${name}" ps -o user= -p "${t3_pid}" | tr -d ' ')"
[ "${service_user}" = vscode ] || fail "T3 Code serve runs as '${service_user}' rather than the service user."
cmdline="$(docker exec --user vscode "${name}" sh -c "tr '\\0' ' ' </proc/${t3_pid}/cmdline")"
grep -q -- "/.t3/runtime/versions/${version}/" <<<"${cmdline}" \
    || fail "T3 Code serve is not running the ${version} runtime: ${cmdline}"
# Services run with the user's full environment (AGENTS.md)
environment="$(docker exec --user vscode "${name}" sh -c "tr '\\0' '\\n' </proc/${t3_pid}/environ")"
for expected in HOME=/home/vscode USER=vscode LOGNAME=vscode; do
    grep -qx -- "${expected}" <<<"${environment}" || fail "The service environment lacks ${expected}."
done

# Still the same process, still serving: s6 restarting a crashing server would
# answer again from a new process
sleep 10
docker exec "${name}" kill -0 "${t3_pid}" 2>/dev/null \
    || { report_container_state; fail "T3 Code ${version} exited after startup (s6 may have restarted it)."; }
[ "$(docker exec "${name}" pgrep --full --exact -- '.*/t3 serve( .*)?' | head -n 1 || true)" = "${t3_pid}" ] \
    || { report_container_state; fail "T3 Code ${version} was restarted after startup."; }
docker exec "${name}" curl --fail --silent --show-error --max-time 5 "http://127.0.0.1:${port}/" >/dev/null \
    || { report_container_state; fail "T3 Code ${version} stopped serving after startup."; }

printf 'T3 Code %s starts and serves under the t3code-server Feature.\n' "${version}"
