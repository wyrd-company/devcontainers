#!/usr/bin/env bash

set -euo pipefail

log() {
    echo "[vector] $*"
}

err() {
    echo "[vector] ERROR: $*" >&2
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
service_user_request="${SERVICEUSER:-automatic}"
api_address="$(normalize_api_address "${APIADDRESS-127.0.0.1:8686}")"
watch_method="${WATCHCONFIGMETHOD:-recommended}"
poll_interval="${WATCHCONFIGPOLLINTERVALSECONDS:-30}"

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

case "${watch_method}" in
    recommended|poll) ;;
    *) err "watchConfigMethod must be 'recommended' or 'poll'." ;;
esac
[[ "${poll_interval}" =~ ^[1-9][0-9]{0,4}$ ]] \
    || err "watchConfigPollIntervalSeconds must be a whole number of seconds from 1 to 99999."

case "$(uname -m)" in
    x86_64|amd64) target=x86_64-unknown-linux-gnu ;;
    arm64|aarch64) target=aarch64-unknown-linux-gnu ;;
    *) err "Unsupported architecture: $(uname -m)." ;;
esac

if [ "${requested_version}" != latest ]; then
    [[ "${requested_version}" =~ ^v?[0-9]+\.[0-9]+\.[0-9]+$ ]] \
        || err "version must be 'latest' or a semantic version such as '0.61.0'."
fi

service_user="$(pick_service_user "${service_user_request}")"
service_group="$(id -gn "${service_user}")"
service_home="$(getent passwd "${service_user}" | cut -d: -f6)"
[ -n "${service_home}" ] || err "Unable to resolve the home directory for ${service_user}."

# The base image's bao-secret answers the openbao secret backend. A pipeline
# that reads a secret fails to load without it; the rest of Vector works.
if [ ! -x /usr/local/bin/bao-secret ]; then
    log "WARNING: /usr/local/bin/bao-secret is missing, so SECRET[openbao.*] cannot be resolved. Use a current ghcr.io/wyrd-company/devcontainers/base image."
fi

export DEBIAN_FRONTEND=noninteractive
apt-get update -y
apt-get install -y --no-install-recommends ca-certificates curl jq

download_dir="$(mktemp -d)"
trap 'rm -rf "${download_dir}"' EXIT

if [ "${requested_version}" = latest ]; then
    log "Resolving the latest stable Vector release..."
    normalized_version="$(resolve_latest_version)"
else
    normalized_version="${requested_version#v}"
fi

archive_name="vector-${normalized_version}-${target}.tar.gz"
checksums_name="vector-${normalized_version}-SHA256SUMS"
release_url="https://github.com/vectordotdev/vector/releases/download/v${normalized_version}"
archive="${download_dir}/${archive_name}"
checksums_file="${download_dir}/${checksums_name}"

log "Downloading Vector ${normalized_version} for ${target}."
curl --fail --location --silent --show-error --retry 5 --retry-all-errors \
    --output "${checksums_file}" "${release_url}/${checksums_name}"
curl --fail --location --silent --show-error --retry 5 --retry-all-errors \
    --output "${archive}" "${release_url}/${archive_name}"

expected_checksum="$(awk -v archive="${archive_name}" '$2 == archive { print $1 }' "${checksums_file}")"
[[ "${expected_checksum}" =~ ^[0-9a-fA-F]{64}$ ]] \
    || err "No valid checksum was published for ${archive_name}."
printf '%s  %s\n' "${expected_checksum}" "${archive}" | sha256sum --check --status \
    || err "Checksum verification failed for ${archive_name}."

extract_dir="${download_dir}/extract"
install -d -m 0755 "${extract_dir}"
tar -xzf "${archive}" -C "${extract_dir}"
binary="${extract_dir}/vector-${target}/bin/vector"
[ -x "${binary}" ] || err "The release archive did not contain bin/vector."
install -m 0755 "${binary}" /usr/local/bin/vector

case "$(/usr/local/bin/vector --version)" in
    "vector ${normalized_version} "*) ;;
    *) err "Installed Vector reports '$(/usr/local/bin/vector --version)', expected ${normalized_version}." ;;
esac

config_file=/etc/vector/vector.yaml
config_dir=/etc/vector/conf.d
data_dir=/var/lib/vector

