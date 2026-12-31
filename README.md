# dotfiles

Français : [docs/fr/README.md](docs/fr/README.md)

zsh, git, mise and Starship, split by machine: dev machine and server.

| Machine | Contents | Check with |
|---|---|---|
| **Dev machine** (Debian or Arch based, for example CachyOS) | Shell + every mise tool + git + `gh` + Claude Code config. A desktop machine gets Bitwarden (SSH agent), Ghostty and the desktop apps from a separate private repo | `just doctor-dev` |
| **Server / VPS** (Debian) | Shell only. No private key, no GitHub account, nothing to steal | `just doctor-server` |

## Why

- **Purpose**: one command keeps the user's dev machines and servers set up and up to date.
- **Users**: one person, a few personal machines and servers.
- **Stakes**: it runs root package upgrades. A broken update can leave a machine unbootable; the btrfs snapshots on the CachyOS PCs are the safety net.
- **Non-goals**: no multi-user support, no unattended root updates, no `NOPASSWD` sudo.
- **Hard constraints**: dotfiles never depends on the machines repo (the dependency goes one way, from machines to dotfiles); Arch and Debian are both supported.

## Contents

- [Why](#why)
- [Where things live](#where-things-live)
- [Once only: the SSH key](#once-only-the-ssh-key)
- [Dev machine](#dev-machine)
  - [Managing servers from the dev machine](#managing-servers-from-the-dev-machine)
- [Server / VPS](#server--vps)
- [Add a connection](#add-a-connection)
- [Commands](#commands)
- [The update command](#the-update-command)
- [Own tools](#own-tools)
- [Shell](#shell)
- [Claude Code](#claude-code)
- [Security](#security)
- [MOTD](#motd)

## Where things live

| What | Where | In the repo |
|---|---|---|
| Private SSH key | Bitwarden, served by its SSH agent on your local machines (the ones running Bitwarden) | Never |
| SSH connections | `~/.ssh/config` on your local machines, copy in a Bitwarden note | Never |
| Git identity | Each repo (`.git/config`), or `~/.gitconfig.local` as an option | Never |
| GitHub access | `gh` token on each dev machine (local machines included) | Never |
| Claude Code config (CLAUDE.md, RTK.md, agents, skills, base settings) | `claude/` | Yes |
| Claude Code credentials, MCP tokens, history | `~/.claude/` and `~/.claude.json` on each dev machine | Never |
| Machine role (`dev` or `server`), written by `just dev` / `just server` and read by `update` | `~/.config/dotfiles/role` | Never |
| Run log of `update` (quiet mode) and its report, the 14 newest of each are kept | `~/.local/state/dotfiles/update/<timestamp>.log` and `<timestamp>.report` | Never |
| Log of the root pacman upgrade started by `update` (root-owned) | `/var/log/dotfiles/pacman-<timestamp>.log` | Never |
| ntfy topic of the Claude Code notifications (`NTFY_TOPIC`) | `~/.zshenv` on each dev machine | Never |
| Own tools to install besides devslot (`tunneler` on machines with a screen), one name per line, `#` comments allowed | `~/.config/dotfiles/own-tools` | Never |
| Commit last installed for each own tool, written by `just own-tools` | `~/.local/state/dotfiles/own-tools/<tool>.commit` | Never |
| Optional `update` hand-off: an executable that a private repo can install, it replaces the role recipe and must run it itself | `~/.config/dotfiles/update-hook` | Never |

The repo is public: it is cloned over HTTPS, with no key or account.

## Once only: the SSH key

1. In Bitwarden, create an **SSH key** item (Ed25519). The private key never leaves the vault.
2. Create a secure note named **ssh config** with the list of connections, in `~/.ssh/config` format:

   ```
   Host mon-serveur
       HostName 203.0.113.10

   Host *
       User sonny
       ServerAliveInterval 5
       ServerAliveCountMax 10
   ```

   No `IdentityFile`: `ssh` asks the Bitwarden agent for the key.

## Dev machine

### Install

1. Base packages. On Debian:

   ```sh
   sudo apt install git curl zsh
   ```

   On Arch (CachyOS for example):

   ```sh
   sudo pacman -S --needed git curl zsh
   ```

2. Clone the repo (the `~/dotfiles` path is hard-coded) and install [mise](https://mise.jdx.dev):

   ```sh
   git clone https://github.com/Sonny93/dotfiles ~/dotfiles
   curl https://mise.run | sh
   export PATH="$HOME/.local/bin:$PATH"
   ```

3. Shell:

   ```sh
   cd ~/dotfiles
   mise exec just -- just shell
   chsh -s "$(command -v zsh)"
   exec zsh
   ```

4. Everything else:

   ```sh
   just dev
   ```

   `just dev` runs `system`, `build-deps` (C toolchain), `shell`, `mise` (all the tools), `git` (config + gitleaks and shellcheck hook), `gh-auth`, `claude` (Claude Code config), `own-tools` (devslot from its clone), then `doctor-dev`, which must print only `OK` / `INFO` lines.

   No default git identity: set it in each repo (`git config user.name` / `user.email`). For a default identity on the machine, put it in `~/.gitconfig.local` (`[user]` section).

### Managing servers from the dev machine

To chain local machine → remote dev machine → server (for example Claude Code on the dev machine working on a VPS), the remote dev machine borrows the client's Bitwarden agent instead of having its own key:

1. In the **ssh config** note and in `~/.ssh/config` on your local machines, enable agent forwarding on the dev machine's `Host`, and on that one only:

   ```
   Host ma-machine-de-dev
       HostName 203.0.113.20
       ForwardAgent yes
   ```

2. On the dev machine, create `~/.ssh/config` with the servers to manage (the same note, without the dev machine itself).

Each connection started from the dev machine asks for approval in Bitwarden, on the client. It only works while an SSH session from the client is open.

### Update

```sh
cd ~/dotfiles && git pull && just dev
exec zsh
```

## Server / VPS

### Install

1. **Give the public key to the server.** It is the lock, not the key: it can be read safely.
   - New VPS: paste the public key (copied from Bitwarden) into the host's form.
   - Existing server, from a local machine, with a password connection:

     ```sh
     ssh-add -L | ssh user@host "umask 077; mkdir -p ~/.ssh && cat >> ~/.ssh/authorized_keys"
     ```

2. Add the connection (see [Add a connection](#add-a-connection)).
3. On the server:

   ```sh
   sudo apt install git curl zsh
   git clone https://github.com/Sonny93/dotfiles ~/dotfiles
   curl https://mise.run | sh
   export PATH="$HOME/.local/bin:$PATH"
   cd ~/dotfiles
   mise exec just -- just shell
   chsh -s "$(command -v zsh)"
   exec zsh
   ```

4. Everything else:

   ```sh
   just server
   ```

   `just server` runs `system`, `shell` and `doctor-server`. `just shell` only installs the tools the shell needs (starship, fzf, just, fastfetch), not the whole mise config.

Never do on a server: put the private key on it, sign in to GitHub from it, or enable `ForwardAgent` to it (root on the server could use your key while you are connected). Agent forwarding is reserved for your own dev machines.

### Update a server

```sh
cd ~/dotfiles && git pull && just server
exec zsh
```

## Add a connection

1. Give the public key to the server (see [Server / VPS](#server--vps)).
2. Add the `Host` to the Bitwarden **ssh config** note, then to `~/.ssh/config` on your local machines (and on the dev machine if it must reach this server).

## Commands

`just` or `just help` lists the commands.

| Command | Purpose | Dev | Server |
|---|---|---|---|
| `just dev` | Install / update a dev machine, and record the role `dev` in `~/.config/dotfiles/role`: `system`, `build-deps`, `shell`, `mise`, `git`, `gh-auth`, `claude`, `own-tools`, `doctor-dev` | ✓ | |
| `just server` | Install / update a server, and record the role `server` in `~/.config/dotfiles/role`: `system`, `shell`, `doctor-server` | | ✓ |
| `just system` | Update the system packages (apt or pacman) | ✓ | ✓ |
| `just build-deps` | Install the system C toolchain, for the Rust linker and native Node modules (Debian: `build-essential`; Arch: `base-devel`) | ✓ | |
| `just shell` | zsh, Starship, the shell's mise tools and an empty `~/.hushlogin` | ✓ | ✓ |
| `just mise` | Install / update every tool in `mise/config.toml` | ✓ | |
| `just git` | The repo's git config + gitleaks and shellcheck hook | ✓ | |
| `just gh-auth` | GitHub sign-in through `gh`, used by git over HTTPS | ✓ | |
| `just claude` | Link the Claude Code config (CLAUDE.md, RTK.md, agents, skills, rtk config) and merge the base settings and global config, uninstall the plugins and marketplaces dropped from them | ✓ | |
| `just own-tools` | Clone devslot (and the tools listed in `~/.config/dotfiles/own-tools`) into `~/dev/<tool>`, pull `main` and run the clone's `scripts/install.sh` when its commit changed; see [Own tools](#own-tools) | ✓ | |
| `just doctor-server` | Check the shell, and report as `WARN` the former MOTD script still enabled | ✓ | ✓ |
| `just doctor-dev` | Check the whole dev machine (also runs `doctor-server`), including delta, which git needs as its pager; reports as `WARN` an own tool that drifted from its clone, a `ds` that does not come from the clone or a second `ds` on the `PATH` (with the removal command); reports an unset `NTFY_TOPIC` as `INFO`; reports as `WARN`, with the command to run by hand and never removing anything, the worktrees of `~/dev` and `~/dotfiles` that linger (already delivered, base not pushed, unshipped work, all without a live Claude session) and the remote branches already merged into the default branch (local refs only, no `git fetch`) | ✓ | |
| `just clean-branches` | Delete the merged remote branches picked from a numbered list, after a `git fetch` and a confirmation; a branch that moved meanwhile is kept, local branches are never touched, and each deletion prints the command that restores it | ✓ | |
| `just test` | Run the Claude status line tests (`claude/*.test.sh`), the Claude hook tests (`claude/hooks/*.test.sh`) and the shared script tests (`scripts/*.test.sh`) | ✓ | |
| `just uninstall-omz` | Remove an old Oh My Zsh / Powerlevel10k install | | |

## The update command

`update` (`scripts/update.sh [--verbose]`) is quiet by default: one banner per phase, one `✓` / `✗` line per step, the list of pulled commits, a compact list of package upgrades with their versions, conflicts and errors with their reason, and a final summary. Everything else goes to a run log; its path is shown whenever a step fails or the summary is not clean. `update --verbose` prints the full output of every step instead and writes no log. Any other argument is rejected.

Before the first step of the apply phase, the run prints the plan once, for example `Étapes (5) : record-role dev · system · build-deps · gh-auth · doctor-dev`, and every step line then carries a `[n/N]` prefix (`✓ [3/5] build-deps`). A step skipped on purpose (`gh-auth` without login, root steps without a sudo ticket) prints `– [4/5] gh-auth (ignoré)` so the counter always ends at N. The update hook prints its own plan (the hook step itself is not counted). The plan labels come from `scripts/dev-update.sh --list [dev|server]`, which prints the step labels one per line without running anything.

Phases:

1. **Pull**: fast-forward only. It skips the pull with a warning when the repo is not on `main`, has uncommitted tracked changes, has no upstream or has diverged, and continues without pulling when offline. The incoming commits are always listed, even in quiet mode: that list is the only review of code that will run as root. When commits were merged, `update` restarts itself so the new version runs.
2. **Apply**: runs `~/.config/dotfiles/update-hook` when an executable one exists (it replaces the role recipe and must run it itself), otherwise `scripts/dev-update.sh` for the recorded role (`just dev` or `just server`, one step per recipe). Without a recorded role or hook, run `just dev` or `just server` once.

Files, in `${XDG_STATE_HOME:-~/.local/state}/dotfiles/update` (mode 700):

- `<timestamp>.log`: output of every step (quiet mode only, exported as `UPDATE_LOG`).
- `<timestamp>.progress`: the step counter of the run (exported as `UPDATE_PROGRESS_FILE`, quiet mode only). `print_step_plan <labels...>` in `scripts/status.sh` resets it and exports `UPDATE_STEP_TOTAL`; `run_quiet_step`, `run_quiet_root_step` and `run_visible_step` advance it and show the prefix, `report_skipped_step <label>` advances it for a skipped step, and `run_container_step` (a step that only wraps others, like the update hook) and `run_uncounted_root_step` (a step nested in another one) leave it alone. Without `UPDATE_PROGRESS_FILE` the output is unchanged.
- `<timestamp>.report`: one `WARN <text>`, `ERROR <text>` or `REBOOT <text>` line per finding (exported as `UPDATE_REPORT`, always written; an empty report after exit 0 means a clean run). A caller can preset `UPDATE_REPORT` to read it afterwards: `update` then uses that path, truncated at the start.
- The 14 newest logs, reports and counters are kept.

`update` exits non-zero when a step failed or the report holds an `ERROR`.

Safety:

- A sudo keep-alive refreshes the credentials every 60 seconds during the run, and `sudo -k` runs on exit. While the file named by `UPDATE_SUDO_PAUSE_FILE` (exported, unique per run, under `$XDG_RUNTIME_DIR`) exists, the keep-alive stops refreshing: a caller such as the update hook creates it before AUR builds (`paru`) and removes it afterwards, so build scripts never get a renewed ticket. `update` also removes it on exit.
- Ctrl+C, SIGTERM or a closed terminal kills the process group of the running quiet step; the step is reported `✗` and `update` stops with a non-zero status.
- Quiet steps run with stdin closed, `GIT_TERMINAL_PROMPT=0`, `LC_ALL=C`, in a new session without a controlling terminal (`setsid`) and under `timeout` (600 seconds by default, 1800 for `mise` and `own-tools`; `UPDATE_STEP_TIMEOUT` overrides both, and a timeout kills the whole process group). Without a terminal, sudo cannot use the terminal-bound ticket kept alive by the keep-alive (`timestamp_type`, see `man sudoers`: with no terminal the record is keyed by parent process id, so a third-party install script calling `sudo -n` fails). A live `… <step>` line is shown on a terminal and replaced by the result line.
- Steps that call sudo (`build-deps`, the orphan removal) keep the terminal. When no sudo ticket is cached, `dev-update.sh` asks once (`sudo -v`, 120 seconds) before the first one and skips the root steps with a `WARN` naming the recipe if that fails.
- Steps that may ask something run attached to the terminal: `system` (the upgrade confirmation) and the update hook. `gh-auth` is skipped with a `WARN` when `gh` is not logged in (run `just gh-auth`).
- Network calls outside steps have their own timeouts: `git fetch` 30 seconds (and aborts below 1000 bytes/s for 20 seconds), `checkupdates` and `paru -Pw` 60 seconds, `gh auth status` 30 seconds.
- The doctor (`just doctor-<role>`) runs once at the end of the non-hook path; `dev-update.sh` skips `doctor-*` recipes.
- `scripts/dev-update.sh [dev|server]` reads the steps from the `dev` (or `server`) recipe dependencies in the Justfile (`just --dump`), so the list is declared once.

### Arch system upgrade (quiet mode)

On Arch, `just system` under a quiet `update` does this (`scripts/arch-upgrade.sh`):

1. Previews without root: `checkupdates` refreshes a temporary sync database, then the exact transaction is listed with the installed versions as an aligned `name  old -> new` table and a count (a new dependency shows as `(new) -> version`). Nothing to upgrade prints one line and skips every root step.
2. Shows the unread Arch news (`paru -Pw`) when paru is installed.
3. Asks one question, `Appliquer ? [O/n]` (default yes). Answering no, or having no terminal, skips the upgrade with a `WARN`.
4. Refuses with an `ERROR` when `/var/lib/pacman/db.lck` exists.
5. Runs `pacman -Syu --noconfirm` as a transient systemd unit (`dotfiles-pacman-<timestamp>`) under `systemd-inhibit` (shutdown, sleep and lid switch blocked), with `Nice=10` and best-effort I/O priority 7. The root logs `/var/log/dotfiles/pacman-*.log` are pruned to the 14 newest. The unit survives Ctrl+C, a closed terminal and a logout: the terminal only follows the root-owned log `/var/log/dotfiles/pacman-<timestamp>.log`, and Ctrl+C there stops the following, never the upgrade (the message gives the log to follow).
6. Prints `✓` or `✗`. On failure it shows the conflict and error lines and the root log path. `warning:` lines (notably `.pacnew` and `.pacsave`) become `WARN` lines, and a `REBOOT` line is added when the CachyOS hook says `Reboot is recommended` or the running kernel's modules are gone.
7. Lists the orphan packages on one line, asks once (`Supprimer les orphelins ? [O/n]`) and removes them, output in the run log.

Verbose mode and Debian keep the previous behavior (`apt` or `pacman` with their own prompts, in the foreground). Parity with the apt/pacman rule: every apt call still has its pacman twin; the preview, the uninterruptible unit and the root log exist on Arch only, so a Debian server upgrade is not protected against a closed terminal.

## Own tools

devslot (`ds`) and tunneler are the user's own tools, and the user wants their latest version, so they are installed from a clone of their public repository instead of a release. One mechanism for every dev machine, `scripts/own-tools.sh` (run by `just own-tools`, a step of `just dev` and therefore of `update`): it knows how to clone, pull and run an installer, while the build recipe stays in the tool's repository, in `scripts/install.sh`.

- **Which tools**: devslot on every dev machine. Any other tool only when its name is a line of `~/.config/dotfiles/own-tools` (tunneler on machines with a screen, never on a server or on the remote dev machine). A clone alone is not enough: a machine can have a clone to develop a tool without installing it. A server never runs the recipe.
- **Clones**: `~/dev/<tool>`, cloned over anonymous HTTPS from `github.com/Sonny93/<tool>` when missing, always on `main` (no tag, same rule on every machine). The clone also serves for development: a clone that is not on `main`, has tracked uncommitted changes, has no upstream or has diverged is never touched. The tool is skipped with a `WARN` and the installed binary stays. Offline, the local `HEAD` is used. The pull is fast-forward only.
- **Build**: only when the clone's `HEAD` differs from the commit recorded in `~/.local/state/dotfiles/own-tools/<tool>.commit`, or when the binary is missing. A failed build never replaces a working binary (`ds` guards the hooks of every Claude Code session): the failure is a `WARN`, the recorded commit does not change and the next run retries. A tool whose clone has no `scripts/install.sh` yet (tunneler today) gets a `WARN` and nothing is installed.
- **Never uninstalls**: the recipe removes nothing by itself. To migrate a machine that has a release `ds`, `just doctor-dev` reports every other `ds` on the `PATH` with the command to run (`sudo apt remove devslot`, `sudo pacman -R devslot` or `rm ~/.local/bin/ds`). It also reports a drift between the clone, the recorded commit, the cargo install source (`~/.cargo/.crates2.json`) and the devslot plugin marketplace (`claude plugin marketplace list`).
- `scripts/own-tools.sh --check` prints those checks alone, changing nothing.

## Shell

zsh + [zinit](https://github.com/zdharma-continuum/zinit) (autosuggestions, syntax-highlighting) + [Starship](https://starship.rs) (prompt) + fzf (`Ctrl+R` / `Ctrl+T` / `Alt+C`) + fastfetch (alias `ff`). The `update` command is described in [The update command](#the-update-command). Keyboard shortcuts (Ctrl+arrows, Home/End, Delete…) come from Oh My Zsh's `key-bindings.zsh` file, loaded on its own through zinit. Every tool comes from mise, with a single config for all machines.

Each machine gets a colored badge (emoji) computed from its hostname, shown in the tab title: no configuration. If two machines collide, rename one of them or add `export MACHINE_BADGE=🟢` to `~/.zshenv` on that machine. The prompt starts with the hostname in capitals on a color computed the same way (red is kept for hostnames starting with `prod`). To choose the name or the color, add `export MACHINE_LABEL_ORANGE=NAME` to the same file (`MAGENTA`, `GREEN`, `YELLOW`, `CYAN`, `BLUE`, `ORANGE`, `PINK`, `WHITE` or `RED`).

On dev machines, `git diff`, `git show` and `git log -p` go through delta (`.gitconfig`; `n` / `N` jump to the next / previous file). mise installs `delta`, `bat` and `ripgrep` there, not on servers.

## Claude Code

`claude/` holds the Claude Code user config, applied by `just claude` (run by `just dev`):

- **Linked**: the top-level `.md` files of `claude/` (`CLAUDE.md`, `RTK.md`), each file of `claude/agents/` and each folder of `claude/skills/` are linked one by one into `~/.claude/` (`~/.claude/CLAUDE.md`, `~/.claude/RTK.md`, `~/.claude/agents/<name>.md`, `~/.claude/skills/<name>`). The rest of `~/.claude/skills/` (`synced/`, skills installed by `npx skills`, plugins) is left untouched.
- **Merged**: `claude/settings.json` is a base merged (jq) into `~/.claude/settings.json`, never linked: Claude Code rewrites that file itself. The repo's keys win, the machine's own keys (`theme`, `modelSettings`…) stay. The base sets the default model (`opusplan`), the auto-compact window and the git push permissions, and disables the skills synced from claude.ai. Its `permissions.allow` and `permissions.deny` arrays replace the machine's lists on each `just claude`. Its empty `SessionStart` and `UserPromptSubmit` hook arrays replace the machine's entries on each `just claude`.
- **Global config**: `claude/claude.json` is merged the same way into `~/.claude.json`, where Claude Code keeps the settings it ignores in `settings.json`. It only turns off copy on select (`copyOnSelect`).
- **Plugins and marketplaces**: those declared in `claude/settings.json` (`enabledPlugins`, `extraKnownMarketplaces`) are recorded in `~/.claude/dotfiles-managed.json`. When one is removed from the repo, `just claude` (through `claude/prune-plugins.sh`) runs `claude plugin uninstall` or `claude plugin marketplace remove` and drops its key from `~/.claude/settings.json`. Plugins installed by hand, never declared in the repo, are never touched. If a removal fails (or `claude` is not on the `PATH`), the record is kept and the next `just claude` retries.
- **Ticket workflow**: `/cadrage` frames a subject and moves its ticket to `Ready`, a separate session implements it (`notion-ticket`), `/livraison` delivers it: commit, branch push, VS Code review link, then, once reviewed, `ds worktree land` (which pushes the base) and the removal of the worktree and its branches. The skill is not named `ship` because Claude Code reserves that name. `/pilote` writes the index ticket of a lot and, once every ticket is `Ready`, runs it unattended: one background session per ticket, in a worktree started from a `lot/<slug>` branch (`ds worktree add --from`) and delivered on it, merged into `main` only on the user's go-ahead.
- **Trackers**: `/tracker` finds a project's private Notion tracker (`Projets > <Project> > To Do`), creates one, or audits it against the shared schema and Kanban view.
- **VS Code review link**: on a dev machine reached over SSH, add `export VSCODE_SSH_ALIAS=<alias>` to `~/.zshenv`, with the `Host` alias your workstation uses for that machine. The alias stays out of the repo. Without it, `/livraison` gives the worktree path.
- **Push permissions**: the base settings allow `git push --force-with-lease` and deny `--force`, `-f`, `+refspec`, `--mirror`, deleting `main`, and a forced push that names `main` or no branch (`HEAD`, `--all`); a plain push of `main` is not denied. The rules match the command text, so forms such as `git -C <path> push` or `git -c <key>=<value> push` escape them. Check them with `/permissions` after `just claude`.
- **Notifications**: `claude/hooks/notify-ntfy.sh`, referenced by the base settings (`Stop`, `StopFailure` and `Notification` hooks), pushes a notification through [ntfy.sh](https://ntfy.sh) when a turn ends (not while background tasks or scheduled wakeups are pending), when it fails, and when Claude waits for an answer. It sends the machine name, the folder name and a fixed sentence, nothing Claude wrote. `preferredNotifChannel` is `notifications_disabled`, so the built-in idle notification never doubles it. To enable it on a dev machine: generate a topic nobody can guess (`openssl rand -hex 16`), subscribe to it in the ntfy app, add `export NTFY_TOPIC=<topic>` to `~/.zshenv`, then open a new shell and restart Claude Code, background sessions included. Anyone who knows the topic can read and send these notifications, so it stays out of the repo. Without `NTFY_TOPIC`, nothing is sent.
- **rtk**: `rtk` (installed by `just mise`) compresses command output before it reaches Claude. The base settings declare its `PreToolUse` hook (`rtk hook claude`) and `CLAUDE.md` imports `RTK.md`: no `rtk init` to run. Do not rerun `rtk init -g` (it would modify `settings.json` and write through the `RTK.md` link); if a new rtk version changes `RTK.md`, regenerate it elsewhere and copy it to `claude/RTK.md`. `rtk/config.toml` is linked to `~/.config/rtk/config.toml` and holds only overrides of rtk's defaults: it excludes `pnpm run lint`, `pnpm lint` and `npm run lint` from the rewrite, because rtk would turn them into `rtk lint`, an ESLint-only run that fails on projects linted with oxlint.
- `claude/statusline.sh` is referenced directly by the base settings: nothing to install. It colors the 5h and 7d usages by pace (usage against the elapsed share of the window, with `+N` points when ahead of it and `-N` when behind it, beyond the tolerance on 5h, always on 7d) and shows the freshest quota values known across sessions instead of each session's own stale ones. A session whose own values just changed is trusted even when they are lower, so a mid-window quota reset shows up. It logs each change of the quota values to `~/.local/state/claude/quota-usage.tsv` (`$XDG_STATE_HOME/claude/` when set), to calibrate the thresholds. In a registered devslot checkout it adds a third line: `● :<port> <tunneler.url>` while the dev server answers on `127.0.0.1` (the link is the `tunneler.url` of `ds info --json`, shown as plain text so the terminal makes it clickable), or `○ arrêté (ds up)` when it does not. Nothing is shown outside a devslot project; the segment is cached for 12 s per directory.
- **Doc and code skill guard**: `claude/hooks/require-skill.sh`, referenced by the base settings (`PreToolUse` hook on `Edit|Write`), refuses any change to a `CLAUDE.md`, `CLAUDE.local.md`, `AGENTS.md` or `.claude/rules/*.md` until the `claude-md` skill has been loaded, to a `README.md`, `docs/**/*.md`, `CONTRIBUTING.md`, `DEPLOY.md`, `PUBLISHING.md` or `SECURITY.md` until the `project-docs` skill has been, and to TypeScript files until `typescript-conventions` has been (plus `react-conventions` for `.tsx`, `adonis-conventions` for `.ts` inside an AdonisJS project, found by its `adonisrc.ts`). Declaration files, `dist/`, `build/`, `.adonisjs/` and `node_modules/` are skipped, and so are `CHANGELOG.md` and `docs/adr/`. A skill counts as loaded when it was invoked in the editing agent's session or preloaded by that agent's definition (`skills:` in `agents/<name>.md`).
- **Browser guard**: `claude/hooks/require-browser-check.sh`, referenced by the base settings (`PreToolUse` hook on `mcp__claude-in-chrome__.*`), refuses Claude in Chrome calls from the main session and lets subagents through, so browser work goes through the `browser-check` agent. There is no bypass, and unreadable hook input blocks the call. Its test runs with `just test`.

Before replacing anything, `just claude` moves what exists to `~/.claude/backups/dotfiles-<date>/` (same relative path) and prints each backup. Nothing is deleted, except links to the repo that became orphaned (skill or agent removed from the repo).

- **Removing a setting**: the merge only adds and overwrites. A key removed from `claude/settings.json` (other than plugins and marketplaces) is removed by hand from `~/.claude/settings.json`.
- **Adding a skill or an agent**: create it in `claude/skills/<name>/SKILL.md` or `claude/agents/<name>.md`, then `just claude`.
- **Outside the repo**: skills installed by `npx skills` or by plugins stay outside the repo.
- Only machine-independent, non-sensitive settings go in `claude/settings.json`.

`c` opens agent view (`claude agents`, background sessions, which keep running when the SSH connection drops) from `~/dev`, so typing `@` in a prompt lists the projects to dispatch the session to; the shell's current folder does not change. Its arguments go to `claude agents` (for example `c --cwd ~/dev/app`). `Enter` on a row opens the session and `←` goes back to the list, so there is no separate `attach` shortcut. The base settings keep transcripts for 10 years (`cleanupPeriodDays: 3650`, since `0` is refused): a session deleted from the list stays readable and resumable with `claude --resume`.

## Security

The repo is public and **never** contains a secret, an identity or server info:

- **SSH key**: only in Bitwarden, on your local machines. Locked vault = no connection possible. A lost machine = sign out of Bitwarden on it.
- **Connections**: in Bitwarden and in `~/.ssh/config` on your local machines, never in the repo.
- **Git identity**: set in each repo. `.gitconfig` also includes `~/.gitconfig.local`, optional and specific to each machine, for a default identity.
- **GitHub**: `gh` token on dev machines only (local machines included). It goes into the system keyring if there is one, otherwise in plain text in `~/.config/gh/hosts.yml`. No SSH key for GitHub: `.gitconfig` rewrites `git@github.com:` remotes to HTTPS, so repos cloned over SSH also go through `gh`, without changing their remote.
- **gitleaks** runs as a pre-commit hook (`githooks/pre-commit`, enabled by `just git`) and blocks any secret trying to get in. The same hook lints staged shell scripts with shellcheck.

## MOTD

`scripts/motd.sh` prints the same message on every machine when you open a session: a full-width band with the machine's name on its color (see [Shell](#shell)), the distribution, kernel and uptime, the RAM and root disk usage (green, orange from 75 %, red from 90 %), the running Docker containers and your previous login. The text is in French.

It shows at every SSH connection and, on a machine with a screen, in every new terminal window, tab or split: not in sub-shells, `exec zsh`, tmux panes, `ssh host command`, `scp`, Claude Code shells or the VS Code terminal. A source that is missing or does not answer within a second hides its own line.

Alerts appear at the bottom, only when there is something to report: failed systemd units (system and user), unhealthy containers, reboot needed.

`just shell` creates `~/.hushlogin`, so that sshd does not print its own "Last login" line. A machine that still has the former hand-installed script turns it off with (`just doctor-server` reports it):

```bash
sudo chmod -x /etc/update-motd.d/99-custom
```
