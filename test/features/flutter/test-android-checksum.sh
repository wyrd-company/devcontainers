#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "$0")/../../.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

# Supply a valid ZIP that would install if the checksum guard were bypassed.
mkdir -p "$work/cmdline-tools/bin"
printf '#!/usr/bin/env bash\nexit 0\n' > "$work/cmdline-tools/bin/sdkmanager"
chmod +x "$work/cmdline-tools/bin/sdkmanager"
(cd "$work" && zip -qr sample-untrusted.zip cmdline-tools)

# The installer runs in a separate shell so its errexit behavior is preserved.
if LC_ALL=C bash -euo pipefail -s -- "$root/src/features/flutter/android.sh" "$work" > "$work/install.log" 2>&1 <<'BASH'
source "$1"
work="$2"
ANDROID_HOME="$work/sdk"
curl() { cp "$work/sample-untrusted.zip" "${@: -1}"; }
unzip() {
    touch "$work/unzip-called"
    command unzip "$@"
}
install_android_cmdline_tools
BASH
then
    echo "Expected the installer to reject the Android archive." >&2
    exit 1
fi

if ! grep -Fqx "$work/android.zip: FAILED" "$work/install.log" || [ -e "$work/unzip-called" ] || [ -e "$work/sdk" ]; then
    cat "$work/install.log" >&2
    echo "Expected a checksum failure before extraction or SDK writes." >&2
    exit 1
fi
echo "Rejected the mismatched Android archive before extraction."
