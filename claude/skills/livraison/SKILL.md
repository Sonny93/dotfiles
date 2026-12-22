---
name: livraison
description: >
  Deliver finished work: clean commit with no wip commit left, branch push,
  VS Code link for review, then, once reviewed, lands on the base branch,
  pushes it and removes the worktree and its branches. Use when the user says "/livraison", "livre",
  "livraison", "ship", "ship ça", "on livre", or approves delivering
  finished work. Never for unfinished work: that is `handoff`.
---

# Livraison

For finished work only. Anything left to do: say so and offer `handoff`. Not named `ship`: Claude Code reserves that name. A project `CLAUDE.md` or skill that defines its own delivery wins.

## 1. Check the work is finished

The ticket's "Critères de fin" are met and the project's checks pass; otherwise stop and report. A business rule added or changed by this work is in the repo's `docs/rules.md` (created with its first rule), in the same commit as the code.

## 2. Commit cleanly

Commit through the `commit` skill. When `git log <base>..HEAD` holds a `wip:` subject, `git reset` (mixed, never `--hard`) to the commit before the oldest one, never past `<base>`, and commit the changes again.

## 3. Push the branch

`git push -u origin <branch>`. When its history was rewritten, `git push --force-with-lease -u origin <branch>` (the flag right after `push`, where the permission rule matches it), on the worktree's dedicated branch only.

## 4. Give the review link

`vscode://vscode-remote/ssh-remote+<alias><absolute worktree path>`, the alias read from `$VSCODE_SSH_ALIAS`. Unset: give the path and say to export it in `~/.zshenv`. The alias never goes into a file, a commit or a ticket. Add the commit list and `git diff --stat <base>...HEAD`.

## 5. Wait for the review

Stop here until the user approves. Go straight on only when they already reviewed this exact work in this conversation and approved delivering it. A ticket of an autonomous lot (its index's « Consignes du lot » say « Mode autonome : oui ») goes straight on too: the lot's mode is the approval. Requested changes: make them and start again at step 1.

## 6. Check what the base will carry

`<base>` is the branch the work lands on: `main`, or the lot branch in an autonomous lot. Run `git fetch origin`. Without a remote, skip this step.

In an autonomous lot, other sessions may have landed commits on the local lot branch that are not pushed yet: they belong to the lot and do not block. When `origin/<base>` is an ancestor of local `<base>`, `git rebase <base>` if `HEAD` does not contain it, rerun the checks, and go to step 7. Otherwise:

- `origin/<base>` is not an ancestor of `HEAD`: when local `<base>` is an ancestor of `origin/<base>`, `git rebase origin/<base>`, rerun the checks (land pushes the base, the branch is not pushed again); when they have diverged, stop and ask (in an autonomous lot: stop as blocked).
- `git log origin/<base>..<base>` lists commits: they are not part of this work and would be pushed with it. Name them and get the user's agreement (in an autonomous lot: stop as blocked).

## 7. Land and push

**devslot repository** (a `devslot.toml`, or a devslot block in `.env`), and any ticket of a lot (its worktree comes from `ds worktree add`): run `ds worktree land` from the worktree with an explicit Bash timeout of 180000 ms. It fast-forwards the base, pushes it (never forced) and deletes the remote branch when merged. A ticket of a lot runs `ds worktree land --onto lot/<slug>`, every relaunch included: the lot's mode approves that branch only, never `main`. Read the exit code and the line that starts with `land: ` (stdout and stderr can mix: the last line is not the contract). A missing or unreadable `land:` line means keep the worktree.

- Exit 0: delivered, unless `base=disabled` (`[land] push = false`): the base is only local, so push the branch yourself (`git push -u origin <branch>`), delete nothing and report "branch pushed, PR to open".
- Exit 1 (refusal, nothing changed): when the base moved, `git rebase <base>`, rerun the checks and run the same land command again (the branch need not be pushed again; land deletes a reviewed remote branch once merged). A conflict resolution goes back to step 5. Any other refusal: explain it, keep the worktree, write the checkpoint (see below), report.
- Exit 2: the tool failed before the fast-forward. Leave the worktree in place and report the error.
- Exit 3 (`base=not-pushed(<reason>)`): report the reason with the `land:` line, never force, keep the worktree, write the checkpoint (see below). For `ambiguous-remote`, give `git config remote.pushDefault <name>`.

**Checkpoint when the worktree is kept** (exit 1 other than a moved base, or exit 3): the ticket stays `In Progress` and gets a dated "Point d'étape" section in French (format of `handoff`, step 5) so a later session can finish: worktree path, branch, the `land:` line and the exit code, the cause and what to fix, and the next command `/reprise <ticket>`. Running the same land command again after an exit 1 or 3 is safe: it finds nothing left to commit, leaves the main checkout alone and pushes the base again without force.

**Repository without devslot**: `git push origin <branch>:<base>` (the server refuses any non fast-forward, never force), then `git -C <main checkout> merge --ff-only origin/<base>` only when that checkout is clean and on the base, otherwise say so. Without a remote, fast-forward the base locally from the main checkout the same way.

**Work done directly on `main`, outside a linked worktree**: skip step 3 and land, keep the review (step 5), then `git push origin main`. Nothing to remove.

## 8. Close

No question about the worktree: the "ok, deliver" of step 5 is the only go-ahead.

1. Ticket: record what was delivered. `Done` only when the remote base carries the work; otherwise leave it `In Progress` with what is missing (PR to open or merge, push refused). Do this before removing anything: a refused removal does not undo the delivery.
2. Remove, only when the base carries the work. devslot: `land:` line read, exit 0 and `base` is `pushed` or `no-remote`. Without devslot, all of: `git status --porcelain` empty, `git log origin/<base>..HEAD` empty (`<base>..HEAD` without a remote), no other line of `git worktree list` on the branch. Then, without devslot and when the branch exists on the remote, `git push origin --delete <branch>`. Finally `ExitWorktree` with action `remove` and `discard_changes: true` from the first call ("Could not verify worktree state" is normal for a devslot worktree, whose `WorktreeRemove` hook stays the real check). Never remove a worktree or a branch another agent or session uses.
3. Verify from the main checkout, do not assume: `git worktree list`, `git branch --list <branch>`, `git ls-remote --heads origin <branch>`. When something is kept on a devslot repository, `ds ls` gives the reason.
4. Report, readable on its own: the delivered commits, "N commits of main outside this branch were pushed too" when land reports N > 0, what the push of the base triggers (deployment, machines that pull it) when the project says, then either "worktree and branches removed, you can close the conversation" or what remains and why (the `land:` line, the `ds ls` reason, push refused, PR to open). When the worktree is kept, also give `/reprise <ticket>` and the fallback to run in a terminal: `cd <worktree> && ds worktree land`, then `ds worktree rm <worktree>` (only once the `land:` line says `base=pushed`).
