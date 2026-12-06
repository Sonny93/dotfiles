#!/usr/bin/env bash
# Tests of worktree-report.sh against throwaway git repositories.
# Usage: worktree-report.test.sh
#   prints `ok <name>` or `FAIL <name>: <detail>` per test and a summary line; exits 1 when a test failed
# Isolation: every test builds its own repositories in a mktemp -d sandbox removed on exit; no global git config, no network.

set -uo pipefail

SCRIPT_DIRECTORY="$(cd -- "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_DIRECTORY
readonly WORKTREE_REPORT_SCRIPT="$SCRIPT_DIRECTORY/worktree-report.sh"
SANDBOX="$(mktemp -d)"
readonly SANDBOX
trap 'rm -rf "$SANDBOX"' EXIT

export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null NO_COLOR=1
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com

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
    dev_root="$scenario_root/dev"
    agents_file="$scenario_root/agents.json"
    mkdir -p "$dev_root"
    echo '[]' >"$agents_file"
}

commit_file() {
    local directory="$1" file="$2"
    echo "$file" >"$directory/$file"
    git -C "$directory" add "$file"
    git -C "$directory" commit --quiet -m "add $file"
}

create_repository() {
    local name="$1" origin="$scenario_root/origin-$1.git"
    git init --quiet --bare -b main "$origin"
    git clone --quiet "$origin" "$dev_root/$name" 2>/dev/null
    commit_file "$dev_root/$name" initial
    git -C "$dev_root/$name" push --quiet -u origin main
    git -C "$dev_root/$name" remote set-head origin main >/dev/null
}

create_worktree() {
    local name="$1" branch="$2"
    git -C "$dev_root/$name" worktree add --quiet -b "$branch" "$scenario_root/wt-$branch" main
}

run_report() {
    output="$(WORKTREE_REPORT_DEV_ROOT="$dev_root" WORKTREE_REPORT_EXTRA_REPOSITORIES="" WORKTREE_REPORT_AGENTS_FILE="$agents_file" "$WORKTREE_REPORT_SCRIPT" 2>&1)"
}

expect_contains() {
    local text="$1" detail=""
    [[ "$output" == *"$text"* ]] || detail="missing [$text] in: $output"
    printf '%s' "$detail"
}

expect_absent() {
    local text="$1" detail=""
    [[ "$output" != *"$text"* ]] || detail="unexpected [$text] in: $output"
    printf '%s' "$detail"
}

test_nothing_to_report() {
    start_test
    create_repository app
    run_report
    local detail=""
    [[ "$output" != *WARN* ]] || detail="unexpected WARN in: $output"
    [[ "$(grep -c '^● OK' <<<"$output")" == 4 ]] || detail="$detail expected 4 OK lines in: $output"
    report "should print one OK per category when nothing lingers" "$detail"
}

test_delivered_worktree() {
    start_test
    create_repository app
    create_worktree app delivered
    git -C "$dev_root/app" merge --quiet --ff-only delivered
    git -C "$dev_root/app" push --quiet origin main
    run_report
    report "should warn about a delivered worktree without session" "$(expect_contains "WARN: worktree $scenario_root/wt-delivered (delivered) is already in origin/main")$(expect_contains "git -C $dev_root/app worktree remove")"
}

test_not_pushed_base() {
    start_test
    create_repository app
    create_worktree app interrupted
    commit_file "$scenario_root/wt-interrupted" feature
    git -C "$dev_root/app" merge --quiet --ff-only interrupted
    run_report
    report "should warn when the branch is in the local base but not pushed" "$(expect_contains "(interrupted) is in main but not in origin/main")$(expect_contains "/reprise <ticket>")"
}

test_unshipped_worktree() {
    start_test
    create_repository app
    create_worktree app unshipped
    commit_file "$scenario_root/wt-unshipped" feature
    run_report
    report "should warn about a sessionless worktree with unshipped work" "$(expect_contains "(unshipped) has no session and unshipped work")"
}

test_dirty_delivered_worktree() {
    start_test
    create_repository app
    create_worktree app dirty
    echo change >"$scenario_root/wt-dirty/untracked"
    run_report
    report "should warn about uncommitted changes even when the branch is in the base" "$(expect_contains "(dirty) has no session and uncommitted changes")$(expect_absent "already in")"
}

test_live_session() {
    start_test
    create_repository app
    create_worktree app live
    commit_file "$scenario_root/wt-live" feature
    printf '[{"cwd": "%s/subdirectory"}]\n' "$scenario_root/wt-live" >"$agents_file"
    run_report
    report "should not report a worktree with a live session" "$(expect_absent "wt-live")"
}

test_devslot_repository() {
    start_test
    create_repository app
    touch "$dev_root/app/devslot.toml"
    create_worktree app delivered
    run_report
    report "should give the devslot removal command in a devslot repository" "$(expect_contains "ds worktree rm $scenario_root/wt-delivered")"
}

test_merged_remote_branch() {
    start_test
    create_repository app
    git -C "$dev_root/app" push --quiet origin main:refs/heads/old-feature
    git -C "$dev_root/app" fetch --quiet
    run_report
    report "should warn about a remote branch merged into the base" "$(expect_contains "remote branch old-feature of $dev_root/app is merged into origin/main")$(expect_contains "push origin --delete old-feature")"
}

test_unmerged_remote_branch() {
    start_test
    create_repository app
    git -C "$dev_root/app" checkout --quiet -b open-feature
    commit_file "$dev_root/app" feature
    git -C "$dev_root/app" push --quiet origin open-feature
    git -C "$dev_root/app" checkout --quiet main
    run_report
    report "should not report a remote branch with unmerged commits" "$(expect_absent "open-feature")"
}

test_remote_branch_with_worktree() {
    start_test
    create_repository app
    create_worktree app in-use
    git -C "$dev_root/app" push --quiet origin in-use
    printf '[{"cwd": "%s"}]\n' "$scenario_root/wt-in-use" >"$agents_file"
    run_report
    report "should not report the remote branch of a checked out worktree" "$(expect_absent "remote branch in-use")"
}

test_nothing_is_removed() {
    start_test
    create_repository app
    create_worktree app delivered
    git -C "$dev_root/app" push --quiet origin main:refs/heads/old-feature
    git -C "$dev_root/app" fetch --quiet
    run_report
    local detail=""
    [[ -d "$scenario_root/wt-delivered" ]] || detail="worktree removed"
    git -C "$dev_root/app" rev-parse --verify --quiet refs/remotes/origin/old-feature >/dev/null || detail="$detail remote branch removed"
    report "should never remove anything" "$detail"
}

test_nothing_to_report
test_delivered_worktree
test_not_pushed_base
test_unshipped_worktree
test_dirty_delivered_worktree
test_live_session
test_devslot_repository
test_merged_remote_branch
test_unmerged_remote_branch
test_remote_branch_with_worktree
test_nothing_is_removed

echo "$passed_count passed, $failed_count failed"
[[ "$failed_count" == 0 ]]
