#!/usr/bin/env bash
# Tests of motd.sh against fixture sources and stubbed commands.
# Usage: motd.test.sh
#   prints `ok <name>` or `FAIL <name>: <detail>` per test and a summary line; exits 1 when a test failed
# Isolation: the script runs with an empty environment and a PATH holding only the sandbox, removed on exit; the machine is never read.

set -uo pipefail

SCRIPT_DIRECTORY="$(cd -- "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_DIRECTORY
readonly MOTD_SCRIPT="$SCRIPT_DIRECTORY/motd.sh"
SANDBOX="$(mktemp -d)"
readonly SANDBOX
trap 'rm -rf "$SANDBOX"' EXIT
readonly BIN="$SANDBOX/bin"
readonly DATA="$SANDBOX/data"
readonly ESCAPE=$'\033'
readonly HUNG_RUN_LIMIT_SECONDS=3

passed_count=0
failed_count=0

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

expect_contains() {
    local name="$1" expected="$2" detail=""
    [[ "$stdout" == *"$expected"* ]] || detail="expected [$expected] in [$stdout]"
    report "$name" "$detail"
}

expect_absent() {
    local name="$1" unexpected="$2" detail=""
    [[ "$stdout" != *"$unexpected"* ]] || detail="unexpected [$unexpected] in [$stdout]"
    report "$name" "$detail"
}

write_stub() {
    local name="$1" body="$2"
    printf '#!/usr/bin/env bash\n%s\n' "$body" >"$BIN/$name"
    chmod +x "$BIN/$name"
}

write_memory() {
    local total="$1" available="$2"
    printf 'MemTotal: %s kB\nMemFree: 1 kB\nMemAvailable: %s kB\n' "$total" "$available" >"$DATA/meminfo"
}

write_disk() {
    local total="$1" used="$2" capacity="$3"
    printf 'Filesystem 1024-blocks Used Available Capacity Mounted on\n/dev/disk %s %s 1 %s%% /\n' "$total" "$used" "$capacity" >"$DATA/df"
}

write_logins() {
    printf '%s\n' "$@" >"$DATA/last"
}

reset_fixtures() {
    local command_name
    rm -rf "$BIN" "$DATA"
    mkdir -p "$BIN" "$DATA"
    for command_name in bash timeout cat id sleep; do
        ln -s "$(command -v "$command_name")" "$BIN/$command_name"
    done
    write_stub df "cat '$DATA/df'"
    write_stub last "cat '$DATA/last'"
    write_stub docker "cat '$DATA/docker'"
    write_stub systemctl "if [[ \$1 == --user ]]; then cat '$DATA/units-user'; else cat '$DATA/units-system'; fi"
    write_stub uname 'echo 6.12.1+deb13-amd64'
    write_memory 16000000 12000000
    write_disk 473899096 302278276 68
    write_logins 'alice pts/1 192.0.2.1 2026-12-31T19:00:00+0100 - still logged in' \
        'alice pts/0 192.0.2.10 2026-12-31T18:01:26+0100 - 2026-12-31T18:11:01+0100 (00:09)' \
        '' 'wtmpdb begins 2026-05-09T17:33:15+0200'
    printf 'Up 2 hours\nUp 3 days (healthy)\n' >"$DATA/docker"
    : >"$DATA/units-system"
    : >"$DATA/units-user"
    printf 'NAME="Debian GNU/Linux"\nVERSION_ID="13"\nID=debian\n' >"$DATA/os-release"
    echo 13.8 >"$DATA/debian_version"
    echo '950400.22 1.00' >"$DATA/uptime"
}

run_motd() {
    stdout="$(env -i PATH="$BIN" USER=alice HOSTNAME=web.example.test \
        OS_RELEASE_FILE="$DATA/os-release" MOTD_DEBIAN_VERSION_FILE="$DATA/debian_version" \
        MOTD_MEMINFO_FILE="$DATA/meminfo" MOTD_UPTIME_FILE="$DATA/uptime" \
        MOTD_REBOOT_REQUIRED_FILE="$DATA/reboot-required" COLUMNS=60 "$@" "$MOTD_SCRIPT" 2>"$SANDBOX/stderr")"
    exit_status=$?
    stdout+=$'\n'
    stderr="$(cat "$SANDBOX/stderr")"
}

test_band_color() {
    local color="$1" style="$2"
    reset_fixtures
    run_motd MOTD_FORCE_COLOR=1 "MACHINE_LABEL_$color=BOX"
    expect_contains "should paint the name on the $color band when MACHINE_LABEL_$color is set" "${ESCAPE}[${style}m BOX "
}

test_hostname_fallback() {
    reset_fixtures
    run_motd MOTD_FORCE_COLOR=1
    expect_contains "should show the hostname in capitals on white when no label is set" "${ESCAPE}[1;30;47m WEB "
}

