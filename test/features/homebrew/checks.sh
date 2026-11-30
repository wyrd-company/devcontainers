#!/usr/bin/env bash
# Shared checks. Set EXPECTED_USER to the account that must own the Homebrew prefix.

set -e

# shellcheck disable=SC1091
source dev-container-features-test-lib

PREFIX=/home/linuxbrew/.linuxbrew
export HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_ANALYTICS=1 HOMEBREW_NO_ENV_HINTS=1

# The test runs as the scenario's remote user, which may differ from the prefix owner.
as_owner() {
    if [ "$(id -un)" = "${EXPECTED_USER}" ]; then bash -c "$*"; else su "${EXPECTED_USER}" -s /bin/bash -c "$*"; fi
}
core_absent() { test ! -e "${PREFIX}/Homebrew/Library/Taps/homebrew/homebrew-core"; }

check "brew is on the PATH" test "$(command -v brew)" = "${PREFIX}/bin/brew"
check "prefix is owned by ${EXPECTED_USER}" test "$(stat -c %U "${PREFIX}")" = "${EXPECTED_USER}"
check "brew runs as ${EXPECTED_USER}" as_owner "brew --version"
check "homebrew/core is not cloned" core_absent
check "brew update works" as_owner "brew update"
check "homebrew/core is still absent after brew update" core_absent
check "formula info comes from the API" as_owner "brew info --json=v2 hello | grep -q '\"name\": \"hello\"'"
check "a bottle installs without homebrew/core" as_owner "brew install hello && ${PREFIX}/bin/hello --version"
check "homebrew/core is still absent after brew install" core_absent

reportResults
