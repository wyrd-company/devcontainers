#!/usr/bin/env bash

set -euo pipefail

log() {
    echo "[opentelemetry-collector] $*"
}

err() {
    echo "[opentelemetry-collector] ERROR: $*" >&2
    exit 1
}

pick_service_user() {
    local requested="${1:-automatic}"
    local candidate

    if [ -n "${requested}" ] && [ "${requested}" != automatic ] && [ "${requested}" != auto ]; then
        id -u "${requested}" >/dev/null 2>&1 \
            || err "Requested service user '${requested}' does not exist."
        echo "${requested}"
        return
    fi

    for candidate in "${_REMOTE_USER:-}" "${_CONTAINER_USER:-}" vscode root; do
        if [ -n "${candidate}" ] && id -u "${candidate}" >/dev/null 2>&1; then
            echo "${candidate}"
            return
        fi
    done

    err "Unable to resolve a service user."
}

# shellcheck disable=SC1091
source "$(dirname "$0")/common.sh"

[ "$(id -u)" -eq 0 ] || err "This Feature must run as root."
[ -r /etc/os-release ] || err "Unable to detect Linux distribution."

requested_version="${VERSION:-latest}"
distribution="${DISTRIBUTION:-core}"
service_user_request="${SERVICEUSER:-automatic}"

# shellcheck disable=SC1091
. /etc/os-release
case "${ID:-} ${ID_LIKE:-}" in
    *debian*|*ubuntu*) ;;
    *) err "This Feature currently supports Debian/Ubuntu-based images." ;;
esac

for required_path in /init /command/s6-rc /etc/s6-overlay/s6-rc.d /etc/s6-overlay/user-bundles.d/user/contents.d; do
    [ -e "${required_path}" ] \
        || err "This Feature requires an s6-overlay 3 image with /init as PID 1."
done

case "${distribution}" in
    core) upstream_binary=otelcol ;;
    contrib) upstream_binary=otelcol-contrib ;;
    *) err "distribution must be 'core' or 'contrib'." ;;
esac

case "$(uname -m)" in
    x86_64|amd64) architecture=amd64 ;;
    arm64|aarch64) architecture=arm64 ;;
    *) err "Unsupported architecture: $(uname -m)." ;;
esac

service_user="$(pick_service_user "${service_user_request}")"
service_home="$(getent passwd "${service_user}" | cut -d: -f6)"
[ -n "${service_home}" ] || err "Unable to resolve the home directory for ${service_user}."

# Rendered secret files from the OpenBao Agent Feature are group-readable.
if [ "${service_user}" != root ] && getent group openbao-secrets >/dev/null 2>&1; then
    usermod -aG openbao-secrets "${service_user}"
fi

export DEBIAN_FRONTEND=noninteractive
apt-get update -y
apt-get install -y --no-install-recommends ca-certificates curl jq

download_dir="$(mktemp -d)"
trap 'rm -rf "${download_dir}"' EXIT

if [ "${requested_version}" = latest ]; then
    log "Resolving the latest stable ${distribution} release for Linux ${architecture}..."
    normalized_version="$(resolve_latest_version)"
else
    [[ "${requested_version}" =~ ^v?[0-9]+\.[0-9]+\.[0-9]+(-[A-Za-z0-9.-]+)?$ ]] \
        || err "version must be 'latest' or a semantic version such as '0.160.0'."
    normalized_version="${requested_version#v}"
fi

archive_name="${upstream_binary}_${normalized_version}_linux_${architecture}.tar.gz"
release_url="https://github.com/open-telemetry/opentelemetry-collector-releases/releases/download/v${normalized_version}"
archive="${download_dir}/${archive_name}"
checksum_file="${archive}.sha256"

log "Downloading ${upstream_binary} ${normalized_version} for Linux ${architecture}."
curl --fail --location --silent --show-error --retry 5 --retry-all-errors \
    --output "${archive}" "${release_url}/${archive_name}"
curl --fail --location --silent --show-error --retry 5 --retry-all-errors \
    --output "${checksum_file}" "${release_url}/${archive_name}.sha256"

expected_checksum="$(tr -d '[:space:]' <"${checksum_file}")"
[[ "${expected_checksum}" =~ ^[0-9a-fA-F]{64}$ ]] \
    || err "Upstream did not publish a valid SHA256 checksum for ${archive_name}."
printf '%s  %s\n' "${expected_checksum}" "${archive}" | sha256sum --check --status \
    || err "Checksum verification failed for ${archive_name}."

extract_dir="${download_dir}/extract"
install -d -m 0755 "${extract_dir}"
tar -xzf "${archive}" -C "${extract_dir}"
[ -x "${extract_dir}/${upstream_binary}" ] \
    || err "The release archive did not contain ${upstream_binary}."
install -m 0755 "${extract_dir}/${upstream_binary}" "/usr/local/bin/${upstream_binary}"
ln -sfn "/usr/local/bin/${upstream_binary}" /usr/local/bin/opentelemetry-collector

config_dir=/etc/opentelemetry-collector
config_file="${config_dir}/config.yaml"
install -d -m 0755 -o root -g root "${config_dir}"
cat >"${config_file}" <<'EOF'
extensions:
  health_check:
    endpoint: 127.0.0.1:13133

