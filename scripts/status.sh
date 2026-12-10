# shellcheck shell=bash
# Status helpers (ok, warn, info, check_link) for doctor recipes and quiet update steps (run_quiet_step, run_visible_step, report_line); meant to be sourced.
#   run_quiet_step runs in a new session (setsid, no controlling terminal: the tty-bound sudo ticket is unusable there);
#   an INT, TERM or HUP received while it runs kills the step's process group and the step returns 130.
#   run_quiet_root_step keeps the terminal for steps that call sudo with the cached ticket.
#   Timeout: UPDATE_STEP_TIMEOUT overrides everything, else STEP_TIMEOUT_SECONDS set for one call, else 600 seconds.
#   UPDATE_LOG (run log) and UPDATE_REPORT (WARN/ERROR/REBOOT lines) are set by update.sh; both unset means plain verbose behavior.
#   Step plan: print_step_plan <labels...> prints the upcoming steps once and exports UPDATE_STEP_TOTAL; every counted step then shows
#   a [n/N] prefix. The counter lives in the file UPDATE_PROGRESS_FILE (set by update.sh), shared by every process of the run.
#   A step that is skipped on purpose calls report_skipped_step so the counter still ends at N; container steps and steps nested
#   in another step use run_container_step and run_uncounted_root_step. Without UPDATE_PROGRESS_FILE the output is unchanged.
readonly COLOR_RED=$'\033[31m'
readonly COLOR_GREEN=$'\033[32m'
readonly COLOR_YELLOW=$'\033[33m'
readonly COLOR_BLUE=$'\033[34m'
readonly COLOR_RESET=$'\033[0m'

print_status() {
    local color="$1" label="$2"
    shift 2
    if [ -t 1 ] && [ -z "${NO_COLOR:-}" ]; then
        printf '%s●%s %s: %s\n' "$color" "$COLOR_RESET" "$label" "$*"
    else
        printf '● %s: %s\n' "$label" "$*"
    fi
}

ok() { print_status "$COLOR_GREEN" OK "$*"; }
warn() {
    print_status "$COLOR_YELLOW" WARN "$*"
    report_line WARN "$*"
}
info() { print_status "$COLOR_BLUE" INFO "$*"; }

check_link() {
    local link="$1" target="$2" recipe="$3"
    if [ "$(readlink "$link")" = "$target" ]; then
        ok "$link -> $target"
    else
        warn "$link is not a symlink to $target, run 'just $recipe'"
    fi
}

readonly DEFAULT_STEP_TIMEOUT_SECONDS=600
readonly KILL_GRACE_SECONDS=30
readonly INTERRUPTED_STATUS=130
readonly FAILURE_EXCERPT_LINES=15
readonly FAILURE_PATTERN='error|fatal|conflict|failed'

report_line() {
    local kind="$1"
    shift
    [ -n "${UPDATE_REPORT:-}" ] || return 0
    printf '%s %s\n' "$kind" "$*" >>"$UPDATE_REPORT"
}

print_marked_line() {
    local color="$1" mark="$2"
    shift 2
    if [ -t 1 ] && [ -z "${NO_COLOR:-}" ]; then
        printf '%s%s%s %s\n' "$color" "$mark" "$COLOR_RESET" "$*"
    else
        printf '%s %s\n' "$mark" "$*"
    fi
}

print_step_ok() { print_marked_line "$COLOR_GREEN" "✓" "$*"; }
print_step_failed() { print_marked_line "$COLOR_RED" "✗" "$*"; }

print_step_header() { printf '==> %s\n' "$*"; }

is_progress_enabled() {
    [ -n "${UPDATE_PROGRESS_FILE:-}" ]
}

read_step_counter() {
    local counter=""
    read -r counter <"$UPDATE_PROGRESS_FILE" 2>/dev/null || true
    echo "${counter:-0}"
}

advance_step_counter() {
    local counter
    counter="$(read_step_counter)"
    counter=$((counter + 1))
    printf '%s\n' "$counter" >"$UPDATE_PROGRESS_FILE"
    echo "$counter"
}

format_step_label() {
    local label="$1" counter
    is_progress_enabled || { echo "$label"; return 0; }
    counter="$(advance_step_counter)"
    [ -n "${UPDATE_STEP_TOTAL:-}" ] || { echo "$label"; return 0; }
    echo "[$counter/$UPDATE_STEP_TOTAL] $label"
}

print_step_plan() {
    local separator=" · " plan_text="" label
    is_progress_enabled || return 0
    : >"$UPDATE_PROGRESS_FILE"
    export UPDATE_STEP_TOTAL="$#"
    for label in "$@"; do
        plan_text="${plan_text:+$plan_text$separator}$label"
    done
    printf 'Étapes (%s) : %s\n' "$#" "$plan_text"
}

report_skipped_step() {
    is_progress_enabled || return 0
    print_marked_line "$COLOR_YELLOW" "–" "$(format_step_label "$1") (ignoré)"
}

