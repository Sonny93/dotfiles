HISTFILE="$HOME/.zsh_history"
HISTSIZE=50000
SAVEHIST=10000
setopt EXTENDED_HISTORY
setopt HIST_EXPIRE_DUPS_FIRST
setopt HIST_IGNORE_DUPS
setopt HIST_IGNORE_SPACE
setopt HIST_VERIFY
setopt SHARE_HISTORY
setopt APPEND_HISTORY

ZINIT_HOME="${XDG_DATA_HOME:-$HOME/.local/share}/zinit/zinit.git"
[ ! -d "$ZINIT_HOME" ] && mkdir -p "$(dirname "$ZINIT_HOME")" && git clone https://github.com/zdharma-continuum/zinit.git "$ZINIT_HOME"
source "$ZINIT_HOME/zinit.zsh"

zinit snippet OMZL::key-bindings.zsh

zinit ice wait lucid
zinit light zsh-users/zsh-autosuggestions

zinit ice wait lucid atload'_zsh_autosuggest_start'
zinit light zsh-users/zsh-syntax-highlighting

export PATH="$HOME/.local/bin:$PATH"
# Claude Code runs commands from a shell snapshot where mise's cd hook never
# fires: shims resolve the project's pinned versions on every call instead.
if [[ -n $CLAUDECODE ]]; then
  eval "$(mise activate zsh --shims)"
else
  eval "$(mise activate zsh)"
fi
MACHINE_BADGES=(🔴 🟠 🟡 🟢 🔵 🟣 🟤 ⚪ 🟥 🟧 🟨 🟩 🟦 🟪 🟫 ⬜)

MACHINE_LABEL_COLORS=(GREEN CYAN ORANGE PINK YELLOW MAGENTA BLUE WHITE)

compute_hostname_checksum() {
  print -n "${HOST%%.*}" | cksum | cut -d' ' -f1
}

compute_machine_badge() {
  print -r -- "${MACHINE_BADGES[$(( $(compute_hostname_checksum) % ${#MACHINE_BADGES} + 1 ))]}"
}

# Red is never picked by checksum: it always means production.
compute_machine_label_color() {
  if [[ "${HOST%%.*}" == prod* ]]; then
    print RED
    return
  fi
  print -r -- "${MACHINE_LABEL_COLORS[$(( $(compute_hostname_checksum) % ${#MACHINE_LABEL_COLORS} + 1 ))]}"
}

export MACHINE_BADGE="${MACHINE_BADGE:-$(compute_machine_badge)}"

# The prompt shows the hostname, unless ~/.zshenv names the machine (MACHINE_LABEL_<COLOR>).
if [[ -z "$MACHINE_LABEL_MAGENTA$MACHINE_LABEL_GREEN$MACHINE_LABEL_YELLOW$MACHINE_LABEL_CYAN$MACHINE_LABEL_BLUE$MACHINE_LABEL_ORANGE$MACHINE_LABEL_PINK$MACHINE_LABEL_WHITE$MACHINE_LABEL_RED" ]]; then
  export "MACHINE_LABEL_$(compute_machine_label_color)=${(U)HOST%%.*}"
fi

# True once per SSH connection, and once per terminal window, tab or split on a machine with a screen.
# Never in tmux panes, sub-shells, remote commands, Claude Code shells or the VS Code terminal.
is_new_terminal() {
  [[ -o interactive && $TERM != dumb && -z $TMUX$CLAUDECODE ]] || return 1
  if [[ -n $SSH_CONNECTION ]]; then
    [[ -o login ]]
    return
  fi
  [[ -n $WAYLAND_DISPLAY$DISPLAY && $TERM_PROGRAM != vscode && $MOTD_SHOWN_ON_TTY != $TTY ]]
}

if [[ -x $HOME/dotfiles/scripts/motd.sh ]] && is_new_terminal; then
  export MOTD_SHOWN_ON_TTY=$TTY
  COLUMNS=$COLUMNS "$HOME/dotfiles/scripts/motd.sh"
fi

eval "$(starship init zsh)"
eval "$(fzf --zsh)"

autoload -Uz compinit
compinit
zstyle ':completion:*' matcher-list 'm:{[:lower:][:upper:]}={[:upper:][:lower:]}' 'r:|=*' 'l:|=* r:|=*'

[ -f "$HOME/dotfiles/.bash_aliases" ] && source "$HOME/dotfiles/.bash_aliases"

# Ctrl+V reaching the shell means there was no text to paste: ignore it instead of showing ^V (quoted-insert)
bindkey -r '^V'

DEV_DIRECTORY="$HOME/dev"

home_directory() {
  if [[ -d "$DEV_DIRECTORY" ]]; then
    print -r -- "$DEV_DIRECTORY"
  else
    print -r -- "$HOME"
  fi
}

cd() {
  if [ $# -eq 0 ]; then
    builtin cd "$(home_directory)"
  else
    builtin cd "$@"
  fi
}

if [[ $SHLVL -eq 1 ]]; then
  cd
fi

if (( $+commands[claude] )) && [[ -d ~/dev ]]; then
  c() {
    (builtin cd ~/dev && claude agents "$@")
  }
fi

TAB_TITLE_MAX_COMMAND_LENGTH=30

set_tab_title() {
  printf '\e]0;%s %s · %s\a' "$MACHINE_BADGE" "${HOST%%.*}" "$1"
}

current_location() {
  local gitRootPath
  gitRootPath=$(git rev-parse --show-toplevel 2>/dev/null)

  if [[ -z "$gitRootPath" ]]; then
    print -P '%2~'
    return
  fi

  local repositoryName="${gitRootPath:t}"
  local relativePath="${PWD#"$gitRootPath"}"
  relativePath="${relativePath#/}"

  if [[ -z "$relativePath" ]]; then
    echo "$repositoryName"
  else
    echo "$repositoryName/$relativePath"
  fi
}

show_idle_title() {
  set_tab_title "$(current_location)"
}

show_running_title() {
  local collapsedCommand="${1//$'\n'/ }"

  if [[ ${#collapsedCommand} -gt $TAB_TITLE_MAX_COMMAND_LENGTH ]]; then
    collapsedCommand="${collapsedCommand[1,$TAB_TITLE_MAX_COMMAND_LENGTH]}…"
  fi

  set_tab_title "▶ $collapsedCommand · $(current_location)"
}

report_working_directory() {
  printf '\e]1337;CurrentDir=%s\a' "$PWD"
}

autoload -Uz add-zsh-hook
add-zsh-hook precmd report_working_directory
add-zsh-hook precmd show_idle_title
add-zsh-hook preexec show_running_title

# pnpm
export PNPM_HOME="$HOME/.local/share/pnpm"
case ":$PATH:" in
  *":$PNPM_HOME/bin:"*) ;;
  *) export PATH="$PNPM_HOME/bin:$PATH" ;;
esac
# pnpm end

#compdef just
source <(JUST_COMPLETE=zsh just)
if [ "$funcstack[1]" = "_just" ]; then
  _clap_dynamic_completer_just "$@"
fi
