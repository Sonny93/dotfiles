# dotfiles

[English](../../README.md)

zsh, git, mise et Starship, répartis par machine : machine de dev et serveur.

| Machine | Contenu | Vérifier avec |
|---|---|---|
| **Machine de dev** (Debian ou base Arch, par exemple CachyOS) | Shell + tous les outils mise + git + `gh` + config Claude Code. Une machine de bureau reçoit Bitwarden (agent SSH), Ghostty et les applications de bureau d'un dépôt privé séparé | `just doctor-dev` |
| **Serveur / VPS** (Debian) | Shell seulement. Pas de clé privée, pas de compte GitHub, rien à voler | `just doctor-server` |

## Pourquoi

- **Objectif** : une commande garde les machines de dev et les serveurs de l'utilisateur installés et à jour.
- **Utilisateurs** : une personne, quelques machines et serveurs personnels.
- **Enjeux** : elle lance des mises à jour de paquets en root. Une mise à jour ratée peut laisser une machine qui ne démarre plus ; les snapshots btrfs des PC CachyOS sont le filet de sécurité.
- **Hors périmètre** : pas de multi-utilisateur, pas de mise à jour root sans surveillance, pas de sudo `NOPASSWD`.
- **Contraintes fermes** : dotfiles ne dépend jamais du dépôt machines (la dépendance va dans un seul sens, de machines vers dotfiles) ; Arch et Debian sont tous deux pris en charge.

## Sommaire

