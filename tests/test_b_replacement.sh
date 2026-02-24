#!/usr/bin/env bash
# Group B — Upgrade / Replacement (vcstool already installed)
set -euo pipefail
source /test/lib/setup.sh

# B1: Install vcs2l alongside existing vcstool
test_b1_install_alongside() {
    clean_slate
    apt_install python3-vcstool

    assert_installed python3-vcstool

    # Try installing vcs2l alongside
    if apt_install python3-vcs2l 2>&1; then
        # If both installed simultaneously, no Conflicts declared
        if assert_installed python3-vcstool 2>/dev/null && assert_installed python3-vcs2l 2>/dev/null; then
            log_info "Both packages coexist — no Conflicts/Replaces declared"
            # Verify no file conflicts by checking overlapping paths
            local vcstool_files vcs2l_files overlap
            vcstool_files=$(dpkg -L python3-vcstool 2>/dev/null | sort)
            vcs2l_files=$(dpkg -L python3-vcs2l 2>/dev/null | sort)
            overlap=$(comm -12 <(echo "$vcstool_files") <(echo "$vcs2l_files") | grep -v "^/$" | grep -v "^/usr$" | grep -v "^/usr/bin$" | grep -v "^/usr/lib$" || true)
            if [ -n "$overlap" ]; then
                log_info "WARNING: overlapping files detected:"
                echo "$overlap"
            else
                log_info "No file path overlaps between packages"
            fi
            return 0
        fi
    fi

    # If install failed, vcs2l likely declares Conflicts: python3-vcstool
    log_info "vcs2l cannot coexist with vcstool (Conflicts declared) — see B2"
    # Check if vcstool was auto-removed
    if assert_installed python3-vcs2l 2>/dev/null; then
        log_info "vcstool was replaced by vcs2l due to Conflicts/Replaces"
        return 0
    fi

    return 1
}

# B2: Install vcs2l when it declares Conflicts+Replaces
test_b2_conflicts_replaces() {
    clean_slate
    apt_install python3-vcstool

    assert_installed python3-vcstool

    # Check if vcs2l declares Conflicts
    local conflicts
    conflicts=$(apt-cache show python3-vcs2l 2>/dev/null | grep "^Conflicts:" || true)
    local replaces
    replaces=$(apt-cache show python3-vcs2l 2>/dev/null | grep "^Replaces:" || true)

    log_info "vcs2l Conflicts: ${conflicts:-<none>}"
    log_info "vcs2l Replaces:  ${replaces:-<none>}"

    if [ -z "$conflicts" ]; then
        log_info "vcs2l does NOT declare Conflicts — auto-removal not expected"
    fi

    apt_install python3-vcs2l

    assert_installed python3-vcs2l

    if [ -n "$conflicts" ]; then
        # vcstool should have been auto-removed
        assert_not_installed python3-vcstool
        log_info "vcstool auto-removed by Conflicts — clean replacement"
    else
        log_info "vcstool status after vcs2l install:"
        dpkg-query -W -f='${Package} ${Status}\n' python3-vcstool 2>/dev/null || echo "  not in dpkg db"
    fi
}

# B3: Remove vcstool then install vcs2l manually
test_b3_remove_then_install() {
    clean_slate
    apt_install python3-vcstool
    assert_installed python3-vcstool

    apt_remove python3-vcstool
    assert_removed python3-vcstool

    apt_install python3-vcs2l
    assert_installed python3-vcs2l

    # vcs command should work
    assert_exit_code 0 vcs --help
    log_info "Clean transition from remove+install succeeded"
}

# B4: Purge vcstool then install vcs2l
test_b4_purge_then_install() {
    clean_slate
    apt_install python3-vcstool
    assert_installed python3-vcstool

    apt_purge python3-vcstool
    assert_purged python3-vcstool

    apt_install python3-vcs2l
    assert_installed python3-vcs2l

    # No residual config files from vcstool
    local conffiles
    conffiles=$(dpkg-query -W -f='${Conffiles}\n' python3-vcstool 2>/dev/null || true)
    if [ -n "$conffiles" ]; then
        log_info "WARNING: residual conffiles from vcstool found"
        echo "$conffiles"
    else
        log_info "No residual conffiles from vcstool"
    fi

    assert_exit_code 0 vcs --help
}

