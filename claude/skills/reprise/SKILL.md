---
name: reprise
description: >
  Resume unfinished work in a fresh session from its Notion ticket: read the
  latest checkpoint, enter the branch's worktree, restart the environment and
  carry on. Use when the user says "/reprise <url>", "reprise", "reprends le
  ticket <url>", or "resume this ticket". Requires a ticket URL or ID: without
  one, ask for it and do nothing else.
---

# Reprise

Without a ticket URL or ID, ask for it and stop: don't guess which ticket.

## 1. Read the ticket

Fetch it with the `mcp__claude_ai_Notion__*` tools and read the latest "Point d'étape" section.

## 2. Enter the worktree

Find the branch's worktree with `git worktree list` and enter it with `EnterWorktree` (`path`). When it doesn't exist on this machine, run `git fetch origin`, `git worktree add` it from the remote branch under `.claude/worktrees/`, then enter it.

## 3. Sync the branch

Run `git fetch`. When the remote branch is ahead, `git merge --ff-only`. When the branches have diverged, stop and ask.

## 4. Start the environment

In a devslot repository, run `ds up --no-run`.

## 5. Undo the wip commits

When the tip of the branch holds `wip:` commits, run `git reset <commit before the first of the consecutive wip: commits>` (mixed: the changes stay, unstaged) so they get reviewed again. When the user prefers, keep the last one and amend it instead. Only the consecutive `wip:` commits at the tip, never past them; never `--hard`. The next push of this dedicated branch then needs `--force-with-lease`.

## 6. Carry on

When the latest "Point d'étape" comes from an interrupted delivery (a `land:` line, land refused or base not pushed): summarize the cause, check that it is fixed, then run `livraison` from its step 6 (what main will carry, land, close) without redoing the review. Steps 2 to 4 stay: the `pre-push` hook that land runs needs the worktree and its environment.

Otherwise, summarize the state and the next step in a few lines, then continue the work.
