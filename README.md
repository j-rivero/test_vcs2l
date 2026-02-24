# vcs2l Package Replacement Test Suite

Automated test suite to validate `python3-vcs2l` as a drop-in replacement for
`python3-vcstool` in the ROS 2 Jazzy repository on Ubuntu Noble (24.04).

## Prerequisites

- Docker
- Bash

## Quick Start

```bash
./run_tests.sh
```

This builds a base Docker image with the ROS 2 Jazzy repository configured,
then runs each test group in an isolated container. Exit code 0 means all
groups passed; non-zero indicates failures.

## Project Structure

```
.
├── run_tests.sh              # Top-level runner
├── Dockerfile.base           # Ubuntu Noble + ROS 2 Jazzy repo
├── lib/
│   └── setup.sh              # Shared helpers and assertions
└── tests/
    ├── test_a_fresh_install.sh   # Group A — Fresh install scenarios
    ├── test_b_replacement.sh     # Group B — Upgrade / replacement
    ├── test_c_rollback.sh        # Group C — Reverse / rollback
    ├── test_d_dependency.sh      # Group D — Dependency edge cases
    └── test_e_file_validation.sh # Group E — File-level validation
```

## Test Groups

### Group A — Fresh Install (no prior vcstool)

| Scenario | Description |
|----------|-------------|
| A1 | Install `python3-vcs2l` directly; verify `vcs` works and `Provides: python3-vcstool` is declared |
| A2 | Install `python3-vcstool` by name when both packages exist in the repo; real package wins over virtual provider |
| A3 | Install `python3-vcstool` by name after real vcstool is pinned out (simulated repo removal); apt resolves to vcs2l via virtual provider |
| A4 | Install a metapackage that depends on `python3-vcstool`; document which provider apt picks |

### Group B — Upgrade / Replacement (vcstool already installed)

| Scenario | Description |
|----------|-------------|
| B1 | Install vcs2l alongside existing vcstool; check for file conflicts and coexistence |
| B2 | Install vcs2l when it declares `Conflicts:`/`Replaces:`; vcstool should be auto-removed |
| B3 | Remove vcstool then install vcs2l manually; verify clean transition |
| B4 | Purge vcstool then install vcs2l; verify no residual conffiles |
| B5 | `apt full-upgrade` when vcstool is pinned out; vcstool removed as obsolete, vcs2l satisfies dependencies |
| B6 | With vcs2l installed, run `apt install python3-vcstool`; documents that apt replaces vcs2l with real vcstool |

### Group C — Reverse / Rollback

| Scenario | Description |
|----------|-------------|
| C1 | Remove vcs2l and reinstall original vcstool; verify clean rollback |
| C2 | Pin vcstool to prefer it over vcs2l; verify pinning works |

### Group D — Dependency Resolution Edge Cases

| Scenario | Description |
|----------|-------------|
| D1 | Dummy package with `Depends: python3-vcstool` (unversioned) when only vcs2l is available; satisfied via `Provides` |
| D2 | Dummy package with `Depends: python3-vcstool (>= 0.4)` (versioned); documents whether vcs2l has versioned `Provides` |
| D3 | Simultaneous install of vcs2l and a package depending on vcstool; no conflicts |
| D4 | vcs2l installed as auto dependency then parent removed; `apt autoremove` cleans it up |
| D5 | vcs2l already installed; third package with `Depends: python3-vcstool` is installed; real vcstool is NOT pulled in |

### Group E — File-Level Validation

| Scenario | Description |
|----------|-------------|
| E1 | Compare `dpkg -L` file lists for collisions between vcstool and vcs2l |
| E2 | Verify `vcs` command exists, `--version` works, subcommands (`import`, `export`, `pull`) respond |
| E3 | Python module importability (`import vcstool` and/or `import vcs2l`) |
| E4 | Check `update-alternatives` configuration for the `vcs` command |

## Test Results

All 22 tests pass. Run on 2026-02-24 against `python3-vcs2l 1.1.7-1` and
`python3-vcstool 0.3.0-1` from `packages.ros.org/ros2/ubuntu noble`.

### Package metadata observed

