#!/usr/bin/env bash

set -e

# shellcheck disable=SC1091
source dev-container-features-test-lib

PREFIX=/home/linuxbrew/.linuxbrew
FEATURE_USER="$(stat -c %U "${PREFIX}")"
export HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_ANALYTICS=1 HOMEBREW_NO_ENV_HINTS=1

# The test runs as root on a plain image and as the container user on the Microsoft base.
as_user() {
    if [ "$(id -un)" = "${FEATURE_USER}" ]; then bash -c "$*"; else su "${FEATURE_USER}" -s /bin/bash -c "$*"; fi
}

check "brew is on the PATH" test "$(command -v brew)" = "${PREFIX}/bin/brew"
check "prefix is owned by the container user" test "${FEATURE_USER}" = "$(id -un 1000 2>/dev/null || echo root)"
check "brew runs as the user" as_user "brew --version"
check "homebrew/core is not cloned" test ! -e "${PREFIX}/Homebrew/Library/Taps/homebrew/homebrew-core"
check "brew repository is a full clone" test "$(git -C "${PREFIX}/Homebrew" rev-parse --is-shallow-repository)" = false
check "formula info comes from the API" as_user "brew info --json=v2 hello | grep -q '\"name\": \"hello\"'"
check "a bottle installs without homebrew/core" as_user "brew install hello && ${PREFIX}/bin/hello --version"

reportResults
