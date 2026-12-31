#!/usr/bin/env bash
# Prints the login message of an SSH session: machine band, system, RAM, disk, Docker, previous login and alerts.
# Usage: motd.sh
#   stdout: the message; always exits 0 and prints nothing on stderr, a source that fails hides its own line only
#   Name and color: the MACHINE_LABEL_<COLOR> variable that is set, else the hostname on white.
#   Colors only on a terminal without NO_COLOR; MOTD_FORCE_COLOR=1 forces them (used by the tests).
#   COLUMNS gives the band width, else tput, else 80.
# Self-contained on purpose: this single file is also installed on machines without the dotfiles.
# Override: OS_RELEASE_FILE, MOTD_DEBIAN_VERSION_FILE, MOTD_MEMINFO_FILE, MOTD_UPTIME_FILE and MOTD_REBOOT_REQUIRED_FILE (used by the tests).

set -uo pipefail

readonly OS_RELEASE_PATH="${OS_RELEASE_FILE:-/etc/os-release}"
readonly DEBIAN_VERSION_PATH="${MOTD_DEBIAN_VERSION_FILE:-/etc/debian_version}"
readonly MEMINFO_PATH="${MOTD_MEMINFO_FILE:-/proc/meminfo}"
readonly UPTIME_PATH="${MOTD_UPTIME_FILE:-/proc/uptime}"
if [[ -n "${MOTD_REBOOT_REQUIRED_FILE:-}" ]]; then
    readonly REBOOT_REQUIRED_PATHS=("$MOTD_REBOOT_REQUIRED_FILE")
else
    readonly REBOOT_REQUIRED_PATHS=(/run/reboot-required /var/run/reboot-required)
fi

readonly SOURCE_TIMEOUT_SECONDS=1
readonly SOURCE_KILL_GRACE_SECONDS=0.2
readonly SOURCE_SUCCEEDED_MARKER=__source_succeeded__

readonly DEFAULT_WIDTH=80
readonly BAR_CELLS=10
readonly PERCENT_PER_CELL=$((100 / BAR_CELLS))
readonly WARNING_PERCENT=75
readonly CRITICAL_PERCENT=90
readonly KIB_PER_GIB=1048576
readonly ONE_DECIMAL_BELOW_TENTHS=100
readonly SECONDS_PER_MINUTE=60
readonly SECONDS_PER_HOUR=3600
readonly SECONDS_PER_DAY=86400

readonly STYLE_RESET=$'\033[0m'
readonly STYLE_BOLD=1
readonly STYLE_GREEN=32
readonly STYLE_RED=31
readonly STYLE_ORANGE='38;5;208'
readonly DEFAULT_BAND_STYLE='1;30;47'
readonly MACHINE_COLORS=(MAGENTA GREEN RED YELLOW CYAN BLUE ORANGE PINK WHITE)
declare -rA BAND_STYLES=(
    [MAGENTA]='1;37;45' [GREEN]='1;30;42' [RED]='1;37;41' [YELLOW]='1;30;43' [CYAN]='1;30;46'
    [BLUE]='1;37;44' [ORANGE]='1;30;48;5;208' [PINK]='1;30;48;5;218' [WHITE]='1;30;47'
)

readonly DAY_NAMES=(dimanche lundi mardi mercredi jeudi vendredi samedi)
readonly MONTH_NAMES=(janvier février mars avril mai juin juillet août septembre octobre novembre décembre)
readonly WEEKDAY_MONTH_OFFSETS=(0 3 2 5 0 3 5 1 4 6 2 4)
readonly TIMESTAMP_PATTERN='([0-9]{4})-([0-9]{2})-([0-9]{2})T([0-9]{2}):([0-9]{2})[^[:space:]]*'
readonly ORIGIN_PATTERN='^[A-Za-z0-9._:%-]+$'
readonly LOCAL_ORIGIN_PATTERN='^(:[0-9].*|0\.0\.0\.0)$'