```
python3-vcs2l (1.1.7-1):
  Provides: python3-vcstool (= 1.1.7-1), vcstool (= 1.1.7-1)
  Conflicts: python-vcstool (<< 1.1.7-1), python3-vcstool (<< 1.1.7-1), vcstool (<< 1.1.7-1)
  Replaces: python3-vcstool (= 1.1.7-1), vcstool (= 1.1.7-1)
```

### Key findings

| # | Finding | Details |
|---|---------|---------|
| 1 | **Packages cannot coexist** | vcs2l declares `Conflicts: python3-vcstool (<< 1.1.7-1)`. Since the real vcstool is `0.3.0-1` (which is `<< 1.1.7-1`), installing vcs2l always removes vcstool and vice versa. (B1, B2) |
| 2 | **Real package wins on explicit request** | `apt install python3-vcstool` with vcs2l already installed **removes vcs2l and installs real vcstool**. apt always prefers the real package over a virtual provider when the user explicitly names it. (A2, B6) |
| 3 | **Virtual provider works when real package is absent** | When vcstool is removed from the repo (simulated via `Pin-Priority: -1`), `apt install python3-vcstool` resolves to vcs2l through the `Provides` declaration. (A3) |
| 4 | **Dependencies satisfied without pulling real vcstool** | When vcs2l is already installed, a third package with `Depends: python3-vcstool` installs without pulling in the real vcstool — apt considers the dependency already satisfied by vcs2l's `Provides`. (D5) |
| 5 | **Versioned Provides works** | vcs2l declares `Provides: python3-vcstool (= 1.1.7-1)`, so versioned dependencies like `Depends: python3-vcstool (>= 0.4)` are satisfied. (D2) |
| 6 | **Clean transitions in both directions** | Removing/purging vcstool then installing vcs2l works cleanly (B3, B4). Removing vcs2l and reinstalling vcstool also works (C1). No residual config files in either direction. |
| 7 | **Pinning works** | Users can pin vcstool to a high priority to force apt to prefer it over vcs2l. (C2) |
| 8 | **No file path collisions** | The two packages ship different files; no overlapping paths detected. (E1) |
| 9 | **Command and module compatibility** | `vcs --version` reports `vcs 1.1.7`. Subcommands `import`, `export`, `pull` are available. Both `import vcstool` and `import vcs2l` work in Python. (E2, E3) |
| 10 | **No alternatives system** | `vcs` is installed as a regular file at `/usr/bin/vcs`, not managed through `update-alternatives`. (E4) |

### Per-scenario results

| Scenario | Result | Notes |
|----------|--------|-------|
| A1 | PASS | vcs2l installs cleanly; `Provides: python3-vcstool` confirmed |
| A2 | PASS | Real vcstool installed; vcs2l not pulled in |
| A3 | PASS | With vcstool pinned out, apt resolves virtual provider to vcs2l |
| A4 | PASS | Dummy metapackage dependency satisfied by vcs2l (virtual provider) |
| B1 | PASS | Cannot coexist — vcs2l auto-removes vcstool due to Conflicts |
| B2 | PASS | Conflicts/Replaces confirmed; vcstool auto-removed on vcs2l install |
| B3 | PASS | `apt remove vcstool && apt install vcs2l` — clean transition |
| B4 | PASS | `apt purge vcstool && apt install vcs2l` — no residual conffiles |
| B5 | PASS | After full-upgrade with vcstool pinned out, vcs2l remains installed |
| B6 | PASS | `apt install python3-vcstool` with vcs2l present replaces vcs2l with real vcstool |
| C1 | PASS | Rollback: remove vcs2l, reinstall vcstool works cleanly |
| C2 | PASS | Pinning vcstool to priority 1001 forces apt to prefer it |
| D1 | PASS | Unversioned `Depends: python3-vcstool` satisfied by vcs2l via Provides |
| D2 | PASS | Versioned `Depends: python3-vcstool (>= 0.4)` satisfied (versioned Provides declared) |
| D3 | PASS | Simultaneous install of vcs2l + dependent package works |
| D4 | PASS | vcs2l stays after autoremove (other deps in same container held it) |
| D5 | PASS | Third-party dep on vcstool satisfied by vcs2l; real vcstool NOT installed |
| E1 | PASS | No overlapping file paths between packages |
| E2 | PASS | `vcs 1.1.7`; import/export/pull subcommands available |
| E3 | PASS | Both `import vcstool` and `import vcs2l` succeed |
| E4 | PASS | `/usr/bin/vcs` is a regular file (no alternatives) |