install -d -m 0755 -o root -g root /etc/vector
# Pipelines can run commands through the exec source, so only the service user
# (and root) may write them.
install -d -m 0755 -o "${service_user}" -g "${service_group}" "${config_dir}"
install -d -m 0750 -o "${service_user}" -g "${service_group}" "${data_dir}"

{
    echo '# Managed by the Vector devcontainer Feature. Add pipelines to /etc/vector/conf.d.'
    printf 'data_dir: %s\n' "${data_dir}"
    echo 'api:'
    if [ -n "${api_address}" ]; then
        echo '  enabled: true'
        printf '  address: "%s"\n' "${api_address}"
    else
        echo '  enabled: false'
    fi
    # Vector resolves secret placeholders even inside comments, so none is written here.
    echo '# The openbao backend reads <mount>/<path>/<field> from OpenBao through BAO_ADDR.'
    echo 'secret:'
    echo '  openbao:'
    echo '    type: exec'
    echo '    command:'
    echo '      - /usr/local/bin/bao-secret'
    echo '      - vector'
} >"${config_file}"
chmod 0644 "${config_file}"

# Vector refuses to validate a configuration without components, so a stub
# pipeline lets Vector itself check the generated file, including apiAddress.
check_dir="${download_dir}/check.d"
install -d -m 0755 "${check_dir}"
cat >"${check_dir}/stub.yaml" <<'EOF'
sources:
  feature_check_source:
    type: demo_logs
    format: json
sinks:
  feature_check_sink:
    type: blackhole
    inputs: [feature_check_source]
EOF
check_output="$(/usr/local/bin/vector validate --no-environment \
    --config-dir "${check_dir}" "${config_file}" 2>&1)" \
    || err "Vector rejected the generated configuration; check apiAddress. ${check_output}"

printf -v quoted_config_file '%q' "${config_file}"
printf -v quoted_config_dir '%q' "${config_dir}"
printf -v quoted_watch_method '%q' "${watch_method}"
printf -v quoted_poll_interval '%q' "${poll_interval}"
# The launcher runs with the user's environment, so its own variables carry a
# reserved prefix and are never exported.
cat >/usr/local/bin/vector-service <<EOF
#!/usr/bin/env bash
set -euo pipefail

__vector_service_config_file=${quoted_config_file}
__vector_service_config_dir=${quoted_config_dir}
__vector_service_watch_method=${quoted_watch_method}
__vector_service_poll_interval=${quoted_poll_interval}
EOF
cat >>/usr/local/bin/vector-service <<'EOF'

# The Feature manages these settings. Some would add configuration beside the
# managed files, and Vector parses all of them even for subcommands.
__vector_service_managed=(
    VECTOR_CONFIG VECTOR_CONFIG_DIR VECTOR_CONFIG_TOML VECTOR_CONFIG_JSON VECTOR_CONFIG_YAML
    VECTOR_WATCH_CONFIG VECTOR_WATCH_CONFIG_METHOD VECTOR_WATCH_CONFIG_POLL_INTERVAL_SECONDS
    VECTOR_ALLOW_EMPTY_CONFIG
)

__vector_service_mode=run
if [ "${1:-}" = validate ]; then
    __vector_service_mode=validate
    shift
fi

unset "${__vector_service_managed[@]}"

if [ "${__vector_service_mode}" = validate ]; then
    exec /usr/local/bin/vector validate \
        --no-environment --resolve-secrets \
        --config-dir "${__vector_service_config_dir}" "$@" "${__vector_service_config_file}"
fi

exec /usr/local/bin/vector \
    --config "${__vector_service_config_file}" \
    --config-dir "${__vector_service_config_dir}" \
    --watch-config \
    --watch-config-method "${__vector_service_watch_method}" \
    --watch-config-poll-interval-seconds "${__vector_service_poll_interval}" \
    --allow-empty-config \
    "$@"
EOF
chmod 0755 /usr/local/bin/vector-service

service_dir=/etc/s6-overlay/s6-rc.d/vector
install -d -m 0755 "${service_dir}/dependencies.d"
printf 'longrun\n' >"${service_dir}/type"
touch "${service_dir}/dependencies.d/base"
if [ -d /etc/s6-overlay/s6-rc.d/ansible-setup ]; then
    touch "${service_dir}/dependencies.d/ansible-setup"
fi
printf -v quoted_user '%q' "${service_user}"
printf -v quoted_home '%q' "${service_home}"
install_uid="$(id -u "${service_user}")"
install_gid="$(id -g "${service_user}")"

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

