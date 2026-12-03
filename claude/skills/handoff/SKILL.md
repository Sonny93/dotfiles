---
name: handoff
description: >
  End a session on unfinished work: wip commit, branch push and a checkpoint
  in the Notion ticket so a fresh session can pick it up. Use when the user
  says "/handoff", "handoff", "fais le handoff", "on s'arrête là", or
  otherwise asks to stop and hand the work over. Invoking this skill IS the
  go-ahead for the wip commit and the branch push.
---

# Handoff

## 1. Check the branch

The current branch must be a work branch. On `main` or `master`, stop and tell the user.

## 2. Commit the work in progress

Run `git status`, stage the relevant files by name (never `git add -A`) and check that nothing secret gets in. Commit with the subject `wip: <subject>`, no assistant attribution, never `--no-verify`. Nothing to commit: skip.

## 3. Push the branch

`git push -u origin <branch>`, without reviewing the diff. When the history of the worktree's dedicated branch was rewritten, `git push --force-with-lease -u origin <branch>` (the flag right after `push`, where the permission rule matches it); never `--force`, never main.

## 4. Stop the environment

In a devslot repository, run `ds down` (it keeps the data).

## 5. Write the checkpoint

With the `mcp__claude_ai_Notion__*` tools, append to the ticket a dated "Point d'étape" section, written in French:

- what is done and what remains
- decisions and open questions
- branch, worktree path and devslot state
- the next command to run

The status stays `In Progress`. Without a ticket, give the checkpoint in the reply.

## 6. Report

Never run `ds worktree land`, never delete the worktree (it stays until delivery), never mark the ticket `Done`. Report briefly.
