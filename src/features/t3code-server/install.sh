#!/usr/bin/env bash

set -euo pipefail

# shellcheck disable=SC1091
source "$(dirname "$0")/common.sh"

require_root
check_debian_family
ensure_s6_overlay
ensure_apt_packages ca-certificates curl python3 tar util-linux

[[ "${PORT}" =~ ^[0-9]+$ ]] || err "port must be an integer between 1 and 65535."
[ "${#PORT}" -le 5 ] || err "port must be an integer between 1 and 65535."
((10#${PORT} >= 1 && 10#${PORT} <= 65535)) || err "port must be an integer between 1 and 65535."

if [ -n "${DNSNAME}" ]; then
    [ "${#DNSNAME}" -le 253 ] || err "dnsName exceeds the 253-character DNS limit."
    IFS=. read -r -a dns_labels <<<"${DNSNAME}"
    [ "${#dns_labels[@]}" -ge 2 ] || err "dnsName must be a fully qualified DNS name."
    for label in "${dns_labels[@]}"; do
        [[ "${label}" =~ ^[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?$ ]] \
            || err "dnsName contains an invalid DNS label: '${label}'."
    done
    [ -d /etc/caddy/conf.d ] \
        || err "dnsName requires the Caddy Feature and its /etc/caddy/conf.d directory."
    [ -d /etc/caddy/required-hosts.d ] \
        || err "dnsName requires a Caddy Feature version with DNS readiness support."
fi

case "$(dpkg --print-architecture)" in
    amd64) arch=x64 ;;
    arm64) arch=arm64 ;;
    *) err "T3 Code release archives support amd64 and arm64 only." ;;
esac

service_user="$(pick_service_user "${SERVICEUSER}")"
service_home="$(user_home_dir "${service_user}")"
[ -n "${service_home}" ] || err "Unable to resolve the home directory for ${service_user}."

lib_dir=/usr/local/lib/t3code-server
install -d -m 0755 "${lib_dir}"
install -m 0755 "$(dirname "$0")/service-state.py" "${lib_dir}/service-state.py"
install -m 0755 "$(dirname "$0")/t3code-runtime" "${lib_dir}/t3code-runtime"
install -m 0755 "$(dirname "$0")/resolve-executable.cjs" "${lib_dir}/resolve-executable.cjs"
install -m 0755 "$(dirname "$0")/resolve-package-source.py" "${lib_dir}/resolve-package-source.py"
install -m 0755 "$(dirname "$0")/browser-setup" "${lib_dir}/browser-setup"
install -m 0755 "$(dirname "$0")/t3code-server-update" /usr/local/bin/t3code-server-update

mapfile -t resolution < <(python3 "${lib_dir}/resolve-package-source.py" "${VERSION}" "${arch}")
[ "${#resolution[@]}" -eq 4 ] || err "Unable to resolve T3 Code ${VERSION}."
package_kind="${resolution[0]}"
package_source="${resolution[1]}"
resolved_version="${resolution[2]}"
checksums_url="${resolution[3]}"

# The runtime tool and the update command read this file; the service wrapper
# exports the server settings from it.
cat >"${lib_dir}/config.env" <<EOF
T3CODE_SERVER_USER=$(printf '%q' "${service_user}")
T3CODE_SERVER_HOME=$(printf '%q' "${service_home}")
T3CODE_SERVER_ARCH=$(printf '%q' "${arch}")
T3CODE_SERVER_PORT=$(printf '%q' "${PORT}")
T3CODE_SERVER_HOST=$(printf '%q' "${HOST}")
T3CODE_SERVER_MODE=$(printf '%q' "${SERVEMODE}")
EOF
chmod 0644 "${lib_dir}/config.env"

install -d -m 0755 -o "${service_user}" -g "$(id -gn "${service_user}")" "${service_home}/.t3"

case "${package_kind}" in
    archive)
        log "Installing T3 Code ${resolved_version} from ${package_source}"
        "${lib_dir}/t3code-runtime" install-archive "${resolved_version}" "${package_source}" "${checksums_url}"
        ;;
    npm)
        log "Installing ${package_source} with npm"
        command -v npm >/dev/null 2>&1 || err "npm is required to install ${package_source}."
        ensure_apt_packages build-essential
        installed="$("${lib_dir}/t3code-runtime" install-npm "${package_source}")"
        resolved_version="${resolved_version:-${installed}}"
        ;;
    *)
        err "Unknown package kind '${package_kind}'."
        ;;
esac
"${lib_dir}/t3code-runtime" select "${resolved_version}"

if [ "${BROWSERDEPENDENCIES:-true}" = true ]; then
    log "Installing the libraries and fonts T3's browser needs"
    "${lib_dir}/browser-setup" --packages-only
fi

# `t3` on PATH always runs the version the service is selected to run, except
# `t3 browser setup`, which runs the root-owned browser-setup. The service user may
# run `t3 browser setup` through sudo. sudo matches the arguments as one space-joined
# string, so `sudo t3 "browser setup"` matches the grant too: under sudo the wrapper
# never falls through to the user-writable runtime.
cat >/usr/local/bin/t3 <<EOF
#!/bin/bash
set -euo pipefail
if [ "\${1-}" = browser ] && [ "\${2-}" = setup ]; then
    shift 2
    exec ${lib_dir@Q}/browser-setup "\$@"