use_color=0
terminal_width=$DEFAULT_WIDTH
docker_running_count=""
docker_unhealthy_count=0

configure_output() {
    local columns="${COLUMNS:-}"
    [[ -n "$columns" ]] || columns="$(tput cols)"
    [[ "$columns" =~ ^[1-9][0-9]*$ ]] && terminal_width="$columns"
    [[ -z "${NO_COLOR:-}" ]] || return 0
    [[ -t 1 || "${MOTD_FORCE_COLOR:-}" == 1 ]] && use_color=1
}

paint() {
    local style="$1" text="$2"
    if ((use_color)); then
        printf '\033[%sm%s%s' "$style" "$text" "$STYLE_RESET"
        return
    fi
    printf '%s' "$text"
}

run_bounded() {
    timeout -k "$SOURCE_KILL_GRACE_SECONDS" "$SOURCE_TIMEOUT_SECONDS" "$@" </dev/null
}

# Each slow command runs in its own process substitution, so they all wait at the same time.
start_slow_sources() {
    local user_name="${USER:-$(id -un)}"
    exec {disk_source}< <(run_bounded df -kP /)
    exec {docker_source}< <(run_bounded docker ps --format '{{.Status}}' && echo "$SOURCE_SUCCEEDED_MARKER")
    exec {system_units_source}< <(run_bounded systemctl list-units --state=failed --no-legend --plain)
    exec {user_units_source}< <(run_bounded systemctl --user list-units --state=failed --no-legend --plain)
    exec {logins_source}< <(run_bounded last --time-format iso -w -n 2 "$user_name")
}

find_machine_color() {
    local color variable
    for color in "${MACHINE_COLORS[@]}"; do
        variable="MACHINE_LABEL_$color"
        [[ -n "${!variable:-}" ]] || continue
        printf '%s' "$color"
        return
    done
}