test_band_width() {
    local name="$1" expected="$2" band detail=""
    shift 2
    run_motd "$@"
    band="${stdout%%$'\n'*}"
    [[ "${#band}" == "$expected" ]] || detail="width ${#band}"
    report "$name" "$detail"
}

test_band_widths() {
    reset_fixtures
    test_band_width "should span COLUMNS when it is set" 60
    test_band_width "should span 80 cells without COLUMNS nor tput" 80 COLUMNS=
    write_stub tput 'echo 50'
    test_band_width "should ask tput for the width without COLUMNS" 50 COLUMNS=
}

test_bar() {
    local percent="$1" bar="$2" style="$3"
    reset_fixtures
    write_memory 1000000 $((1000000 - percent * 10000))
    run_motd MOTD_FORCE_COLOR=1
    expect_contains "should draw $bar in color $style at $percent percent" "RAM      ${ESCAPE}[${style}m$bar${ESCAPE}[0m"
}

test_number_format() {
    local name="$1" total="$2" available="$3" expected="$4"
    reset_fixtures
    write_memory "$total" "$available"
    run_motd
    expect_contains "$name" "$expected"
}

test_disk_line() {
    reset_fixtures
    run_motd
    expect_contains "should use the df capacity and sizes for the disk" "Disque   ███████░░░  68 %   288 / 452 Go"
}

test_uptime() {
    local seconds="$1" expected="$2"
    reset_fixtures
    echo "$seconds.50 1.00" >"$DATA/uptime"
    run_motd
    expect_contains "should say $expected after $seconds seconds" "allumé depuis $expected"$'\n'
}

test_system_line() {
    local name="$1" expected="$2"
    shift 2
    reset_fixtures
    printf '%s\n' "$@" >"$DATA/os-release"
    run_motd
    expect_contains "$name" "  $expected · Linux 6.12 · "
}

test_docker() {
    reset_fixtures
    run_motd
    expect_contains "should count the running containers" "Docker   2 conteneurs actifs"
    : >"$DATA/docker"
    run_motd
    expect_contains "should show zero containers when none runs" "Docker   0 conteneur actif"
    write_stub docker 'echo "permission denied" >&2; exit 1'
    run_motd
    expect_absent "should hide the Docker line when docker is unusable" Docker
    rm "$BIN/docker"
    run_motd
    expect_absent "should hide the Docker line when docker is missing" Docker
}

test_previous_login() {
    reset_fixtures
    run_motd
    expect_contains "should show the previous login and skip the current one" \
        "Dernière connexion : jeudi 31 décembre, 18:01, depuis 192.0.2.10"$'\n'
}

test_login_rows() {
    local name="$1" row="$2" expected="$3"
    reset_fixtures
    write_logins 'alice pts/1 192.0.2.1 2026-12-31T19:00:00+0100 - still logged in' "$row"
    run_motd
    expect_contains "$name" "Dernière connexion : $expected"$'\n'
}

test_no_login_line() {
    local name="$1"
    shift
    reset_fixtures
    write_logins "$@"
    run_motd
    expect_absent "$name" "Dernière connexion"
}

test_missing_last() {
    reset_fixtures
    rm "$BIN/last"
    run_motd
    expect_absent "should hide the login line when last is missing" "Dernière connexion"
}

test_no_alert() {
    reset_fixtures
    run_motd
    expect_absent "should show no alert on a healthy machine" "⚠"
}

test_failed_units() {
    reset_fixtures
    echo 'a.service loaded failed failed A' >"$DATA/units-system"
    run_motd
    expect_contains "should report one failed service in the singular" "⚠ 1 service en échec"
    printf 'b.service loaded failed failed B\nc.service loaded failed failed C\n' >"$DATA/units-user"
    run_motd
    expect_contains "should add system and user failed services" "⚠ 3 services en échec"
}

test_unhealthy_containers() {
    reset_fixtures
    echo 'Up 1 hour (unhealthy)' >"$DATA/docker"
    run_motd
    expect_contains "should report one unhealthy container in the singular" "⚠ 1 conteneur en mauvaise santé"
    printf 'Up 1 hour (unhealthy)\nUp 2 hours (unhealthy)\n' >"$DATA/docker"
    run_motd
    expect_contains "should report unhealthy containers in the plural" "⚠ 2 conteneurs en mauvaise santé"
}

test_reboot_required() {
    reset_fixtures
    : >"$DATA/reboot-required"
    run_motd MOTD_FORCE_COLOR=1
    expect_contains "should report a needed reboot in bold orange" "${ESCAPE}[1;38;5;208m⚠ redémarrage nécessaire"
}

test_no_escape_codes() {
    reset_fixtures
    : >"$DATA/reboot-required"
    run_motd
    expect_absent "should print no escape code outside a terminal" "$ESCAPE"
    run_motd MOTD_FORCE_COLOR=1 NO_COLOR=1
    expect_absent "should print no escape code when NO_COLOR is set" "$ESCAPE"
}

