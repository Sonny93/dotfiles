#!/usr/bin/env bash
# Tests of own-tools.sh against throwaway git repositories and a fake installer.
# Usage: own-tools.test.sh
#   prints `ok <name>` or `FAIL <name>: <detail>` per test and a summary line; exits 1 when a test failed
# Isolation: every test builds its own origin, clones, state and cargo directory in a mktemp -d sandbox removed on exit; no network.

set -uo pipefail

SCRIPT_DIRECTORY="$(cd -- "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_DIRECTORY
readonly OWN_TOOLS_SCRIPT="$SCRIPT_DIRECTORY/own-tools.sh"
SANDBOX="$(mktemp -d)"
readonly SANDBOX
trap 'rm -rf "$SANDBOX"' EXIT

export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null NO_COLOR=1
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com

# Stands in for mise, which would otherwise read the machine's config and could install tools over the network.
mkdir -p "$SANDBOX/fake-bin"
cat >"$SANDBOX/fake-bin/mise" <<'EOF'
#!/usr/bin/env bash
[[ "$1 $2" == "exec --" ]] || exit 64
shift 2
FAKE_MISE_DIRECTORY="$PWD" FAKE_MISE_TRUSTED="${MISE_TRUSTED_CONFIG_PATHS:-}" exec "$@"
EOF
chmod +x "$SANDBOX/fake-bin/mise"
export PATH="$SANDBOX/fake-bin:$PATH"

passed_count=0
failed_count=0
test_counter=0

report() {
    local name="$1" detail="$2"
    if [[ -z "$detail" ]]; then
        echo "ok $name"
        passed_count=$((passed_count + 1))
        return
    fi
    echo "FAIL $name: $detail"
    failed_count=$((failed_count + 1))
}

start_test() {
    test_counter=$((test_counter + 1))
    scenario_root="$SANDBOX/test-$test_counter"
    remote_base="$scenario_root/remotes"
    dev_root="$scenario_root/dev"
    state_directory="$scenario_root/state"
    config_file="$scenario_root/own-tools"
    cargo_directory="$scenario_root/cargo"
    install_log="$scenario_root/install.log"
    mkdir -p "$remote_base" "$dev_root" "$cargo_directory/bin"
}

write_installer() {
    local directory="$1" behavior="$2"
    mkdir -p "$directory/scripts"
    cat >"$directory/scripts/install.sh" <<EOF
#!/usr/bin/env bash
echo run >>"$install_log"
$behavior
EOF
    chmod +x "$directory/scripts/install.sh"
}

default_installer_behavior() {
    echo "touch \"$cargo_directory/bin/ds\" && chmod +x \"$cargo_directory/bin/ds\""
}

create_origin() {
    local tool="$1" installer_behavior="${2:-$(default_installer_behavior)}" seed="$scenario_root/seed-$1"
    git init --quiet -b main "$seed"
    if [[ "$installer_behavior" != none ]]; then
        write_installer "$seed" "$installer_behavior"
    else
        echo "$tool" >"$seed/README"
    fi
    git -C "$seed" add -A
    git -C "$seed" commit --quiet -m initial
    git clone --quiet --bare "$seed" "$remote_base/$tool"
    git -C "$seed" remote add origin "$remote_base/$tool"
    git -C "$seed" fetch --quiet origin
    git -C "$seed" branch --quiet --set-upstream-to=origin/main main
}

push_new_commit() {
    local tool="$1" seed="$scenario_root/seed-$1"
    echo "$RANDOM" >"$seed/change"
    git -C "$seed" add change
    git -C "$seed" commit --quiet -m change
    git -C "$seed" push --quiet origin main
}

run_own_tools() {
    output="$(
        OWN_TOOLS_DEV_ROOT="$dev_root" OWN_TOOLS_CONFIG_FILE="$config_file" OWN_TOOLS_STATE_DIRECTORY="$state_directory" \
            OWN_TOOLS_REMOTE_BASE="$remote_base" OWN_TOOLS_CARGO_DIRECTORY="$cargo_directory" \
            "$OWN_TOOLS_SCRIPT" "$@" 2>&1
    )"
    exit_status=$?
}

count_installer_runs() {
    if [[ -f "$install_log" ]]; then
        wc -l <"$install_log" | tr -d ' '
    else
        echo 0
    fi
}

recorded_commit() {
    cat "$state_directory/$1.commit" 2>/dev/null || true
}

expect_contains() {
    local text="$1" detail=""
    [[ "$output" == *"$text"* ]] || detail="missing [$text] in: $output"
    printf '%s' "$detail"
}

expect_equal() {
    local label="$1" expected="$2" actual="$3" detail=""
    [[ "$expected" == "$actual" ]] || detail="$label: expected [$expected], got [$actual]"
    printf '%s' "$detail"
}

