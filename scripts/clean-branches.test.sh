#!/usr/bin/env bash
# Tests of clean-branches.sh against throwaway git repositories.
# Usage: clean-branches.test.sh
#   prints `ok <name>` or `FAIL <name>: <detail>` per test and a summary line; exits 1 when a test failed
# Isolation: every test builds its own repositories in a mktemp -d sandbox removed on exit; no global git config, no network.

set -uo pipefail

SCRIPT_DIRECTORY="$(cd -- "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_DIRECTORY
readonly CLEAN_BRANCHES_SCRIPT="$SCRIPT_DIRECTORY/clean-branches.sh"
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

commit_file() {
    echo "$2" >"$1/$2"
    git -C "$1" add "$2"
    git -C "$1" commit --quiet -m "add $2"
}

# A repository with two merged remote branches (first, second) and one unmerged (pending).
start_test() {
    test_counter=$((test_counter + 1))
    scenario_root="$SANDBOX/test-$test_counter"
    dev_root="$scenario_root/dev"
    repository="$dev_root/app"
    origin="$scenario_root/origin.git"
    mkdir -p "$dev_root"
    echo '[]' >"$scenario_root/agents.json"
    git init --quiet --bare -b main "$origin"
    git clone --quiet "$origin" "$repository" 2>/dev/null
    commit_file "$repository" initial
    git -C "$repository" push --quiet -u origin main
    git -C "$repository" remote set-head origin main >/dev/null
    git -C "$repository" push --quiet origin main:refs/heads/first main:refs/heads/second
    git -C "$repository" switch --quiet -c pending
    commit_file "$repository" unmerged
    git -C "$repository" push --quiet origin pending
    git -C "$repository" switch --quiet main
}

run_clean() {
    WORKTREE_REPORT_DEV_ROOT="$dev_root" WORKTREE_REPORT_EXTRA_REPOSITORIES="" \
        WORKTREE_REPORT_AGENTS_FILE="$scenario_root/agents.json" "$CLEAN_BRANCHES_SCRIPT" 2>&1
}

list_remote_branches() {
    git -C "$origin" for-each-ref --format='%(refname:short)' refs/heads | tr '\n' ' '
}

expect_remote_branches() {
    local actual
    actual="$(list_remote_branches)"
    [[ "$actual" == "$1 " ]] || printf 'remote branches [%s], output: %s' "$actual" "$output"
}

test_deletes_only_the_picked_branch() {
    start_test
    output="$(printf '1\no\n' | run_clean)"
    report "should delete only the picked branch and keep the local one" \
        "$(expect_remote_branches "main pending second")$(git -C "$repository" rev-parse --verify --quiet pending >/dev/null || echo ' local branch gone')"
}

test_all_except_never_offers_unmerged_work() {
    start_test
    output="$(printf 'tout sauf 2\no\n' | run_clean)"
    report "should keep the excluded and the unmerged branches with 'tout sauf'" "$(expect_remote_branches "main pending second")"
}

test_empty_answer_deletes_nothing() {
    start_test
    output="$(printf '\n' | run_clean)"
    report "should delete nothing when the answer is empty" "$(expect_remote_branches "first main pending second")"
}

test_refused_confirmation_deletes_nothing() {
    start_test
    output="$(printf 'tout\nn\n' | run_clean)"
    report "should delete nothing when the confirmation is refused" "$(expect_remote_branches "first main pending second")"
}

test_invalid_answer_deletes_nothing() {
    start_test
    output="$(printf '1 9\no\n' | run_clean)"
    report "should delete nothing when a number is out of range" "$(expect_remote_branches "first main pending second")"
}

test_branch_moved_after_the_list_is_kept() {
    local output_file clean_status=0
    start_test
    output_file="$scenario_root/output"
    {
        for _ in $(seq 100); do
            grep -q 'second' "$output_file" 2>/dev/null && break
            sleep 0.1
        done
        git -C "$origin" update-ref refs/heads/first refs/heads/pending
        printf '1\no\n'
    } | run_clean >"$output_file" || clean_status=$?
    output="$(cat "$output_file")"
    report "should keep a branch that received commits after the list was shown" \
        "$(expect_remote_branches "first main pending second")$([[ "$clean_status" != 0 ]] || echo ' exit 0')"
}

test_deletes_only_the_picked_branch
test_all_except_never_offers_unmerged_work
test_empty_answer_deletes_nothing
test_refused_confirmation_deletes_nothing
test_invalid_answer_deletes_nothing
test_branch_moved_after_the_list_is_kept

echo "$passed_count passed, $failed_count failed"
[[ "$failed_count" == 0 ]]
