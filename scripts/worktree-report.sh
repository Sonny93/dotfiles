#!/usr/bin/env bash
# Reports linked git worktrees and remote branches that linger, without removing anything.
# Usage: worktree-report.sh
#   prints WARN lines (with the command to run by hand) and one OK line per category with nothing to report
# Scope: every git repository directly under ~/dev, plus ~/dotfiles. Local refs only (no git fetch: ~25 repositories, no network).
# A worktree with a live Claude session (claude agents --json, cwd equal to or under the worktree) is never reported.
# Override (used by the tests): WORKTREE_REPORT_DEV_ROOT, WORKTREE_REPORT_EXTRA_REPOSITORIES (space separated),
#   WORKTREE_REPORT_AGENTS_FILE (JSON file replacing the output of claude agents --json).

set -uo pipefail

SCRIPT_DIRECTORY="$(cd -- "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_DIRECTORY
# shellcheck source=status.sh
source "$SCRIPT_DIRECTORY/status.sh"

readonly DEV_ROOT="${WORKTREE_REPORT_DEV_ROOT:-$HOME/dev}"
readonly EXTRA_REPOSITORIES="${WORKTREE_REPORT_EXTRA_REPOSITORIES-$HOME/dotfiles}"
readonly AGENTS_TIMEOUT_SECONDS=10
readonly FIELD_SEPARATOR=$'\t'

LIVE_SESSION_DIRECTORIES=()

