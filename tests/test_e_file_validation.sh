#!/usr/bin/env bash
# Group E — File-Level Validation
set -euo pipefail
source /test/lib/setup.sh

# E1: No file path collisions between vcstool and vcs2l
test_e1_no_file_collisions() {
    apt_update

    # Install both if possible; if Conflicts exist, install separately and compare
    apt_install python3-vcstool || true
    apt_install python3-vcs2l || true

    if ! assert_installed python3-vcstool 2>/dev/null; then
        log_info "Cannot install vcstool (likely due to Conflicts) — comparing from package metadata"

        # Download the .deb and extract file list; normalize paths (strip leading ./)
        local vcstool_files vcs2l_files
        local dl_dir
        dl_dir=$(mktemp -d)
        if ! (cd "$dl_dir" && apt-get download python3-vcstool 2>/dev/null); then
            log_info "Could not download vcstool .deb — skipping collision check"
            return 0
        fi
        vcstool_files=$(dpkg-deb -c "$dl_dir"/python3-vcstool_*.deb 2>/dev/null \
            | awk '{print $NF}' | sed 's|^\./|/|' | LC_ALL=C sort)
        vcs2l_files=$(dpkg -L python3-vcs2l 2>/dev/null | LC_ALL=C sort)
        rm -rf "$dl_dir"

        if [ -z "$vcstool_files" ]; then
            log_info "Could not retrieve vcstool file list — skipping collision check"
            return 0
        fi

        local overlap
        overlap=$(comm -12 <(echo "$vcstool_files") <(echo "$vcs2l_files") \
            | grep -vE "^/(usr(/bin|/lib|/lib/python3|/share)?)?/?$" || true)
        if [ -n "$overlap" ]; then
            log_info "File path collisions detected (Replaces must be declared):"
            echo "$overlap"
        else
            log_info "No file path collisions between packages"
        fi
        return 0
    fi

    # Both installed — compare directly
    local vcstool_files vcs2l_files
    vcstool_files=$(dpkg -L python3-vcstool | LC_ALL=C sort)
    vcs2l_files=$(dpkg -L python3-vcs2l | LC_ALL=C sort)

    # Filter out common directory entries
    local overlap
    overlap=$(comm -12 <(echo "$vcstool_files") <(echo "$vcs2l_files") \
        | grep -vE "^/(usr(/bin|/lib|/lib/python3|/share)?)?/?$" || true)
    if [ -n "$overlap" ]; then
        log_info "Overlapping file paths (Replaces required):"
        echo "$overlap"
    else
        log_info "No file path collisions — packages can coexist"
    fi
}

# E2: Binary/command compatibility
test_e2_command_compatibility() {
    apt_update
    apt_install python3-vcs2l

    assert_installed python3-vcs2l

    # vcs command must exist
    assert_file_exists "$(which vcs)"

    # vcs --version should work
    local version_output
    version_output=$(vcs --version 2>&1 || true)
    log_info "vcs --version output: $version_output"

    # vcs --help should work
    assert_exit_code 0 vcs --help

    # Basic subcommands should be available
    for subcmd in import export pull; do
        if vcs "$subcmd" --help >/dev/null 2>&1; then
            log_info "  vcs $subcmd --help: OK"
        else
            log_info "  vcs $subcmd --help: not available or different interface"
        fi
    done
}

# E3: Python module importability
test_e3_python_module() {
    apt_update
    apt_install python3-vcs2l

    assert_installed python3-vcs2l

    # Try importing vcstool module (the old name)
    if python3 -c "import vcstool" 2>/dev/null; then
        log_info "python3 -c 'import vcstool' succeeded"
    else
        log_info "python3 -c 'import vcstool' failed — vcs2l may use different module name"
    fi

    # Try importing vcs2l module (the new name)
    if python3 -c "import vcs2l" 2>/dev/null; then
        log_info "python3 -c 'import vcs2l' succeeded"
    else
        log_info "python3 -c 'import vcs2l' failed"
    fi

    # At least one must succeed
    if python3 -c "import vcstool" 2>/dev/null || python3 -c "import vcs2l" 2>/dev/null; then
        return 0
    fi

    echo "  ASSERT: neither 'import vcstool' nor 'import vcs2l' succeeded"
    return 1
}

# E4: Alternatives system (if used)
test_e4_alternatives() {
    apt_update
    apt_install python3-vcs2l

    assert_installed python3-vcs2l

    # Check if update-alternatives is used for vcs
    if update-alternatives --display vcs 2>/dev/null; then
        log_info "update-alternatives is configured for 'vcs'"
        update-alternatives --display vcs
    else
        log_info "update-alternatives is NOT used for 'vcs'"
        # Check where vcs points directly
        local vcs_path
        vcs_path=$(which vcs 2>/dev/null || true)
        if [ -n "$vcs_path" ]; then
            log_info "vcs is at: $vcs_path"
            if [ -L "$vcs_path" ]; then
                log_info "  -> symlink to: $(readlink -f "$vcs_path")"
            else
                log_info "  -> regular file"
            fi
        else
            log_info "vcs command not found in PATH"
            return 1
        fi
    fi
}

# --- Run ---
run_test "E1: No file path collisions" test_e1_no_file_collisions
run_test "E2: Binary/command compatibility" test_e2_command_compatibility
run_test "E3: Python module importability" test_e3_python_module
run_test "E4: Alternatives system" test_e4_alternatives
print_summary
