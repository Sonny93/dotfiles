#!/usr/bin/env bash
# Tests of notify-ntfy.sh: pipes hook JSON into the script with a stubbed curl and asserts on what it would send.
# Usage: notify-ntfy.test.sh
#   prints `ok <name>` or `FAIL <name>: <detail>` per test and a summary line; exits 1 when a test failed

set -uo pipefail

HOOKS_DIRECTORY="$(cd -- "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly HOOKS_DIRECTORY
readonly NOTIFY_SCRIPT="$HOOKS_DIRECTORY/notify-ntfy.sh"
readonly TEST_TOPIC="test-topic"
SANDBOX="$(mktemp -d)"
readonly SANDBOX
trap 'rm -rf "$SANDBOX"' EXIT

passed_count=0
failed_count=0

write_curl_stub() {
    mkdir -p "$SANDBOX/bin"
    cat >"$SANDBOX/bin/curl" <<STUB
#!/usr/bin/env bash
printf '%s\n' "\$*" >"$SANDBOX/arguments"
cat >"$SANDBOX/body"
exit "\${CURL_STUB_STATUS:-0}"
STUB
    chmod +x "$SANDBOX/bin/curl"
}

run_hook() {
    rm -f "$SANDBOX/arguments" "$SANDBOX/body"
    PATH="$SANDBOX/bin:$PATH" NTFY_TOPIC="${topic-$TEST_TOPIC}" HOSTNAME="box.lan" bash "$NOTIFY_SCRIPT" <<<"$1" 2>"$SANDBOX/stderr"
}

sent_field() {
    jq -r ".$1" "$SANDBOX/body"
}

expect_notification() {
    run_hook "$1" >/dev/null || { echo "script failed"; return; }
    [[ -f "$SANDBOX/body" ]] || { echo "nothing sent"; return; }
    [[ "$(sent_field topic)" == "$TEST_TOPIC" && "$(sent_field message)" == "$2" ]] || echo "unexpected body [$(cat "$SANDBOX/body")]"
}

expect_silence() {
    local output
    output=$(run_hook "$1") || { echo "script failed"; return; }
    [[ -z "$output" && ! -f "$SANDBOX/body" ]] || echo "expected nothing sent, got [$output] [$(cat "$SANDBOX/body" 2>/dev/null)]"
}

should_notify_when_stop_has_no_pending_work() {
    expect_notification '{"hook_event_name":"Stop","background_tasks":[],"session_crons":[]}' "Tour terminé"
}

should_title_with_machine_and_folder_and_keep_claude_text_local() {
    run_hook '{"hook_event_name":"Stop","cwd":"/home/someone/dev/app","last_assistant_message":"private answer"}' >/dev/null || { echo "script failed"; return; }
    [[ "$(sent_field title)" == "box · app" ]] || echo "title [$(sent_field title)]"
    [[ "$(cat "$SANDBOX/body")" != *"private answer"* && "$(cat "$SANDBOX/body")" != *"/home/someone"* ]] || echo "leaked [$(cat "$SANDBOX/body")]"
}

should_keep_the_topic_out_of_the_curl_command_line() {
    run_hook '{"hook_event_name":"Stop"}' >/dev/null || { echo "script failed"; return; }
    [[ "$(cat "$SANDBOX/arguments")" != *"$TEST_TOPIC"* ]] || echo "arguments [$(cat "$SANDBOX/arguments")]"
}

should_stay_silent_when_topic_is_empty() {
    topic="" expect_silence '{"hook_event_name":"Stop"}'
}

should_stay_silent_when_stop_has_a_running_shell_task() {
    expect_silence '{"hook_event_name":"Stop","background_tasks":[{"type":"shell","id":"b1"}],"session_crons":[]}'
}

should_stay_silent_when_stop_has_a_session_cron() {
    expect_silence '{"hook_event_name":"Stop","background_tasks":[],"session_crons":[{"id":"c1"}]}'
}

should_notify_when_stop_failure() {
    expect_notification '{"hook_event_name":"StopFailure"}' "Tour interrompu par une erreur d'API"
}

should_notify_when_notification_is_a_permission_prompt() {
    expect_notification '{"hook_event_name":"Notification","notification_type":"permission_prompt","message":"run rm"}' "Claude attend une réponse"
}

should_stay_silent_when_notification_is_idle_prompt() {
    expect_silence '{"hook_event_name":"Notification","notification_type":"idle_prompt"}'
}

should_stay_silent_when_notification_repeats_a_background_session_stop() {
    expect_silence '{"hook_event_name":"Notification","notification_type":"agent_completed"}'
}

should_stay_silent_when_event_is_unrelated() {
    expect_silence '{"hook_event_name":"PreToolUse"}'
}

should_fail_without_naming_the_topic_when_curl_fails() {
    local status=0
    CURL_STUB_STATUS=22 run_hook '{"hook_event_name":"Stop"}' >/dev/null || status=$?
    [[ "$status" == 1 ]] || echo "exit status $status"
    [[ "$(cat "$SANDBOX/stderr")" == "ntfy notification not sent (curl exit 22)" ]] || echo "stderr [$(cat "$SANDBOX/stderr")]"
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
    write_curl_stub
    while IFS= read -r test_name; do
        run_test "$test_name"
    done < <(declare -F | awk '$3 ~ /^should_/ { print $3 }')
    echo "$passed_count passed, $failed_count failed"
    [[ "$failed_count" -eq 0 ]]
}

main