list_repositories() {
    local directory
    for directory in "$DEV_ROOT"/*/ $EXTRA_REPOSITORIES; do
        directory="${directory%/}"
        [[ -d "$directory/.git" ]] && printf '%s\n' "$directory"
    done
    return 0
}

read_agents_json() {
    if [[ -n "${WORKTREE_REPORT_AGENTS_FILE:-}" ]]; then
        cat "$WORKTREE_REPORT_AGENTS_FILE" 2>/dev/null
        return 0
    fi
    timeout "$AGENTS_TIMEOUT_SECONDS" claude agents --json 2>/dev/null
}

load_live_session_directories() {
    command -v jq >/dev/null 2>&1 || return 0
    mapfile -t LIVE_SESSION_DIRECTORIES < <(read_agents_json | jq -r '.[].cwd // empty' 2>/dev/null)
}

has_live_session() {
    local worktree="$1" directory
    for directory in "${LIVE_SESSION_DIRECTORIES[@]}"; do
        [[ "$directory" == "$worktree" || "$directory" == "$worktree"/* ]] && return 0
    done
    return 1
}

is_ancestor() {
    local repository="$1" candidate="$2" target="$3"
    git -C "$repository" merge-base --is-ancestor "$candidate" "$target" 2>/dev/null
}

has_ref() {
    local repository="$1" ref="$2"
    git -C "$repository" rev-parse --verify --quiet "$ref" >/dev/null
}

is_devslot_repository() {
    local repository="$1"
    [[ -f "$repository/devslot.toml" ]] && return 0
    grep -qi devslot "$repository/.env" 2>/dev/null
}

print_removal_command() {
    local repository="$1" worktree="$2"
    if is_devslot_repository "$repository"; then
        printf 'ds worktree rm %s' "$worktree"
        return 0
    fi
    printf 'git -C %s worktree remove %s' "$repository" "$worktree"
}

list_linked_worktrees() {
    local repository="$1" line path="" branch="" is_main_checkout=1
    while IFS= read -r line; do
        case "$line" in
            "worktree "*) path="${line#worktree }" ;;
            "branch refs/heads/"*) branch="${line#branch refs/heads/}" ;;
            "")
                if ((is_main_checkout)); then
                    is_main_checkout=0
                elif [[ -n "$branch" && -d "$path" ]]; then
                    printf '%s%s%s\n' "$path" "$FIELD_SEPARATOR" "$branch"
                fi
                path=""
                branch=""
                ;;
        esac
    done < <(git -C "$repository" worktree list --porcelain; echo)
}

resolve_base_branch() {
    local repository="$1" branch="$2" configured_base
    configured_base="$(git -C "$repository" config --get "branch.$branch.devslotBase")"
    if [[ -n "$configured_base" ]]; then
        printf '%s\n' "$configured_base"
        return 0
    fi
    git -C "$repository" symbolic-ref --short HEAD
}

emit_finding() {
    printf '%s%s%s\n' "$1" "$FIELD_SEPARATOR" "$2"
}

classify_worktree() {
    local repository="$1" worktree="$2" branch="$3" base remote_base removal
    base="$(resolve_base_branch "$repository" "$branch")"
    removal="$(print_removal_command "$repository" "$worktree")"
    remote_base="origin/$base"
    has_ref "$repository" "refs/remotes/$remote_base" || remote_base=""

    if [[ -n "$(git -C "$worktree" status --porcelain 2>/dev/null)" ]]; then
        emit_finding unshipped "worktree $worktree ($branch) has no session and uncommitted changes, resume it with '/reprise <ticket>' or drop it with '$removal' (preview first)"
    elif is_ancestor "$repository" "$branch" "${remote_base:-$base}"; then
        emit_finding delivered "worktree $worktree ($branch) is already in ${remote_base:-$base} and has no session, remove it with: $removal"
    elif [[ -n "$remote_base" ]] && is_ancestor "$repository" "$branch" "$base"; then
        emit_finding not-pushed "worktree $worktree ($branch) is in $base but not in $remote_base (delivery interrupted, run 'git -C $repository fetch' first if the ref is stale), resume it with '/reprise <ticket>' or 'cd $worktree && ds worktree land'"
    else
        emit_finding unshipped "worktree $worktree ($branch) has no session and unshipped work, resume it with '/reprise <ticket>' or drop it with '$removal' (preview first)"
    fi
}

collect_worktree_findings() {
    local repository="$1" worktree branch
    while IFS="$FIELD_SEPARATOR" read -r worktree branch; do
        has_live_session "$worktree" && continue
        classify_worktree "$repository" "$worktree" "$branch"
    done < <(list_linked_worktrees "$repository")
}

resolve_default_remote() {
    git -C "$1" symbolic-ref --short refs/remotes/origin/HEAD 2>/dev/null
}

# Remote branches already in the default one and checked out in no worktree.
list_merged_remote_branches() {
    local repository="$1" default_remote="$2" branch checked_out
    checked_out="$(git -C "$repository" worktree list --porcelain | sed -n 's|^branch refs/heads/||p')"
    while IFS= read -r branch; do
        [[ "$branch" == HEAD || "origin/$branch" == "$default_remote" ]] && continue
        grep -qxF "$branch" <<<"$checked_out" && continue
        is_ancestor "$repository" "origin/$branch" "$default_remote" || continue
        printf '%s\n' "$branch"
    done < <(git -C "$repository" for-each-ref --format='%(refname:lstrip=3)' refs/remotes/origin)
}

collect_merged_branch_findings() {
    local repository="$1" default_remote branch
    default_remote="$(resolve_default_remote "$repository")" || return 0
    while IFS= read -r branch; do
        emit_finding merged-branch "remote branch $branch of $repository is merged into $default_remote, remove it with: just -f ~/dotfiles/Justfile clean-branches"
    done < <(list_merged_remote_branches "$repository" "$default_remote")
}

collect_findings() {
    local repository
    while IFS= read -r repository; do
        collect_worktree_findings "$repository"
        collect_merged_branch_findings "$repository"
    done < <(list_repositories)
}

report_category() {
    local category="$1" ok_message="$2" findings="$3" line_category message has_finding=0
    while IFS="$FIELD_SEPARATOR" read -r line_category message; do
        [[ "$line_category" == "$category" ]] || continue
        warn "$message"
        has_finding=1
    done <<<"$findings"
    ((has_finding)) || ok "$ok_message"
}

main() {
    local findings
    load_live_session_directories
    findings="$(collect_findings)"
    report_category delivered "no delivered worktree left behind" "$findings"
    report_category not-pushed "no worktree with an unpushed base" "$findings"
    report_category unshipped "no sessionless worktree with unshipped work" "$findings"
    report_category merged-branch "no merged remote branch left behind" "$findings"
}

[[ "${BASH_SOURCE[0]}" != "$0" ]] || main