test_missing_clone_is_cloned_and_installed() {
    start_test
    create_origin devslot
    run_own_tools
    local head_commit
    head_commit="$(git -C "$dev_root/devslot" rev-parse HEAD 2>/dev/null)"
    report "should clone a missing devslot, run its installer and record the commit" \
        "$(expect_equal "installer runs" 1 "$(count_installer_runs)")$(expect_equal "recorded commit" "$head_commit" "$(recorded_commit devslot)")$(expect_equal "exit status" 0 "$exit_status")"
}

test_installer_runs_with_the_versions_of_the_clone() {
    start_test
    create_origin devslot "echo \"\$FAKE_MISE_DIRECTORY|\$FAKE_MISE_TRUSTED\" >\"$scenario_root/mise.log\""
    run_own_tools
    report "should run the installer under mise exec in the clone, trusted for that run" \
        "$(expect_equal "mise context" "$dev_root/devslot|$dev_root/devslot" "$(cat "$scenario_root/mise.log" 2>/dev/null)")"
}

test_unchanged_head_does_not_rebuild() {
    start_test
    create_origin devslot
    run_own_tools
    run_own_tools
    report "should not rerun the installer when HEAD is unchanged" \
        "$(expect_equal "installer runs" 1 "$(count_installer_runs)")$(expect_contains "devslot up to date")"
}

test_new_upstream_commit_is_pulled_and_installed() {
    start_test
    create_origin devslot
    run_own_tools
    push_new_commit devslot
    run_own_tools
    report "should pull a new upstream commit and rebuild" \
        "$(expect_equal "installer runs" 2 "$(count_installer_runs)")$(expect_equal "recorded commit" "$(git -C "$dev_root/devslot" rev-parse HEAD)" "$(recorded_commit devslot)")"
}

test_missing_binary_triggers_rebuild() {
    start_test
    create_origin devslot
    run_own_tools
    rm "$cargo_directory/bin/ds"
    run_own_tools
    report "should rebuild when the binary is missing at the same commit" "$(expect_equal "installer runs" 2 "$(count_installer_runs)")"
}

test_other_branch_is_skipped() {
    start_test
    create_origin devslot
    run_own_tools
    local recorded_before
    recorded_before="$(recorded_commit devslot)"
    git -C "$dev_root/devslot" checkout --quiet -b feature
    push_new_commit devslot
    run_own_tools
    report "should skip a clone on another branch and keep the recorded commit" \
        "$(expect_contains "WARN: devslot clone $dev_root/devslot is not on main")$(expect_equal "installer runs" 1 "$(count_installer_runs)")$(expect_equal "recorded commit" "$recorded_before" "$(recorded_commit devslot)")"
}

test_dirty_clone_is_skipped() {
    start_test
    create_origin devslot
    run_own_tools
    echo changed >>"$dev_root/devslot/scripts/install.sh"
    push_new_commit devslot
    run_own_tools
    report "should skip a clone with tracked uncommitted changes" \
        "$(expect_contains "has uncommitted changes")$(expect_equal "installer runs" 1 "$(count_installer_runs)")$(expect_equal "local HEAD stays" "$(git -C "$scenario_root/seed-devslot" rev-parse HEAD~1)" "$(git -C "$dev_root/devslot" rev-parse HEAD)")"
}

test_diverged_clone_is_skipped() {
    start_test
    create_origin devslot
    run_own_tools
    echo local >"$dev_root/devslot/local-change"
    git -C "$dev_root/devslot" add local-change
    git -C "$dev_root/devslot" commit --quiet -m local
    push_new_commit devslot
    run_own_tools
    report "should skip a clone that diverged from its upstream" \
        "$(expect_contains "has diverged")$(expect_equal "installer runs" 1 "$(count_installer_runs)")"
}

test_failed_installer_keeps_recorded_commit() {
    start_test
    create_origin devslot
    run_own_tools
    local recorded_before
    recorded_before="$(recorded_commit devslot)"
    write_installer "$scenario_root/seed-devslot" "exit 1"
    git -C "$scenario_root/seed-devslot" commit --quiet -am "break the build"
    git -C "$scenario_root/seed-devslot" push --quiet origin main
    run_own_tools
    run_own_tools
    report "should keep the recorded commit and the binary when the installer fails, and retry next run" \
        "$(expect_contains "WARN: devslot build failed")$(expect_equal "recorded commit" "$recorded_before" "$(recorded_commit devslot)")$(expect_equal "installer runs" 3 "$(count_installer_runs)")$(expect_equal "exit status" 0 "$exit_status")$([[ -e "$cargo_directory/bin/ds" ]] || echo "binary removed")"
}

test_unlisted_tunneler_is_ignored() {
    start_test
    create_origin devslot
    create_origin tunneler
    run_own_tools
    report "should ignore tunneler when it is not listed" \
        "$([[ ! -e "$dev_root/tunneler" ]] || echo "tunneler cloned")$(expect_equal "installer runs" 1 "$(count_installer_runs)")"
}