- [Pourquoi](#pourquoi)
- [Où vit quoi](#où-vit-quoi)
- [Une seule fois : la clé SSH](#une-seule-fois--la-clé-ssh)
- [Machine de dev](#machine-de-dev)
  - [Gérer des serveurs depuis la machine de dev](#gérer-des-serveurs-depuis-la-machine-de-dev)
- [Serveur / VPS](#serveur--vps)
- [Ajouter une connexion](#ajouter-une-connexion)
- [Commandes](#commandes)
- [La commande update](#la-commande-update)
- [Outils maison](#outils-maison)
- [Shell](#shell)
- [Claude Code](#claude-code)
- [Sécurité](#sécurité)
- [MOTD](#motd)

## Où vit quoi

| Quoi | Où | Dans le repo |
|---|---|---|
| Clé SSH privée | Bitwarden, servie par son agent SSH sur tes machines locales (celles qui font tourner Bitwarden) | Jamais |
| Connexions SSH | `~/.ssh/config` sur tes machines locales, copie dans une note Bitwarden | Jamais |
| Identité git | Chaque repo (`.git/config`), ou `~/.gitconfig.local` en option | Jamais |
| Accès GitHub | Jeton `gh` sur chaque machine de dev (machines locales comprises) | Jamais |
| Config Claude Code (CLAUDE.md, RTK.md, agents, skills, réglages de base) | `claude/` | Oui |
| Identifiants Claude Code, jetons MCP, historique | `~/.claude/` et `~/.claude.json` sur chaque machine de dev | Jamais |
| Rôle de la machine (`dev` ou `server`), écrit par `just dev` / `just server` et lu par `update` | `~/.config/dotfiles/role` | Jamais |
| Journal d'exécution de `update` (mode silencieux) et son rapport, les 14 plus récents de chaque sont gardés | `~/.local/state/dotfiles/update/<horodatage>.log` et `<horodatage>.report` | Jamais |
| Journal de la mise à jour pacman en root lancée par `update` (propriété de root) | `/var/log/dotfiles/pacman-<horodatage>.log` | Jamais |
| Topic ntfy des notifications Claude Code (`NTFY_TOPIC`) | `~/.zshenv` de chaque machine de dev | Jamais |
| Outils maison à installer en plus de devslot (`tunneler` sur les machines avec écran), un nom par ligne, commentaires `#` permis | `~/.config/dotfiles/own-tools` | Jamais |
| Dernier commit installé de chaque outil maison, écrit par `just own-tools` | `~/.local/state/dotfiles/own-tools/<outil>.commit` | Jamais |
| Délégation optionnelle de `update` : un exécutable qu'un dépôt privé peut installer, il remplace la recette du rôle et doit la lancer lui-même | `~/.config/dotfiles/update-hook` | Jamais |

Le repo est public : on le clone en HTTPS, sans clé ni compte.

## Une seule fois : la clé SSH

1. Dans Bitwarden, créer un élément **Clé SSH** (Ed25519). La clé privée ne quittera jamais le coffre.
2. Créer une note sécurisée **ssh config** avec la liste des connexions, au format `~/.ssh/config` :

   ```
   Host mon-serveur
       HostName 203.0.113.10

   Host *
       User sonny
       ServerAliveInterval 5
       ServerAliveCountMax 10
   ```

   Pas de `IdentityFile` : `ssh` demande la clé à l'agent Bitwarden.

## Machine de dev

### Installer

1. Paquets de base. Sur Debian :

   ```sh
   sudo apt install git curl zsh
   ```

   Sur Arch (CachyOS par exemple) :

   ```sh
   sudo pacman -S --needed git curl zsh
   ```

2. Cloner le repo (le chemin `~/dotfiles` est codé en dur) et installer [mise](https://mise.jdx.dev) :

   ```sh
   git clone https://github.com/Sonny93/dotfiles ~/dotfiles
   curl https://mise.run | sh
   export PATH="$HOME/.local/bin:$PATH"
   ```

3. Shell :

   ```sh
   cd ~/dotfiles
   mise exec just -- just shell
   chsh -s "$(command -v zsh)"
   exec zsh
   ```

4. Tout le reste :

   ```sh
   just dev
   ```

   `just dev` enchaîne `system`, `build-deps` (chaîne de compilation C), `shell`, `mise` (tous les outils), `git` (config + hook gitleaks et shellcheck), `gh-auth`, `claude` (config Claude Code), `own-tools` (devslot depuis son clone), puis `doctor-dev`, qui ne doit afficher que des lignes `OK` / `INFO`.

   Pas d'identité git par défaut : on la définit dans chaque repo (`git config user.name` / `user.email`). Pour une identité par défaut sur la machine, la mettre dans `~/.gitconfig.local` (section `[user]`).

### Gérer des serveurs depuis la machine de dev

Pour enchaîner machine locale → machine de dev distante → serveur (par exemple Claude Code sur la machine de dev qui intervient sur un VPS), la machine de dev distante emprunte l'agent Bitwarden du client au lieu d'avoir sa propre clé :

1. Dans la note **ssh config** et `~/.ssh/config` de tes machines locales, activer le transfert d'agent sur le `Host` de la machine de dev, et seulement lui :

   ```
   Host ma-machine-de-dev
       HostName 203.0.113.20
       ForwardAgent yes
   ```

2. Sur la machine de dev, créer `~/.ssh/config` avec les serveurs à gérer (la même note, sans la machine de dev elle-même).

Chaque connexion lancée depuis la machine de dev demande une validation dans Bitwarden, sur le client. Ça ne marche que tant qu'une session SSH depuis le client est ouverte.

### Mettre à jour

```sh
cd ~/dotfiles && git pull && just dev
exec zsh
```

## Serveur / VPS

### Installer

1. **Donner la clé publique au serveur.** C'est la serrure, pas la clé : elle peut être lue sans risque.
   - VPS neuf : coller la clé publique (copiée depuis Bitwarden) dans le formulaire de l'hébergeur.
   - Serveur existant, depuis une machine locale, avec une connexion par mot de passe :

     ```sh
     ssh-add -L | ssh user@host "umask 077; mkdir -p ~/.ssh && cat >> ~/.ssh/authorized_keys"
     ```

2. Ajouter la connexion (voir [Ajouter une connexion](#ajouter-une-connexion)).
3. Sur le serveur :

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

4. Tout le reste :

   ```sh
   just server
   ```

   `just server` enchaîne `system`, `shell` et `doctor-server`. `just shell` n'installe que les outils dont le shell a besoin (starship, fzf, just, fastfetch), pas toute la config mise.

À ne jamais faire sur un serveur : y mettre la clé privée, s'y connecter à GitHub, ou activer `ForwardAgent` vers lui (root sur le serveur pourrait utiliser ta clé tant que tu es connecté). Le transfert d'agent est réservé aux machines de dev à toi.

### Mettre à jour un serveur

```sh
cd ~/dotfiles && git pull && just server
exec zsh
```

## Ajouter une connexion

1. Donner la clé publique au serveur (voir [Serveur / VPS](#serveur--vps)).
2. Ajouter le `Host` dans la note **ssh config** de Bitwarden, puis dans `~/.ssh/config` de tes machines locales (et de la machine de dev si elle doit joindre ce serveur).

## Commandes

`just` ou `just help` liste les commandes.

| Commande | Rôle | Dev | Serveur |
|---|---|---|---|
| `just dev` | Installer / mettre à jour une machine de dev, et enregistrer le rôle `dev` dans `~/.config/dotfiles/role` : `system`, `build-deps`, `shell`, `mise`, `git`, `gh-auth`, `claude`, `own-tools`, `doctor-dev` | ✓ | |
| `just server` | Installer / mettre à jour un serveur, et enregistrer le rôle `server` dans `~/.config/dotfiles/role` : `system`, `shell`, `doctor-server` | | ✓ |
| `just system` | Mettre à jour les paquets système (apt ou pacman) | ✓ | ✓ |
| `just build-deps` | Installer la chaîne de compilation C du système, pour l'éditeur de liens de Rust et les modules Node natifs (Debian : `build-essential` ; Arch : `base-devel`) | ✓ | |
| `just shell` | zsh, Starship, les outils mise du shell et un `~/.hushlogin` vide | ✓ | ✓ |
| `just mise` | Installer / mettre à jour tous les outils de `mise/config.toml` | ✓ | |
| `just git` | Config git du repo + hook gitleaks et shellcheck | ✓ | |
| `just gh-auth` | Connexion GitHub via `gh`, utilisée par git en HTTPS | ✓ | |
| `just claude` | Lier la config Claude Code (CLAUDE.md, RTK.md, agents, skills, config rtk) et fusionner les réglages et la config globale de base, désinstaller les plugins et marketplaces retirés de ceux-ci | ✓ | |
| `just own-tools` | Cloner devslot (et les outils listés dans `~/.config/dotfiles/own-tools`) dans `~/dev/<outil>`, tirer `main` et lancer le `scripts/install.sh` du clone quand son commit a changé ; voir [Outils maison](#outils-maison) | ✓ | |
| `just doctor-server` | Vérifier le shell, et signaler en `WARN` l'ancien script MOTD encore actif | ✓ | ✓ |
| `just doctor-dev` | Vérifier toute la machine de dev (lance aussi `doctor-server`), y compris delta, dont git a besoin comme pager ; signale en `WARN` un outil maison qui a dérivé de son clone, un `ds` qui ne vient pas du clone ou un second `ds` sur le `PATH` (avec la commande de retrait) ; signale en `INFO` un `NTFY_TOPIC` absent ; signale en `WARN`, avec la commande à lancer à la main et sans rien supprimer, les worktrees de `~/dev` et `~/dotfiles` qui traînent (déjà livrés, base non poussée, travail non livré, tous sans session Claude vivante) et les branches distantes déjà fusionnées dans la branche par défaut (refs locales, sans `git fetch`) | ✓ | |
| `just clean-branches` | Supprimer les branches distantes fusionnées choisies dans une liste numérotée, après un `git fetch` et une confirmation ; une branche qui a bougé entre-temps est gardée, les branches locales ne sont jamais touchées, et chaque suppression affiche la commande qui la restaure | ✓ | |
| `just test` | Lancer les tests de la barre d'état Claude (`claude/*.test.sh`), les tests des hooks Claude (`claude/hooks/*.test.sh`) et les tests des scripts partagés (`scripts/*.test.sh`) | ✓ | |
| `just uninstall-omz` | Supprimer une ancienne install Oh My Zsh / Powerlevel10k | | |

## La commande update

`update` (`scripts/update.sh [--verbose]`) est silencieuse par défaut : un bandeau par phase, une ligne `✓` / `✗` par étape, la liste des commits tirés, une liste compacte des mises à jour de paquets avec leurs versions, les conflits et erreurs avec leur raison, puis un résumé final. Tout le reste va dans un journal d'exécution, dont le chemin est affiché dès qu'une étape échoue ou que le résumé n'est pas propre. `update --verbose` affiche à la place toute la sortie de chaque étape et n'écrit pas de journal. Tout autre argument est refusé.

Avant la première étape de la phase d'application, l'exécution affiche le plan une fois, par exemple `Étapes (5) : record-role dev · system · build-deps · gh-auth · doctor-dev`, et chaque ligne d'étape porte ensuite un préfixe `[n/N]` (`✓ [3/5] build-deps`). Une étape sautée volontairement (`gh-auth` sans connexion, étapes root sans ticket sudo) affiche `– [4/5] gh-auth (ignoré)` : le compteur finit toujours à N. Le hook de mise à jour affiche son propre plan (l'étape du hook elle-même n'est pas comptée). Les libellés du plan viennent de `scripts/dev-update.sh --list [dev|server]`, qui affiche les libellés des étapes, un par ligne, sans rien exécuter.

Phases :

1. **Pull** : fast-forward uniquement. Il est sauté avec un avertissement quand le repo n'est pas sur `main`, a des modifications suivies non commitées, n'a pas d'upstream ou a divergé, et continue sans pull hors ligne. Les commits entrants sont toujours listés, même en mode silencieux : cette liste est la seule relecture d'un code qui tournera en root. Quand des commits ont été fusionnés, `update` se relance pour exécuter la nouvelle version.
2. **Application** : lance `~/.config/dotfiles/update-hook` quand un exécutable existe (il remplace la recette du rôle et doit la lancer lui-même), sinon `scripts/dev-update.sh` pour le rôle enregistré (`just dev` ou `just server`, une étape par recette). Sans rôle enregistré ni hook, lancer `just dev` ou `just server` une fois.

Fichiers, dans `${XDG_STATE_HOME:-~/.local/state}/dotfiles/update` (mode 700) :

- `<horodatage>.log` : sortie de chaque étape (mode silencieux seulement, exporté en `UPDATE_LOG`).
- `<horodatage>.progress` : le compteur d'étapes de l'exécution (exporté en `UPDATE_PROGRESS_FILE`, mode silencieux seulement). `print_step_plan <libellés...>` de `scripts/status.sh` le remet à zéro et exporte `UPDATE_STEP_TOTAL` ; `run_quiet_step`, `run_quiet_root_step` et `run_visible_step` l'avancent et affichent le préfixe, `report_skipped_step <libellé>` l'avance pour une étape sautée, et `run_container_step` (une étape qui n'en enveloppe que d'autres, comme le hook de mise à jour) et `run_uncounted_root_step` (une étape imbriquée dans une autre) n'y touchent pas. Sans `UPDATE_PROGRESS_FILE`, la sortie est inchangée.
- `<horodatage>.report` : une ligne `WARN <texte>`, `ERROR <texte>` ou `REBOOT <texte>` par constat (exporté en `UPDATE_REPORT`, toujours écrit ; un rapport vide après une sortie 0 signifie une exécution propre). Un appelant peut fixer `UPDATE_REPORT` à l'avance pour le lire ensuite : `update` utilise alors ce chemin, vidé au départ.
- Les 14 journaux, rapports et compteurs les plus récents sont gardés.

`update` sort avec un code non nul quand une étape a échoué ou que le rapport contient un `ERROR`.

Sécurité :

- Un maintien de sudo rafraîchit les droits toutes les 60 secondes pendant l'exécution, et `sudo -k` tourne à la sortie. Tant que le fichier désigné par `UPDATE_SUDO_PAUSE_FILE` (exporté, unique par exécution, sous `$XDG_RUNTIME_DIR`) existe, le maintien ne rafraîchit plus : un appelant comme le hook le crée avant les compilations AUR (`paru`) et le supprime après, pour que les scripts de compilation n'obtiennent jamais un ticket renouvelé. `update` le supprime aussi à la sortie.
- Ctrl+C, SIGTERM ou un terminal fermé tuent le groupe de processus de l'étape silencieuse en cours ; l'étape est signalée `✗` et `update` s'arrête avec un code non nul.
- Les étapes silencieuses tournent avec stdin fermé, `GIT_TERMINAL_PROMPT=0`, `LC_ALL=C`, dans une nouvelle session sans terminal de contrôle (`setsid`) et sous `timeout` (600 secondes par défaut, 1800 pour `mise` et `own-tools` ; `UPDATE_STEP_TIMEOUT` remplace les deux, et un délai dépassé tue tout le groupe de processus). Sans terminal, sudo ne peut pas utiliser le ticket lié au terminal que le maintien garde valide (`timestamp_type`, voir `man sudoers` : sans terminal l'enregistrement dépend du PID parent, donc un script d'installation tiers qui appelle `sudo -n` échoue). Une ligne `… <étape>` s'affiche en direct sur un terminal et est remplacée par la ligne de résultat.
- Les étapes qui appellent sudo (`build-deps`, la suppression des orphelins) gardent le terminal. Sans ticket sudo en cache, `dev-update.sh` le demande une fois (`sudo -v`, 120 secondes) avant la première, et saute les étapes root avec un `WARN` qui nomme la recette si cela échoue.
- Les étapes qui peuvent poser une question restent attachées au terminal : `system` (la confirmation de la mise à jour) et le hook. `gh-auth` est sautée avec un `WARN` quand `gh` n'est pas connecté (lancer `just gh-auth`).
- Les appels réseau hors étapes ont leur propre délai : `git fetch` 30 secondes (et abandon sous 1000 octets/s pendant 20 secondes), `checkupdates` et `paru -Pw` 60 secondes, `gh auth status` 30 secondes.
- Le doctor (`just doctor-<rôle>`) tourne une fois à la fin du chemin sans hook ; `dev-update.sh` saute les recettes `doctor-*`.
- `scripts/dev-update.sh [dev|server]` lit les étapes dans les dépendances de la recette `dev` (ou `server`) du Justfile (`just --dump`) : la liste n'est déclarée qu'une fois.

### Mise à jour système Arch (mode silencieux)

Sur Arch, `just system` sous un `update` silencieux fait ceci (`scripts/arch-upgrade.sh`) :

1. Aperçu sans root : `checkupdates` rafraîchit une base de synchronisation temporaire, puis la transaction exacte est listée avec les versions installées en tableau aligné `nom  ancienne -> nouvelle` et un total (une nouvelle dépendance s'affiche `(new) -> version`). Rien à mettre à jour : une ligne, et aucune étape root.
2. Affiche les nouvelles Arch non lues (`paru -Pw`) quand paru est installé.
3. Pose une seule question, `Appliquer ? [O/n]` (oui par défaut). Répondre non, ou ne pas avoir de terminal, saute la mise à jour avec un `WARN`.
4. Refuse avec un `ERROR` quand `/var/lib/pacman/db.lck` existe.
5. Lance `pacman -Syu --noconfirm` comme unité systemd transitoire (`dotfiles-pacman-<horodatage>`) sous `systemd-inhibit` (arrêt, veille et capot bloqués), avec `Nice=10` et une priorité d'E/S best-effort 7. Les journaux root `/var/log/dotfiles/pacman-*.log` sont réduits aux 14 plus récents. L'unité survit à Ctrl+C, à un terminal fermé et à une déconnexion : le terminal ne fait que suivre le journal root `/var/log/dotfiles/pacman-<horodatage>.log`, et Ctrl+C arrête le suivi, jamais la mise à jour (le message donne le journal à suivre).
6. Affiche `✓` ou `✗`. En cas d'échec : les lignes de conflit et d'erreur et le chemin du journal root. Les lignes `warning:` (notamment `.pacnew` et `.pacsave`) deviennent des `WARN`, et une ligne `REBOOT` est ajoutée quand le hook CachyOS dit `Reboot is recommended` ou que les modules du noyau en cours ont disparu.
7. Liste les paquets orphelins sur une ligne, demande une fois (`Supprimer les orphelins ? [O/n]`) et les supprime, sortie dans le journal d'exécution.

Le mode verbeux et Debian gardent le comportement précédent (`apt` ou `pacman` avec leurs propres invites, au premier plan). Parité apt/pacman : chaque appel apt garde son jumeau pacman ; l'aperçu, l'unité ininterruptible et le journal root n'existent que sur Arch, donc la mise à jour d'un serveur Debian n'est pas protégée contre un terminal fermé.

## Outils maison

devslot (`ds`) et tunneler sont les outils de l'utilisateur, qui veut toujours leur dernière version : ils s'installent donc depuis un clone de leur dépôt public, pas depuis une release. Un seul mécanisme pour toutes les machines de dev, `scripts/own-tools.sh` (lancé par `just own-tools`, une étape de `just dev` donc de `update`) : il sait cloner, tirer et lancer un installeur, la recette de build restant dans le dépôt de l'outil, dans `scripts/install.sh`.

- **Quels outils** : devslot sur toute machine de dev. Tout autre outil seulement si son nom est une ligne de `~/.config/dotfiles/own-tools` (tunneler sur les machines avec écran, jamais sur un serveur ni sur la machine de dev distante). Un clone ne suffit pas : une machine peut avoir un clone pour développer un outil sans l'installer. Un serveur ne lance jamais la recette.
- **Clones** : `~/dev/<outil>`, clonés en HTTPS anonyme depuis `github.com/Sonny93/<outil>` s'ils manquent, toujours sur `main` (pas de tag, même règle partout). Le clone sert aussi au développement : un clone qui n'est pas sur `main`, qui a des modifications suivies non commitées, qui n'a pas d'upstream ou qui a divergé n'est jamais touché. L'outil est sauté avec un `WARN` et le binaire installé reste. Hors ligne, le `HEAD` local est utilisé. Le pull est en fast-forward uniquement.
- **Build** : seulement quand le `HEAD` du clone diffère du commit enregistré dans `~/.local/state/dotfiles/own-tools/<outil>.commit`, ou quand le binaire manque. Un build raté ne remplace jamais un binaire qui marche (`ds` garde les hooks de toutes les sessions Claude Code) : l'échec est un `WARN`, le commit enregistré ne change pas et le passage suivant réessaie. Un outil dont le clone n'a pas encore de `scripts/install.sh` (tunneler aujourd'hui) reçoit un `WARN` et rien n'est installé.
- **Ne désinstalle jamais** : la recette ne retire rien d'elle-même. Pour migrer une machine qui a le `ds` d'une release, `just doctor-dev` signale tout autre `ds` du `PATH` avec la commande à lancer (`sudo apt remove devslot`, `sudo pacman -R devslot` ou `rm ~/.local/bin/ds`). Il signale aussi une dérive entre le clone, le commit enregistré, la source de l'installation cargo (`~/.cargo/.crates2.json`) et le marketplace du plugin devslot (`claude plugin marketplace list`).
- `scripts/own-tools.sh --check` n'affiche que ces contrôles, sans rien changer.

## Shell

zsh + [zinit](https://github.com/zdharma-continuum/zinit) (autosuggestions, syntax-highlighting) + [Starship](https://starship.rs) (prompt) + fzf (`Ctrl+R` / `Ctrl+T` / `Alt+C`) + fastfetch (alias `ff`). La commande `update` est décrite dans [La commande update](#la-commande-update). Les raccourcis clavier (Ctrl+flèches, Home/End, Suppr…) viennent du fichier `key-bindings.zsh` d'Oh My Zsh, chargé seul via zinit. Tous les outils viennent de mise, avec une seule config pour toutes les machines.

Chaque machine reçoit une pastille colorée (emoji) calculée à partir de son nom d'hôte, affichée dans le titre d'onglet : aucune configuration. En cas de collision entre deux machines, renommer l'une d'elles ou ajouter `export MACHINE_BADGE=🟢` dans `~/.zshenv` sur cette machine. Le prompt commence par le nom d'hôte en majuscules, sur une couleur calculée de la même façon (le rouge est réservé aux noms d'hôte qui commencent par `prod`). Pour choisir le nom ou la couleur, ajouter `export MACHINE_LABEL_ORANGE=NOM` au même fichier (`MAGENTA`, `GREEN`, `YELLOW`, `CYAN`, `BLUE`, `ORANGE`, `PINK`, `WHITE` ou `RED`).

Sur les machines de dev, `git diff`, `git show` et `git log -p` passent par delta (`.gitconfig` ; `n` / `N` sautent au fichier suivant / précédent). mise y installe `delta`, `bat` et `ripgrep`, pas sur les serveurs.

## Claude Code

`claude/` contient la config utilisateur de Claude Code, appliquée par `just claude` (lancé par `just dev`) :

- **Liés** : les fichiers `.md` de premier niveau de `claude/` (`CLAUDE.md`, `RTK.md`), chaque fichier de `claude/agents/` et chaque dossier de `claude/skills/` sont liés un par un dans `~/.claude/` (`~/.claude/CLAUDE.md`, `~/.claude/RTK.md`, `~/.claude/agents/<nom>.md`, `~/.claude/skills/<nom>`). Le reste de `~/.claude/skills/` (`synced/`, skills installés par `npx skills`, plugins) n'est pas touché.
- **Fusionné** : `claude/settings.json` est une base fusionnée (jq) dans `~/.claude/settings.json`, jamais liée : Claude Code réécrit ce fichier lui-même. Les clés du repo l'emportent, les clés propres à la machine (`theme`, `modelSettings`…) restent. La base fixe le modèle par défaut (`opusplan`), la fenêtre de compactage automatique et les permissions de `git push`, et désactive les skills synchronisés depuis claude.ai. Ses tableaux `permissions.allow` et `permissions.deny` remplacent les listes de la machine à chaque `just claude`. Ses tableaux de hooks `SessionStart` et `UserPromptSubmit` vides remplacent les entrées de la machine à chaque `just claude`.
- **Config globale** : `claude/claude.json` est fusionné de la même façon dans `~/.claude.json`, où Claude Code garde les réglages qu'il ignore dans `settings.json`. Il désactive seulement la copie à la sélection (`copyOnSelect`).
- **Plugins et marketplaces** : ceux déclarés dans `claude/settings.json` (`enabledPlugins`, `extraKnownMarketplaces`) sont enregistrés dans `~/.claude/dotfiles-managed.json`. Quand l'un est retiré du repo, `just claude` (via `claude/prune-plugins.sh`) lance `claude plugin uninstall` ou `claude plugin marketplace remove` et retire sa clé de `~/.claude/settings.json`. Les plugins installés à la main, jamais déclarés dans le repo, ne sont jamais touchés. Si un retrait échoue (ou si `claude` n'est pas dans le `PATH`), l'enregistrement est conservé et le `just claude` suivant réessaie.
- **Cycle des tickets** : `/cadrage` cadre un sujet et passe son ticket à `Ready`, une session séparée l'implémente (`notion-ticket`), `/livraison` le livre : commit, push de la branche, lien de relecture VS Code, puis, après relecture, `ds worktree land` (qui pousse la base) et la suppression du worktree et de ses branches. Le skill ne s'appelle pas `ship` car Claude Code réserve ce nom. `/pilote` écrit le ticket index d'un lot et, une fois tous ses tickets `Ready`, le déroule sans surveillance : une session en arrière-plan par ticket, dans un worktree parti d'une branche `lot/<slug>` (`ds worktree add --from`) et livrée sur elle, fusionnée dans `main` seulement sur le feu vert de l'utilisateur.
- **Trackers** : `/tracker` retrouve le tracker Notion privé d'un projet (`Projets > <Projet> > To Do`), en crée un, ou l'audite par rapport au schéma et à la vue Kanban communs.
- **Lien de relecture VS Code** : sur une machine de dev jointe en SSH, ajouter `export VSCODE_SSH_ALIAS=<alias>` dans `~/.zshenv`, avec l'alias `Host` que le poste de travail utilise pour cette machine. L'alias reste hors du repo. Sans lui, `/livraison` donne le chemin du worktree.
- **Permissions de push** : les réglages de base autorisent `git push --force-with-lease` et refusent `--force`, `-f`, `+refspec`, `--mirror`, la suppression de `main`, et un push forcé qui nomme `main` ou aucune branche (`HEAD`, `--all`) ; le push simple de `main` n'est pas refusé. Les règles portent sur le texte de la commande : des formes comme `git -C <chemin> push` ou `git -c <clé>=<valeur> push` leur échappent. Les vérifier avec `/permissions` après `just claude`.
- **Notifications** : `claude/hooks/notify-ntfy.sh`, référencé par les réglages de base (hooks `Stop`, `StopFailure` et `Notification`), pousse une notification via [ntfy.sh](https://ntfy.sh) quand un tour se termine (pas tant que des tâches en arrière-plan ou des réveils programmés sont en attente), quand il échoue, et quand Claude attend une réponse. Elle envoie le nom de la machine, le nom du dossier et une phrase fixe, rien de ce que Claude a écrit. `preferredNotifChannel` vaut `notifications_disabled`, donc la notification d'inactivité intégrée ne la double jamais. Pour l'activer sur une machine de dev : générer un topic impossible à deviner (`openssl rand -hex 16`), s'y abonner dans l'application ntfy, ajouter `export NTFY_TOPIC=<topic>` à `~/.zshenv`, puis ouvrir un nouveau shell et relancer Claude Code, sessions en arrière-plan comprises. Quiconque connaît le topic peut lire et envoyer ces notifications : il reste hors du dépôt. Sans `NTFY_TOPIC`, rien n'est envoyé.
- **rtk** : `rtk` (installé par `just mise`) compresse la sortie des commandes avant qu'elle n'atteigne Claude. Les réglages de base déclarent son hook `PreToolUse` (`rtk hook claude`) et `CLAUDE.md` importe `RTK.md` : aucun `rtk init` à lancer. Ne pas relancer `rtk init -g` (il modifierait `settings.json` et écrirait à travers le lien `RTK.md`) ; si une nouvelle version de rtk change `RTK.md`, le régénérer ailleurs et le copier dans `claude/RTK.md`. `rtk/config.toml` est lié vers `~/.config/rtk/config.toml` et ne contient que des surcharges des valeurs par défaut de rtk : il exclut `pnpm run lint`, `pnpm lint` et `npm run lint` de la réécriture, car rtk les transformerait en `rtk lint`, un run ESLint uniquement qui échoue sur les projets lintés avec oxlint.
- `claude/statusline.sh` est référencé directement par les réglages de base : rien à installer. Il colore les usages 5h et 7d selon le rythme (usage comparé à la part écoulée de la fenêtre, avec `+N` points quand il est en avance et `-N` quand il est en retard, au-delà de la tolérance sur le 5h, toujours sur le 7d) et affiche les quotas les plus récents connus toutes sessions confondues plutôt que ceux, périmés, de chaque session. Une session dont les valeurs viennent de changer est crue même quand elles sont plus basses, pour qu'une réinitialisation de quota en cours de fenêtre apparaisse. Il journalise chaque changement des quotas dans `~/.local/state/claude/quota-usage.tsv` (`$XDG_STATE_HOME/claude/` si défini), pour calibrer les seuils. Dans un checkout devslot enregistré, il ajoute une troisième ligne : `● :<port> <tunneler.url>` tant que le serveur de dev répond sur `127.0.0.1` (le lien est le `tunneler.url` de `ds info --json`, affiché en clair pour que le terminal le rende cliquable), ou `○ arrêté (ds up)` sinon. Rien n'est affiché hors d'un projet devslot ; le segment est mis en cache 12 s par dossier.
- **Garde des skills de doc et de code** : `claude/hooks/require-skill.sh`, référencé par les réglages de base (hook `PreToolUse` sur `Edit|Write`), refuse toute modification d'un `CLAUDE.md`, `CLAUDE.local.md`, `AGENTS.md` ou `.claude/rules/*.md` tant que le skill `claude-md` n'a pas été chargé, d'un `README.md`, `docs/**/*.md`, `CONTRIBUTING.md`, `DEPLOY.md`, `PUBLISHING.md` ou `SECURITY.md` tant que le skill `project-docs` ne l'a pas été, et des fichiers TypeScript tant que `typescript-conventions` ne l'a pas été (plus `react-conventions` pour les `.tsx`, `adonis-conventions` pour les `.ts` d'un projet AdonisJS, repéré par son `adonisrc.ts`). Les fichiers de déclaration, `dist/`, `build/`, `.adonisjs/` et `node_modules/` sont ignorés, ainsi que `CHANGELOG.md` et `docs/adr/`. Un skill compte comme chargé quand il a été invoqué dans la session de l'agent qui édite, ou préchargé par la définition de cet agent (`skills:` dans `agents/<nom>.md`).
- **Garde du navigateur** : `claude/hooks/require-browser-check.sh`, référencé par les réglages de base (hook `PreToolUse` sur `mcp__claude-in-chrome__.*`), refuse les appels à Claude in Chrome depuis la session principale et laisse passer les sous-agents : le travail dans le navigateur passe donc par l'agent `browser-check`. Aucun contournement, et une entrée de hook illisible bloque l'appel. Son test tourne avec `just test`.

Avant de remplacer quoi que ce soit, `just claude` déplace l'existant dans `~/.claude/backups/dotfiles-<date>/` (même chemin relatif) et affiche chaque sauvegarde. Rien n'est supprimé, sauf les liens vers le repo devenus orphelins (skill ou agent retiré du repo).

- **Retirer un réglage** : la fusion ajoute et écrase seulement. Une clé retirée de `claude/settings.json` (hors plugins et marketplaces) se retire à la main de `~/.claude/settings.json`.
- **Ajouter un skill ou un agent** : le créer dans `claude/skills/<nom>/SKILL.md` ou `claude/agents/<nom>.md`, puis `just claude`.
- **Hors repo** : les skills installés par `npx skills` ou par des plugins restent hors du repo.
- Seuls les réglages indépendants de la machine et non sensibles vont dans `claude/settings.json`.

`c` ouvre la vue des agents (`claude agents`, sessions en arrière-plan, qui continuent quand la connexion SSH tombe) depuis `~/dev`, pour que `@` tapé dans un prompt liste les projets où lancer la session ; le dossier courant du shell ne change pas. Ses arguments vont à `claude agents` (par exemple `c --cwd ~/dev/app`). `Entrée` sur une ligne ouvre la session et `←` revient à la liste, d'où l'absence de raccourci `attach` séparé. Les réglages de base gardent les transcripts 10 ans (`cleanupPeriodDays: 3650`, car `0` est refusé) : une session supprimée de la liste reste lisible et reprenable avec `claude --resume`.

## Sécurité

Le repo est public et ne contient **jamais** de secret, d'identité ni d'infos sur les serveurs :

- **Clé SSH** : seulement dans Bitwarden, sur tes machines locales. Coffre verrouillé = aucune connexion possible. Une machine perdue = se déconnecter de Bitwarden dessus.
- **Connexions** : dans Bitwarden et `~/.ssh/config` de tes machines locales, jamais dans le repo.
- **Identité git** : définie dans chaque repo. `.gitconfig` inclut aussi `~/.gitconfig.local`, optionnel et propre à chaque machine, pour une identité par défaut.
- **GitHub** : jeton `gh` sur les machines de dev uniquement (machines locales comprises). Il va dans le trousseau système s'il y en a un, sinon en clair dans `~/.config/gh/hosts.yml`. Aucune clé SSH pour GitHub : `.gitconfig` réécrit les remotes `git@github.com:` en HTTPS, donc les repos clonés en SSH passent aussi par `gh`, sans changer leur remote.
- **gitleaks** tourne en pre-commit (`githooks/pre-commit`, activé par `just git`) et bloque tout secret qui tenterait d'entrer. Le même hook analyse les scripts shell indexés avec shellcheck.

## MOTD

`scripts/motd.sh` affiche le même message sur toutes les machines à l'ouverture d'une session : un bandeau pleine largeur avec le nom de la machine sur sa couleur (voir [Shell](#shell)), la distribution, le noyau et la durée d'allumage, l'occupation de la RAM et du disque racine (vert, orange à partir de 75 %, rouge à partir de 90 %), les conteneurs Docker actifs et ta connexion précédente.

Il apparaît à chaque connexion SSH et, sur une machine avec écran, dans chaque nouvelle fenêtre, nouvel onglet ou nouveau panneau de terminal : ni dans les sous-shells, après `exec zsh` ou dans les panneaux tmux, ni avec `ssh hôte commande`, `scp`, les shells de Claude Code ou le terminal de VS Code. Une source absente ou qui ne répond pas en une seconde masque seulement sa ligne.

Les alertes s'affichent en bas, seulement quand il y a quelque chose à signaler : unités systemd en échec (système et utilisateur), conteneurs en mauvaise santé, redémarrage nécessaire.

`just shell` crée `~/.hushlogin`, pour que sshd n'affiche pas sa propre ligne « Last login ». Une machine qui a encore l'ancien script installé à la main le désactive avec (`just doctor-server` le signale) :

```bash
sudo chmod -x /etc/update-motd.d/99-custom
```