append_log_header() {
    [ -n "${UPDATE_LOG:-}" ] || return 0
    printf '==== %s ====\n' "$*" >>"$UPDATE_LOG"
}

print_failure_excerpt() {
    local log_offset="$1" step_output matching
    step_output="$(tail -c "+$((log_offset + 1))" "$UPDATE_LOG")"
    matching="$(grep -iE "$FAILURE_PATTERN" <<<"$step_output" | tail -n "$FAILURE_EXCERPT_LINES" || true)"
    if [ -z "$matching" ]; then
        matching="$(tail -n "$FAILURE_EXCERPT_LINES" <<<"$step_output")"
    fi
    [ -z "$matching" ] || sed 's/^/    /' <<<"$matching"
    echo "    log: $UPDATE_LOG"
}

resolve_step_timeout() {
    echo "${UPDATE_STEP_TIMEOUT:-${STEP_TIMEOUT_SECONDS:-$DEFAULT_STEP_TIMEOUT_SECONDS}}"
}

run_detached_command() {
    local step_pid command_status=0 was_interrupted=0 saved_traps
    saved_traps="$(trap -p INT TERM HUP)"
    env GIT_TERMINAL_PROMPT=0 LC_ALL=C setsid timeout -k "$KILL_GRACE_SECONDS" "$(resolve_step_timeout)" "$@" \
        </dev/null >>"$UPDATE_LOG" 2>&1 &
    step_pid=$!
    trap 'was_interrupted=1; kill -TERM -- -"$step_pid" 2>/dev/null' INT TERM HUP
    wait "$step_pid" || command_status=$?
    if [ "$was_interrupted" -eq 1 ]; then
        wait "$step_pid" 2>/dev/null || true
        command_status="$INTERRUPTED_STATUS"
    fi
    trap - INT TERM HUP
    [ -z "$saved_traps" ] || eval "$saved_traps"
    return "$command_status"
}

run_attached_command() {
    env GIT_TERMINAL_PROMPT=0 LC_ALL=C timeout --foreground -k "$KILL_GRACE_SECONDS" "$(resolve_step_timeout)" "$@" \
        </dev/null >>"$UPDATE_LOG" 2>&1
}

begin_step_progress() {
    [ -t 1 ] && [ -z "${NO_COLOR:-}" ] || return 0
    printf '… %s' "$*"
}

end_step_progress() {
    [ -t 1 ] && [ -z "${NO_COLOR:-}" ] || return 0
    printf '\r\033[K'
}

run_logged_step() {
    local runner="$1" label="$2" log_offset command_status=0 display_label
    shift 2
    display_label="$(format_step_label "$label")"
    if [ -z "${UPDATE_LOG:-}" ]; then
        print_step_header "$display_label"
        "$@" || command_status=$?
        [ "$command_status" -eq 0 ] || report_line ERROR "$label"
        return "$command_status"
    fi
    append_log_header "$label"
    log_offset="$(stat -c %s "$UPDATE_LOG")"
    begin_step_progress "$display_label"
    "$runner" "$@" || command_status=$?
    end_step_progress
    if [ "$command_status" -eq 0 ]; then
        print_step_ok "$display_label"
        return 0
    fi
    print_step_failed "$display_label"
    print_failure_excerpt "$log_offset"
    report_line ERROR "$label"
    return "$command_status"
}

run_quiet_step() { run_logged_step run_detached_command "$@"; }

run_quiet_root_step() { run_logged_step run_attached_command "$@"; }

run_uncounted_root_step() {
    UPDATE_STEP_TOTAL="" UPDATE_PROGRESS_FILE="" run_quiet_root_step "$@"
}

run_visible_labelled() {
    local display_label="$1" label="$2" command_status=0
    shift 2
    print_step_header "$display_label"
    append_log_header "$label"
    "$@" || command_status=$?
    if [ "$command_status" -ne 0 ]; then
        print_step_failed "$display_label"
        report_line ERROR "$label"
        return "$command_status"
    fi
    print_step_ok "$display_label"
}

run_visible_step() {
    local label="$1"
    shift
    run_visible_labelled "$(format_step_label "$label")" "$label" "$@"
}

run_container_step() {
    local label="$1"
    shift
    run_visible_labelled "$label" "$label" "$@"
}

readonly STYLE_BOLD=$'\033[1m'
readonly COLOR_CYAN=$'\033[36m'
readonly SUMMARY_TEXT_LIMIT=140
readonly MERGED_BRANCH_PATTERN='^remote branch ([^ ]+) of ([^ ]+) is merged into [^ ]+, remove it with: '
readonly RUN_ACTION_PATTERN="^(.*), run '([^']+)'( to [^,]*)?\$"
readonly REMOVE_ACTION_PATTERN='^(.*), remove it with: (.*)$'
readonly RESUME_ACTION_PATTERN='^(.*), (resume it with .*)$'