fi
if [ "\$(id -u)" -eq 0 ] && [ -n "\${SUDO_USER-}" ] && [ "\${SUDO_USER}" != root ]; then
    echo "t3: through sudo, only 'sudo t3 browser setup' is allowed; run other t3 commands without sudo." >&2
    exit 1
fi
exec "\$(${lib_dir@Q}/t3code-runtime selected-entry)" "\$@"
EOF
chmod 0755 /usr/local/bin/t3

printf -v quoted_home '%q' "${service_home}"
printf -v quoted_port '%q' "${PORT}"
printf -v quoted_host '%q' "${HOST}"
printf -v quoted_mode '%q' "${SERVEMODE}"

cat >/usr/local/bin/t3code-server <<EOF
#!/usr/bin/env bash
set -euo pipefail

export HOME=${quoted_home}
export USER=${service_user@Q}
export LOGNAME=${service_user@Q}
export T3CODE_NO_BROWSER=1

default_port=${quoted_port}
default_host=${quoted_host}
default_mode=${quoted_mode}
port="\${T3CODE_PORT:-\${default_port}}"
host="\${T3CODE_HOST:-\${default_host}}"
mode="\${T3CODE_SERVE_MODE:-\${default_mode}}"
${lib_dir@Q}/t3code-runtime bootstrap
if [ -f "\${HOME}/.t3/runtime/service-state.json" ]; then
    # Upstream's launcher starts children with only the serve subcommand, so pass the same
    # resolved settings through its supported environment instead of flags.
    export T3CODE_HOME="\${HOME}/.t3"
    export T3CODE_HOST="\${host}" T3CODE_PORT="\${port}"
    if [ -n "\${mode}" ]; then
        export T3CODE_MODE="\${mode}"
    else
        unset T3CODE_MODE
    fi
    exec "\${HOME}/.t3/runtime/service-launcher" __service-launcher "\$@"
fi
args=(serve --host="\${host}" --port="\${port}" --base-dir "\${HOME}/.t3")
if [ -n "\${mode}" ]; then
    args+=(--mode="\${mode}")
fi

# A restarted service runs whichever version is selected by then.
exec "\$(${lib_dir@Q}/t3code-runtime selected-entry)" "\${args[@]}" "\$@"
EOF
chmod 0755 /usr/local/bin/t3code-server

service_dir=/etc/s6-overlay/s6-rc.d/t3code-server
install -d -m 0755 "${service_dir}/dependencies.d"
printf 'longrun\n' >"${service_dir}/type"
touch "${service_dir}/dependencies.d/base"
if [ -d /etc/s6-overlay/s6-rc.d/ansible-setup ]; then
    touch "${service_dir}/dependencies.d/ansible-setup"
fi

printf -v quoted_user '%q' "${service_user}"
# T3 Code starts agents that are npm packages. They need a node on PATH, and the container's can
# belong to another user.
node_path=
if [ "${service_user}" = root ] && command -v node >/dev/null 2>&1; then
    node_path=":/usr/local/lib/t3code-server/bin"
    install -D -m 0755 "$(readlink -f "$(command -v node)")" /usr/local/lib/t3code-server/bin/node
fi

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
environment=(PATH="\${PATH}:${service_home}/.local/bin${node_path}" HOME=${quoted_home} USER=root)
for name in TZ LANG LC_ALL HTTP_PROXY HTTPS_PROXY NO_PROXY http_proxy https_proxy no_proxy SSH_AUTH_SOCK BAO_ADDR VAULT_ADDR T3CODE_HOST T3CODE_PORT T3CODE_SERVE_MODE; do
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
$(print_start /usr/local/bin/t3code-server)
EOF
chmod 0755 "${service_dir}/run"
touch /etc/s6-overlay/user-bundles.d/user/contents.d/t3code-server

# The service user updates the service and sets up its browser with root-owned commands and nothing else.
if [ "${service_user}" != root ] && command -v visudo >/dev/null 2>&1; then
    cat >/etc/sudoers.d/t3code-server <<EOF
# Let the T3 Code service user update the service in place.
${service_user} ALL=(root) NOPASSWD: /usr/local/bin/t3code-server-update, /usr/local/bin/t3code-server-update *
# Let it install its browser's libraries and fonts. /usr/local/bin/t3 hands this to a root-owned script.
${service_user} ALL=(root) NOPASSWD: /usr/local/bin/t3 browser setup, /usr/local/bin/t3 browser setup *
EOF
    chmod 0440 /etc/sudoers.d/t3code-server
    visudo --check --file=/etc/sudoers.d/t3code-server >/dev/null
fi

if [ -n "${DNSNAME}" ]; then
    cat >/etc/caddy/conf.d/t3code-server.caddy <<EOF
${DNSNAME} {
    reverse_proxy 127.0.0.1:${PORT}
}
EOF
    chmod 0644 /etc/caddy/conf.d/t3code-server.caddy
    printf '%s\n' "${DNSNAME}" >/etc/caddy/required-hosts.d/t3code-server.host
    chmod 0644 /etc/caddy/required-hosts.d/t3code-server.host
    log "Configured https://${DNSNAME} to proxy to T3 Code on 127.0.0.1:${PORT}."
fi

installed_version="$(run_as_user "${service_user}" env HOME="${service_home}" /usr/local/bin/t3 --version)"
"$(dirname "$0")/verify-version.sh" "${installed_version}" "${resolved_version}"
log "Installed T3 Code ${installed_version}"
rm -rf /var/lib/apt/lists/*
