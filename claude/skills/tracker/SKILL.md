---
name: tracker
description: >
  Find, create or audit a project's private Notion tracker
  (`Projets > <Project> > To Do`) against one shared schema and Kanban view.
  Use when the user says "/tracker", "crée un tracker", "audite les
  trackers", "aligne le tracker", or whenever a project's tracker has to be
  located before reading or filing tickets.
---

# Tracker

Three modes: **find** (default), **create**, **audit**. Uses the `mcp__claude_ai_Notion__*` tools (Notion connector from claude.ai). No tracker URL or ID ever goes into a repository.

## Location

Every tracker is a database named `To Do`, in the page of its project, under the Notion page `Projets`. The project name is the folder name of the main checkout (a worktree folder is not the project):

```bash
basename "$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")"
```

## Shared schema

| Property | Type | Options, in this order (color) |
|---|---|---|
| `Name` | title | |
| `Status` | select | `Needs Triage` (blue), `Cadrage` (yellow), `Ready` (brown), `In Progress` (orange), `Done` (gray), `Cancelled` (purple) |
| `Type` | select | `Bug` (red), `Feature` (blue), `Enhancement` (green), `Study` (pink), `Decision` (purple), `Tech debt` (orange), `Documentation` (gray) |
| `Size` | select | `S` (green), `M` (yellow), `L` (orange), `XL` (red) |
| `Last edited time` | last edited time | |

Optional, added only when the project needs them: `Scope` (multi-select of the project's areas), `Release` (select), `Bloqué par` and `Bloque` (the two sides of one self-relation).

Kanban view: a board named `Kanban`, grouped by `Status`, cards showing `Name`, `Type`, `Size`, plus `Scope` and `Bloqué par` when they exist, sorted by `Size` ascending, `Type` ascending, `Last edited time` descending:

```
GROUP BY "Status"; SHOW "Name", "Type", "Size"; SORT BY "Size" ASC, "Type" ASC, "Last edited time" DESC
```

The three sorts go in one `SORT BY`: repeating the directive keeps only the last one.

The Notion tools cannot reorder view tabs: ask the user to drag `Kanban` first.

## find

1. Fetch the `Projets` page (find it with `notion-search`) and take the child page whose title matches the project name, ignoring case, spaces and hyphens.
2. Fetch that page, then its `To Do` database, for the data source and the schema.
3. No page, no `To Do` database, or several matches: say so and stop. Creating is a separate request.

## create

Only for a project with at least one idea waiting to be filed, or when the user asks for that project's tracker anyway.

1. Run **find** first: never create a second tracker.
2. Create the project page under `Projets` when missing, with a one-line description in French.
3. Create the `To Do` database in that page with the shared schema (`notion-create-database`).
4. Add the Kanban view (`notion-create-view`, type `board`).
5. File the waiting ideas as tickets in French, `Status` `Needs Triage`.

## audit

Takes one project, or every child page of `Projets` that holds a `To Do` database.

### 1. Report the gaps

For each tracker, compare the data source schema and its views with the sections above. A gap is a missing property or option, a `Status` option outside the shared list, or a Kanban view that is missing or differs. Extra properties and extra `Scope` or `Release` options are not gaps: keep them, and mention a property that duplicates a shared one under another name. Present the gaps and the ticket moves they imply, and change nothing until the user agrees.

### 2. Record before changing

- Count the tickets per `Status`, archived ones included.
- List every ticket holding a status that will disappear, with its URL and former status, in the audit's ticket or in the report: moving them erases that distinction.

Query rows through a view (`mode: "view"` on `notion-query-data-sources`, `archive_status: "all"`, follow `next_cursor`) when SQL is refused: its allowance is small and shared by the whole workspace.

### 3. Move tickets, then change the schema

1. Set the tickets in `To Do` or `Ideas` to `Needs Triage`, never `Ready`. Any other unknown status: ask where its tickets go.
2. Query again: **never remove a `Status` option that still carries a ticket**, archived ones included.
3. `ALTER COLUMN "Status" SET SELECT(...)` through `notion-update-data-source`, listing every option to keep: an omitted option is removed. Same rule when adding options to `Type`. A renamed option is a new one, and every page holding the old name loses its value: record the values first, restore them after, trying one page before the rest.
4. Add missing properties, then create or update the Kanban view.
5. Check database page templates for a removed status.

### 4. Verify

Fetch the schema and views again and count per `Status` again: the total of each tracker is unchanged (apart from tickets filed meanwhile, which you name) and no gap is left. Report both counts.
