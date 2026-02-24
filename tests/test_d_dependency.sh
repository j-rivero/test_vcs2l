#!/usr/bin/env bash
# Group D — Dependency Resolution Edge Cases
set -euo pipefail
source /test/lib/setup.sh

# D1: Package with Depends: python3-vcstool when only vcs2l is in the repo
test_d1_virtual_satisfies_unversioned_dep() {
    clean_slate

    # Pin real vcstool out to simulate repo removal
    pin_package python3-vcstool -1
    apt_update

    # Create a dummy package that Depends: python3-vcstool (unversioned)
    local deb_path
    deb_path=$(create_dummy_deb test-dep-unversioned 1.0 "python3-vcstool")
    log_info "Created dummy deb: $deb_path"

    # Install the dummy — apt should pull in vcs2l via Provides
    dpkg -i "$deb_path" 2>/dev/null || true
    apt_install -f

    assert_installed test-dep-unversioned
    assert_installed python3-vcs2l
    assert_not_installed python3-vcstool
    log_info "Unversioned Depends: python3-vcstool satisfied by vcs2l"
}

# D2: Package with Depends: python3-vcstool (>= 0.4) (versioned dependency)
test_d2_versioned_dep() {
    clean_slate

    # Pin real vcstool out
    pin_package python3-vcstool -1
    apt_update

    # Check if vcs2l declares versioned Provides
    local provides
    provides=$(apt-cache show python3-vcs2l 2>/dev/null | grep "^Provides:" || true)
    log_info "vcs2l Provides: ${provides:-<none>}"

    # Create a dummy package with versioned dependency
    local deb_path
    deb_path=$(create_dummy_deb test-dep-versioned 1.0 "python3-vcstool (>= 0.4)")
    log_info "Created dummy deb: $deb_path"

    dpkg -i "$deb_path" 2>/dev/null || true

    if apt_install -f 2>&1; then
        # apt succeeded — versioned Provides must be declared
        assert_installed test-dep-versioned
        assert_installed python3-vcs2l
        assert_not_installed python3-vcstool
        log_info "Versioned dependency satisfied by vcs2l (has versioned Provides)"
    else
        # apt failed — vcs2l does not have versioned Provides
        log_info "Versioned dependency NOT satisfied — vcs2l lacks versioned Provides"
        log_info "vcs2l needs 'Provides: python3-vcstool (= X.Y)' for this to work"
        return 1
    fi
}

# D3: Simultaneous install of vcs2l + a package depending on vcstool
test_d3_simultaneous_install() {
    clean_slate

    # Create dummy that depends on python3-vcstool
    local deb_path
    deb_path=$(create_dummy_deb test-dep-simul 1.0 "python3-vcstool")

    # Copy deb to a local repo so apt can resolve it
    local repo_dir=/tmp/local-repo
    mkdir -p "$repo_dir"
    cp "$deb_path" "$repo_dir/"
    (cd "$repo_dir" && dpkg-scanpackages . /dev/null 2>/dev/null | gzip > Packages.gz)
    echo "deb [trusted=yes] file://$repo_dir ./" > /etc/apt/sources.list.d/local-test.list
    apt_update

    # Install both simultaneously
    apt_install python3-vcs2l test-dep-simul

    assert_installed python3-vcs2l
    assert_installed test-dep-simul
    log_info "Simultaneous install succeeded — vcs2l satisfies vcstool dependency"
}

# D4: vcs2l installed as auto dependency, then autoremoved
#     Starts from clean state to avoid leftover reverse dependencies from other tests.
test_d4_autoremove() {
    clean_slate

    # Remove any leftover dummy packages from prior tests
    apt-get purge -y test-dep-unversioned test-dep-versioned test-dep-simul 2>/dev/null || true
    apt-get autoremove -y 2>/dev/null || true
    rm -f /etc/apt/sources.list.d/local-test*.list
    apt_update

    # Create dummy that depends on python3-vcs2l directly
    local deb_path
    deb_path=$(create_dummy_deb test-dep-auto 1.0 "python3-vcs2l")

    local repo_dir=/tmp/local-repo-d4
    mkdir -p "$repo_dir"
    cp "$deb_path" "$repo_dir/"
    (cd "$repo_dir" && dpkg-scanpackages . /dev/null 2>/dev/null | gzip > Packages.gz)
    echo "deb [trusted=yes] file://$repo_dir ./" > /etc/apt/sources.list.d/local-test-d4.list
    apt_update

    # Install the dummy package — vcs2l will be pulled in as a dependency (auto-installed)
    apt_install test-dep-auto

    assert_installed test-dep-auto
    assert_installed python3-vcs2l

    # Mark vcs2l as auto-installed
    apt-mark auto python3-vcs2l

    # Verify no other installed packages depend on vcs2l
    log_info "Reverse dependencies of python3-vcs2l (installed):"
    apt-cache rdepends --installed python3-vcs2l 2>/dev/null || true

    # Remove the parent package
    apt_remove test-dep-auto
    assert_removed test-dep-auto

    # Autoremove should clean up vcs2l
    apt-get autoremove -y

    assert_not_installed python3-vcs2l
    log_info "vcs2l was autoremoved as expected"
}

# D5: vcs2l already installed; third package Depends: python3-vcstool
#     apt should NOT pull in real vcstool — the dependency is already satisfied by vcs2l
test_d5_dep_satisfied_without_real_vcstool() {
    clean_slate
    apt_install python3-vcs2l
    assert_installed python3-vcs2l

    # Create a dummy package that Depends: python3-vcstool
    local deb_path
    deb_path=$(create_dummy_deb test-dep-no-real 1.0 "python3-vcstool")

    # Put it in a local repo so apt can resolve it
    local repo_dir=/tmp/local-repo-d5
    mkdir -p "$repo_dir"
    cp "$deb_path" "$repo_dir/"
    (cd "$repo_dir" && dpkg-scanpackages . /dev/null 2>/dev/null | gzip > Packages.gz)
    echo "deb [trusted=yes] file://$repo_dir ./" > /etc/apt/sources.list.d/local-test-d5.list
    apt_update

    log_info "Installing test-dep-no-real (Depends: python3-vcstool) with vcs2l already present..."
    apt_install test-dep-no-real

    assert_installed test-dep-no-real
    assert_installed python3-vcs2l
    assert_not_installed python3-vcstool

    log_info "Third-party dep on python3-vcstool satisfied by vcs2l — real vcstool NOT installed"
}

# --- Run ---
run_test "D1: Unversioned dep satisfied by virtual provider" test_d1_virtual_satisfies_unversioned_dep
run_test "D2: Versioned dep behavior" test_d2_versioned_dep
run_test "D3: Simultaneous install with dependency" test_d3_simultaneous_install
run_test "D4: Autoremove vcs2l after parent removed" test_d4_autoremove
run_test "D5: Dep on vcstool satisfied by vcs2l without installing real vcstool" test_d5_dep_satisfied_without_real_vcstool
print_summary
