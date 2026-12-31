home := env_var('HOME')
dotfiles := home + '/dotfiles'
shell_tools := 'starship fzf just fastfetch'
hook_tools := 'gitleaks shellcheck'
code_tools := 'delta bat rg'
debian_build_packages := 'build-essential'
arch_build_packages := 'base-devel'

[private]
default: help

# List available targets
help:
    @just --list --unsorted

# Record the machine role (dev or server) that `update` re-applies
[private]
record-role role:
    #!/usr/bin/env bash
    set -euo pipefail
    case "{{role}}" in
        dev|server) ;;
        *)
            echo "ERROR: role must be dev or server, got '{{role}}'." >&2
            exit 1
            ;;
    esac
    config_directory="${XDG_CONFIG_HOME:-$HOME/.config}/dotfiles"
    mkdir -p "$config_directory"
    printf '%s\n' "{{role}}" >"$config_directory/role"

# Set up or update a dev machine
dev: (record-role 'dev') system build-deps shell mise git gh-auth claude own-tools doctor-dev
    #!/usr/bin/env bash
    echo "Dev setup done. Reload the shell with 'exec zsh'."

# Set up or update a server
server: (record-role 'server') system shell doctor-server
    #!/usr/bin/env bash
    echo "Server setup done. Reload the shell with 'exec zsh'."

# Upgrade system packages (apt or pacman)
system:
    #!/usr/bin/env bash
    set -e
    family="$({{dotfiles}}/scripts/distro-family.sh)"
    case "$family" in
        debian)
            sudo apt update
            sudo apt full-upgrade
            sudo apt autoremove
            ;;
        arch)
            if [ -n "${UPDATE_LOG:-}" ]; then
                exec {{dotfiles}}/scripts/arch-upgrade.sh
            fi
            sudo pacman -Syu
            mapfile -t orphan_packages < <(pacman -Qdtq)
            if [ "${#orphan_packages[@]}" -eq 0 ]; then
                echo "No orphan packages."
                exit 0
            fi
            sudo pacman -Rns "${orphan_packages[@]}"
            ;;
    esac

# Install the system C toolchain (Rust linker, native Node modules)
build-deps:
    #!/usr/bin/env bash
    set -e
    family="$({{dotfiles}}/scripts/distro-family.sh)"
    case "$family" in
        debian) sudo apt install -y {{debian_build_packages}} ;;
        arch) sudo pacman -S --needed --noconfirm {{arch_build_packages}} ;;
    esac
    echo "Build dependencies installed."

# Set up zsh, Starship and the mise tools the shell needs
shell:
    #!/usr/bin/env bash
    set -e
    if ! command -v zsh >/dev/null 2>&1; then
        family="$({{dotfiles}}/scripts/distro-family.sh)"
        case "$family" in
            debian) install_command="sudo apt install zsh" ;;
            arch) install_command="sudo pacman -S zsh" ;;
        esac
        echo "ERROR: zsh is not installed. Run '$install_command' first."
        exit 1
    fi
    mkdir -p {{home}}/.config/mise
    ln -sf {{dotfiles}}/.zshrc {{home}}/.zshrc
    ln -sf {{dotfiles}}/starship.toml {{home}}/.config/starship.toml
    ln -sf {{dotfiles}}/mise/config.toml {{home}}/.config/mise/config.toml
    [ -e {{home}}/.hushlogin ] || touch {{home}}/.hushlogin
    mise trust {{dotfiles}}/mise/config.toml
    mise install {{shell_tools}}
    mise upgrade {{shell_tools}}
    login_shell="$(getent passwd "$USER" | cut -d: -f7)"
    if [ "$(basename "$login_shell")" != "zsh" ]; then
        echo "Login shell is $login_shell. Make zsh the default with:"
        echo "    chsh -s \"\$(command -v zsh)\""
    fi
    echo "Shell setup done."

# Install or upgrade every tool from mise/config.toml
mise:
    #!/usr/bin/env bash
    set -e
    mise self-update -y
    mise install
    mise upgrade
    echo "Tools installed/updated via mise."

