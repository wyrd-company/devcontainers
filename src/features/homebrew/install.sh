#!/usr/bin/env bash
#-------------------------------------------------------------------------------------------------------------
# Derived from https://github.com/meaningful-ooo/devcontainer-features/tree/main/src/homebrew (2.0.5).
# Changes are described in NOTES.md.
#
# MIT License
#
# Copyright (c) 2022 Meaningful
#
# Permission is hereby granted, free of charge, to any person obtaining a copy
# of this software and associated documentation files (the "Software"), to deal
# in the Software without restriction, including without limitation the rights
# to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
# copies of the Software, and to permit persons to whom the Software is
# furnished to do so, subject to the following conditions:
#
# The above copyright notice and this permission notice shall be included in all
# copies or substantial portions of the Software.
#
# THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
# IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
# FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
# AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
# LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
# OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
# SOFTWARE.
#-------------------------------------------------------------------------------------------------------------

set -euo pipefail

BREW_PREFIX="/home/linuxbrew/.linuxbrew"
BREW_REPOSITORY="${BREW_PREFIX}/Homebrew"
# As upstream: the prefix owner ignores the remote user, so a root remoteUser still gets a vscode-owned prefix.
USERNAME="${USERNAME:-"automatic"}"

log() { echo "[homebrew] $*"; }
err() { echo "[homebrew] ERROR: $*" >&2; exit 1; }

[ "$(id -u)" -eq 0 ] || err 'Script must be run as root. Use sudo, su, or add "USER root" to your Dockerfile.'

# shellcheck source=/dev/null
. /etc/os-release
case "${ID}:${ID_LIKE:-}" in
    debian:*|ubuntu:*|*:*debian*) ;;
    *) err "Unsupported distribution ${ID}; this Feature supports Debian and Ubuntu." ;;
esac

case "$(uname -m)" in
    x86_64|amd64|aarch64|arm64) ;;
    *) err "Unsupported architecture $(uname -m)." ;;
esac

# Ensure that login shells get the correct path if the user updated the PATH using ENV.
rm -f /etc/profile.d/00-restore-env.sh
echo "export PATH=${PATH//$(sh -lc 'echo $PATH')/\$PATH}" > /etc/profile.d/00-restore-env.sh
chmod +x /etc/profile.d/00-restore-env.sh

# Determine the appropriate non-root user
if [ "${USERNAME}" = "auto" ] || [ "${USERNAME}" = "automatic" ]; then
    USERNAME=""
    for candidate in vscode node codespace "$(awk -v val=1000 -F ":" '$3==val{print $1}' /etc/passwd)"; do
        if [ -n "${candidate}" ] && id -u "${candidate}" >/dev/null 2>&1; then
            USERNAME="${candidate}"
            break
        fi
    done
    USERNAME="${USERNAME:-root}"
elif [ "${USERNAME}" = "none" ] || ! id -u "${USERNAME}" >/dev/null 2>&1; then
    USERNAME=root
fi

export DEBIAN_FRONTEND=noninteractive
packages=(bzip2 ca-certificates curl file fonts-dejavu-core g++ git less libz-dev locales make netbase
    openssh-client patch sudo tzdata uuid-runtime)
if ! dpkg -s "${packages[@]}" >/dev/null 2>&1; then
    log "Installing dependencies"
    apt-get update -y
    apt-get -y install --no-install-recommends "${packages[@]}"
fi

# A full clone of Homebrew/brew so that `brew update` works. homebrew/core is not cloned: Homebrew reads
# formulae from its JSON API, and the tap's checkout (over a gigabyte) is only needed to develop formulae.
log "Installing Homebrew to ${BREW_PREFIX}"
mkdir -p "${BREW_PREFIX}"
if [ ! -d "${BREW_REPOSITORY}/.git" ]; then
    git clone https://github.com/Homebrew/brew "${BREW_REPOSITORY}"
fi
mkdir -p "${BREW_PREFIX}/bin"
ln -sfn "${BREW_REPOSITORY}/bin/brew" "${BREW_PREFIX}/bin/brew"
chown -R "${USERNAME}" "${BREW_PREFIX}"

log "Installed $(su "${USERNAME}" -s /bin/sh -c "HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_ANALYTICS=1 '${BREW_PREFIX}/bin/brew' --version" | head -1)"

rm -rf /var/lib/apt/lists/*
log "Done"
