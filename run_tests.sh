#!/usr/bin/env bash
# Top-level runner: builds base image, runs each test group in isolated containers
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
IMAGE_NAME="vcs2l-test-base"

RED='\033[0;31m'
GREEN='\033[0;32m'
BOLD='\033[1m'
RESET='\033[0m'

TOTAL=0
PASSED=0
FAILED=0
FAILED_GROUPS=()

# --- Build base image ---
echo -e "${BOLD}Building base Docker image...${RESET}"
docker build -t "$IMAGE_NAME" -f "$SCRIPT_DIR/Dockerfile.base" "$SCRIPT_DIR"
echo ""

# --- Run a test group ---
run_group() {
    local test_script="$1"
    local group_name
    group_name=$(basename "$test_script" .sh)

    TOTAL=$((TOTAL + 1))
    echo -e "${BOLD}============================================${RESET}"
    echo -e "${BOLD}Running: $group_name${RESET}"
    echo -e "${BOLD}============================================${RESET}"

    if docker run --rm \
        --name "vcs2l-test-${group_name}" \
        "$IMAGE_NAME" \
        bash "/test/tests/$(basename "$test_script")"; then
        PASSED=$((PASSED + 1))
        echo -e "${GREEN}[GROUP PASS]${RESET} $group_name"
    else
        FAILED=$((FAILED + 1))
        FAILED_GROUPS+=("$group_name")
        echo -e "${RED}[GROUP FAIL]${RESET} $group_name"
    fi
    echo ""
}

# --- Run all test groups ---
for test_file in "$SCRIPT_DIR"/tests/test_*.sh; do
    run_group "$test_file"
done

# --- Final summary ---
echo -e "${BOLD}============================================${RESET}"
echo -e "${BOLD}           FINAL SUMMARY${RESET}"
echo -e "${BOLD}============================================${RESET}"
echo -e "  Groups total:  $TOTAL"
echo -e "  ${GREEN}Groups passed: $PASSED${RESET}"
echo -e "  ${RED}Groups failed: $FAILED${RESET}"
if [ ${#FAILED_GROUPS[@]} -gt 0 ]; then
    echo ""
    echo -e "${RED}Failed groups:${RESET}"
    for g in "${FAILED_GROUPS[@]}"; do
        echo "  - $g"
    done
fi
echo -e "${BOLD}============================================${RESET}"

exit "$FAILED"