test_hung_commands() {
    local command_name started_at detail=""
    reset_fixtures
    for command_name in docker df last systemctl; do
        write_stub "$command_name" 'sleep 10'
    done
    started_at=$SECONDS
    run_motd
    ((SECONDS - started_at < HUNG_RUN_LIMIT_SECONDS)) || detail="took $((SECONDS - started_at)) s"
    [[ "$exit_status" == 0 && -z "$stderr" ]] || detail="$detail status $exit_status stderr [$stderr]"
    [[ "$stdout" == *RAM* && "$stdout" != *Docker* && "$stdout" != *Disque* ]] || detail="$detail stdout [$stdout]"
    report "should cut hung commands together and keep the other lines" "$detail"
}

test_missing_sources() {
    local detail=""
    reset_fixtures
    rm -rf "$DATA" "$BIN/df" "$BIN/last" "$BIN/docker" "$BIN/systemctl" "$BIN/uname"
    mkdir -p "$DATA"
    run_motd
    [[ "$exit_status" == 0 ]] || detail="exit status $exit_status"
    [[ -z "$stderr" ]] || detail="$detail stderr [$stderr]"
    [[ "${stdout//[[:space:]]/}" == WEB ]] || detail="$detail stdout [$stdout]"
    report "should exit 0 with only the band when every source is missing" "$detail"
}

test_band_color MAGENTA '1;37;45'
test_band_color GREEN '1;30;42'
test_band_color RED '1;37;41'
test_band_color YELLOW '1;30;43'
test_band_color CYAN '1;30;46'
test_band_color BLUE '1;37;44'
test_band_color ORANGE '1;30;48;5;208'
test_band_color PINK '1;30;48;5;218'
test_band_color WHITE '1;30;47'
test_hostname_fallback
test_band_widths
test_bar 4 ░░░░░░░░░░ 32
test_bar 5 █░░░░░░░░░ 32
test_bar 74 ███████░░░ 32
test_bar 75 ████████░░ '38;5;208'
test_bar 89 █████████░ '38;5;208'
test_bar 90 █████████░ 31
test_bar 100 ██████████ 31
test_number_format "should use a decimal comma under 10 Go" 16123494 12348621 "3,6 / 15 Go"
test_number_format "should keep the zero decimal under 10 Go" 8388608 5242880 "3,0 / 8,0 Go"
test_number_format "should drop the decimal when rounding reaches 10 Go" 10447000 0 "10 / 10 Go"
test_disk_line
test_uptime 950400 '11 jours'
test_uptime 86400 '1 jour'
test_uptime 10800 '3 heures'
test_uptime 3600 '1 heure'
test_uptime 720 '12 minutes'
test_uptime 60 '1 minute'
test_uptime 30 "moins d'une minute"
test_system_line "should take the Debian point release from debian_version" "Debian 13.8" 'NAME="Debian GNU/Linux"' 'VERSION_ID="13"' 'ID=debian'
test_system_line "should use VERSION_ID for another distribution" "Ubuntu 24.04" 'NAME=Ubuntu' 'VERSION_ID="24.04"' 'ID=ubuntu' 'ID_LIKE=debian'
test_system_line "should show no version on a rolling distribution" "Arch Linux" 'NAME="Arch Linux"' 'ID=arch' 'BUILD_ID=rolling' 'VERSION_ID=20261201'
test_docker
test_previous_login
test_login_rows "should omit the origin of a local login" 'alice tty1 2026-01-01T08:05:00+01:00 - 2026-01-01T09:00:00+01:00 (00:55)' "jeudi 1er janvier, 08:05"
test_login_rows "should omit a display as origin" 'alice tty2 :0 2026-03-02T08:05:00+0100 - down' "lundi 2 mars, 08:05"
test_login_rows "should keep an IPv6 origin" 'alice pts/3 2001:db8::1 2026-08-09T23:59:00+0200 - down' "dimanche 9 août, 23:59, depuis 2001:db8::1"
test_no_login_line "should hide the login line when there is no earlier login" 'alice pts/1 192.0.2.1 2026-12-31T19:00:00+0100 - still logged in'
test_no_login_line "should hide the login line when the row does not parse" 'alice pts/1 192.0.2.1 2026-12-31T19:00:00+0100' 'alice pts/0 192.0.2.10 Thu Dec 31 18:01'
test_no_login_line "should ignore the rows of other users" 'alice pts/1 192.0.2.1 2026-12-31T19:00:00+0100' 'bob pts/0 192.0.2.10 2026-12-31T18:01:00+0100'
test_missing_last
test_no_alert
test_failed_units
test_unhealthy_containers
test_reboot_required
test_no_escape_codes
test_hung_commands
test_missing_sources

echo "$passed_count passed, $failed_count failed"
[[ "$failed_count" == 0 ]]
