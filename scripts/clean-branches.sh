#!/usr/bin/env bash
# Deletes merged remote branches picked from a list, in the repositories scanned by worktree-report.sh.
# Usage: clean-branches.sh
#   fetches the repositories that have a candidate, lists the branches still merged, deletes only the picked ones after a confirmation
#   a branch that received commits since the fetch is refused by git (lease on the listed commit)
#   only the remote branch is deleted: local branches and worktrees are never touched
#   each deletion prints the command that restores the branch

# shellcheck source=worktree-report.sh
# shellcheck source-path=SCRIPTDIR
source "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/worktree-report.sh"

readonly FETCH_TIMEOUT_SECONDS=30

CANDIDATE_REPOSITORIES=()
CANDIDATE_BRANCHES=()
CANDIDATE_COMMITS=()

fetch_repository() {
    GIT_TERMINAL_PROMPT=0 timeout "$FETCH_TIMEOUT_SECONDS" git -C "$1" fetch --quiet --prune origin
}

add_repository_candidates() {
    local repository="$1" default_remote branch
    default_remote="$(resolve_default_remote "$repository")" || return 0
    [[ -n "$(list_merged_remote_branches "$repository" "$default_remote")" ]] || return 0
    if ! fetch_repository "$repository"; then
        warn "fetch failed, $repository skipped"
        return 0
    fi
    while IFS= read -r branch; do
        [[ -n "$branch" ]] || continue
        CANDIDATE_REPOSITORIES+=("$repository")
        CANDIDATE_BRANCHES+=("$branch")
        CANDIDATE_COMMITS+=("$(git -C "$repository" rev-parse "refs/remotes/origin/$branch")")
    done < <(list_merged_remote_branches "$repository" "$default_remote")
}

collect_candidates() {
    local repository
    local -a repositories
    mapfile -t repositories < <(list_repositories)
    for repository in "${repositories[@]}"; do
        add_repository_candidates "$repository"
    done
}

print_candidates() {
    local index previous_repository=""
    echo "Branches distantes déjà fusionnées :"
    for index in "${!CANDIDATE_BRANCHES[@]}"; do
        if [[ "${CANDIDATE_REPOSITORIES[index]}" != "$previous_repository" ]]; then
            previous_repository="${CANDIDATE_REPOSITORIES[index]}"
            printf '\n  %s\n' "$(shorten_home "$previous_repository")"
        fi
        printf '    %3d  %s\n' "$((index + 1))" "${CANDIDATE_BRANCHES[index]}"
    done
    echo
}

# Prints the indexes picked by an answer ("1 3", "tout", "tout sauf 2"); fails on anything else.
parse_selection() {
    local count="$1" is_exclusion=0 word index
    local -a words
    local -A named=()
    read -r -a words <<<"$2"
    if [[ "${words[0]:-}" == tout ]]; then
        if ((${#words[@]} == 1)); then
            seq 0 $((count - 1))
            return 0
        fi
        [[ "${words[1]}" == sauf ]] && ((${#words[@]} > 2)) || return 1
        is_exclusion=1
        words=("${words[@]:2}")
    fi
    for word in "${words[@]}"; do
        [[ "$word" =~ ^[1-9][0-9]*$ ]] && ((word <= count)) || return 1
        named[$((word - 1))]=1
    done
    for ((index = 0; index < count; index++)); do
        if [[ -n "${named[$index]:-}" ]]; then
            ((is_exclusion)) || echo "$index"
        else
            ((is_exclusion)) && echo "$index"
        fi
    done
    return 0
}

confirm_deletion() {
    local index answer
    echo
    echo "À supprimer sur le dépôt distant :"
    for index in "$@"; do
        echo "  ${CANDIDATE_BRANCHES[index]} ($(shorten_home "${CANDIDATE_REPOSITORIES[index]}"))"
    done
    read -r -p "Confirmer ? [o/N] " answer || return 1
    [[ "$answer" == o ]]
}

delete_branch() {
    local repository="${CANDIDATE_REPOSITORIES[$1]}" branch="${CANDIDATE_BRANCHES[$1]}" commit="${CANDIDATE_COMMITS[$1]}"
    if ! GIT_TERMINAL_PROMPT=0 git -C "$repository" push --quiet --force-with-lease="refs/heads/$branch:$commit" origin ":refs/heads/$branch"; then
        warn "$branch of $repository kept: deletion refused (new commits since the list, or push error)"
        return 1
    fi
    ok "$branch deleted, restore with: git -C $repository push origin $commit:refs/heads/$branch"
}

main() {
    local answer selection index failed_count=0
    local -a picked
    load_live_session_directories
    collect_candidates
    if ((${#CANDIDATE_BRANCHES[@]} == 0)); then
        ok "no merged remote branch left behind"
        return 0
    fi
    print_candidates
    read -r -p "Numéros à supprimer (ex. 1 3, tout, tout sauf 2), Entrée pour annuler : " answer || answer=""
    if ! selection="$(parse_selection "${#CANDIDATE_BRANCHES[@]}" "$answer")"; then
        echo "Réponse non comprise, rien n'est supprimé." >&2
        return 1
    fi
    if [[ -z "$selection" ]]; then
        echo "Rien n'est supprimé."
        return 0
    fi
    mapfile -t picked <<<"$selection"
    if ! confirm_deletion "${picked[@]}"; then
        echo "Rien n'est supprimé."
        return 0
    fi
    for index in "${picked[@]}"; do
        delete_branch "$index" || failed_count=$((failed_count + 1))
    done
    ((failed_count == 0))
}

main