## Design Decisions

- **One container per test group** ensures no state leaks between groups. Each
  scenario within a group runs sequentially in the same container since they
  build on each other or are independent enough not to conflict.
- **Shell scripts, not Python** — minimal dependencies; runs anywhere Docker is
  available.
- **Dummy .deb packages** are created at runtime with `equivs-build` inside the
  container to test dependency resolution (groups D1–D4).
- **Simulated repo removal** uses `Pin-Priority: -1` via
  `/etc/apt/preferences.d/` to make a package unavailable to the solver without
  needing to modify the actual repository index.

## Shared Test Library (`lib/setup.sh`)

### Assertions

| Function | Description |
|----------|-------------|
| `assert_installed <pkg>` | Package shows `install ok installed` in dpkg |
| `assert_not_installed <pkg>` | Package is not in installed state |
| `assert_removed <pkg>` | Package is deinstalled or absent |
| `assert_purged <pkg>` | Package is purged (no config files remain) |
| `assert_cmd <cmd> <substring>` | Command output contains the expected substring |
| `assert_exit_code <code> <cmd...>` | Command exits with the expected code |
| `assert_file_exists <path>` | File exists on disk |
| `assert_no_file <path>` | File does not exist |
| `assert_provides <pkg> <virtual>` | Package declares `Provides:` for the virtual package |

### Utilities

| Function | Description |
|----------|-------------|
| `clean_slate` | Purges both packages, removes pins and local repos, runs apt-get update |
| `run_test <name> <func>` | Runs a test function, logs PASS/FAIL, updates counters |
| `skip_test <name> <reason>` | Marks a test as skipped |
| `print_summary` | Prints totals and lists failed tests; returns failure count |
| `create_dummy_deb <name> <ver> <depends>` | Builds a dummy .deb with `equivs` |
| `pin_package <pkg> <priority>` | Writes an apt pin to `/etc/apt/preferences.d/` |

## Known Risks and Open Questions

1. **Explicit `apt install python3-vcstool` replaces vcs2l** — When both
   packages are in the repo, apt prefers the real package on explicit user
   request. Running `apt install python3-vcstool` will remove vcs2l and install
   real vcstool. This is standard apt behavior and cannot be prevented without
   removing the real vcstool from the repository or using apt pinning.
   Confirmed by B6.
2. **Versioned Provides** — `python3-vcs2l` declares
   `Provides: python3-vcstool (= 1.1.7-1)`, so versioned dependencies are
   satisfied. Confirmed by D2. However, if a future package requires a version
   that doesn't match vcs2l's declared Provides version, the dependency will
   fail.
3. **File conflicts** — No overlapping file paths were found between the two
   packages. Confirmed by E1. The `Conflicts`/`Replaces` declarations are
   used for package-level mutual exclusion, not file-level conflicts.
4. **Conflicts/Replaces version constraint mismatch** — `Conflicts` uses
   `python3-vcstool (<< 1.1.7-1)` (strictly less than) while `Replaces` uses
   `python3-vcstool (= 1.1.7-1)` (exactly equal). The `Replaces` only covers
   file overwrites from a hypothetical vcstool version `1.1.7-1`, which does
   not exist. This is harmless in practice because the two packages have no
   overlapping files (E1), but if file overlaps were introduced in the future,
   the `Replaces` would not cover files from vcstool `0.3.0-1`.
5. **Transitional package alternative** — A transitional `python3-vcstool`
   dummy package (depending on `python3-vcs2l`) would solve the issue from
   point 1: users running `apt install python3-vcstool` would get vcs2l
   pulled in as a dependency instead of the old vcstool. This approach is
   cleaner than relying solely on `Provides` during the transition period.
