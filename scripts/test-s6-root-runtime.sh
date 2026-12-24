#!/usr/bin/env bash
#
# Proves that vscode cannot influence what the s6 scripts of one Feature do as root.
#
# usage: test-s6-root-runtime.sh FEATURE
#
# Installs the Feature on the base image once for each configuration below and runs
# scripts/check-s6-root.sh on the result.

set -euo pipefail

feature="${1:?usage: test-s6-root-runtime.sh FEATURE}"
repo_root="$(cd "$(dirname "$0")/.." && pwd)"
base_image="${BASE_IMAGE:-$("${repo_root}/scripts/build-base-image.sh" noble)}"
metadata="${repo_root}/src/features/${feature}/devcontainer-feature.json"

# One line per configuration: option overrides|docker run options. A Feature with a serviceUser option
# is also tested with a service that runs as root.
configurations() {
    case "${feature}" in
        ansible)
            echo 'SOURCE=/srv/sample-playbook|'
            echo 'SOURCE=/srv/sample-playbook SERVICEUSER=vscode|'
            ;;
        caddy) echo '|' ;;
        caddy-header-auth|dagu|openobserve|opentelemetry-collector|t3code-server|vector)
            echo '|'
            echo 'SERVICEUSER=root|'
            ;;
        codex-cli)
            echo 'EXECSERVER=true|'
            echo 'EXECSERVER=true SERVICEUSER=root|'
            ;;
        docker-in-docker) echo '|--privileged' ;;
        docker-outside-of-docker) echo '|--volume /var/run/docker.sock:/var/run/docker-host.sock' ;;
        openbao-agent)
            echo 'SERVICEUSER=vscode|'
            echo '|'
            ;;
        opencodex)
            echo '|'
            echo 'MODE=standalone|'
            echo 'MODE=standalone SERVICEUSER=root|'
            ;;
        sshd) echo '|' ;;
        *)
            echo "No s6 root configuration for ${feature}." >&2
            exit 1
            ;;
    esac
}

# Every option at its declared default, as the Feature installer reads them.
defaults="$(jq -r '(.options // {}) | to_entries[] | "\(.key | ascii_upcase)=\(.value.default)"' "${metadata}" | tr '\n' ' ')"
configured="$(configurations)"
index=0
while IFS='|' read -r overrides run_options; do
    index=$((index + 1))
    image="devcontainers-s6-root-${feature}:${index}"
    printf '[%s] Testing %s\n' "${feature}" "${overrides:-the default options}"
    docker build \
        --file "${repo_root}/test/ansible-dependency/Dockerfile" \
        --build-arg "BASE_IMAGE=${base_image}" \
        --build-arg "FEATURE=${feature}" \
        --build-arg "FEATURE_ENV=${defaults}${overrides}" \
        --tag "${image}" \
        "${repo_root}" >&2
    "${repo_root}/scripts/check-sudo-no-all.sh" "${image}" &
    checks=("$!")
    # shellcheck disable=SC2086
    "${repo_root}/scripts/check-s6-root.sh" "${image}" ${run_options} &
    checks+=("$!")
    # With this setting s6-overlay gives every script the container's environment.
    # shellcheck disable=SC2086
    "${repo_root}/scripts/check-s6-root.sh" "${image}" ${run_options} --env S6_KEEP_ENV=1 &
    checks+=("$!")
    failed=0
    for check in "${checks[@]}"; do wait "${check}" || failed=1; done
    [ "${failed}" -eq 0 ] || exit 1
done <<<"${configured}"
