---
name: pilote
description: >
  Run a lot of Ready Notion tickets listed in an index ticket, unattended:
  one background session per ticket in the index order, on a lot branch
  that keeps main clean, no code review by the user, no release. Also
  frames a lot's tickets in grouped framing sessions, and creates or
  updates the index ticket of a lot. Use when the user says "/pilote",
  "pilote le lot", "cadre le lot", "lance le lot <index>", "crée un ticket
  index", "on en est où du lot", or asks for a pilot session that drives
  the other sessions of a lot. Refuses to run a lot while any of its
  tickets is not Ready.
---

# Pilote

Three modes: **framing** (get the lot's tickets to `Ready`), **index** (write or update the index ticket of a lot) and **run** (drive the lot). The pilot never implements a ticket itself and never releases anything. Uses the `mcp__claude_ai_Notion__*` tools; tickets and index are written in French, like every tracker ticket.

The pilot must be a main conversation, never a subagent: only a main conversation receives the idle notices of the sessions it launches. It is named `<project>-lot<NN>-pilote`, and every session it launches `<project>-lot<NN>-<ticket numbers>-<short-name>` (naming rules in `background-sessions`). Framing mode arbitrates between tickets: `opus`, effort `high` (`fable` for a lot that reshapes the data model or the security core). Run mode is mechanical: `sonnet`, effort `medium`.

## Mode framing

Frame a lot just before implementing it, not every lot in advance: the decisions of the earlier lots are then settled.

1. Gather the lot's tickets (`tracker` skill) and read them with their « Bloqué par » links.
2. Group them by coupling: tickets that share tables, routes or rules go together, whatever their number, and a ticket coupled to none stays alone. A group too big for one readable plan (beyond about six tickets) splits along its dependencies: the tickets whose decisions the others reuse form the first group. A ticket whose decisions others reuse goes in an earlier group.
3. Launch one framing session per group through `background-sessions` (`opus`, effort `medium`, no worktree: plan mode would wait for the user in that session), at most three at once, a group only once the groups it depends on have written their decisions. Prompt: `/cadrage <urls>`, the line « Cadrage pour la session pilote `<this session's name>` (section « Framing for a pilot » du skill cadrage) : questions, contradictions et plan passent par elle », the other sessions running, and the framed tickets whose decisions to reuse. Subscribe to each (`SendMessage`, `notify_when_idle: true`).
4. A contradiction sent by a session: settle it from the written decisions when it is technical, and tell the sessions concerned; when it is sensitive (the questions listed in `cadrage`, step 2), put it to the user.
5. The user talks only to the pilot. Put the sessions' questions and plans to the user in one batch, each prefixed with its tickets (`KILOZ-41 (inscription)`), with the options and a recommendation, the sensitive ones first. Relay the user's answers and approvals verbatim to each session, saying they are the user's. Never answer a sensitive question in the user's place.
6. A session reports its tickets written: fetch each, check that no question is left open, then set it `Ready` only on the user's explicit yes given in this session (one yes may cover the whole group or lot when the user says so). The classifier of a framing session refuses a status change relayed from another session; here the yes is the user's own.
7. When every ticket is `Ready`: report the decisions written, the contradictions settled, and offer index mode.

## Index ticket

One ticket in the tracker of the lot's main project (`tracker` skill), `Type` `Documentation`, `Status` `In Progress`. It carries no work: it orders the tickets of one or several trackers. Sections, in this order:

1. **Objectif**: two or three lines, and links to the study or mockup behind the lot.
2. **Ordre de traitement**: numbered steps. Each step is one ticket (a mention, prefixed by its project when the lot spans several trackers, with its `Size`), plus what it waits for (« après 2 et 4 ») and, when it is sensitive, « sensible : essai réel avant livraison ». Tickets a step absorbs are nested under it. Steps that may run in parallel are said so.
3. **Ensuite**: later steps, outside this run.
4. **Pourquoi cet ordre**: one line per non-obvious choice.
5. **Consignes du lot**: the template below, filled in.
6. **État**: maintained by the pilot (see Run).
7. **Critères de fin**.

Every ticket of the lot starts with this line, added by the pilot when it lists the ticket:

> **Index du chantier** : <mention of the index>, étape N. Consignes d'exécution du lot dans l'index, à lire avant de commencer.

A ticket filed later for the lot goes into the index at its place, with that line.

### Consignes du lot (template)

```markdown
- **Mode autonome** : oui. Pas de relecture de code par l'utilisateur : une session termine son ticket, le livre sur la branche du lot et s'arrête. `notion-ticket` et `livraison` ne s'arrêtent pas pour attendre une relecture.
- **Branche du lot** : `lot/<slug>`, dans chaque repo du lot, créée depuis `origin/main`. Les sessions travaillent dans un worktree parti de la branche du lot et livrent sur cette branche. Rien ne va sur `main` pendant le lot.
- **Modèle** : `sonnet`, effort `medium` pour S et M, `high` pour L et XL.
- **Contrôles** : en local, lint, format, types et seulement les fichiers de test écrits ou corrigés (la suite complète en local seulement sans CI) ; les jobs rapides de la CI font foi ; et les relecteurs que le diff appelle (sécurité, accessibilité, performance), comme d'habitude.
- **Tests de bout en bout** : la session lance seulement ceux que son ticket écrit ou touche, et n'attend pas le job de bout en bout de la CI. La suite complète se vérifie en fin de lot.
- **Tickets sensibles** : essai réel dans l'environnement de test du lot avant de livrer, décrit dans le ticket.
- **Conditions d'arrêt** : le cadrage ne couvre pas un cas ; un relecteur signale un problème de sécurité que la session ne sait pas corriger ; un test réel échoue deux fois ; `livraison` refuse (rebase en conflit, push refusé). La session écrit alors un « Point d'étape » commençant par « Bloqué : <cause> », laisse le ticket `In Progress` et s'arrête, sans poser de question.
- **Jamais** : de release, de tag, de push sur `main`, de changement de statut pour passer une porte.
```

Adjust the template only where the user asked.

## Mode index

1. Gather the tickets with the user: find them in the trackers (`tracker` skill), file the missing ones (French, `Needs Triage`).
2. Choose the order: dependencies first (a contract before its consumer), then what unblocks the most, then risk (sensitive steps after the plain ones). Write one line of reason for each choice that is not obvious.
3. Write the index, then add the « Index du chantier » line at the start of every listed ticket.
4. Report the index link and the order; the run waits until every ticket of the steps is `Ready`.

## Mode run

### 1. Gate: every ticket Ready

Fetch the index, then every ticket of « Ordre de traitement », absorbed ones included. Each must be `Ready`, `Done` or `Cancelled`. Any other status: list those tickets with their status and stop. No exception, not even for a step far down the list, and never a status change to pass the gate. The « Consignes du lot » section must exist and say « Mode autonome : oui »; otherwise stop and say so.

### 2. Set up the lot

First, `ds worktree add --help` must answer. Otherwise stop and give the command that installs a recent `ds`: `just own-tools`, from the dotfiles checkout.

Then, for each repository of the lot, from its main checkout and without changing its branch:

1. `git fetch origin`.
2. Get the lot branch, never resetting an existing one. A local `lot/<slug>`: reuse it (`git fetch origin lot/<slug>:lot/<slug>` when it is behind). Only on the remote: `git branch --track lot/<slug> origin/lot/<slug>`. Nowhere: `git branch --no-track lot/<slug> origin/main`.
3. `git push -u origin lot/<slug>`.

Write the branch in « État ».

### 3. Launch the ready steps

A step is ready when every step it waits for is `Done`. Launch each ready step through the `background-sessions` skill, from its repository's main checkout, with a Bash timeout of 180000 ms:

```bash
ds worktree add <ticket number>-<short-name> --from lot/<slug> \
  && [ "$(git config branch.<ticket number>-<short-name>.devslotBase)" = lot/<slug> ] \
  && claude --bg -n <repo>-lot<NN>-<ticket number>-<short-name> --worktree <ticket number>-<short-name> --model sonnet --effort <by size> --permission-mode <this session's mode> "<prompt>"
```

`ds worktree add` comes first: `claude --worktree` alone would start the session from `main`. A refusal or a base that differs: launch nothing and say why.

The prompt, in French: `Occupe-toi du ticket Notion <url>. Il fait partie d'un lot en mode autonome : lis les consignes du lot dans l'index <url> avant de commencer. Ta base est lot/<slug>.`, plus one line naming the other sessions running.

- At most 3 sessions at once, and two at once only when they touch different repositories or clearly separate files; otherwise one after the other.
- Right after each launch, subscribe to its end: `SendMessage` to the session name with `notify_when_idle: true` and no message.
- Update « État »: step, session name, `en cours`.

### 4. On each idle notice

Fetch the ticket of that session.

- `Done`: mark the step `livré` with the commit range, then launch the steps it unblocks (step 3).
- `In Progress` with a « Point d'étape » starting with « Bloqué : »: mark the step `bloqué`, with the cause. Do not launch the steps that wait for it; keep launching the independent ones. Tell the user (`PushNotification` when available) in one line: step, ticket, cause.
- `In Progress` without a blocking checkpoint: the session went idle for another reason. Read the end of its log (`claude logs <name>`); when it asks a question, answer it only from the ticket, the index or the cadrage, else treat the step as blocked. Subscribe again.
- An expired subscription: check `claude agents --json`; subscribe again while the session works.

Between steps, read the last end-to-end run of the lot branch without waiting for it. A failure: launch a session to fix it before the next step.

Never fix, commit or deliver in place of a session.

### 5. End of the lot

When every step is `livré` (or the user stops the lot) and no ticket session is still running, for each repository:

1. `git fetch origin`, then `git log lot/<slug>..origin/lot/<slug>` must be empty (else `git fetch origin lot/<slug>:lot/<slug>`). `git merge-base --is-ancestor origin/main lot/<slug>` succeeds: `main` has not moved, no worktree and no new checks, go to 3.
2. `main` moved: rebase the lot branch in a temporary worktree, since the main checkout keeps its branch. First, for each blocked ticket, write its start commit (`git merge-base lot/<slug> <ticket branch>`) in its « Point d'étape »: without it, resuming would replay the commits of the rewritten lot.
   - `lot_worktree="$(mktemp -d)/lot"`, `git worktree add "$lot_worktree" lot/<slug>`, then in that folder `git rebase origin/main`, install the dependencies, run the project's checks (with CI: lint and typecheck locally, the tests in CI) and `git push --force-with-lease origin lot/<slug>`.
   - A local check that fails: push anyway (the lot branch is not `main`), report it and launch a session to fix it; nothing reaches `main` before the suite is green.
   - A conflict: note the files (`git diff --name-only --diff-filter=U`), `git rebase --abort`, remove the worktree, name the files and stop. Nothing is pushed.
   - `git worktree remove "$lot_worktree"`.
3. The full suite, end-to-end included, is green on the final commit of the lot: read its CI run. CI does not run on `lot/**`: trigger it on the branch (`gh workflow run`) or open a pull request from the lot branch. Without CI, run it in a temporary worktree.
4. Report to the user: steps delivered, steps blocked and why, `git log --oneline origin/main..lot/<slug>` per repository, and what to try by hand before merging (the sensitive steps first).
5. Wait. Only on the user's explicit go-ahead: `git fetch origin`, then `git push origin lot/<slug>:main`, never forced. Refused because `main` moved again: start again at 1 and ask again. A release stays the user's own step.
6. `git fetch origin`. Once `origin/main` and `lot/<slug>` are the same commit: `git branch -d lot/<slug>`, `git push origin --delete lot/<slug>`, `git merge --ff-only origin/main` when the main checkout is clean and on `main`, then set the index to `Done`.

## Questions about the lot

« On en est où ? » gets « État »: delivered, running, blocked (with cause), waiting, then the next step. It is not a go-ahead to change anything.