test_listed_tunneler_is_installed() {
    start_test
    create_origin devslot
    create_origin tunneler "echo tunneler"
    printf '# machines with a screen\ntunneler\n\ntunneler\n' >"$config_file"
    run_own_tools
    report "should install a listed tunneler once even when the list repeats it" \
        "$(expect_equal "installer runs" 2 "$(count_installer_runs)")$([[ -n "$(recorded_commit tunneler)" ]] || echo "tunneler commit not recorded")"
}

test_listed_tunneler_without_installer_warns() {
    start_test
    create_origin devslot
    create_origin tunneler none
    echo tunneler >"$config_file"
    run_own_tools
    report "should warn when a listed tunneler has no installer yet" \
        "$(expect_contains "WARN: tunneler has no scripts/install.sh yet")$(expect_equal "exit status" 0 "$exit_status")$(expect_equal "installer runs" 1 "$(count_installer_runs)")"
}

test_unknown_tool_warns() {
    start_test
    create_origin devslot
    echo nonsense >"$config_file"
    run_own_tools
    report "should warn about an unknown tool name and still install devslot" \
        "$(expect_contains "WARN: unknown tool 'nonsense'")$(expect_equal "installer runs" 1 "$(count_installer_runs)")"
}

test_unreachable_origin_warns_without_failing() {
    start_test
    run_own_tools
    report "should warn when devslot cannot be cloned and exit 0" \
        "$(expect_contains "WARN: devslot could not be cloned")$(expect_equal "exit status" 0 "$exit_status")"
}

test_offline_uses_local_head() {
    start_test
    create_origin devslot
    run_own_tools
    rm -rf "$remote_base/devslot"
    rm "$cargo_directory/bin/ds"
    run_own_tools
    report "should keep going on the local HEAD when the fetch fails" \
        "$(expect_contains "WARN: devslot: git fetch failed")$(expect_equal "installer runs" 2 "$(count_installer_runs)")"
}

test_usage_error() {
    start_test
    run_own_tools --nonsense
    report "should exit 2 on an unknown argument" "$(expect_equal "exit status" 2 "$exit_status")$(expect_contains "Usage:")"
}

test_check_reports_drift() {
    start_test
    create_origin devslot
    run_own_tools
    push_new_commit devslot
    git -C "$dev_root/devslot" pull --quiet --ff-only
    run_own_tools --check
    report "should warn about drift when the clone moved past the recorded commit" "$(expect_contains "WARN: devslot drift")"
}

test_check_reports_missing_clone() {
    start_test
    run_own_tools --check
    report "should warn about a missing clone in check mode" "$(expect_contains "WARN: devslot clone missing")"
}

test_check_reports_other_binary_on_path() {
    start_test
    create_origin devslot
    run_own_tools
    mkdir -p "$scenario_root/other-bin"
    printf '#!/bin/sh\n' >"$scenario_root/other-bin/ds"
    chmod +x "$scenario_root/other-bin/ds"
    PATH="$scenario_root/other-bin:/usr/bin:/bin" run_own_tools --check
    report "should warn about a second ds on the PATH with a removal command" \
        "$(expect_contains "WARN: another ds on the PATH: $scenario_root/other-bin/ds, remove it with: rm $scenario_root/other-bin/ds")"
}

test_check_ignores_mise_shims() {
    start_test
    create_origin devslot
    run_own_tools
    mkdir -p "$scenario_root/mise/shims"
    printf '#!/bin/sh\n' >"$scenario_root/mise/shims/ds"
    chmod +x "$scenario_root/mise/shims/ds"
    PATH="$scenario_root/mise/shims:/usr/bin:/bin" run_own_tools --check
    report "should not warn about a mise shim" "$(expect_contains "OK: ds comes only from")"
}

test_check_is_read_only() {
    start_test
    create_origin devslot
    run_own_tools --check
    report "should not clone or install in check mode" \
        "$([[ ! -e "$dev_root/devslot" ]] || echo "clone created")$(expect_equal "installer runs" 0 "$(count_installer_runs)")"
}

test_missing_clone_is_cloned_and_installed
test_installer_runs_with_the_versions_of_the_clone
test_unchanged_head_does_not_rebuild
test_new_upstream_commit_is_pulled_and_installed
test_missing_binary_triggers_rebuild
test_other_branch_is_skipped
test_dirty_clone_is_skipped
test_diverged_clone_is_skipped
test_failed_installer_keeps_recorded_commit
test_unlisted_tunneler_is_ignored
test_listed_tunneler_is_installed
test_listed_tunneler_without_installer_warns
test_unknown_tool_warns
test_unreachable_origin_warns_without_failing
test_offline_uses_local_head
test_usage_error
test_check_reports_drift
test_check_reports_missing_clone
test_check_reports_other_binary_on_path
test_check_ignores_mise_shims
test_check_is_read_only

echo "$passed_count passed, $failed_count failed"
[[ "$failed_count" == 0 ]]
