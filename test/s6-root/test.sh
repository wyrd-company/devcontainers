#!/usr/bin/env bash
#
# Regression test for scripts/check-s6-root.sh. Adds sample services to BASE and asserts that the
# check accepts it or rejects it for the expected reason.

set -euo pipefail

base="${1:?usage: test.sh BASE_IMAGE}"
repo_root="$(cd "$(dirname "$0")/../.." && pwd)"
check="${repo_root}/scripts/check-s6-root.sh"
work_dir="$(mktemp -d)"
trap 'rm -rf "${work_dir}"' EXIT

fixed_path='export PATH=/command:/usr/sbin:/usr/bin:/sbin:/bin'
drop='exec s6-setuidgid vscode with-contenv /usr/bin/env HOME=/home/vscode sleep infinity'

# try_one <"accept" or the expected failure> <service type> <script>
try_one() {
    local expected="$1" type="$2" script="$3" output build_dir tag
    build_dir="$(mktemp -d "${work_dir}/XXXXXX")"
    tag="check-s6-root-sample:$$-${build_dir##*/}"
    printf '%s\n' "${script}" >"${build_dir}/script"
    cat >"${build_dir}/Dockerfile" <<EOF
FROM ${base}
COPY --chmod=0755 script /usr/local/bin/sample-script
RUN dir=/etc/s6-overlay/s6-rc.d/sample && install -d "\${dir}/dependencies.d" && touch "\${dir}/dependencies.d/base" \\
    && echo ${type%-up} >"\${dir}/type" && touch /etc/s6-overlay/user-bundles.d/user/contents.d/sample \\
    && if [ ${type} = longrun ]; then mv /usr/local/bin/sample-script "\${dir}/run"; \\
    elif [ ${type} = oneshot-up ]; then mv /usr/local/bin/sample-script "\${dir}/up"; else echo /usr/local/bin/sample-script >"\${dir}/up"; fi
EOF
    docker build --quiet --tag "${tag}" "${build_dir}" >/dev/null
    if output="$(HEALTH_SECONDS="${HEALTH_SECONDS:-120}" "${check}" "${tag}" 2>&1)"; then
        output="accept"
    fi
    docker image rm --force "${tag}" >/dev/null 2>&1 || true
    if ! grep -Fq -- "${expected}" <<<"${output}"; then
        printf 'Expected "%s" for:\n%s\n\nGot:\n%s\n' "${expected}" "${script}" "${output}" >&2
        exit 1
    fi
    printf 'ok: %s: %s\n' "${expected}" "$(sed -n '1p;$p' <<<"${script}" | tr '\n' ' ')"
}

# The cases do not depend on each other. Runs up to four at a time.
cases=0
try() {
    cases=$((cases + 1))
    while [ "$(jobs -rp | wc -l)" -ge 4 ]; do sleep 0.2; done
    { try_one "$@" && touch "${work_dir}/passed-${cases}"; } &
}

try accept longrun "#!/bin/bash -p
${fixed_path}
install -d -o vscode /run/sample
${drop}"
try 'UID 0 ran bash' longrun '#!/command/with-contenv bash
exec s6-setuidgid vscode sleep infinity'
try 'UID 0 ran bash' longrun "#!/usr/bin/env bash
${fixed_path}
${drop}"
try 'UID 0 ran id' longrun "#!/bin/bash -p
id >/dev/null
${fixed_path}
${drop}"
try 'UID 0 loaded BASH_ENV' longrun "#!/command/with-contenv /bin/bash
${fixed_path}
${drop}"
try 'the first command of a oneshot' oneshot-up 's6-setuidgid vscode /bin/true'
HEALTH_SECONDS=20 try 'a service is not healthy' longrun "#!/bin/bash -p
${fixed_path}
exec false"
try "do not get the container's PATH" longrun "#!/bin/bash -p
${fixed_path}
exec s6-setuidgid vscode /bin/sleep infinity"
try "get the container's environment" longrun "#!/bin/bash -p
${fixed_path}
exec with-contenv /bin/sleep infinity"
try 'UID 0 ran true' oneshot '#!/command/with-contenv /bin/sh
/usr/bin/env true'
try 'root followed a link' longrun "#!/bin/bash -p
${fixed_path}
install -d -o vscode /run/sample
mkdir -p /run/sample/nested
chown vscode /run/sample/nested
${drop}"
try 'while root changes owners' longrun "#!/bin/bash -p
${fixed_path}
find /run/sample -exec chown -h vscode {} +
${drop}"

wait
passed="$(find "${work_dir}" -maxdepth 1 -name 'passed-*' | wc -l)"
echo "${passed} of ${cases} cases passed."
[ "${passed}" -eq "${cases}" ]
