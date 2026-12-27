#!/usr/bin/env bash
# Installs the user's own tools (devslot, tunneler) from clones of their public repositories, and checks them for drift.
# Usage: own-tools.sh            clone, pull and install what changed
#        own-tools.sh --check    report drift as OK / WARN / INFO lines, change nothing
#   tools: devslot always, plus one name per line of ~/.config/dotfiles/own-tools (blank lines and # comments ignored)
#   clones: ~/dev/<tool>, cloned over anonymous HTTPS from github.com/Sonny93/<tool> when missing, on the main branch
#   a clone that is not on main, has tracked uncommitted changes, has no upstream, or has diverged is left alone (WARN),
#   and the installed binary stays; offline, the local HEAD is used; pulls are fast-forward only
#   the build recipe stays in the tool's own repository: <clone>/scripts/install.sh, run only when HEAD differs from the
#   commit recorded in ~/.local/state/dotfiles/own-tools/<tool>.commit (or the binary is missing); a failed installer
#   leaves the recorded commit untouched, so the next run retries
#   the installer runs under `mise exec` in the clone, so it gets the versions the clone asks for (missing ones are installed)
#   --check ignores mise shims (they hand over to the binary mise finds, here the cargo one)
#   exit status: 0, or 2 on a usage error; every other problem is a WARN so that `update` carries on
# Override (used by the tests): OWN_TOOLS_DEV_ROOT, OWN_TOOLS_CONFIG_FILE, OWN_TOOLS_STATE_DIRECTORY,
#   OWN_TOOLS_REMOTE_BASE (replaces https://github.com/Sonny93), OWN_TOOLS_CARGO_DIRECTORY (replaces ~/.cargo).

set -uo pipefail

SCRIPT_DIRECTORY="$(cd -- "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_DIRECTORY
# shellcheck source=status.sh
# shellcheck source-path=SCRIPTDIR
source "$SCRIPT_DIRECTORY/status.sh"

readonly DEV_ROOT="${OWN_TOOLS_DEV_ROOT:-$HOME/dev}"
readonly CONFIG_FILE="${OWN_TOOLS_CONFIG_FILE:-${XDG_CONFIG_HOME:-$HOME/.config}/dotfiles/own-tools}"
readonly STATE_DIRECTORY="${OWN_TOOLS_STATE_DIRECTORY:-${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles/own-tools}"
readonly REMOTE_BASE="${OWN_TOOLS_REMOTE_BASE:-https://github.com/Sonny93}"
readonly CARGO_DIRECTORY="${OWN_TOOLS_CARGO_DIRECTORY:-${CARGO_HOME:-$HOME/.cargo}}"
readonly MAIN_BRANCH="main"
readonly INSTALLER_PATH="scripts/install.sh"
readonly CLONE_TIMEOUT_SECONDS=120
readonly FETCH_TIMEOUT_SECONDS=30
readonly FETCH_LOW_SPEED_LIMIT=1000
readonly FETCH_LOW_SPEED_SECONDS=20
readonly USAGE_STATUS=2
readonly KNOWN_TOOLS=(devslot tunneler)
readonly ALWAYS_TOOLS=(devslot)

is_known_tool() {
    local candidate="$1" tool
    for tool in "${KNOWN_TOOLS[@]}"; do
        [[ "$tool" == "$candidate" ]] && return 0
    done
    return 1
}

tool_binary() {
    case "$1" in
        devslot) echo ds ;;
    esac
}

tool_crate() {
    case "$1" in
        devslot) echo devslot ;;
    esac
}

list_selected_tools() {
    local line
    printf '%s\n' "${ALWAYS_TOOLS[@]}"
    [[ -f "$CONFIG_FILE" ]] || return 0
    while IFS= read -r line || [[ -n "$line" ]]; do
        line="${line//[[:space:]]/}"
        case "$line" in
            "" | "#"*) continue ;;
        esac
        printf '%s\n' "$line"
    done <"$CONFIG_FILE"
}

list_unique_tools() {
    list_selected_tools | awk '!seen[$0]++'
}

git_in() {
    local clone="$1"
    shift
    GIT_TERMINAL_PROMPT=0 git -C "$clone" "$@"
}

fetch_clone() {
    local clone="$1"
    GIT_TERMINAL_PROMPT=0 timeout "$FETCH_TIMEOUT_SECONDS" git \
        -c "http.lowSpeedLimit=$FETCH_LOW_SPEED_LIMIT" -c "http.lowSpeedTime=$FETCH_LOW_SPEED_SECONDS" \
        -C "$clone" fetch --quiet
}