# The Dev Container CLI can change the service user's UID and GID when it
# creates the container (updateRemoteUserUID), and then fixes the ownership of
# the user's home directory only. The run script runs as root before it drops
# to the service user, so it hands the Feature's paths over:
# - in the pipeline directory, only the files and directories that still have
#   the IDs recorded here, so that files of other owners and bind-mounted
#   project files keep theirs;
# - the data directory belongs to Vector alone, so all of it, which also
#   covers a volume kept from a container with yet another UID.
# Symlinks are not followed. Vector does not start until a repair succeeds.
#
# The user can replace paths in both directories while root works in them:
# - in the shared pipeline directory, reown opens each entry and checks and
#   changes the open file, so root changes nothing but files with a recorded
#   ID, whatever the user puts in their place;
# - root owns the data directory until its contents are done, and hands it over
#   last, so an incomplete repair is repeated at the next start.
cat >"${service_dir}/run" <<EOF
#!/bin/bash -p
service_path="\${PATH}"
export PATH=/command:/usr/sbin:/usr/bin:/sbin:/bin
set -euo pipefail
install_uid=${install_uid}
install_gid=${install_gid}
service_uid="\$(id -u ${quoted_user})"
service_gid="\$(id -g ${quoted_user})"
fail() {
    echo "[vector] ERROR: \$*" >&2
    sleep 10
    exit 1
}
# find -xdev enters a bind mount of the same filesystem, so refuse to repair around any mount.
reject_mounts_in() {
    ! awk -v d="\$1/" 'index(\$5, d) == 1 { found = 1 } END { exit !found }' /proc/self/mountinfo \\
        || fail "Unable to repair the owners in \$1: something is mounted inside it."
}
# Arguments: 4 for the UID or 5 for the GID (indexes of Perl's stat), the ID to replace, the new ID, paths.
# shellcheck disable=SC2016
reown='
    use Fcntl qw(O_RDONLY O_NOFOLLOW O_NONBLOCK);
    my (\$field, \$from, \$to, @paths) = @ARGV;
    my \$failed = 0;
    for my \$path (@paths) {
        if (!sysopen(my \$entry, \$path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)) {
            \$failed = 1;
        } elsif ((stat \$entry)[\$field] == \$from) {
            chown(\$field == 4 ? (\$to, -1) : (-1, \$to), \$entry) or \$failed = 1;
        }
    }
    exit \$failed;
'
if [ "\${service_uid}:\${service_gid}" != "\${install_uid}:\${install_gid}" ]; then
    reject_mounts_in ${config_dir}
fi
if [ "\${service_uid}" != "\${install_uid}" ]; then
    find ${config_dir} -xdev \( -type f -o -type d \) -uid "\${install_uid}" \\
        -execdir /usr/bin/env -i /usr/bin/perl -e "\${reown}" 4 "\${install_uid}" "\${service_uid}" {} + \\
        || fail "Unable to give ${config_dir} to UID \${service_uid}."
fi
if [ "\${service_gid}" != "\${install_gid}" ]; then
    find ${config_dir} -xdev \( -type f -o -type d \) -gid "\${install_gid}" \\
        -execdir /usr/bin/env -i /usr/bin/perl -e "\${reown}" 5 "\${install_gid}" "\${service_gid}" {} + \\
        || fail "Unable to give ${config_dir} to GID \${service_gid}."
fi
owner="\${service_uid}:\${service_gid}"
if [ "\$(stat -c %u:%g ${data_dir})" != "\${owner}" ]; then
    reject_mounts_in ${data_dir}
    if chown root:root ${data_dir} && chmod 0700 ${data_dir} \\
        && find ${data_dir} -xdev -mindepth 1 -depth -execdir chown -h "\${owner}" {} + \\
        && chmod 0750 ${data_dir}; then
        chown "\${owner}" ${data_dir}
    else
        fail "Unable to give ${data_dir} to \${owner}."
    fi
fi
$(print_start /usr/local/bin/vector-service)
EOF
chmod 0755 "${service_dir}/run"
touch /etc/s6-overlay/user-bundles.d/user/contents.d/vector

rm -rf /var/lib/apt/lists/*
log "Installed Vector ${normalized_version} as an s6 service running as ${service_user}; add pipelines to ${config_dir}."
