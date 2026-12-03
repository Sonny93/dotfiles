---
name: livraison
description: >
  Deliver finished work: clean commit with no wip commit left, branch push,
  VS Code link for review, then, once reviewed, `ds worktree land` and
  `git push origin main`. Use when the user says "/livraison", "livre",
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

Stop here until the user approves. Go straight on only when they already reviewed this exact work in this conversation and approved delivering it. Requested changes: make them and start again at step 1.

## 6. Check what main will carry

Run `git fetch origin`.

- `origin/main` is not an ancestor of `HEAD`: when local `main` is an ancestor of `origin/main`, `git rebase origin/main`, rerun the checks and push the branch again; when they have diverged, stop and ask.
- `git log origin/main..main` lists commits: they are not part of this work and would be pushed with it. Name them and get the user's agreement.

## 7. Land and push main

Run `ds worktree land` from the worktree. It only fast-forwards: when the base moved, `git rebase <base>`, rerun the checks and run it again. A conflict resolution goes back to step 5. Any other refusal: explain it and ask.

Then `git push origin main` (the base branch, when the worktree was based on another one). Rejected: report it, never force.

Work done directly on `main`, outside a linked worktree: skip step 3 and `ds worktree land`, keep the review (step 5) before pushing.

## 8. Close

Record in the ticket what was delivered and set it to `Done`. Report the commits, and what the push of `main` triggers (deployment, machines that pull it) when the project says. Keep the worktree unless the user asks to remove it.