find_clone_blocker() {
    local clone="$1"
    if [[ "$(git_in "$clone" rev-parse --abbrev-ref HEAD 2>/dev/null)" != "$MAIN_BRANCH" ]]; then
        echo "is not on $MAIN_BRANCH"
    elif [[ -n "$(git_in "$clone" status --porcelain --untracked-files=no)" ]]; then
        echo "has uncommitted changes"
    elif ! git_in "$clone" rev-parse --abbrev-ref '@{u}' >/dev/null 2>&1; then
        echo "has no upstream branch"
    fi
}

clone_tool() {
    local tool="$1" clone="$2"
    mkdir -p "$(dirname "$clone")"
    if GIT_TERMINAL_PROMPT=0 timeout "$CLONE_TIMEOUT_SECONDS" git clone --quiet "$REMOTE_BASE/$tool" "$clone"; then
        info "$tool cloned into $clone"
        return 0
    fi
    warn "$tool could not be cloned from $REMOTE_BASE/$tool (offline?), run 'just own-tools' again"
    return 1
}

update_clone() {
    local tool="$1" clone="$2" blocker
    blocker="$(find_clone_blocker "$clone")"
    if [[ -n "$blocker" ]]; then
        warn "$tool clone $clone $blocker, skipped it and kept the installed binary"
        return 1
    fi
    if ! fetch_clone "$clone"; then
        warn "$tool: git fetch failed (offline?), continuing with the local HEAD"
        return 0
    fi
    if ! git_in "$clone" merge-base --is-ancestor HEAD '@{u}'; then
        warn "$tool clone $clone has diverged from its upstream, skipped it and kept the installed binary"
        return 1
    fi
    [[ "$(git_in "$clone" rev-parse HEAD)" != "$(git_in "$clone" rev-parse '@{u}')" ]] || return 0
    if ! git_in "$clone" merge --quiet --ff-only '@{u}'; then
        warn "$tool: fast-forward failed in $clone, skipped it and kept the installed binary"
        return 1
    fi
}

prepare_clone() {
    local tool="$1" clone="$2"
    if [[ ! -e "$clone/.git" ]]; then
        clone_tool "$tool" "$clone"
        return
    fi
    update_clone "$tool" "$clone"
}

read_recorded_commit() {
    cat "$STATE_DIRECTORY/$1.commit" 2>/dev/null || true
}

record_commit() {
    local tool="$1" commit="$2"
    mkdir -p "$STATE_DIRECTORY"
    printf '%s\n' "$commit" >"$STATE_DIRECTORY/$tool.commit"
}

has_installed_binary() {
    local binary
    binary="$(tool_binary "$1")"
    [[ -z "$binary" || -x "$CARGO_DIRECTORY/bin/$binary" ]]
}

# The clone picks its own tool versions (.node-version, .mise.toml), not the caller's. It is trusted for this run
# only: its installer is about to be executed anyway.
run_installer() {
    local clone="$1"
    (cd "$clone" && MISE_TRUSTED_CONFIG_PATHS="$clone" mise exec -- "./$INSTALLER_PATH")
}

install_tool() {
    local tool="$1" clone="$2" head_commit
    head_commit="$(git_in "$clone" rev-parse HEAD)"
    if [[ "$head_commit" == "$(read_recorded_commit "$tool")" ]] && has_installed_binary "$tool"; then
        ok "$tool up to date at ${head_commit:0:12}"
        return 0
    fi
    if [[ ! -x "$clone/$INSTALLER_PATH" ]]; then
        warn "$tool has no $INSTALLER_PATH yet in $clone, nothing installed"
        return 0
    fi
    if run_installer "$clone"; then
        record_commit "$tool" "$head_commit"
        ok "$tool installed at ${head_commit:0:12}"
        return 0
    fi
    warn "$tool build failed, the previous install is kept, run 'just own-tools' to retry"
}

run_tool() {
    local tool="$1" clone="$DEV_ROOT/$1"
    prepare_clone "$tool" "$clone" || return 0
    install_tool "$tool" "$clone"
}

list_binary_candidates() {
    local binary="$1" candidate resolved seen=""
    while IFS= read -r candidate; do
        [[ -n "$candidate" ]] || continue
        resolved="$(readlink -f "$candidate" 2>/dev/null || echo "$candidate")"
        [[ "$seen" == *"|$resolved|"* ]] && continue
        seen="$seen|$resolved|"
        printf '%s\t%s\n' "$resolved" "$candidate"
    done < <(type -ap "$binary" 2>/dev/null)
}

