#!/usr/bin/env bash
# Sends an ntfy push notification when Claude really needs the user.
# It replaces preferredNotifChannel: the built-in idle notification fires about 60s after Claude finishes, only if the
# user has not typed since.
# Events: Stop (turn done, silent while background tasks or scheduled wakeups are pending), StopFailure (turn ended on
# an API error), Notification (permission, question; the types that ask nothing of the user are dropped).
# The topic is the secret that grants access: it comes from NTFY_TOPIC, set per machine, and an unset or empty value
# sends nothing. jq reads it from the environment and it travels in the request body, so it never shows in a command line.
# Only the machine name, the folder name and a fixed sentence leave the machine, never what Claude or a tool wrote.
set -euo pipefail

readonly NTFY_URL="https://ntfy.sh"
readonly REQUEST_TIMEOUT_SECONDS=3
# agent_completed repeats the Stop of the finished background session.
readonly SILENT_NOTIFICATION_TYPES=" idle_prompt agent_completed auth_success elicitation_complete elicitation_response quota_auto_resume_fired "
readonly TURN_DONE_MESSAGE="Tour terminé"
readonly TURN_FAILED_MESSAGE="Tour interrompu par une erreur d'API"
readonly ATTENTION_MESSAGE="Claude attend une réponse"

hook_input=$(cat)

read_input_field() {
    jq -r --arg field "$1" '.[$field] // empty' <<<"$hook_input"
}

build_title() {
    local working_directory folder_name
    working_directory=$(read_input_field cwd)
    folder_name="${working_directory##*/}"
    echo "${HOSTNAME%%.*}${folder_name:+ · $folder_name}"
}

send_notification() {
    local payload
    payload=$(jq -nc --arg title "$(build_title)" --arg message "$1" '{topic: env.NTFY_TOPIC, title: $title, message: $message}')
    curl --silent --fail --max-time "$REQUEST_TIMEOUT_SECONDS" --data-binary @- "$NTFY_URL" <<<"$payload" >/dev/null 2>&1 && return 0
    echo "ntfy notification not sent (curl exit $?)" >&2
    return 1
}

has_pending_work() {
    jq -e '((.background_tasks // []) | length > 0) or ((.session_crons // []) | length > 0)' <<<"$hook_input" >/dev/null
}

handle_stop() {
    has_pending_work && return 0
    send_notification "$TURN_DONE_MESSAGE"
}

handle_notification() {
    local notification_type
    notification_type=$(read_input_field notification_type)
    [[ -n "$notification_type" && "$SILENT_NOTIFICATION_TYPES" == *" $notification_type "* ]] && return 0
    send_notification "$ATTENTION_MESSAGE"
}

main() {
    [[ -n "${NTFY_TOPIC:-}" ]] || return 0
    case "$(read_input_field hook_event_name)" in
        Stop) handle_stop ;;
        StopFailure) send_notification "$TURN_FAILED_MESSAGE" ;;
        Notification) handle_notification ;;
        *) ;;
    esac
}

main