# B5: apt full-upgrade when real vcstool is removed from the repo index
#     Start with vcstool installed, pin it out, then run full-upgrade WITHOUT
#     pre-installing vcs2l — full-upgrade must handle the transition itself.
test_b5_full_upgrade_obsolete() {
    clean_slate
    apt_install python3-vcstool
    assert_installed python3-vcstool

    log_info "vcstool installed: $(dpkg-query -W -f='${Version}' python3-vcstool)"

    # Simulate vcstool being removed from the repo by pinning it out
    pin_package python3-vcstool -1
    apt_update

    log_info "Before full-upgrade:"
    log_info "  vcstool: $(dpkg-query -W -f='${Status}' python3-vcstool 2>/dev/null || echo 'not in db')"
    log_info "  vcs2l:   $(dpkg-query -W -f='${Status}' python3-vcs2l 2>/dev/null || echo 'not in db')"

    # full-upgrade — with vcstool pinned out, apt may remove it as obsolete
    log_info "Running: apt-get full-upgrade -y"
    apt-get full-upgrade -y 2>&1 || true

    log_info "After full-upgrade:"
    log_info "  vcstool: $(dpkg-query -W -f='${Status}' python3-vcstool 2>/dev/null || echo 'not in db')"
    log_info "  vcs2l:   $(dpkg-query -W -f='${Status}' python3-vcs2l 2>/dev/null || echo 'not in db')"

    # Document what full-upgrade did — vcstool may stay (just pinned, not removed)
    # or be removed. Either way, the system should be consistent.
    if assert_not_installed python3-vcstool 2>/dev/null; then
        log_info "full-upgrade removed obsolete vcstool"
        if assert_installed python3-vcs2l 2>/dev/null; then
            log_info "vcs2l was pulled in as replacement"
        else
            log_info "vcs2l was NOT pulled in — no dependency required it"
        fi
    else
        log_info "full-upgrade kept vcstool installed (pinned out but not removed)"
        log_info "This is expected: full-upgrade does not remove installed packages"
        log_info "unless they conflict with an upgrade. vcstool has no newer version."
    fi

    # At minimum, the system must be in a consistent state
    assert_exit_code 0 dpkg --audit
}

# B6: With vcs2l installed, what happens when user runs apt install python3-vcstool?
#     When both packages are in the repo, apt prefers the real package over the
#     virtual provider when the user explicitly requests it by name. This means
#     apt will REMOVE vcs2l and INSTALL real vcstool (due to Conflicts).
#     This is expected apt behavior — the real package always wins on explicit request.
test_b6_vcstool_replaces_vcs2l_on_explicit_request() {
    clean_slate
    apt_install python3-vcs2l
    assert_installed python3-vcs2l

    # Prove the real python3-vcstool package exists in the repo
    log_info "Real python3-vcstool available in repo:"
    apt-cache policy python3-vcstool
    local candidate
    candidate=$(apt-cache policy python3-vcstool | grep "Candidate:" | awk '{print $2}')
    log_info "Candidate version: $candidate"

    # Show what apt WOULD do (dry-run) — this clearly logs the plan
    log_info "Dry-run: apt-get install --simulate python3-vcstool"
    apt-get install --simulate python3-vcstool 2>&1 || true

    # Now actually attempt the install
    log_info "Running: apt-get install -y python3-vcstool"
    local apt_output
    local apt_rc=0
    apt_output=$(apt-get install -y --no-install-recommends python3-vcstool 2>&1) || apt_rc=$?

    echo "$apt_output"

    log_info "apt exit code: $apt_rc"

    # Verify final state
    log_info "Final package states:"
    log_info "  python3-vcs2l:   $(dpkg-query -W -f='${Status}' python3-vcs2l 2>/dev/null || echo 'not installed')"
    log_info "  python3-vcstool: $(dpkg-query -W -f='${Status}' python3-vcstool 2>/dev/null || echo 'not installed')"

    # When both packages are in the repo, apt installs the real package:
    # it removes vcs2l (Conflicts) and installs the real vcstool.
    # This is standard apt behavior: real packages win over virtual providers
    # on explicit user request.
    assert_installed python3-vcstool
    assert_not_installed python3-vcs2l
    log_info "apt replaced vcs2l with real vcstool on explicit request (expected apt behavior)"
}

# --- Run ---
run_test "B1: Install vcs2l alongside vcstool" test_b1_install_alongside
run_test "B2: Conflicts/Replaces auto-removal" test_b2_conflicts_replaces
run_test "B3: Remove vcstool then install vcs2l" test_b3_remove_then_install
run_test "B4: Purge vcstool then install vcs2l" test_b4_purge_then_install
run_test "B5: full-upgrade with obsolete vcstool" test_b5_full_upgrade_obsolete
run_test "B6: explicit apt install vcstool replaces vcs2l" test_b6_vcstool_replaces_vcs2l_on_explicit_request
print_summary