# Wire the repo git config and gitleaks hook
git:
    #!/usr/bin/env bash
    if [ ! -f "{{home}}/.gitconfig" ]; then
        echo "# Main Git configuration" > {{home}}/.gitconfig
    fi
    if ! grep -q "path = {{dotfiles}}/.gitconfig" {{home}}/.gitconfig; then
        printf "\n# Include custom .gitconfig\n[include]\n    path = {{dotfiles}}/.gitconfig\n" >> {{home}}/.gitconfig
        echo "Custom .gitconfig include added."
    else
        echo "Custom .gitconfig include already present."
    fi
    git -C {{dotfiles}} config core.hooksPath {{dotfiles}}/githooks
    chmod +x {{dotfiles}}/githooks/pre-commit
    echo "Git hooksPath set to {{dotfiles}}/githooks"
    if [ ! -f "{{home}}/.gitconfig.local" ]; then
        echo "INFO: no ~/.gitconfig.local, set the git identity per repo (or add a [user] section there for a machine default)."
    fi

# Log in to GitHub with gh and use it for git over HTTPS
gh-auth:
    #!/usr/bin/env bash
    if [ -n "${GITHUB_TOKEN:-}" ]; then
        echo "GITHUB_TOKEN still exported this shell — unset it, reload .zshrc, retry."
        exit 1
    fi
    if ! gh auth status >/dev/null 2>&1; then
        echo "No gh auth found, launching 'gh auth login'..."
        gh auth login
    else
        echo "gh already authenticated:"
        gh auth status
    fi
    gh config set git_protocol https
    for host in github.com gist.github.com; do
        git config --global --replace-all "credential.https://$host.helper" ''
        git config --global --add "credential.https://$host.helper" '!gh auth git-credential'
    done
    echo "git uses gh for GitHub over HTTPS."

