# Testing Plan: python3-vcs2l replacing python3-vcstool

## Context

- `python3-vcstool` is an existing package in the ROS 2 repositories.
- `python3-vcs2l` is a new package, also in the ROS 2 repositories, that declares `Provides: python3-vcstool` — it is a drop-in replacement.
- Target distribution: **ROS 2 Jazzy** on **Ubuntu Noble (24.04)**.
- Repository source: `packages.ros.org/ros2/ubuntu`.
- Both packages coexist in the same repository during the transition period.

---

## Test Scenarios

### Group A — Fresh Install (no prior vcstool)

| #   | Scenario                                           | Command                                              | Expected Result                                                        |
|-----|----------------------------------------------------|------------------------------------------------------|------------------------------------------------------------------------|
| A1  | Install vcs2l directly                             | `apt install python3-vcs2l`                          | Installs successfully; `vcs` command works; `dpkg -l python3-vcstool` shows not installed; `apt show python3-vcs2l` lists `Provides: python3-vcstool` |
| A2  | Install vcstool by name when both real vcstool and vcs2l are in the repo | `apt install python3-vcstool`  | Real package wins over virtual provider; `python3-vcstool` installed, not `python3-vcs2l` |
| A3  | Install vcstool by name after real vcstool is removed from the repo | `apt install python3-vcstool` | apt resolves the virtual package to `python3-vcs2l` and installs it    |
| A4  | Install a metapackage that depends on `python3-vcstool` (e.g. `ros-jazzy-desktop`) | `apt install ros-jazzy-desktop` | Dependency satisfied; document whether apt picks real vcstool or vcs2l |

### Group B — Upgrade / Replacement (vcstool already installed)

| #   | Scenario                                           | Command                                              | Expected Result                                                        |
|-----|----------------------------------------------------|------------------------------------------------------|------------------------------------------------------------------------|
| B1  | Install vcs2l alongside existing vcstool (no Conflicts declared) | `apt install python3-vcs2l`                 | Both installed simultaneously **if** no `Conflicts:`/`Replaces:` declared; verify no file conflicts |
| B2  | Install vcs2l when it declares `Conflicts: python3-vcstool` and `Replaces: python3-vcstool` | `apt install python3-vcs2l` | apt removes `python3-vcstool` automatically before installing `python3-vcs2l`; no file overwrite prompts |
| B3  | Remove vcstool then install vcs2l manually         | `apt remove python3-vcstool && apt install python3-vcs2l` | Clean transition; no leftover config files interfere |
| B4  | Purge vcstool then install vcs2l                   | `apt purge python3-vcstool && apt install python3-vcs2l` | Completely clean state; no residual conffiles                          |
| B5  | `apt full-upgrade` when real vcstool is removed from the repo index | `apt full-upgrade`              | vcstool removed as obsolete; if something still depends on it, vcs2l should satisfy via Provides |

### Group C — Reverse / Rollback

| #   | Scenario                                           | Command                                              | Expected Result                                                        |
|-----|----------------------------------------------------|------------------------------------------------------|------------------------------------------------------------------------|
| C1  | Remove vcs2l and reinstall original vcstool        | `apt remove python3-vcs2l && apt install python3-vcstool` | Original vcstool restored cleanly                                 |
| C2  | With pinning: user pins vcstool to prefer it over vcs2l | `/etc/apt/preferences.d/vcstool-pin`            | `apt install python3-vcstool` always picks real package even when vcs2l available |

### Group D — Dependency Resolution Edge Cases

| #   | Scenario                                           | Command / Setup                                      | Expected Result                                                        |
|-----|----------------------------------------------------|------------------------------------------------------|------------------------------------------------------------------------|
| D1  | Package with `Depends: python3-vcstool` when only vcs2l is in the repo | `apt install that-pkg`        | Satisfied by vcs2l via Provides; installs correctly                    |
| D2  | Package with `Depends: python3-vcstool (>= 0.4)` (versioned dep) | `apt install that-pkg`              | **Fails** unless vcs2l uses versioned `Provides: python3-vcstool (= X.Y)`; document behavior |
| D3  | Simultaneous install of package depending on vcstool + vcs2l | `apt install python3-vcs2l some-ros-pkg`       | No conflicts; dependency satisfied                                     |
| D4  | vcs2l installed as auto dependency, then depending package removed | `apt autoremove`                        | vcs2l autoremoved if marked auto and nothing else depends on it        |

### Group E — File-Level Validation

| #   | Check                                              | Method                                               | Expected Result                                                        |
|-----|----------------------------------------------------|------------------------------------------------------|------------------------------------------------------------------------|
| E1  | No file path collisions between vcstool and vcs2l  | `dpkg -L python3-vcstool` vs `dpkg -L python3-vcs2l` | No overlapping paths (or `Replaces:` must be declared)                |
| E2  | Binary/command compatibility                       | `which vcs && vcs --version` after installing vcs2l  | `vcs` command exists and works; version string reflects vcs2l          |
| E3  | Python module importability                        | `python3 -c "import vcstool"` (or equivalent)        | Module loads successfully after swap                                   |
| E4  | Alternatives system (if used)                      | `update-alternatives --display vcs`                  | Alternatives point to vcs2l binary                                     |

---

## Verification Checklist (per scenario)

For every scenario above, verify:

- [ ] `apt` exit code is 0 (or expected non-zero for negative tests)
- [ ] `dpkg -l python3-vcs2l` shows `ii` (installed) when expected
- [ ] `dpkg -l python3-vcstool` shows correct state (installed / not installed / removed / purged)
- [ ] `vcs --version` returns expected output
- [ ] `vcs import`, `vcs export`, `vcs pull` functional smoke tests pass
- [ ] No leftover files from the replaced package in `/usr/lib/python3/dist-packages/`
- [ ] `apt-cache policy python3-vcstool` shows correct candidate and provider info
- [ ] `apt-cache showpkg python3-vcstool` lists vcs2l as reverse provider

---

## Test Environment

- **Base image**: Ubuntu 24.04 (Noble) minimal / Docker `ubuntu:noble`
- **Containers**: Disposable Docker containers for each scenario to ensure clean state
- **ROS 2 repo setup per container**:
  ```bash
  apt-get update && apt-get install -y curl gnupg lsb-release
  curl -sSL https://raw.githubusercontent.com/ros/rosdistro/master/ros.asc | apt-key add -
  echo "deb http://packages.ros.org/ros2/ubuntu noble main" > /etc/apt/sources.list.d/ros2.list
  apt-get update
  ```
- **Automation**: Each scenario should be a self-contained shell script that exits non-zero on failure.

---

## Risks and Open Questions

1. **Versioned Provides**: Does `python3-vcs2l` declare `Provides: python3-vcstool (= <version>)`? If not, versioned dependencies will **not** be satisfied (Debian policy constraint).
2. **File conflicts**: If both packages ship the same files (e.g., `/usr/bin/vcs`), `Replaces:` must be declared alongside `Conflicts:`. Without it, dpkg aborts with file overwrite errors.
3. **Conffile handling**: If vcstool ships configuration files, purge vs remove behavior matters for clean replacement.
4. **apt solver behavior**: When both real and virtual providers coexist in the same repo, apt's default solver picks the real package. The new apt solver in Noble may behave differently — test with both `apt` and `aptitude`.
5. **Transitional package alternative**: Consider whether a transitional `python3-vcstool` dummy package (depending on `python3-vcs2l`) would be cleaner than relying solely on `Provides:`.
