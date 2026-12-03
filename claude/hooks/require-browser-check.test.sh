#!/usr/bin/env bash
# Tests of require-browser-check.sh: pipes hook JSON into the script and asserts on its stdout and exit status.
# Usage: require-browser-check.test.sh
#   prints `ok <name>` or `FAIL <name>: <detail>` per test and a summary line; exits 1 when a test failed

set -uo pipefail

HOOKS_DIRECTORY="$(cd -- "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly HOOKS_DIRECTORY
readonly REQUIRE_BROWSER_CHECK_SCRIPT="$HOOKS_DIRECTORY/require-browser-check.sh"
readonly BLOCKING_EXIT_STATUS=2

passed_count=0
failed_count=0

run_hook() {
    bash "$REQUIRE_BROWSER_CHECK_SCRIPT" <<<"$1"
}

expect_denial() {
    local output decision reason
    output=$(run_hook "$1") || { echo "script failed"; return; }
    decision=$(jq -r '.hookSpecificOutput.permissionDecision' <<<"$output" 2>/dev/null)
    reason=$(jq -r '.hookSpecificOutput.permissionDecisionReason' <<<"$output" 2>/dev/null)
    [[ "$decision" == "deny" ]] || { echo "expected a deny decision, got [$output]"; return; }
    [[ "$reason" == *browser-check* ]] || echo "expected the reason to mention browser-check, got [$reason]"
}

expect_silence() {
    local output
    output=$(run_hook "$1") || { echo "script failed"; return; }
    [[ -z "$output" ]] || echo "expected no output, got [$output]"
}

expect_block() {
    local output status
    output=$(run_hook "$1" 2>/dev/null)
    status=$?
    [[ "$status" -eq "$BLOCKING_EXIT_STATUS" ]] || echo "expected exit status $BLOCKING_EXIT_STATUS, got $status with [$output]"
}

should_deny_when_the_main_session_calls_a_browser_tool() {
    expect_denial '{"hook_event_name":"PreToolUse","tool_name":"mcp__claude-in-chrome__navigate"}'
}

should_stay_silent_when_a_subagent_calls_a_browser_tool() {
    expect_silence '{"hook_event_name":"PreToolUse","tool_name":"mcp__claude-in-chrome__navigate","agent_id":"a1","agent_type":"browser-check"}'
}

should_deny_when_the_main_session_was_started_with_an_agent() {
    expect_denial '{"hook_event_name":"PreToolUse","tool_name":"mcp__claude-in-chrome__navigate","agent_type":"browser-check"}'
}

should_block_when_the_input_is_not_valid_json() {
    expect_block 'not json'
}

run_test() {
    local test_name="$1" failure
    failure=$("$test_name")
    if [[ -n "$failure" ]]; then
        echo "FAIL $test_name: $failure"
        failed_count=$((failed_count + 1))
        return
    fi
    echo "ok $test_name"
    passed_count=$((passed_count + 1))
}

main() {
    local test_name
    while IFS= read -r test_name; do
        run_test "$test_name"
    done < <(declare -F | awk '$3 ~ /^should_/ { print $3 }')
    echo "$passed_count passed, $failed_count failed"
    [[ "$failed_count" -eq 0 ]]
}

main