# Link the Claude Code config (CLAUDE.md, RTK.md, agents, skills, rtk config) and merge the base settings, uninstall plugins dropped from them
claude:
    #!/usr/bin/env bash
    set -euo pipefail
    repo_config="{{dotfiles}}/claude"
    claude_home="{{home}}/.claude"
    base_settings="$repo_config/settings.json"
    local_settings="$claude_home/settings.json"
    backup_dir="$claude_home/backups/dotfiles-$(date +%Y%m%d-%H%M%S)"

    require_jq() {
        if ! command -v jq >/dev/null 2>&1; then
            echo "ERROR: jq is not installed. Run 'just mise' first."
            exit 1
        fi
    }

    backup_path() {
        local path="$1"
        local backup_path_target="$backup_dir/${path#"$claude_home"/}"
        mkdir -p "$(dirname "$backup_path_target")"
        mv "$path" "$backup_path_target"
        echo "Backed up $path -> $backup_path_target"
    }

    link_into() {
        local target="$1" link="$2"
        if [ "$(readlink "$link")" = "$target" ]; then
            return 0
        fi
        if [ -e "$link" ] || [ -L "$link" ]; then
            backup_path "$link"
        fi
        ln -s "$target" "$link"
        echo "Linked $link -> $target"
    }

    link_repo_entries() {
        local markdown agent skill
        for markdown in "$repo_config"/*.md; do
            link_into "$markdown" "$claude_home/$(basename "$markdown")"
        done
        for agent in "$repo_config"/agents/*.md; do
            link_into "$agent" "$claude_home/agents/$(basename "$agent")"
        done
        for skill in "$repo_config"/skills/*/; do
            skill="${skill%/}"
            link_into "$skill" "$claude_home/skills/$(basename "$skill")"
        done
    }

    link_rtk_config() {
        mkdir -p "{{home}}/.config/rtk"
        link_into "{{dotfiles}}/rtk/config.toml" "{{home}}/.config/rtk/config.toml"
    }

    prune_dangling_links() {
        local directory="$1" link
        for link in "$directory"/*; do
            [ -L "$link" ] || continue
            [ -e "$link" ] && continue
            case "$(readlink "$link")" in
                "$repo_config"/*) ;;
                *) continue ;;
            esac
            rm "$link"
            echo "Removed dangling link $link"
        done
    }

    compute_merged_settings() {
        if [ ! -f "$local_settings" ]; then
            jq . "$base_settings"
            return 0
        fi
        jq -s '.[0] * .[1]' "$local_settings" "$base_settings"
    }

    merge_settings() {
        local merged temporary_file
        merged="$(compute_merged_settings)"
        if [ -f "$local_settings" ] && [ "$(jq -S . "$local_settings")" = "$(jq -S . <<<"$merged")" ]; then
            echo "settings.json already up to date."
            return 0
        fi
        if [ -f "$local_settings" ]; then
            mkdir -p "$backup_dir"
            cp -p "$local_settings" "$backup_dir/settings.json"
            echo "Backed up $local_settings -> $backup_dir/settings.json"
        fi
        temporary_file="$(mktemp "$claude_home/settings.json.XXXXXX")"
        chmod 600 "$temporary_file"
        printf '%s\n' "$merged" >"$temporary_file"
        mv "$temporary_file" "$local_settings"
        echo "Merged base settings into $local_settings"
    }

    # ~/.claude.json holds what /config calls global settings, next to state and tokens: only the base keys are set
    merge_global_config() {
        local global_config="{{home}}/.claude.json" current="{}" merged temporary_file
        if [ -f "$global_config" ]; then
            current="$(cat "$global_config")"
        fi
        merged="$(jq -s '.[0] * .[1]' <(printf '%s' "$current") "$repo_config/claude.json")"
        if [ "$(jq -S . <<<"$current")" = "$(jq -S . <<<"$merged")" ]; then
            echo ".claude.json already up to date."
            return 0
        fi
        temporary_file="$(mktemp "$global_config.XXXXXX")"
        printf '%s\n' "$merged" >"$temporary_file"
        mv "$temporary_file" "$global_config"
        echo "Merged base global config into $global_config"
    }

    eval "$(mise env -s bash)"
    require_jq
    jq empty "$base_settings"
    jq empty "$repo_config/claude.json"
    "$repo_config/prune-plugins.sh" "$base_settings" "$claude_home"
    mkdir -p "$claude_home/agents" "$claude_home/skills"
    link_repo_entries
    link_rtk_config
    prune_dangling_links "$claude_home/agents"
    prune_dangling_links "$claude_home/skills"
    merge_settings
    merge_global_config
    echo "Claude Code config linked."

# Install devslot (and the tools listed in ~/.config/dotfiles/own-tools) from clones of their repositories in ~/dev
own-tools:
    #!/usr/bin/env bash
    set -euo pipefail
    eval "$(mise env -s bash)"
    {{dotfiles}}/scripts/own-tools.sh

# Check the shell setup (servers and dev machines)
doctor-server:
    #!/usr/bin/env bash
    source {{dotfiles}}/scripts/status.sh
    if command -v zsh >/dev/null 2>&1; then
        ok "zsh installed"
    else
        family="$({{dotfiles}}/scripts/distro-family.sh 2>/dev/null)" || family=""
        case "$family" in
            debian) warn "zsh missing, run 'sudo apt install zsh' then 'just shell'" ;;
            arch) warn "zsh missing, run 'sudo pacman -S zsh' then 'just shell'" ;;
            *) warn "zsh missing, install zsh with your package manager then run 'just shell'" ;;
        esac
    fi
    login_shell="$(getent passwd "$USER" | cut -d: -f7)"
    if [ "$(basename "$login_shell")" = "zsh" ]; then
        ok "login shell is zsh"
    else
        warn "login shell is $login_shell, run 'chsh -s \"\$(command -v zsh)\"'"
    fi
    check_link "{{home}}/.zshrc" "{{dotfiles}}/.zshrc" shell
    check_link "{{home}}/.config/starship.toml" "{{dotfiles}}/starship.toml" shell
    check_link "{{home}}/.config/mise/config.toml" "{{dotfiles}}/mise/config.toml" shell
    if command -v mise >/dev/null 2>&1; then
        ok "mise on PATH"
    else
        warn "mise not on PATH, install mise then run 'just shell'"
    fi
    for tool in {{shell_tools}}; do
        if mise which "$tool" >/dev/null 2>&1; then
            ok "$tool installed via mise"
        else
            warn "$tool missing, run 'just shell'"
        fi
    done
    config_directory="${XDG_CONFIG_HOME:-$HOME/.config}/dotfiles"
    recorded_role="$(cat "$config_directory/role" 2>/dev/null || true)"
    if [ "$recorded_role" = "dev" ] || [ "$recorded_role" = "server" ]; then
        ok "machine role recorded: $recorded_role"
    else
        warn "no machine role recorded, run 'just dev' or 'just server'"
    fi
    if [ -x /etc/update-motd.d/99-custom ]; then
        warn "old login message still enabled, run 'sudo chmod -x /etc/update-motd.d/99-custom'"
    fi
    if [ -x "$config_directory/update-hook" ]; then
        info "update hands off to $(readlink -f "$config_directory/update-hook")"
    fi

# Run the script tests: the Claude status line, the Claude hooks and the shared scripts
test:
    #!/usr/bin/env bash
    set -euo pipefail
    failed=0
    for test_file in {{dotfiles}}/claude/*.test.sh {{dotfiles}}/claude/hooks/*.test.sh {{dotfiles}}/scripts/*.test.sh; do
        "$test_file" || failed=1
    done
    exit "$failed"

# Check the full dev machine setup
doctor-dev: doctor-server
    #!/usr/bin/env bash
    source {{dotfiles}}/scripts/status.sh
    if [ -n "${GITHUB_TOKEN:-}" ]; then
        warn "GITHUB_TOKEN still exported, unset it and reload .zshrc"
    else
        ok "no GITHUB_TOKEN"
    fi
    if gh auth status >/dev/null 2>&1; then
        ok "gh authenticated"
    else
        warn "gh not authenticated, run 'just gh-auth'"
    fi
    if [ "$(git config --global --get-all credential.https://github.com.helper | tail -n 1)" = '!gh auth git-credential' ] && [ "$(gh config get git_protocol)" = "https" ]; then
        ok "git and gh use HTTPS through gh"
    else
        warn "git credential helper or gh protocol not set, run 'just gh-auth'"
    fi
    if [ "$(git ls-remote --get-url git@github.com:Sonny93/dotfiles)" = "https://github.com/Sonny93/dotfiles" ]; then
        ok "GitHub SSH remotes rewritten to HTTPS"
    else
        warn "GitHub SSH remotes not rewritten to HTTPS, run 'just git'"
    fi
    if grep -q "path = {{dotfiles}}/.gitconfig" {{home}}/.gitconfig 2>/dev/null; then
        ok "~/.gitconfig includes the repo config"
    else
        warn "~/.gitconfig does not include the repo config, run 'just git'"
    fi
    if [ -f {{home}}/.gitconfig.local ]; then
        ok "~/.gitconfig.local present"
    else
        info "no ~/.gitconfig.local, git identity is set per repo"
    fi
    if [ "$(git -C {{dotfiles}} config core.hooksPath)" = "{{dotfiles}}/githooks" ]; then
        ok "git hooks wired"
    else
        warn "git hooks not wired, run 'just git'"
    fi
    for tool in {{hook_tools}}; do
        if mise which "$tool" >/dev/null 2>&1; then
            ok "$tool installed via mise"
        else
            warn "$tool missing, run 'just mise'"
        fi
    done
    for tool in {{code_tools}}; do
        if mise which "$tool" >/dev/null 2>&1; then
            ok "$tool installed via mise"
        else
            warn "$tool missing, run 'just mise'"
        fi
    done
    family="$({{dotfiles}}/scripts/distro-family.sh 2>/dev/null)" || family=""
    missing_build_packages=0
    case "$family" in
        debian)
            for package in {{debian_build_packages}}; do
                [ "$(dpkg-query -W -f='${Status}' "$package" 2>/dev/null)" = "install ok installed" ] || missing_build_packages=1
            done
            ;;
        arch)
            for package in {{arch_build_packages}}; do
                pacman -Q "$package" >/dev/null 2>&1 || missing_build_packages=1
            done
            ;;
    esac
    if [ -z "$family" ]; then
        warn "unsupported distribution (only Debian and Arch families), build packages not checked"
    elif [ "$missing_build_packages" = 0 ]; then
        ok "build packages installed"
    else
        warn "build packages missing, run 'just build-deps'"
    fi
    if [ -n "${NTFY_TOPIC:-}" ]; then
        ok "NTFY_TOPIC set, Claude Code notifications go to ntfy"
    else
        info "NTFY_TOPIC unset, no ntfy notification (add 'export NTFY_TOPIC=<topic>' to ~/.zshenv)"
    fi
    eval "$(mise env -s bash)"
    claude_home="{{home}}/.claude"
    repo_config="{{dotfiles}}/claude"
    for markdown in "$repo_config"/*.md; do
        check_link "$claude_home/$(basename "$markdown")" "$markdown" claude
    done
    for agent in "$repo_config"/agents/*.md; do
        check_link "$claude_home/agents/$(basename "$agent")" "$agent" claude
    done
    for skill in "$repo_config"/skills/*/; do
        skill="${skill%/}"
        check_link "$claude_home/skills/$(basename "$skill")" "$skill" claude
    done
    check_link "{{home}}/.config/rtk/config.toml" "{{dotfiles}}/rtk/config.toml" claude
    for link in "$claude_home"/agents/* "$claude_home"/skills/*; do
        [ -L "$link" ] && [ ! -e "$link" ] || continue
        case "$(readlink "$link")" in
            "$repo_config"/*) warn "$link is a dangling link into the repo, run 'just claude'" ;;
        esac
    done
    if [ ! -f "$claude_home/settings.json" ]; then
        warn "$claude_home/settings.json missing, run 'just claude'"
    elif ! command -v jq >/dev/null 2>&1; then
        warn "jq missing, run 'just mise'"
    elif [ "$(jq -S --slurpfile base "$repo_config/settings.json" '. * $base[0]' "$claude_home/settings.json")" = "$(jq -S . "$claude_home/settings.json")" ]; then
        ok "Claude Code settings contain the base settings"
    else
        warn "Claude Code settings differ from the base settings, run 'just claude'"
    fi
    if command -v jq >/dev/null 2>&1; then
        if jq -e --slurpfile base "$repo_config/claude.json" '. * $base[0] == .' "{{home}}/.claude.json" >/dev/null 2>&1; then
            ok "Claude Code global config contains the base keys"
        else
            warn "Claude Code global config differs from the base keys, run 'just claude'"
        fi
    fi
    missing_tools="$(mise ls --global --missing)"
    if [ -z "$missing_tools" ]; then
        ok "every mise tool installed"
    else
        warn "mise tools missing, run 'just mise':"
        echo "$missing_tools"
    fi
    {{dotfiles}}/scripts/own-tools.sh --check
    {{dotfiles}}/scripts/worktree-report.sh

# Delete merged remote branches, picked from a list
clean-branches:
    #!/usr/bin/env bash
    set -euo pipefail
    {{dotfiles}}/scripts/clean-branches.sh

# Remove a leftover Oh My Zsh / Powerlevel10k install
uninstall-omz:
    #!/usr/bin/env bash
    echo "Will remove:"
    echo "  {{home}}/.oh-my-zsh          (full OMZ install, incl. P10k theme + dead starship-plugin stub)"
    echo "  {{home}}/.p10k.zsh"
    echo "  {{home}}/.cache/p10k-*       (instant-prompt cache + dumps)"
    read -p "Confirm? [y/N] " confirm
    if [ "$confirm" = "y" ]; then
        rm -rf {{home}}/.oh-my-zsh
        rm -f {{home}}/.p10k.zsh
        rm -rf {{home}}/.cache/p10k-*
        echo "Removed."
    else
        echo "Aborted."
    fi