print_removal_command() {
    local path="$1" tool="$2" family
    case "$path" in
        /usr/*)
            family="$("$SCRIPT_DIRECTORY/distro-family.sh" 2>/dev/null)" || family=""
            case "$family" in
                arch) echo "sudo pacman -R $tool" ;;
                *) echo "sudo apt remove $tool" ;;
            esac
            ;;
        *) echo "rm $path" ;;
    esac
}

check_other_binaries() {
    local tool="$1" binary cargo_binary resolved candidate has_other=0
    binary="$(tool_binary "$tool")"
    [[ -n "$binary" ]] || return 0
    cargo_binary="$(readlink -f "$CARGO_DIRECTORY/bin/$binary" 2>/dev/null || echo "$CARGO_DIRECTORY/bin/$binary")"
    while IFS=$'\t' read -r resolved candidate; do
        [[ "$resolved" == "$cargo_binary" || "$candidate" == */mise/shims/* ]] && continue
        has_other=1
        warn "another $binary on the PATH: $candidate, remove it with: $(print_removal_command "$candidate" "$tool")"
    done < <(list_binary_candidates "$binary")
    ((has_other)) || ok "$binary comes only from $CARGO_DIRECTORY/bin"
}

read_cargo_source() {
    local crate="$1" crates_file="$CARGO_DIRECTORY/.crates2.json"
    [[ -f "$crates_file" ]] || return 0
    jq -r --arg prefix "$crate " '.installs | keys[] | select(startswith($prefix))' "$crates_file" 2>/dev/null |
        sed -n '1s/.*(path+file:\/\/\(.*\))$/\1/p'
}

check_cargo_source() {
    local tool="$1" clone="$2" crate source
    crate="$(tool_crate "$tool")"
    [[ -n "$crate" ]] || return 0
    command -v jq >/dev/null 2>&1 || { warn "jq missing, run 'just mise'"; return 0; }
    source="$(read_cargo_source "$crate")"
    if [[ "$source" == "$clone" ]]; then
        ok "$crate is installed by cargo from $clone"
    else
        warn "$crate is installed by cargo from '${source:-nowhere}' instead of $clone, run 'just own-tools'"
    fi
}

read_marketplace_path() {
    command -v claude >/dev/null 2>&1 && command -v jq >/dev/null 2>&1 || return 0
    claude plugin marketplace list --json 2>/dev/null | jq -r '.[] | select(.name == "devslot") | .path // empty' 2>/dev/null
}

check_marketplace() {
    local clone="$1" marketplace_path
    command -v claude >/dev/null 2>&1 || { info "claude not on PATH, devslot plugin not checked"; return 0; }
    marketplace_path="$(read_marketplace_path)"
    if [[ "$marketplace_path" == "$clone" ]]; then
        ok "devslot plugin marketplace points at $clone"
    else
        warn "devslot plugin marketplace points at '${marketplace_path:-nowhere}' instead of $clone, run 'just own-tools'"
    fi
}

check_tool() {
    local tool="$1" clone="$DEV_ROOT/$1" head_commit
    if [[ ! -e "$clone/.git" ]]; then
        warn "$tool clone missing at $clone, run 'just own-tools'"
        return 0
    fi
    ok "$tool clone present at $clone"
    if [[ ! -x "$clone/$INSTALLER_PATH" ]]; then
        info "$tool has no $INSTALLER_PATH yet, nothing to install"
        return 0
    fi
    head_commit="$(git_in "$clone" rev-parse HEAD)"
    if [[ "$head_commit" == "$(read_recorded_commit "$tool")" ]]; then
        ok "$tool installed from the current clone commit ${head_commit:0:12}"
    else
        warn "$tool drift: the clone is at ${head_commit:0:12}, the last installed commit is '$(read_recorded_commit "$tool")', run 'just own-tools'"
    fi
    check_cargo_source "$tool" "$clone"
    check_other_binaries "$tool"
    [[ "$tool" != devslot ]] || check_marketplace "$clone"
}

run_for_each_tool() {
    local action="$1" tool
    while IFS= read -r tool; do
        if ! is_known_tool "$tool"; then
            warn "unknown tool '$tool' in $CONFIG_FILE (known: ${KNOWN_TOOLS[*]})"
            continue
        fi
        "$action" "$tool"
    done < <(list_unique_tools)
}

main() {
    case "${1:-}" in
        "") run_for_each_tool run_tool ;;
        --check) run_for_each_tool check_tool ;;
        *)
            echo "Usage: own-tools.sh [--check]" >&2
            return "$USAGE_STATUS"
            ;;
    esac
}

main "$@"