receivers:
  otlp:
    protocols:
      grpc:
        endpoint: 127.0.0.1:4317
      http:
        endpoint: 127.0.0.1:4318

processors:
  batch:

exporters:
  debug:

service:
  extensions: [health_check]
  pipelines:
    traces:
      receivers: [otlp]
      processors: [batch]
      exporters: [debug]
    metrics:
      receivers: [otlp]
      processors: [batch]
      exporters: [debug]
    logs:
      receivers: [otlp]
      processors: [batch]
      exporters: [debug]
EOF
chmod 0644 "${config_file}"

printf -v quoted_config '%q' "${config_file}"
cat >/usr/local/bin/opentelemetry-collector-service <<EOF
#!/usr/bin/env bash
set -euo pipefail

secret_file=/run/openbao/secrets/opentelemetry-collector.env
if [ -x /usr/local/bin/openbao-wait-for-secrets ]; then
    /usr/local/bin/openbao-wait-for-secrets opentelemetry-collector
fi
if [ -e "\${secret_file}" ] && [ ! -r "\${secret_file}" ]; then
    echo "[opentelemetry-collector] ERROR: \${secret_file} exists but is not readable by \$(id -un)." >&2
    exit 1
fi
# Root loads no variables that another user can choose. -O: owned by the user of this process.
if [ "\$(id -u)" -eq 0 ] && [ -e "\${secret_file}" ] \\
    && { [ ! -O "\${secret_file}" ] || [ ! -O "\${secret_file%/*}" ]; }; then
    echo "[opentelemetry-collector] ERROR: \${secret_file} belongs to another user; run OpenBao Agent as root, too." >&2
    exit 1
fi
if [ -r "\${secret_file}" ]; then
    # Values are literal text, not shell. The container environment takes precedence.
    while IFS= read -r line || [ -n "\${line}" ]; do
        line="\${line#"\${line%%[![:space:]]*}"}"
        case "\${line}" in
            ''|'#'*) continue ;;
        esac
        name="\${line%%=*}"
        if [ "\${name}" = "\${line}" ] || ! [[ "\${name}" =~ ^[A-Za-z_][A-Za-z0-9_]*\$ ]]; then
            echo "[opentelemetry-collector] ERROR: \${secret_file} contains a line that is not NAME=value." >&2
            exit 1
        fi
        if [ -z "\${!name+x}" ]; then
            export "\${name}=\${line#*=}"
        fi
    done <"\${secret_file}"
fi

exec /usr/local/bin/opentelemetry-collector --config=${quoted_config} "\$@"
EOF
chmod 0755 /usr/local/bin/opentelemetry-collector-service

service_dir=/etc/s6-overlay/s6-rc.d/opentelemetry-collector
install -d -m 0755 "${service_dir}/dependencies.d"
printf 'longrun\n' >"${service_dir}/type"
touch "${service_dir}/dependencies.d/base"
if [ -d /etc/s6-overlay/s6-rc.d/ansible-setup ]; then
    touch "${service_dir}/dependencies.d/ansible-setup"
fi
if [ -d /etc/s6-overlay/s6-rc.d/openbao-secrets ]; then
    touch "${service_dir}/dependencies.d/openbao-secrets"
fi
printf -v quoted_user '%q' "${service_user}"
printf -v quoted_home '%q' "${service_home}"

# Prints the end of the run script, which starts $1 as the service user. Root never loads the
# container's environment, because it can name files that another user can write. A service that
# runs as root gets only the variables named here.
print_start() {
    if [ "${service_user}" != root ]; then
        # With S6_KEEP_ENV=1, with-contenv does not restore the container's PATH.
        # shellcheck disable=SC2016
        printf 'exec s6-setuidgid %s with-contenv /usr/bin/env PATH="${service_path}" HOME=%s USER=%s %s\n' \
            "${quoted_user}" "${quoted_home}" "${quoted_user}" "$1"
        return
    fi
    cat <<START
environment=(PATH="\${PATH}" HOME=${quoted_home} USER=root)
for name in TZ LANG LC_ALL HTTP_PROXY HTTPS_PROXY NO_PROXY http_proxy https_proxy no_proxy SSH_AUTH_SOCK BAO_ADDR VAULT_ADDR; do
    # The second directory is the one that s6-overlay uses with S6_KEEP_ENV=1.
    for file in "/run/s6/container_environment/\${name}" "/run/s6/basedir/env/\${name}"; do
        [ -f "\${file}" ] || continue
        environment+=("\${name}=\$(<"\${file}")")
        break
    done
done
exec s6-setuidgid root env -i "\${environment[@]}" $1
START
}

cat >"${service_dir}/run" <<EOF
#!/bin/bash -p
service_path="\${PATH}"
export PATH=/command:/usr/sbin:/usr/bin:/sbin:/bin
$(print_start /usr/local/bin/opentelemetry-collector-service)
EOF
chmod 0755 "${service_dir}/run"
touch /etc/s6-overlay/user-bundles.d/user/contents.d/opentelemetry-collector

env HOME="${service_home}" USER="${service_user}" \
    /usr/local/bin/opentelemetry-collector validate --config="${config_file}" >/dev/null
rm -rf /var/lib/apt/lists/*
log "Installed ${upstream_binary} ${normalized_version} as an s6 service running as ${service_user}."
