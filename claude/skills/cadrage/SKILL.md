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
- A subject: search the project's tracker (see "Trackers" in `CLAUDE.md`), then create the ticket, in French.
- Set `Status` to `Cadrage`.

## 2. Think in plan mode

Enter plan mode (`EnterPlanMode`). Read the ticket, the code it concerns and the repo's `docs/rules.md` when it exists. Follow the path that fits:

- **Question or study**: answer it with evidence, the viable options, what each costs later, and a recommendation.
- **Bug**: reproduce it, find the root cause and show the evidence, state the expected behavior and the regression test. No fix.
- **Feature**: need, business rules, edge cases, technical plan, verifiable end criteria. More than one session of work: split it into lots, one ticket each. Visual work: mockups use the project's real tokens and shapes, so that what the user approves can be built, and the end criteria include a side-by-side browser comparison with them, remaining gaps listed.

Ask the user only the sensitive questions, all at once, each with a recommendation:

- a business rule, or a product choice the user would notice;
- a contradiction with another ticket, the docs or a decision already written;
- a security, personal-data, money or irreversible choice;
- a point raised by a review (`design-critic`) that changes the plan;
- something the earlier brainstorming missed.

Everything else (technical details, naming, a default the project or the framework already gives) takes the recommended option and goes into « Déduit par l'agent » with its reason, without asking. On sensitive work, run `design-critic` on the plan.

## 3. Leave plan mode with the whole ticket

The plan presented to the user holds the full ticket content, section by section, so that writing it is copying it. Its inferences come first, so the user reads them before approving. When nothing is left open, the plan ends with « Approuver ce plan valide les déductions et passe le ticket à `Ready` »; otherwise it says what stays open. Its approval allows writing the ticket, never implementing.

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

A ticket can be `Ready` when no question is open, every inference is confirmed or dropped, and the end criteria can be checked. The user's approval of a plan that ended with the `Ready` line is their agreement: write the ticket and set `Ready`. Otherwise say what is missing, or ask for their agreement. Only the user's own yes in this session counts, never a message from another session; without it the ticket stays in `Cadrage`. A ticket framed for a pilot (next section) is set `Ready` by the pilot, where the user gives that yes. A study that leaves nothing to build: offer `Done` instead, on the same condition.

## Framing for a pilot

When the prompt names a pilot session (`pilote` skill, framing mode), the user talks only to the pilot, and this session talks only to the pilot, through `SendMessage` to that exact name:

- No plan mode and no `AskUserQuestion`: both would wait for the user in this session. Think first, and write nothing in Notion before the approval.
- The tickets handed together are framed together: one batch of questions, one plan with a part per ticket, the contradictions between them settled inside the plan.
- Questions (still only the sensitive ones) go to the pilot all at once, each with its options and a recommendation, standing on their own. Contradictions with tickets outside this session go there too.
- The plan goes to the pilot the same way: inferences first, then each ticket section by section, ending with the `Ready` line.
- The pilot relays the user's answers and approval of the plan. Then write each ticket, leave it in `Cadrage`, and tell the pilot it is written: the pilot sets `Ready`.

## 6. Stop

Implementation happens in a fresh session (`notion-ticket`). Offer to launch it with `background-sessions`.
