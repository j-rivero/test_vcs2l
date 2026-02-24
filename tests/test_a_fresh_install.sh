#!/usr/bin/env bash
# Group A — Fresh Install (no prior vcstool)
set -euo pipefail
source /test/lib/setup.sh

# A1: Install vcs2l directly
test_a1_install_vcs2l_directly() {
    clean_slate
    apt_install python3-vcs2l

    assert_installed python3-vcs2l
    assert_not_installed python3-vcstool

    # vcs command should work
    assert_exit_code 0 vcs --help

    # vcs2l should declare Provides: python3-vcstool
    assert_provides python3-vcs2l python3-vcstool
}

# A2: Install vcstool by name when both packages are in the repo
#     Real package wins over virtual provider
test_a2_install_vcstool_real_wins() {
    clean_slate

    # Check that both packages are available in the repo
    if ! apt-cache show python3-vcstool >/dev/null 2>&1; then
        echo "  python3-vcstool not in repo — cannot test real vs virtual"
        return 1
    fi

    apt_install python3-vcstool

    assert_installed python3-vcstool
    # Real package should be picked, not vcs2l
    assert_not_installed python3-vcs2l
}

# A3: Install vcstool by name when the real vcstool is blocked (simulated removal from repo)
#     apt should resolve the virtual package to vcs2l
test_a3_install_vcstool_virtual_provider() {
    clean_slate

    # Pin real vcstool to -1 so apt won't consider it — simulates repo removal
    pin_package python3-vcstool -1
    apt_update

    # Now requesting python3-vcstool should resolve to vcs2l via Provides
    apt_install python3-vcstool

    assert_installed python3-vcs2l
    assert_not_installed python3-vcstool
    log_info "apt resolved virtual provider python3-vcs2l correctly"
}

# A4: Install a metapackage that depends on python3-vcstool
#     Document whether apt picks real vcstool or vcs2l
test_a4_metapackage_dependency() {
    clean_slate

    # Pin real vcstool out so virtual provider is tested
    pin_package python3-vcstool -1
    apt_update

    # Create a dummy package for testing
    log_info "Creating dummy metapackage with Depends: python3-vcstool"
    local deb_path
    deb_path=$(create_dummy_deb test-meta 1.0 "python3-vcstool")
    dpkg -i "$deb_path" 2>/dev/null || true
    apt_install -f

    assert_installed test-meta
    assert_installed python3-vcs2l
    assert_not_installed python3-vcstool
    log_info "Metapackage dependency satisfied by vcs2l (virtual provider)"
}

# --- Run ---
run_test "A1: Install vcs2l directly" test_a1_install_vcs2l_directly
run_test "A2: Install vcstool — real wins over virtual" test_a2_install_vcstool_real_wins
run_test "A3: Install vcstool — virtual provider via pin" test_a3_install_vcstool_virtual_provider
run_test "A4: Metapackage dependency resolution" test_a4_metapackage_dependency
print_summary