print_styled() {
    local style="$1"
    shift
    if [ -t 1 ] && [ -z "${NO_COLOR:-}" ]; then
        printf '%s%s%s\n' "$style" "$*" "$COLOR_RESET"
    else
        printf '%s\n' "$*"
    fi
}

shorten_home() {
    local tilde='~'
    printf '%s' "${1//"$HOME"/$tilde}"
}

shorten_text() {
    local text
    text="$(shorten_home "$1")"
    [ "${#text}" -le "$SUMMARY_TEXT_LIMIT" ] || text="${text:0:SUMMARY_TEXT_LIMIT}…"
    printf '%s' "$text"
}

list_report_messages() {
    sed -n "s/^$1 //p" "$UPDATE_REPORT"
}

is_actionable() {
    [[ "$1" =~ $RUN_ACTION_PATTERN || "$1" =~ $REMOVE_ACTION_PATTERN || "$1" =~ $RESUME_ACTION_PATTERN ]]
}

# Prints one warning as its subject, then what to do about it on its own line.
print_action() {
    local message="$1"
    [[ "$message" =~ $RUN_ACTION_PATTERN || "$message" =~ $REMOVE_ACTION_PATTERN || "$message" =~ $RESUME_ACTION_PATTERN ]] || return 0
    local subject="${BASH_REMATCH[1]}" action="${BASH_REMATCH[2]}"
    printf '\n  %s\n' "$(shorten_text "$subject")"
    print_styled "$COLOR_CYAN" "    → $(shorten_home "$action")"
}

# Groups the merged remote branches of the arguments by repository, with one command template for all of them.
print_merged_branches() {
    local message repository
    local -a repositories=()
    local -A branches_by_repository=()
    for message in "$@"; do
        [[ "$message" =~ $MERGED_BRANCH_PATTERN ]] || continue
        repository="${BASH_REMATCH[2]}"
        [ -n "${branches_by_repository[$repository]:-}" ] || repositories+=("$repository")
        branches_by_repository[$repository]+="  ${BASH_REMATCH[1]}"
    done
    [ "${#repositories[@]}" -gt 0 ] || return 0
    printf '\n  Branches distantes déjà fusionnées\n'
    for repository in "${repositories[@]}"; do
        printf '    %s\n   %s\n' "$(shorten_home "$repository")" "${branches_by_repository[$repository]}"
    done
    print_styled "$COLOR_CYAN" "    → git -C <dépôt> fetch --prune && git -C <dépôt> push origin --delete <branche>"
}

print_reboot_section() {
    local message
    while IFS= read -r message; do
        printf '\n'
        print_styled "$COLOR_YELLOW$STYLE_BOLD" "⟳ REDÉMARRAGE : $message"
    done < <(list_report_messages REBOOT)
}

print_error_section() {
    local -a errors
    local message
    mapfile -t errors < <(list_report_messages ERROR)
    [ "${#errors[@]}" -gt 0 ] || return 0
    printf '\n'
    print_styled "$COLOR_RED$STYLE_BOLD" "ERREURS"
    for message in "${errors[@]}"; do
        print_styled "$COLOR_RED" "  ✗ $(shorten_home "$message")"
    done
}

print_warning_sections() {
    local -a warnings merged=() actions=() notes=()
    local message
    mapfile -t warnings < <(list_report_messages WARN)
    for message in "${warnings[@]}"; do
        if [[ "$message" =~ $MERGED_BRANCH_PATTERN ]]; then
            merged+=("$message")
        elif is_actionable "$message"; then
            actions+=("$message")
        else
            notes+=("$message")
        fi
    done
    if [ $((${#merged[@]} + ${#actions[@]})) -gt 0 ]; then
        printf '\n'
        print_styled "$STYLE_BOLD" "À FAIRE"
        print_merged_branches "${merged[@]}"
        for message in "${actions[@]}"; do
            print_action "$message"
        done
    fi
    [ "${#notes[@]}" -gt 0 ] || return 0
    printf '\n'
    print_styled "$STYLE_BOLD" "À SAVOIR"
    for message in "${notes[@]}"; do
        printf '  %s\n' "$(shorten_text "$message")"
    done
}

print_report_summary() {
    local report="${UPDATE_REPORT:-}" warning_count error_count reboot_count
    [ -s "$report" ] || return 0
    warning_count="$(grep -c '^WARN ' "$report" || true)"
    error_count="$(grep -c '^ERROR ' "$report" || true)"
    reboot_count="$(grep -c '^REBOOT ' "$report" || true)"
    printf '\n'
    print_styled "$STYLE_BOLD" "Summary: $warning_count WARN, $error_count ERROR, $reboot_count REBOOT"
    print_reboot_section
    print_error_section
    print_warning_sections
    [ -z "${UPDATE_LOG:-}" ] || printf '\n  log: %s\n' "$UPDATE_LOG"
    [ "$error_count" -eq 0 ]
}
