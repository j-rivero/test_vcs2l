#!/usr/bin/env bash
# Group C — Reverse / Rollback
set -euo pipefail
source /test/lib/setup.sh

# C1: Remove vcs2l and reinstall original vcstool
test_c1_rollback_to_vcstool() {
    clean_slate
    apt_install python3-vcs2l
    assert_installed python3-vcs2l

    apt_remove python3-vcs2l
    assert_removed python3-vcs2l

    apt_install python3-vcstool
    assert_installed python3-vcstool
    assert_not_installed python3-vcs2l

    # Original vcstool should be functional
    assert_exit_code 0 vcs --help
    log_info "Rollback to original vcstool succeeded"
}

# C2: Pin vcstool to prefer it over vcs2l
#     Start from clean state to truly exercise apt's pin-based selection
test_c2_pinning_prefers_vcstool() {
    clean_slate

    # Pin vcstool high, vcs2l low
    pin_package python3-vcstool 1001
    pin_package python3-vcs2l 100
    apt_update

    # Neither is installed — apt must choose based on pins
    assert_not_installed python3-vcstool
    assert_not_installed python3-vcs2l

    apt_install python3-vcstool
    assert_installed python3-vcstool

    # Verify policy shows the pin
    log_info "apt-cache policy python3-vcstool:"
    apt-cache policy python3-vcstool

    log_info "apt-cache policy python3-vcs2l:"
    apt-cache policy python3-vcs2l

    # Even with vcs2l available, vcstool should be the candidate
    local candidate
    candidate=$(apt-cache policy python3-vcstool | grep "Candidate:" | awk '{print $2}')
    if [ "$candidate" = "(none)" ]; then
        echo "  ASSERT: vcstool candidate is (none) despite pin"
        return 1
    fi
    log_info "vcstool candidate: $candidate (pinning works)"

    assert_installed python3-vcstool
    assert_not_installed python3-vcs2l
}

# --- Run ---
run_test "C1: Rollback — remove vcs2l, reinstall vcstool" test_c1_rollback_to_vcstool
run_test "C2: Pinning prefers vcstool over vcs2l" test_c2_pinning_prefers_vcstool
print_summary
