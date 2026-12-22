---
name: notion-ticket
description: >
  Implement a Ready Notion ticket end-to-end: fetch it, flag it In
  Progress, do the work, keep the ticket updated, stop and wait for the
  user's review before committing anything (unless the ticket's lot runs
  in autonomous mode), then deliver it through `livraison`. Use when the user says "occupe-toi du ticket notion <id>",
  "prends le ticket <id>", or otherwise hands off
  one or several Notion tickets/cards to work on. When several unrelated
  tickets are handed at once, this session keeps one subject and the
  others run in their own background sessions. Requires at least one
  ticket ID or URL, or a criterion to pick tickets from the tracker
  ("les moins coûteux"): with neither, ask for it and do nothing else.
---

# Notion Ticket

Takes one or several arguments: Notion ticket IDs, page IDs, or URLs. If
no ticket was given when this skill was invoked, ask for it and stop:
don't guess which ticket, don't list the database and pick one yourself.

Uses the `mcp__claude_ai_Notion__*` tools (Notion connector from claude.ai).

## Ticket lifecycle

`Needs Triage`, `Cadrage`, `Ready`, `In Progress`, `Done`, `Cancelled`. This
skill only starts a `Ready` ticket:

- `Needs Triage`, `Cadrage` or no status: stop and offer the `cadrage` skill.
- `In Progress`, not started by this session: it is unfinished work, resume
  it with the `reprise` skill.
- `Done` or `Cancelled`: say so and stop.

Never change a status to get past this gate. A tracker without a `Ready`
option: ask.

## Several tickets

When more than one ticket is handed at once, check every status first (only
`Ready` ones are worked or launched, the others are listed with their
status), then split them before starting:

- Group them into subjects. Related tickets (same feature or area, likely
  the same files, one depends on another, or they need the same context)
  form one subject, worked one after the other in the same session.
  Clearly unrelated tickets are separate subjects. When unsure, keep them
  together and say so in the report so the user can split them.
- This session keeps the first subject and works it with the process
  below. Every other subject goes to its own background session through
  the `background-sessions` skill: one prompt per subject listing its
  ticket URLs, each loading this skill there.
- Handing several tickets at once is the go-ahead to launch those
  sessions: don't ask first, unless it would make more than 4 sessions in
  total including this one (each session costs quota); then ask.
- Before starting your own work, tell the user which session handles which
  tickets (session name, ticket titles) and which subject this session
  kept.
- When the user asks to choose tickets from the tracker by a criterion
  (for example "the cheapest ones"), list the chosen tickets with one line
  of reason each in that same message, then proceed as above: their
  criterion is the go-ahead. With no ticket and no criterion, the rule
  above still applies: ask and stop.

## Process

### 1. Fetch the ticket

Use `notion-fetch` (or search first with `notion-search` if given a loose
reference instead of a direct ID/URL) to load the ticket's current title,
Status, Scope, Type, and body content. Read the full body: it may already
contain scope notes, links, or prior progress from an earlier session.

When the ticket starts with an « Index du chantier » line, fetch that index
and read its « Consignes du lot » before anything else: they bind this
session (see [Autonomous lot](#autonomous-lot)).

### 2. Flag it In Progress

Once it passed the lifecycle gate and before doing any other work, update the ticket's `Status` property to
`In Progress` via `notion-update-page`. Do this first, not after
finishing: the board should reflect reality while work is happening,
not just at the end.

Don't touch the title format: no `[Type]` prefix, the `Type` select
column already carries that. Don't rename an existing title unless the
user asked you to.

### 3. Do the work

Implement whatever the ticket describes: its decisions are locked, its
"Critères de fin" say when it is done. Read the repo's `docs/rules.md` when
it exists, and update it in the same commit as the code when a business rule
changes. Follow whatever project-specific conventions apply in the repo
(framework skills, CLAUDE.md, existing patterns): this skill only governs the
ticket lifecycle, not how to write the code.

In a repository that uses devslot (a `devslot.toml`, a devslot block in
`.env`, or a devslot message at session start), write code and start
environments only in a devslot worktree: enter one with `EnterWorktree`,
named after the ticket, before the first edit. Reading, searching and
updating the ticket work from the main checkout.

### 4. Keep the ticket updated

As the work progresses (and definitely before finishing), update the
ticket body with the information someone would need to understand what
happened: what was actually built (it may diverge from the original
ask), key decisions, any follow-up left open, relevant commit-to-be
scope. Use `notion-update-page` / append content as needed. Keep it
factual and skimmable, not a transcript of the session.

### 5. Stop: do not commit yet

When the work is done, outside an autonomous lot:

- Leave `Status` at `In Progress` while the user reviews the result.
- **Do not** commit yet. Report that the work is ready for review, with the
  VS Code link to the worktree (format in `livraison`, step 4), and wait.

### 6. Deliver: only after explicit go-ahead

In an autonomous lot, the lot's mode is that go-ahead: run `livraison`
as soon as the work is done and checked. Otherwise, once the user approves the reviewed work, run the `livraison` skill: that
approval covers its review step, as long as the diff has not changed since.
Asked only to commit: use the `commit` skill, push the work branch, and
leave the ticket `In Progress`.

### 7. Move the ticket to Done

Follow `livraison` step 8: `Done` only once the remote base carries the work
(not with `[land] push = false` or a refused push: then it stays `In Progress`
with what is missing), and the session ends with that delivery report, with no
question about the worktree. Set `Status` via `notion-update-page`.
Do the same for every ticket created or flagged In Progress during this
session (e.g. sub-tickets filed for findings) whose work is delivered; leave
any whose work is still open at `In Progress` and say so in the report. The
board is sorted by last edited time, so the ticket lands at the top of the
Done column on its own.

## Autonomous lot

A ticket whose index says « Mode autonome : oui » in its « Consignes du lot »
is run unattended, usually by a session the `pilote` skill launched. The
consignes win over this skill where they differ. In that mode:

- Before any work, check the base of the worktree the session is in:
  `git config branch.<current branch>.devslotBase` must be the lot branch
  named in the index. Anything else (no value, `main`, the main checkout)
  means the session was launched without `ds worktree add`: stop as blocked,
  write no code and push nothing.
- Do not stop for a review (step 5): once the « Critères de fin » are met,
  the project's checks pass, the reviewers the diff calls for have run and
  their findings are fixed, and the real test the index asks for a
  sensitive step has passed, run `livraison`, which lands on the lot branch.
- Never ask the user a question and wait: an idle session reads as finished
  or blocked to the pilot. On a stop condition of the consignes, or a case
  the ticket does not settle, write a dated « Point d'étape » (format of
  `handoff`, step 5) starting with « Bloqué : <cause> », push the work
  branch, leave the ticket `In Progress`, and end with one line starting
  with « Bloqué : ».
- Never release, tag, push `main`, or change a status to pass a gate.
