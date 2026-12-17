alias ff='fastfetch'
alias l='ls -alF'
alias gs='git status'
alias drm='docker rm -f $(docker ps -aq) && docker volume rm -f $(docker volume ls -q)'
alias dup='docker compose up -d --wait --build'
alias dcrm='docker rm -f $(docker ps -aq)'
alias dirm='docker image rm -f $(docker image ls -q)'
alias dvrm='docker volume rm -f $(docker volume ls -q)'
alias dpsa='docker ps -a --format="table {{.Names}}\t{{.Image}}\t{{.Status}}\t{{.Ports}}"'
alias dockerClean='docker system prune -af --volumes'
alias watchContainers="watch -n 1 'docker ps -a --format=\"table {{.Names}}\t{{.Image}}\t{{.Status}}\t{{.Ports}}\"'"
alias k='kubectl'
alias ncu='npx --yes npm-check-updates --format group --interactive -p pnpm'
alias dive='docker run -ti --rm  -v /var/run/docker.sock:/var/run/docker.sock wagoodman/dive'
alias dis='echo -n '\''Nom image Docker (tag optionnel) : '\'' && read image && echo '\''Taille approximative (Mo): '\''$(docker save $image | gzip -c | wc -c | awk '\''{printf "%.2f", $1/1048576}'\'') Mo'
alias ggh='cd $(git rev-parse --show-toplevel)'
function update {
  ~/dotfiles/scripts/update.sh
}

SSHP_MAX_INCLUDE_DEPTH=5
SSHP_PREVIEW_KEYS='hostname|user|port|identityfile|proxyjump|proxycommand|forwardagent'
SSHP_HOST_AWK_PROGRAM='
  {
    line = $0
    gsub(/\r/, "", line)
    sub(/^[ \t]+/, "", line)
    if (!match(line, /^[Hh][Oo][Ss][Tt]([ \t]*=[ \t]*|[ \t]+)/)) next
    count = split(substr(line, RLENGTH + 1), tokens, /[ \t]+/)
    for (position = 1; position <= count; position++) {
      if (tokens[position] ~ /^#/) break
      if (tokens[position] ~ /^[A-Za-z0-9][A-Za-z0-9._-]*$/) print tokens[position]
    }
  }'
SSHP_INCLUDE_AWK_PROGRAM='
  {
    line = $0
    sub(/^[ \t]+/, "", line)
    if (!match(line, /^[Ii][Nn][Cc][Ll][Uu][Dd][Ee]([ \t]*=[ \t]*|[ \t]+)/)) next
    count = split(substr(line, RLENGTH + 1), tokens, /[ \t]+/)
    for (position = 1; position <= count; position++) {
      if (tokens[position] ~ /^#/) break
      if (tokens[position] != "") print tokens[position]
    }
  }'

_sshp_config_files() {
  local config_file="$1" depth="$2" pattern included_file
  [[ -r $config_file ]] || return 0
  print -r -- "$config_file"
  (( depth < SSHP_MAX_INCLUDE_DEPTH )) || return 0
  for pattern in ${(f)"$(LC_ALL=C awk "$SSHP_INCLUDE_AWK_PROGRAM" "$config_file")"}; do
    pattern="${pattern/#\~/$HOME}"
    [[ $pattern == /* ]] || pattern="$HOME/.ssh/$pattern"
    for included_file in ${~pattern}(N.); do
      _sshp_config_files "$included_file" $(( depth + 1 ))
    done
  done
}

_sshp_hosts() {
  local config_file
  for config_file in ${(f)"$(_sshp_config_files "$HOME/.ssh/config" 0)"}; do
    LC_ALL=C awk "$SSHP_HOST_AWK_PROGRAM" "$config_file"
  done | LC_ALL=C sort -u
}

# Pick an SSH host from ~/.ssh/config (and its Include files) with fzf, then connect. An optional argument pre-fills the filter.
sshp() {
  if (( ! $+commands[fzf] )); then
    print -u2 "sshp: fzf is not installed"
    return 1
  fi
  local -a hosts=( ${(f)"$(_sshp_hosts)"} )
  if (( ${#hosts} == 0 )); then
    print -u2 "sshp: no Host entry found in ~/.ssh/config"
    return 1
  fi
  local selected_host
  selected_host="$(print -rl -- $hosts | fzf --prompt='ssh> ' --query="$*" --select-1 \
    --preview="ssh -G -- {} | grep -E '^($SSHP_PREVIEW_KEYS) '" --preview-window=right:50%:wrap)" || return 0
  [[ -n $selected_host ]] || return 0
  print -s -- "ssh $selected_host"
  ssh "$selected_host"
}
