---
name: cadrage
description: >
  Frame a subject before any implementation: a question or study, a bug or a
  feature, thought through in plan mode, written into a Notion ticket, and
  moved to Ready only with the user's agreement. Use when the user says
  "/cadrage", "cadre", "cadrons", "on cadre", "cadrage de", or asks to frame,
  scope or study a subject or a ticket before implementing it.
---

# Cadrage

Takes a ticket URL or ID, or a subject in the user's words. With neither, ask and stop. Nothing gets implemented in this session.

## 1. Open the ticket (outside plan mode)

Plan mode refuses Notion writes, so this comes first. In a session already in plan mode, read only and do these writes after leaving it.

- A ticket: fetch it with its parent. `Ready`, `In Progress`, `Done` or `Cancelled`: ask before framing it again.
- A subject: search the project's tracker (see "Project Notes and Trackers" in `CLAUDE.md`), then create the ticket, in French.
- Set `Status` to `Cadrage`.

## 2. Think in plan mode

Enter plan mode (`EnterPlanMode`). Read the ticket, the code it concerns and the repo's `docs/rules.md` when it exists. Follow the path that fits:

- **Question or study**: answer it with evidence, the viable options, what each costs later, and a recommendation.
- **Bug**: reproduce it, find the root cause and show the evidence, state the expected behavior and the regression test. No fix.
- **Feature**: need, business rules, edge cases, technical plan, verifiable end criteria. More than one session of work: split it into lots, one ticket each.

Ask the user the questions whose answers change the result, with a recommendation for each. On sensitive work, run `design-critic` on the plan.

## 3. Leave plan mode with the whole ticket

The plan presented to the user holds the full ticket content, section by section, so that writing it is copying it. Its approval allows writing the ticket, never implementing.

## 4. Write the ticket

In French, copying what was decided: no new decision at this stage. Keep the text the user wrote.

```markdown
## Besoin
### Demandé (explicite)
### Déduit par l'agent (à confirmer)
## Règles métier
## Questions ouvertes
- [x] <question> : <réponse>
## Décisions
## Plan technique
## Critères de fin
```

Never mix what the user asked for with what the agent inferred. A business rule that outlives the ticket is noted to go into the repo's `docs/rules.md`, in the implementation commit.

## 5. The Ready gate

A ticket can be `Ready` when no question is open, every inference is confirmed or dropped, and the end criteria can be checked. Say which of these is missing, or ask for the user's agreement to move it to `Ready`. Only their explicit yes sets it; otherwise it stays in `Cadrage`. A study that leaves nothing to build: offer `Done` instead, on the same condition.

## 6. Stop

Implementation happens in a fresh session (`notion-ticket`). Offer to launch it with `background-sessions`.
