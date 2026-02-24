#!/usr/bin/env bash
# Shared test helpers for vcs2l replacement test suite
set -euo pipefail

# --- Colors ---
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[0;33m'
BOLD='\033[1m'
RESET='\033[0m'

# --- Counters ---
TESTS_RUN=0
TESTS_PASSED=0
TESTS_FAILED=0
TESTS_SKIPPED=0
FAILED_NAMES=()

# --- Logging ---
log_info()  { echo -e "${BOLD}[INFO]${RESET}  $*"; }
log_pass()  { echo -e "${GREEN}[PASS]${RESET}  $*"; }
log_fail()  { echo -e "${RED}[FAIL]${RESET}  $*"; }
log_skip()  { echo -e "${YELLOW}[SKIP]${RESET}  $*"; }

# --- Assertions ---

assert_installed() {
    local pkg="$1"
    if dpkg-query -W -f='${Status}' "$pkg" 2>/dev/null | grep -q "install ok installed"; then
        return 0
    fi
    echo "  ASSERT: expected '$pkg' to be installed, but it is not"
    return 1
}

assert_not_installed() {
    local pkg="$1"
    if dpkg-query -W -f='${Status}' "$pkg" 2>/dev/null | grep -q "install ok installed"; then
        echo "  ASSERT: expected '$pkg' to NOT be installed, but it is"
        return 1
    fi
    return 0
}

assert_removed() {
    local pkg="$1"
    local status
    status=$(dpkg-query -W -f='${Status}' "$pkg" 2>/dev/null || true)
    if [ -z "$status" ] || echo "$status" | grep -qE "^(deinstall|purge|unknown)"; then
        return 0
    fi
    if echo "$status" | grep -q "install ok installed"; then
        echo "  ASSERT: expected '$pkg' to be removed, but status is: $status"
        return 1
    fi
    return 0
}

assert_purged() {
    local pkg="$1"
    local status
    status=$(dpkg-query -W -f='${Status}' "$pkg" 2>/dev/null || true)
    # Purged means either unknown to dpkg or explicitly purged (no config files left)
    if [ -z "$status" ] || echo "$status" | grep -q "purge"; then
        return 0
    fi
    # "deinstall ok config-files" means removed but not purged
    if echo "$status" | grep -q "config-files"; then
        echo "  ASSERT: expected '$pkg' to be purged, but config files remain: $status"
        return 1
    fi
    if echo "$status" | grep -q "install ok installed"; then
        echo "  ASSERT: expected '$pkg' to be purged, but it is still installed"
        return 1
    fi
    return 0
}

assert_cmd() {
    local cmd="$1"
    local expected="$2"
    local output
    output=$(eval "$cmd" 2>&1) || true
    if echo "$output" | grep -qF "$expected"; then
        return 0
    fi
    echo "  ASSERT: command '$cmd' output did not contain '$expected'"
    echo "  Got: $output"
    return 1
}

assert_exit_code() {
    local expected="$1"
    shift
    local actual=0
    "$@" >/dev/null 2>&1 || actual=$?
    if [ "$actual" -eq "$expected" ]; then
        return 0
    fi
    echo "  ASSERT: expected exit code $expected from '$*', got $actual"
    return 1
}

assert_file_exists() {
    local path="$1"
    if [ -e "$path" ]; then
        return 0
    fi
    echo "  ASSERT: expected file '$path' to exist"
    return 1
}

assert_no_file() {
    local path="$1"
    if [ ! -e "$path" ]; then
        return 0
    fi
    echo "  ASSERT: expected file '$path' to NOT exist"
    return 1
}

assert_provides() {
    local pkg="$1"
    local virtual="$2"
    if apt-cache show "$pkg" 2>/dev/null | grep -q "Provides:.*${virtual}"; then
        return 0
    fi
    echo "  ASSERT: expected '$pkg' to Provide '$virtual'"
    return 1
}

# --- Test runner ---

run_test() {
    local name="$1"
    local func="$2"
    TESTS_RUN=$((TESTS_RUN + 1))
    echo ""
    echo -e "${BOLD}--- $name ---${RESET}"
    if "$func"; then
        TESTS_PASSED=$((TESTS_PASSED + 1))
        log_pass "$name"
    else
        TESTS_FAILED=$((TESTS_FAILED + 1))
        FAILED_NAMES+=("$name")
        log_fail "$name"
    fi
}

skip_test() {
    local name="$1"
    local reason="$2"
    TESTS_RUN=$((TESTS_RUN + 1))
    TESTS_SKIPPED=$((TESTS_SKIPPED + 1))
    echo ""
    log_skip "$name — $reason"
}

# --- Summary ---

print_summary() {
    echo ""
    echo -e "${BOLD}========== TEST SUMMARY ==========${RESET}"
    echo -e "  Total:   $TESTS_RUN"
    echo -e "  ${GREEN}Passed:  $TESTS_PASSED${RESET}"
    echo -e "  ${RED}Failed:  $TESTS_FAILED${RESET}"
    echo -e "  ${YELLOW}Skipped: $TESTS_SKIPPED${RESET}"
    if [ ${#FAILED_NAMES[@]} -gt 0 ]; then
        echo ""
        echo -e "${RED}Failed tests:${RESET}"
        for name in "${FAILED_NAMES[@]}"; do
            echo "  - $name"
        done
    fi
    echo -e "${BOLD}==================================${RESET}"
    return "$TESTS_FAILED"
}

# --- Helpers ---

apt_update() {
    apt-get update -qq
}

apt_install() {
    apt-get install -y --no-install-recommends "$@"
}

apt_remove() {
    apt-get remove -y "$@"
}

apt_purge() {
    apt-get purge -y "$@"
}

# Create a dummy .deb that Depends: on a given package
# Usage: create_dummy_deb <name> <version> <depends>
create_dummy_deb() {
    local name="$1"
    local version="$2"
    local depends="$3"
    local workdir
    workdir=$(mktemp -d)

    cat > "$workdir/control" <<CTRL
Section: misc
Priority: optional
Standards-Version: 3.9.2
Package: ${name}
Version: ${version}
Depends: ${depends}
Description: Dummy package for testing dependency resolution
 This package is auto-generated by the test harness.
CTRL

    (cd "$workdir" && equivs-build control >/dev/null 2>&1)
    echo "$workdir"/${name}_*.deb
}

# Remove both vcstool and vcs2l, clean pins and local repos — guarantees a fresh state
clean_slate() {
    apt-get purge -y python3-vcs2l python3-vcstool 2>/dev/null || true
    apt-get autoremove -y 2>/dev/null || true
    rm -f /etc/apt/preferences.d/*-pin
    rm -f /etc/apt/sources.list.d/local-test*.list
    apt-get update -qq
}

# Pin a package to a specific priority
# Usage: pin_package <pkg> <priority>
pin_package() {
    local pkg="$1"
    local priority="$2"
    cat > /etc/apt/preferences.d/"${pkg}-pin" <<PIN
Package: ${pkg}
Pin: version *
Pin-Priority: ${priority}
PIN
}