print_band() {
    local color variable name style="$DEFAULT_BAND_STYLE" text padding
    color="$(find_machine_color)"
    if [[ -n "$color" ]]; then
        variable="MACHINE_LABEL_$color"
        name="${!variable}"
        style="${BAND_STYLES[$color]}"
    else
        name="${HOSTNAME%%.*}"
        name="${name^^}"
    fi
    text=" $name"
    padding=$((terminal_width - ${#text}))
    ((padding > 0)) && printf -v text '%s%*s' "$text" "$padding" ''
    paint "$style" "$text"
    printf '\n'
}

read_debian_version() {
    local fallback="$1" version=""
    [[ -r "$DEBIAN_VERSION_PATH" ]] && read -r version <"$DEBIAN_VERSION_PATH"
    [[ "$version" =~ ^[0-9] ]] || version="$fallback"
    printf '%s' "$version"
}

describe_distribution() {
    [[ -r "$OS_RELEASE_PATH" ]] || return 0
    (
        # shellcheck disable=SC1090
        . "$OS_RELEASE_PATH"
        name="${NAME:-}"
        name="${name% GNU/Linux}"
        version="${VERSION_ID:-}"
        [[ "${BUILD_ID:-}" != rolling ]] || version=""
        [[ "${ID:-}" != debian ]] || version="$(read_debian_version "$version")"
        [[ -z "$name" ]] || printf '%s' "$name${version:+ $version}"
    )
}

describe_kernel() {
    local release
    release="$(run_bounded uname -r)"
    [[ "$release" =~ ^[0-9]+\.[0-9]+ ]] && printf 'Linux %s' "${BASH_REMATCH[0]}"
}

format_count() {
    local count="$1" singular="$2" plural="$3"
    if ((count > 1)); then
        printf '%s %s' "$count" "$plural"
        return
    fi
    printf '%s %s' "$count" "$singular"
}

describe_uptime() {
    local seconds="" duration
    [[ -r "$UPTIME_PATH" ]] && read -r seconds _ <"$UPTIME_PATH"
    seconds="${seconds%%.*}"
    [[ "$seconds" =~ ^[0-9]+$ ]] || return 0
    if ((seconds >= SECONDS_PER_DAY)); then
        duration="$(format_count $((seconds / SECONDS_PER_DAY)) jour jours)"
    elif ((seconds >= SECONDS_PER_HOUR)); then
        duration="$(format_count $((seconds / SECONDS_PER_HOUR)) heure heures)"
    elif ((seconds >= SECONDS_PER_MINUTE)); then
        duration="$(format_count $((seconds / SECONDS_PER_MINUTE)) minute minutes)"
    else
        duration="moins d'une minute"
    fi
    printf 'allumé depuis %s' "$duration"
}

print_system_line() {
    local line="" part
    for part in "$(describe_distribution)" "$(describe_kernel)" "$(describe_uptime)"; do
        [[ -n "$part" ]] || continue
        line="${line:+$line · }$part"
    done
    [[ -z "$line" ]] || printf '  %s\n' "$line"
}

format_gibibytes() {
    local kibibytes="$1" tenths
    tenths=$(((kibibytes * 10 + KIB_PER_GIB / 2) / KIB_PER_GIB))
    if ((tenths < ONE_DECIMAL_BELOW_TENTHS)); then
        printf '%s,%s' $((tenths / 10)) $((tenths % 10))
        return
    fi
    printf '%s' $(((kibibytes + KIB_PER_GIB / 2) / KIB_PER_GIB))
}

draw_bar() {
    local percent="$1" filled_count cell bar="" style="$STYLE_GREEN"
    filled_count=$(((percent + PERCENT_PER_CELL / 2) / PERCENT_PER_CELL))
    for ((cell = 0; cell < BAR_CELLS; cell++)); do
        if ((cell < filled_count)); then bar+="█"; else bar+="░"; fi
    done
    ((percent >= WARNING_PERCENT)) && style="$STYLE_ORANGE"
    ((percent >= CRITICAL_PERCENT)) && style="$STYLE_RED"
    paint "$style" "$bar"
}

print_usage_line() {
    local label="$1" percent="$2" used_kibibytes="$3" total_kibibytes="$4"
    printf '  %-9s%s  %2d %%   %s / %s Go\n' "$label" "$(draw_bar "$percent")" "$percent" \
        "$(format_gibibytes "$used_kibibytes")" "$(format_gibibytes "$total_kibibytes")"
}

print_memory_line() {
    local field value total="" available="" used
    [[ -r "$MEMINFO_PATH" ]] || return 0
    while read -r field value _; do
        case "$field" in
            MemTotal:) total="$value" ;;
            MemAvailable:) available="$value" ;;
        esac
    done <"$MEMINFO_PATH"
    [[ "$total" =~ ^[1-9][0-9]*$ && "$available" =~ ^[0-9]+$ ]] || return 0
    used=$((total - available))
    print_usage_line RAM $(((used * 100 + total / 2) / total)) "$used" "$total"
}

print_disk_line() {
    local total="" used="" capacity=""
    {
        read -r _
        read -r _ total used _ capacity _
    } <&"$disk_source"
    capacity="${capacity%\%}"
    [[ "$total" =~ ^[0-9]+$ && "$used" =~ ^[0-9]+$ && "$capacity" =~ ^[0-9]+$ ]] || return 0
    print_usage_line Disque "$capacity" "$used" "$total"
}

collect_containers() {
    local -a statuses=()
    local status
    mapfile -t statuses <&"$docker_source"
    ((${#statuses[@]} > 0)) || return 0
    [[ "${statuses[-1]}" == "$SOURCE_SUCCEEDED_MARKER" ]] || return 0
    unset 'statuses[-1]'
    docker_running_count="${#statuses[@]}"
    for status in "${statuses[@]}"; do
        [[ "$status" != *"(unhealthy)"* ]] || docker_unhealthy_count=$((docker_unhealthy_count + 1))
    done
}

print_docker_line() {
    [[ -n "$docker_running_count" ]] || return 0
    printf '  %-9s%s\n' Docker "$(format_count "$docker_running_count" "conteneur actif" "conteneurs actifs")"
}

read_previous_login_row() {
    local user_name="${USER:-$(id -un)}" row_user row_details login_count=0
    while read -r row_user row_details; do
        [[ "$row_user" == "$user_name" ]] || continue
        login_count=$((login_count + 1))
        ((login_count == 2)) || continue
        printf '%s' "$row_details"
        return
    done <&"$logins_source"
}

format_french_date() {
    local year="$1" month="$((10#$2))" day="$((10#$3))" shifted_year weekday day_label
    ((month >= 1 && month <= 12)) || return 1
    shifted_year=$((month < 3 ? year - 1 : year))
    weekday=$(((shifted_year + shifted_year / 4 - shifted_year / 100 + shifted_year / 400 + WEEKDAY_MONTH_OFFSETS[month - 1] + day) % 7))
    day_label="$day"
    ((day != 1)) || day_label=1er
    printf '%s %s %s' "${DAY_NAMES[weekday]}" "$day_label" "${MONTH_NAMES[month - 1]}"
}

describe_origin() {
    local origin="$1"
    [[ "$origin" =~ $ORIGIN_PATTERN ]] || return 0
    [[ ! "$origin" =~ $LOCAL_ORIGIN_PATTERN ]] || return 0
    printf ', depuis %s' "$origin"
}

print_last_login_line() {
    local row prefix origin="" date_label time_label
    row="$(read_previous_login_row)"
    [[ "$row" =~ $TIMESTAMP_PATTERN ]] || return 0
    prefix="${row%%"${BASH_REMATCH[0]}"*}"
    time_label="${BASH_REMATCH[4]}:${BASH_REMATCH[5]}"
    date_label="$(format_french_date "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}" "${BASH_REMATCH[3]}")" || return 0
    read -r _ origin <<<"$prefix"
    printf '  Dernière connexion : %s, %s%s\n' "$date_label" "$time_label" "$(describe_origin "$origin")"
}

count_failed_units() {
    local -a units=()
    local unit count=0
    mapfile -t units < <(cat <&"$system_units_source"; cat <&"$user_units_source")
    for unit in "${units[@]}"; do
        [[ -z "$unit" ]] || count=$((count + 1))
    done
    printf '%s' "$count"
}

is_reboot_required() {
    local path
    for path in "${REBOOT_REQUIRED_PATHS[@]}"; do
        [[ ! -e "$path" ]] || return 0
    done
    return 1
}

format_alert() {
    local style="$1" message="$2"
    printf '  %s' "$(paint "$STYLE_BOLD;$style" "⚠ $message")"
}

print_alerts() {
    local -a alerts=()
    local failed_count
    failed_count="$(count_failed_units)"
    ((failed_count == 0)) || alerts+=("$(format_alert "$STYLE_RED" "$(format_count "$failed_count" "service en échec" "services en échec")")")
    ((docker_unhealthy_count == 0)) || alerts+=("$(format_alert "$STYLE_RED" \
        "$(format_count "$docker_unhealthy_count" "conteneur en mauvaise santé" "conteneurs en mauvaise santé")")")
    ! is_reboot_required || alerts+=("$(format_alert "$STYLE_ORANGE" "redémarrage nécessaire")")
    ((${#alerts[@]} > 0)) || return 0
    printf '\n'
    printf '%s\n' "${alerts[@]}"
}

print_details() {
    print_system_line
    print_memory_line
    print_disk_line
    collect_containers
    print_docker_line
    print_last_login_line
}

main() {
    configure_output
    start_slow_sources
    print_band
    printf '\n'
    print_details
    print_alerts
    printf '\n'
}

main 2>/dev/null
exit 0
